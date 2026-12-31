import SanjayaProtocol
import SwiftUI

extension SpokenLanguage {
    var name: String {
        switch self {
        case .hindi: "Hindi"
        case .telugu: "Telugu"
        }
    }
}

extension HostSession {
    func isSpoken(_ language: SpokenLanguage) -> Binding<Bool> {
        Binding { self.voice.languages.contains(language) } set: { isOn in
            if isOn { self.voice.languages.insert(language) } else { self.voice.languages.remove(language) }
        }
    }
}

enum SkyfallApp {
    static func get() { NSWorkspace.shared.open(URL(string: "https://github.com/PycKamil/skyfall/releases/latest")!) }
}

/// The same choices as in the setup, for later.
struct VoiceMenu: View {
    @Bindable var session: HostSession

    var body: some View {
        Menu("Voice") {
            if SkyfallRequests.isInstalled {
                Toggle("Use Voice with Skyfall", isOn: $session.voice.isOn)
                Divider()
                Text("English is always included")
                ForEach(SpokenLanguage.allCases, id: \.self) { language in
                    Toggle(language.name, isOn: session.isSpoken(language))
                }
                .disabled(!session.voice.isOn || !SkyfallRequests.canTranslate)
            } else {
                Text("Voice needs Skyfall on this Mac")
                Button("Get Skyfall…") { SkyfallApp.get() }
            }
        }
    }
}

/// The setup's page.
struct VoiceSetup: View {
    @Bindable var session: HostSession
    let hasSkyfall: Bool

    var body: some View {
        VStack(spacing: 12) {
            ChoiceCard("No voice", "Type and point as usual. You can turn voice on later.", "keyboard", isChosen: !session.voice.isOn) {
                session.voice.isOn = false
            }
            ChoiceCard(
                "Voice, with Skyfall", "Hold a key on your phone and say what you want. Skyfall, a separate free app, does it on this Mac.",
                "mic", isChosen: session.voice.isOn
            ) { session.voice.isOn = true }
            if session.voice.isOn { details }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasSkyfall {
                Label("Skyfall is on this Mac.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                HStack {
                    Text("Install Skyfall and open it once.")
                    Button("Get Skyfall…") { SkyfallApp.get() }
                }
            }
            Label("English is included and needs nothing extra.", systemImage: "checkmark")
            ForEach(SpokenLanguage.allCases, id: \.self) { language in
                Toggle("Also \(language.name)", isOn: session.isSpoken(language)).disabled(!SkyfallRequests.canTranslate)
            }
            Text(
                SkyfallRequests.canTranslate
                    ? "These use about 300 MB of memory on this Mac, only while you talk and for two minutes after."
                    : "This copy of Sanjaya was built without other languages."
            )
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
    }
}
