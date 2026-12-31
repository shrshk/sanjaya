#if DEBUG
import SanjayaProtocol
import SwiftUI

/// `Sanjaya Host --setup-pictures`: draws every step of the setup into a folder, without showing a window.
/// Quit the installed app first: the pairing step listens on the same port.
@MainActor
enum SetupPictures {
    static func run(_ session: HostSession) {
        Task {
            let folder = FileManager.default.temporaryDirectory.appending(path: "sanjaya-setup")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let chosen = session.voice
            session.voice = VoiceOffer(isOn: true, languages: [.hindi])
            for step in SetupWizard.Step.allCases {
                let view = NSHostingView(rootView: SetupWizard(session: session, step: step).background(Color(nsColor: .windowBackgroundColor)))
                view.frame = CGRect(origin: .zero, size: view.fittingSize)
                let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                try? await Task.sleep(for: .milliseconds(500))
                if let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(step.rawValue)-\(step).png"))
                }
            }
            session.voice = chosen
            try? Data().write(to: folder.appending(path: "done"))
            NSApplication.shared.terminate(nil)
        }
    }
}
#endif
