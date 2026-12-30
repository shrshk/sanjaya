import AVFoundation
import SanjayaProtocol
import SwiftUI

/// The Mac's screen above, its keyboard and trackpad below.
struct SessionView: View {
    let model: ClientModel
    let mac: SavedMac
    @AppStorage("showsKeyboard") private var showsKeyboard = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                    }
                    .padding(24).background(.regularMaterial, in: .rect(cornerRadius: 16))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            SessionBar(model: model, mac: mac, showsKeyboard: $showsKeyboard)
            ZStack {
                if showsKeyboard {
                    KeyboardSurface(send: model.send, isOn: model.state == .connected)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                        .zIndex(1)
                } else {
                    TrackpadSurface(send: model.send, isOn: model.state == .connected)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .clipped()
            .animation(.snappy(duration: 0.3), value: showsKeyboard)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SessionBar: View {
    let model: ClientModel
    let mac: SavedMac
    @Binding var showsKeyboard: Bool
    @State private var numbers = VideoSink.Numbers()
    @AppStorage("showsNumbers") private var showsNumbers = true

    var body: some View {
        HStack(spacing: 14) {
            Button("Close", systemImage: "xmark") { model.close() }
            Button { showsNumbers.toggle() } label: {
                Text(showsNumbers ? line : mac.name).font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in texts.forEach(model.type) }
            }
            .labelStyle(.iconOnly).controlSize(.mini).disabled(model.state != .connected)
            Button { showsKeyboard.toggle() } label: {
                Label(
                    showsKeyboard ? "Show trackpad" : "Show keyboard",
                    systemImage: showsKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                    .font(.title3)
                    .frame(width: 48, height: 34)
                    .contentShape(.rect)
            }
            .foregroundStyle(.primary)
        }
        .labelStyle(.iconOnly)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 34)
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
