import SanjayaCrypto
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
            .onOpenURL { model.offer($0) }
            #if DEBUG && TINYASR
            .task { if VoiceCheck.isWanted { await VoiceCheck.run() } }
            #endif
            .background {
                // Apart from the other alert, because one view shows only one.
                Color.clear.alert(
                    "Pair with \(model.offered?.name ?? "this Mac")?", isPresented: Binding { model.offered != nil && !lock.isLocked } set: { if !$0 { model.offered = nil } },
                    presenting: model.offered
                ) { offer in
                    Button("Pair") { _ = model.pair(offer.text) }
                    Button("Cancel", role: .cancel) {}
                } message: { _ in
                    Text("Only go on if you just scanned this code on your own Mac.")
                }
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
