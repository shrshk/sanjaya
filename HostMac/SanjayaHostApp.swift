import SwiftUI

@main
enum Main {
    static func main() {
        #if DEBUG
        if let mode = CodecSpike.requestedMode { CodecSpike.run(mode) }
        #endif
        SanjayaHostApp.main()
    }
}

struct SanjayaHostApp: App {
    var body: some Scene {
        MenuBarExtra("Sanjaya", systemImage: "rectangle.on.rectangle") {
            Text("Not sharing")
            Divider()
            Button("Quit Sanjaya") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
