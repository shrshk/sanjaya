import CoreImage.CIFilterBuiltins
import SanjayaCrypto
import SwiftUI

struct PairingView: View {
    let session: HostSession

    var body: some View { PairingCode(session: session).padding(28).frame(width: 440, height: 520) }
}

/// The code to scan. Pairing is open for as long as this is on the screen.
struct PairingCode: View {
    let session: HostSession
    @State private var text: String?
    @State private var devicesBefore = 0
    @State private var isExpired = false

    var body: some View {
        VStack(spacing: 16) {
            if session.devices.count > devicesBefore, session.offer == nil {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(.green)
                Text("\(session.devices.last?.name ?? "Your phone") is paired").font(.title2.bold())
                Text("It can connect on its own from now on. To remove it, use the Sanjaya menu.").foregroundStyle(.secondary)
            } else if let text, let code = QRCode.image(text), !isExpired {
                Text("Scan this with your iPhone").font(.title2.bold())
                Text("Use the Camera app, or the scan button in Sanjaya.").foregroundStyle(.secondary)
                Image(nsImage: code).interpolation(.none).resizable().frame(width: 300, height: 300)
                    .padding(12).background(.white, in: .rect(cornerRadius: 12))
                    .accessibilityLabel("Pairing code")
                Text("Anyone who scans it can control this Mac. It works once, for five minutes.").foregroundStyle(.secondary)
            } else if text == nil {
                ProgressView()
                Text(session.problem ?? "Making a code…").foregroundStyle(.secondary)
            } else {
                Text("This code is too old").font(.title2.bold())
                Button("Make a New Code", action: open).keyboardShortcut(.defaultAction)
            }
        }
        .multilineTextAlignment(.center)
        .onAppear(perform: open)
        .onChange(of: session.port) { if text == nil, session.port != nil { open() } }
        .onDisappear { session.closePairing() }
        .task(id: text) {
            guard let offer = session.offer else { return }
            try? await Task.sleep(for: .seconds(offer.expires.timeIntervalSinceNow))
            if !Task.isCancelled { isExpired = true }
        }
    }

    private func open() {
        devicesBefore = session.devices.count
        text = session.openPairing()
        isExpired = false
    }

}

enum QRCode {
    static func image(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return NSImage(cgImage: drawn, size: image.extent.size)
    }
}
