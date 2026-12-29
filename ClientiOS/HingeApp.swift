import SwiftUI

@main
struct HingeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentUnavailableView(
                "No Macs yet",
                systemImage: "desktopcomputer",
                description: Text("Macs running Hinge Host will show up here.")
            )
        }
    }
}
