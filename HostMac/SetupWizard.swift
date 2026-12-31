import ServiceManagement
import SwiftUI

/// Everything a new Mac needs, one thing at a time. A step that macOS confirms goes on to the next by itself. macOS restarts
/// the app for Screen Recording, so the wizard picks up at the first thing still missing.
struct SetupWizard: View {
    enum Step: Int, CaseIterable { case welcome, control, see, reach, pair, voice, done }

    let session: HostSession
    @State var step: Step
    @State private var reach = Reach.chosen ?? (Tailscale.state == .on ? .anywhere : .home)
    @State private var tailscale = Tailscale.state
    @State private var hasSkyfall = SkyfallRequests.isInstalled
    @State private var opensAtLogin = !UserDefaults.standard.bool(forKey: Self.finishedKey) || SMAppService.mainApp.status == .enabled
    @Environment(\.dismiss) private var dismiss
    private static let finishedKey = "hasFinishedSetup"

    @MainActor static func firstStep(_ session: HostSession) -> Step {
        let canControl = InputInjector.isAllowed, canSee = ScreenPermission.isOn
        if !canControl { return canSee || !session.devices.isEmpty ? .control : .welcome }
        if !canSee { return .see }
        return Reach.chosen != nil && session.devices.isEmpty ? .pair : .reach
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 0) { page }.frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            footer
        }
        .padding(28)
        .frame(width: 540, height: 580)
        .task {
            while !Task.isCancelled {
                tailscale = Tailscale.state
                hasSkyfall = SkyfallRequests.isInstalled
                if step == .control, InputInjector.isAllowed { go(.see) }
                if step == .see, ScreenPermission.isOn { go(.reach) }
                try? await Task.sleep(for: .milliseconds(700))
            }
        }
        .onChange(of: session.devices.count) { before, now in if step == .pair, now > before { go(.voice) } }
    }

    private func go(_ next: Step) {
        withAnimation(.snappy) { step = next }
        // One click at the start leads through both questions of macOS.
        if next == .control, !InputInjector.isAllowed { InputPermission.ask() }
        if next == .see, !ScreenPermission.isOn { ScreenPermission.ask() }
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome:
            title("Your Mac, on your iPhone", "Setting up takes about two minutes. macOS will ask you to allow two things.") {
                Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 128, height: 128)
            }
            promise
        case .control:
            title("Let Sanjaya type and point", "In the window macOS opened, turn on Sanjaya Host under Accessibility.") { symbol("keyboard") }
            waiting("Waiting for Accessibility…") { InputPermission.ask() }
        case .see:
            title(
                "Let Sanjaya see the screen",
                "Turn on Sanjaya Host under Screen & System Audio Recording. Sound is never recorded. If macOS offers Quit & Reopen, "
                    + "choose it, and this window comes back.") { symbol("rectangle.inset.filled.and.person.filled") }
            waiting("Waiting for Screen Recording…") { ScreenPermission.ask() }
            Button("I turned it on, but nothing happens") { ScreenPermission.reopen() }.buttonStyle(.link)
        case .reach:
            title("Where will you use it?", "You can change this later under Setup in the Sanjaya menu.") { EmptyView() }
            VStack(spacing: 12) {
                ChoiceCard(
                    "Home Wi-Fi only", "Nothing else to install. The phone must be on the same network as this Mac.", "wifi",
                    isChosen: reach == .home) { reach = .home }
                ChoiceCard(
                    "Anywhere, with Tailscale", "A free private network between your own devices. Works away from home too.", "globe",
                    isChosen: reach == .anywhere) { reach = .anywhere }
                if reach == .anywhere { tailscaleSteps }
            }
            .padding(.top, 20)
        case .pair:
            PairingCode(session: session)
        case .voice:
            title("Do you want to use your voice?", "It is optional. You can change this later under Voice in the Sanjaya menu.") { EmptyView() }
            VoiceSetup(session: session, hasSkyfall: hasSkyfall).padding(.top, 20)
        case .done:
            title("You're all set", "Open Sanjaya on your phone whenever you need this Mac.") {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 72)).foregroundStyle(.green)
            }
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Open Sanjaya when I log in", isOn: $opensAtLogin)
                Label("Sanjaya lives in the menu bar. Its eye fills in while a phone is connected.", systemImage: "menubar.rectangle")
                Label("This Mac must be awake and unlocked. Sanjaya cannot wake it yet.", systemImage: "moon.zzz")
            }
            .padding(.top, 24)
        }
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { one in
                    Circle().fill(one == step ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
                }
            }
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
            Spacer()
            if step == .pair { Button("Back") { go(.reach) } }
            if step == .voice { Button("Back") { go(.pair) } }
            switch step {
            case .welcome: next("Set Up") { go(InputInjector.isAllowed ? .see : .control) }
            case .control, .see: EmptyView()
            case .reach:
                next("Continue") {
                    Reach.chosen = reach
                    go(.pair)
                }
                .disabled(reach == .anywhere && tailscale != .on)
            case .pair: if !session.devices.isEmpty { next("Skip") { go(.voice) } }
            case .voice: next("Continue") { go(.done) }.disabled(session.voice.isOn && !hasSkyfall)
            case .done: next("Finish", action: finish)
            }
        }
        .frame(height: 32)
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.finishedKey)
        let login = SMAppService.mainApp
        if opensAtLogin != (login.status == .enabled) { try? opensAtLogin ? login.register() : login.unregister() }
        dismiss()
    }

    // MARK: Pieces

    private func title(_ text: String, _ detail: String, @ViewBuilder picture: () -> some View) -> some View {
        VStack(spacing: 14) {
            picture()
            Text(text).font(.title.bold())
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.center)
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 60)).foregroundStyle(.tint).frame(height: 84)
    }

    private func next(_ text: String, action: @escaping () -> Void) -> some View {
        Button(text, action: action).keyboardShortcut(.defaultAction).controlSize(.large)
    }

    private func waiting(_ text: String, again: @escaping () -> Void) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(text)
            }
            Button("Open Settings Again", action: again)
        }
        .padding(.vertical, 24)
    }

    private var promise: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("No account with us, and no server of ours in between", systemImage: "person.crop.circle.badge.xmark")
            Label("Only phones you pair get in, and everything is encrypted", systemImage: "lock.fill")
            Label("Nothing you see or type is saved", systemImage: "eye.slash")
        }
        .padding(.top, 28)
    }

    private var tailscaleSteps: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Label("On this Mac", systemImage: tailscale == .on ? "checkmark.circle.fill" : "1.circle").font(.headline)
                    .foregroundStyle(tailscale == .on ? .green : .primary)
                switch tailscale {
                case .on: Text("Tailscale is connected.")
                case .off:
                    Text("Tailscale is here but not connected. Open it and sign in.")
                    Button("Open Tailscale") { Tailscale.open() }
                case .missing:
                    Text("Install Tailscale and sign in.")
                    Button("Get Tailscale…") { Tailscale.open() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Label("On your phone", systemImage: "2.circle").font(.headline)
                HStack(alignment: .top) {
                    if let code = QRCode.image(Tailscale.phoneApp) {
                        Image(nsImage: code).interpolation(.none).resizable().frame(width: 76, height: 76)
                            .padding(5).background(.white, in: .rect(cornerRadius: 6)).accessibilityLabel("Tailscale in the App Store")
                    }
                    Text("Scan to get Tailscale. Sign in with the same account.").fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.callout)
        .padding(.horizontal, 6)
    }
}

/// One of a few answers, of which one is chosen.
struct ChoiceCard: View {
    private let name, detail, symbol: String
    private let isChosen: Bool
    private let choose: () -> Void

    init(_ name: String, _ detail: String, _ symbol: String, isChosen: Bool, choose: @escaping () -> Void) {
        self.name = name
        self.detail = detail
        self.symbol = symbol
        self.isChosen = isChosen
        self.choose = choose
    }

    var body: some View {
        Button { withAnimation(.snappy) { choose() } } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.headline)
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary)).font(.title3)
            }
            .padding(14)
            .contentShape(.rect)
            .background(.quaternary.opacity(isChosen ? 0.7 : 0.3), in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
