import LocalAuthentication
import Observation
import SwiftUI

/// Asks for Face ID before the Mac can be seen or used, because a paired phone is a key to the Mac.
@MainActor @Observable
final class AppLock {
    var isOn = UserDefaults.standard.object(forKey: AppLock.key) as? Bool ?? true {
        didSet { UserDefaults.standard.set(isOn, forKey: Self.key) }
    }
    private(set) var isLocked: Bool
    @ObservationIgnored private var left: ContinuousClock.Instant?
    /// The question itself makes the app inactive for a moment, which must not bring up another one.
    @ObservationIgnored private var hasAsked = false
    private static let key = "asksForFaceID"
    /// Looking something up in another app and coming back does not ask again.
    private static let grace = Duration.seconds(60)

    init() {
        isLocked = false
        isLocked = isOn
    }

    func leave() {
        left = .now
        hasAsked = false
    }

    /// True when the app may go on now.
    func enter() async -> Bool {
        if isOn, let left, .now - left > Self.grace { isLocked = true }
        left = nil
        if isLocked, !hasAsked { await unlock() }
        return !isLocked
    }

    func unlock() async {
        hasAsked = true
        let context = LAContext()
        // Face ID, and the passcode when that fails. Without a passcode there is nothing to ask for.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            isLocked = false
            return
        }
        if (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock to use your Mac")) == true {
            isLocked = false
        }
    }
}

/// Hides the Mac's screen while the app is locked, and from the app switcher.
struct LockCover: View {
    let lock: AppLock
    let unlocked: () -> Void

    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 20) {
                Image(systemName: "eye.slash").font(.system(size: 44)).foregroundStyle(.secondary)
                if lock.isLocked {
                    Button("Unlock") {
                        Task {
                            await lock.unlock()
                            if !lock.isLocked { unlocked() }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }
}
