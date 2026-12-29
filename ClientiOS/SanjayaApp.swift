import SwiftUI

@main
struct SanjayaApp: App {
    var body: some Scene {
        WindowGroup {
            ContentUnavailableView(
                "No Macs yet",
                systemImage: "desktopcomputer",
                description: Text("Macs running Sanjaya Host will show up here.")
            )
        }
    }
}
