import SwiftUI

@main
enum Main {
    static func main() {
        #if DEBUG
        if let mode = CodecSpike.requestedMode { CodecSpike.run(mode) }
        #endif
        HingeHostApp.main()
    }
}

struct HingeHostApp: App {
    var body: some Scene {
        MenuBarExtra("Hinge", systemImage: "rectangle.on.rectangle") {
            Text("Not sharing")
            Divider()
            Button("Quit Hinge") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
