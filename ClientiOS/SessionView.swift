import AVFoundation
import SanjayaProtocol
import SwiftUI

/// The Mac's screen above, its keyboard and trackpad below.
struct SessionView: View {
    let model: ClientModel
    let mac: SavedMac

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
        ScreenPicture(video: model.video, send: model.send)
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
            SessionBar(model: model, mac: mac)
            KeyboardSurface(send: model.send, isOn: model.state == .connected)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SessionBar: View {
    let model: ClientModel
    let mac: SavedMac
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
    let video: VideoSink
    let send: (Message) -> Void

    func makeUIView(context: Context) -> PictureView { PictureView(video, send) }
    func updateUIView(_ view: PictureView, context: Context) {}

    final class PictureView: UIView {
        private let video: VideoSink
        private let send: (Message) -> Void
        private var lastTap = (time: 0.0, place: CGPoint.zero, count: UInt8(0))

        init(_ video: VideoSink, _ send: @escaping (Message) -> Void) {
            self.video = video
            self.send = send
            super.init(frame: .zero)
            backgroundColor = .black
            layer.addSublayer(video.layer)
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
            send(.pointerTo(x: Float((spot.x - picture.minX) / picture.width), y: Float((spot.y - picture.minY) / picture.height)))
            send(.button(.left, isDown: true, clicks: count))
            send(.button(.left, isDown: false, clicks: count))
        }
    }
}
