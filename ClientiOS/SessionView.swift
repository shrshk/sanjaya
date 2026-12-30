import AVFoundation
import SanjayaProtocol
import SwiftUI

/// The Mac's screen above, its keyboard and trackpad below.
struct SessionView: View {
    let model: ClientModel
    let lock: AppLock
    let mac: SavedMac
    @AppStorage("showsNumbers") private var showsNumbers = true

    var body: some View {
        halves
            .background(.black)
            .persistentSystemOverlays(.hidden)
            .statusBarHidden()
            .defersSystemGestures(on: .all)
            .preferredColorScheme(.dark)
    }

    @ViewBuilder private var halves: some View {
        if #available(iOS 27.1, *) {
            ArrangementView { picture } secondary: { controls }
                .arrangementViewStyle(.split.axes(.vertical))
        } else {
            VStack(spacing: 0) {
                picture
                controls
            }
        }
    }

    private var picture: some View {
        ScreenPicture(model: model)
            .overlay {
                if model.state != .connected {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(model.state == .connecting ? "Connecting to \(mac.name)…" : "Looking for \(mac.name)…")
                        if model.isStuck { StuckHelp { model.close() } }
                    }
                    .padding(24).background(.regularMaterial, in: .rect(cornerRadius: 16))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) {
                if showsNumbers, model.state == .connected { SessionNumbers(model: model) }
            }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            SessionBar(model: model, lock: lock, showsNumbers: $showsNumbers)
            ControlSurface(model: model, isOn: model.state == .connected, showsKeys: model.showsKeys)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StuckHelp: View {
    let close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("The Mac is awake and Sanjaya Host is in its menu bar", systemImage: "desktopcomputer")
            Label("Both are on the same Wi-Fi, or both on Tailscale", systemImage: "wifi")
            Label("Local Network is on for Sanjaya in Settings", systemImage: "network")
        }
        .font(.footnote).foregroundStyle(.secondary)
        HStack {
            Button("Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
            Button("Stop", role: .cancel, action: close)
        }
        .buttonStyle(.bordered)
    }
}

/// Along the fold: the Mac's open apps, and what is not on a Mac keyboard.
private struct SessionBar: View {
    @Bindable var model: ClientModel
    @Bindable var lock: AppLock
    @Binding var showsNumbers: Bool

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Text size", systemImage: "textformat.size", selection: $model.textSize) {
                    Text("Normal").tag(TextSize.normal)
                    Text("Large").tag(TextSize.large)
                    Text("Larger").tag(TextSize.larger)
                }
                .pickerStyle(.menu)
                Toggle("Ask for Face ID", systemImage: "faceid", isOn: $lock.isOn)
                Toggle("Show delay", systemImage: "speedometer", isOn: $showsNumbers)
                Button("Disconnect", systemImage: "xmark") { model.close() }
            } label: {
                Label("Session", systemImage: "ellipsis").frame(width: 36, height: 40).contentShape(.rect)
            }
            AppRow(model: model)
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in texts.forEach(model.type) }
            }
            .controlSize(.mini).disabled(model.state != .connected)
            Button { model.toggleKeys() } label: {
                Label(
                    model.showsKeys ? "Hide keys" : "Show keys",
                    systemImage: model.showsKeys ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.title3)
                    .frame(width: 44, height: 40)
                    .contentShape(.rect)
            }
        }
        .labelStyle(.iconOnly)
        .tint(.primary)
        .padding(.horizontal, 8)
        .frame(height: 42)
    }
}

private struct AppRow: View {
    let model: ClientModel

    var body: some View {
        ScrollViewReader { row in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(model.apps) { app in
                        Button { model.send(.bringForward(app: app.id)) } label: { icon(app) }
                            .buttonStyle(Springy())
                            .accessibilityLabel(app.name)
                            .accessibilityAddTraits(app.isFront ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .onChange(of: model.apps.first(where: \.isFront)?.id) { _, front in
                withAnimation { row.scrollTo(front) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func icon(_ app: OpenApp) -> some View {
        VStack(spacing: 2) {
            Group {
                if let image = model.icons[app.id] {
                    Image(uiImage: image).resizable()
                } else {
                    RoundedRectangle(cornerRadius: 7).fill(.quaternary)
                }
            }
            .frame(width: 30, height: 30)
            .opacity(app.isFront ? 1 : 0.65)
            Capsule().fill(app.isFront ? AnyShapeStyle(.indigo) : AnyShapeStyle(.clear)).frame(width: 14, height: 3)
                .animation(.snappy(duration: 0.2), value: app.isFront)
        }
        .frame(width: 38, height: 40)
        .contentShape(.rect)
    }
}

/// Gives under the finger at once and springs back.
private struct Springy: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .animation(configuration.isPressed ? nil : .spring(duration: 0.3, bounce: 0.5), value: configuration.isPressed)
    }
}

/// How the session is doing, on a corner of the picture.
private struct SessionNumbers: View {
    let model: ClientModel
    @State private var numbers = VideoSink.Numbers()

    var body: some View {
        Text(line)
            .font(.caption2.monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(0.55), in: .capsule)
            .padding(6)
            .allowsHitTesting(false)
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    numbers = model.video.takeNumbers()
                }
            }
    }

    private var line: String {
        func ms(_ value: Double?) -> String { value.map { "\(Int($0.rounded())) ms" } ?? "–" }
        let megabits = numbers.megabits.formatted(.number.precision(.fractionLength(1)))
        return "\(ms(numbers.delay)) delay · \(numbers.framesPerSecond) fps · \(megabits) Mbps · \(ms(numbers.roundTrip)) ping"
    }
}

/// The picture. A tap on it clicks there.
private struct ScreenPicture: UIViewRepresentable {
    let model: ClientModel

    func makeUIView(context: Context) -> PictureView { PictureView(model) }
    func updateUIView(_ view: PictureView, context: Context) {}

    final class PictureView: UIView {
        private let model: ClientModel
        private var video: VideoSink { model.video }
        private var settled: Task<Void, Never>?
        private var lastTap = (time: 0.0, place: CGPoint.zero, count: UInt8(0))

        init(_ model: ClientModel) {
            self.model = model
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            layer.addSublayer(video.layer)
            layer.addSublayer(model.pointer.layer)
            video.onSize = { [weak self] in Task { @MainActor in self?.placePointer() } }
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            isAccessibilityElement = true
            accessibilityLabel = "Mac screen"
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            video.layer.frame = bounds
            CATransaction.commit()
            placePointer()
            // Folding goes through many sizes. Only the last one is worth a new picture size.
            settled?.cancel()
            let pixels = CGSize(width: bounds.width * traitCollection.displayScale, height: bounds.height * traitCollection.displayScale)
            guard pixels.width > 0, pixels.height > 0 else { return }
            settled = Task { [model] in
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { model.setSpace(pixels) }
            }
        }

        private func placePointer() {
            model.pointer.picture = video.size.map { AVMakeRect(aspectRatio: $0, insideRect: bounds) } ?? .zero
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            guard let size = video.size else { return }
            let picture = AVMakeRect(aspectRatio: size, insideRect: bounds)
            let place = tap.location(in: self)
            guard picture.contains(place) else { return }
            let now = CACurrentMediaTime()
            let isAgain = now - lastTap.time < 0.4 && hypot(place.x - lastTap.place.x, place.y - lastTap.place.y) < 20
            let count = isAgain ? min(lastTap.count + 1, 3) : 1
            // The second tap of a double click lands on the same spot as the first.
            let spot = isAgain ? lastTap.place : place
            lastTap = (now, spot, count)
            model.send(.pointerTo(x: Float((spot.x - picture.minX) / picture.width), y: Float((spot.y - picture.minY) / picture.height)))
            model.send(.button(.left, isDown: true, clicks: count))
            model.send(.button(.left, isDown: false, clicks: count))
        }
    }
}
