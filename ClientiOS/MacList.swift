import AVFoundation
import SwiftUI
import VisionKit

struct MacList: View {
    let model: ClientModel
    @Bindable var lock: AppLock
    @State private var isScanning = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.macs) { mac in
                    Button { model.open(mac) } label: {
                        Label(mac.name, systemImage: "desktopcomputer").font(.headline).padding(.vertical, 8)
                    }
                    .swipeActions { Button("Remove", role: .destructive) { model.forget(mac) } }
                }
            }
            .overlay {
                if model.macs.isEmpty {
                    FirstSteps { isScanning = true } demo: { model.openDemo() }
                }
            }
            .navigationTitle("Sanjaya")
            .toolbar {
                Menu("Settings", systemImage: "ellipsis") {
                    Toggle("Ask for Face ID", systemImage: "faceid", isOn: $lock.isOn)
                    Button("Try the Demo", systemImage: "sparkles.rectangle.stack") { model.openDemo() }
                }
                if !model.macs.isEmpty { Button("Add a Mac", systemImage: "qrcode.viewfinder") { isScanning = true } }
            }
        }
        .sheet(isPresented: $isScanning) { ScanView(model: model) }
    }
}

private struct FirstSteps: View {
    let scan: () -> Void
    let demo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Your Mac, in your hands").font(.title.bold())
            step(1, "Get Sanjaya Host on your Mac", "It is at github.com/shrshk/sanjaya.")
            step(2, "Open it and follow its setup", "It asks where you will use it: at home, or anywhere with Tailscale.")
            step(3, "Scan the code", "With this button or the Camera app, on the same Wi-Fi as the Mac.")
            Button(action: scan) { Text("Scan the Code").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).controlSize(.large)
            Button(action: demo) { Text("Try It Without a Mac").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).controlSize(.large)
            Label("No account and no server. Your Mac's screen comes straight here, encrypted.", systemImage: "lock.fill")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: 480)
    }

    private func step(_ number: Int, _ title: String, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "\(number).circle.fill").font(.title2).foregroundStyle(.indigo)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ScanView: View {
    let model: ClientModel
    @State private var isWrong = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Group {
                if [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) {
                    ContentUnavailableView {
                        Label("The camera is off for Sanjaya", systemImage: "camera")
                    } description: {
                        Text("Sanjaya only uses it to scan the code on your Mac.")
                    } actions: {
                        Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                            .buttonStyle(.borderedProminent)
                    }
                } else if DataScannerViewController.isSupported {
                    CodeScanner { text in
                        isWrong = !model.pair(text)
                        if !isWrong { dismiss() }
                    }
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        Text(isWrong ? "That is not a Sanjaya code" : "Point the camera at the code on your Mac")
                            .padding().background(.regularMaterial, in: .capsule).padding()
                    }
                } else {
                    ContentUnavailableView("This device cannot scan codes", systemImage: "camera")
                }
            }
            .toolbar { Button("Cancel") { dismiss() } }
        }
    }
}

private struct CodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onCode = onCode
        // The first time this also asks for the camera.
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) { scanner.stopScanning() }

    func makeCoordinator() -> Coordinator { Coordinator(onCode) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onCode: (String) -> Void
        init(_ onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items { if let text = code.payloadStringValue { return onCode(text) } }
        }
    }
}
