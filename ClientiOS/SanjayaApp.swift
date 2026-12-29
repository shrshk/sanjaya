import SwiftUI

@main
struct SanjayaApp: App {
    @State private var model = ClientModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let mac = model.current { SessionView(model: model, mac: mac) } else { MacList(model: model) }
            }
            .alert("Sanjaya", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) {
            } message: {
                Text(model.problem ?? "")
            }
        }
        .onChange(of: phase) { _, phase in
            // Inactive also happens for a banner or the control centre, so only the background counts.
            if phase == .background { model.pause() } else if phase == .active { model.resume() }
        }
    }
}
