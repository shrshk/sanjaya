import SwiftUI

/// Hold it, talk, let go. Sliding away before letting go throws it away. A quick tap goes to the next language.
struct VoiceKey: View {
    let model: ClientModel
    @GestureState private var drag: CGSize?
    @State private var isAway = false
    @State private var pressed = ContinuousClock.now

    private var isOn: Bool { [.preparing, .listening].contains(model.voice.stage) }

    var body: some View {
        Image(systemName: isOn ? "mic.fill" : "mic")
            .font(.title3)
            .foregroundStyle(isOn ? AnyShapeStyle(.indigo) : AnyShapeStyle(.primary))
            .scaleEffect(drag == nil ? 1 : 1.25)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: drag == nil)
            .frame(width: 40, height: 40)
            .overlay(alignment: .bottomTrailing) {
                if model.voice.languages.count > 1 {
                    Text(model.voice.language.name.prefix(1)).font(.system(size: 11, weight: .bold)).foregroundStyle(.indigo)
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).updating($drag) { value, drag, _ in drag = value.translation })
            .onChange(of: drag) { old, new in
                if let new {
                    if old == nil {
                        pressed = .now
                        model.talk()
                    }
                    isAway = hypot(new.width, new.height) > 90
                } else if old != nil {
                    // Also when the system takes the touch away.
                    if isAway {
                        model.voice.cancel()
                    } else if model.voice.languages.count > 1, .now - pressed < .milliseconds(250) {
                        model.voice.nextLanguage()
                    } else {
                        model.voice.release()
                    }
                    isAway = false
                }
            }
            .accessibilityLabel("Talk to the Mac")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if isOn { model.voice.release() } else { model.talk() } }
    }
}

/// What was heard, at the bottom of the picture.
struct VoiceBanner: View {
    let voice: Voice

    var body: some View {
        Group {
            if voice.stage != .off {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .foregroundStyle(.indigo)
                        .symbolEffect(.variableColor.iterative, isActive: voice.stage == .listening)
                    Text(words).lineLimit(3).truncationMode(.head)
                }
                .font(.callout)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: .rect(cornerRadius: 18))
                .padding(10)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.snappy(duration: 0.2), value: voice.stage == .off)
        .allowsHitTesting(false)
    }

    private var symbol: String {
        switch voice.stage {
        case .note: "info.circle"
        case .sending: "arrow.up.circle"
        default: "waveform"
        }
    }

    private var words: String {
        switch voice.stage {
        case .note(let words): words
        case .preparing: voice.text.isEmpty ? "One moment…" : voice.text
        default: voice.text.isEmpty ? "Listening…" : voice.text
        }
    }
}
