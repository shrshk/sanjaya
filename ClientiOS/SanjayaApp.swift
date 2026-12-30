import SwiftUI

@main
struct SanjayaApp: App {
    @State private var model = ClientModel()
    @State private var lock = AppLock()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let mac = model.current { SessionView(model: model, lock: lock, mac: mac) } else { MacList(model: model, lock: lock) }
            }
            .overlay { if phase != .active || lock.isLocked { LockCover(lock: lock) { model.resume() } } }
            .alert("Sanjaya", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) {
            } message: {
                Text(model.problem ?? "")
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            // Inactive also happens for a banner or the control centre, so only the background counts.
            if phase == .background {
                model.pause()
                lock.leave()
            } else if phase == .active {
                // The question can outlast the app being in front.
                Task { if await lock.enter(), UIApplication.shared.applicationState != .background { model.resume() } }
            }
        }
    }
}
