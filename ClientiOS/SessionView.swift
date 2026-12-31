import AVFoundation
import SanjayaInput
import SanjayaProtocol
import SwiftUI

/// The Mac's screen above, its keyboard and trackpad below.
struct SessionView: View {
    let model: ClientModel
    let lock: AppLock
    let mac: SavedMac
    @AppStorage("showsNumbers") private var showsNumbers = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            if #available(iOS 27.1, *), space.isFoldedLikeALaptop {
                ArrangementView {
                    picture()
                } secondary: {
                    VStack(spacing: 0) {
                        SessionBar(model: model, lock: lock, showsNumbers: $showsNumbers, canHidePad: false)
                        ControlSurface(model: model, isOn: model.state == .connected, showsKeys: model.showsKeys)
                    }
                }
                .arrangementViewStyle(.split.axes(.vertical))
            } else {
                large(in: space.size)
            }
        }
        .background(.black)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden()
        .defersSystemGestures(on: .all)
        .preferredColorScheme(.dark)
    }

    /// The picture as large as it gets. The pad slides in and out below the bar, and stays in place unseen, so that it
    /// opens at once.
    private func large(in space: CGSize) -> some View {
        let height = SessionLayout.padHeight(in: space), isOpen = model.showsPad
        return ZStack(alignment: .bottom) {
            picture(covered: isOpen ? height : 0).padding(.bottom, SessionLayout.bar)
            VStack(spacing: 0) {
                SessionBar(model: model, lock: lock, showsNumbers: $showsNumbers, canHidePad: true)
                ControlSurface(model: model, isOn: model.state == .connected && isOpen, showsKeys: model.showsKeys)
                    .frame(height: height)
                    .accessibilityHidden(!isOpen)
            }
            .background(.black)
            .offset(y: isOpen ? 0 : height)
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: isOpen)
        }
        .frame(width: space.width, height: space.height)
        .clipped()
        .onChange(of: SessionLayout.isNarrow(space), initial: true) { _, isNarrow in model.startPad(open: isNarrow) }
    }

    private func picture(covered: CGFloat = 0) -> some View {
        ScreenPicture(model: model, covered: covered)
            .overlay {
                if model.state != .connected {
                    VStack(spacing: 12) {
                        LogoView(width: 84, isTurning: true)
                        Text(model.state == .connecting ? "Connecting to \(mac.name)…" : "Looking for \(mac.name)…")
                        if model.isStuck { StuckHelp { model.close() } }
                    }
                    .padding(24).background(.regularMaterial, in: .rect(cornerRadius: 16))
                    .padding(.bottom, covered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) {
                if showsNumbers, model.state == .connected, !model.isDemo { SessionNumbers(model: model).padding(.bottom, covered) }
            }
            .overlay(alignment: .bottom) { VoiceBanner(voice: model.voice).padding(.bottom, covered) }
    }
}

@available(iOS 27.1, *)
private extension GeometryProxy {
    /// Folded, with the fold across the screen. In any other position a vertical split shows only its first view.
    var isFoldedLikeALaptop: Bool {
        reservedRegions(kind: .division).contains { $0.isActive && $0.frame.width > $0.frame.height }
    }
}

private struct StuckHelp: View {
    let close: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("The Mac is awake and Sanjaya Host is in its menu bar", systemImage: "desktopcomputer")
            Label("Both are on the same Wi-Fi. Away from home, Tailscale is on for both", systemImage: "wifi")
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
    let canHidePad: Bool

    var body: some View {
        HStack(spacing: 10) {
            Menu {
                if !model.isDemo {
                    Picker("Text size", systemImage: "textformat.size", selection: $model.textSize) {
                        Text("Normal").tag(TextSize.normal)
                        Text("Large").tag(TextSize.large)
                        Text("Larger").tag(TextSize.larger)
                    }
                    .pickerStyle(.menu)
                    Toggle("Show delay", systemImage: "speedometer", isOn: $showsNumbers)
                }
                if model.hasVoice, model.voice.languages.count > 1 {
                    Picker("Voice", systemImage: "mic", selection: Bindable(model.voice).language) {
                        ForEach(model.voice.languages, id: \.self) { Text($0.name) }
                    }
                    .pickerStyle(.menu)
                }
                if !model.hasVoice, model.state == .connected, !model.isDemo {
                    Text("Voice is off. Turn it on in the Mac's Sanjaya menu.")
                }
                Toggle("Ask for Face ID", systemImage: "faceid", isOn: $lock.isOn)
                Button(model.isDemo ? "Leave the Demo" : "Disconnect", systemImage: "xmark") { model.close() }
            } label: {
                Label("Session", systemImage: "ellipsis").frame(width: 36, height: 40).contentShape(.rect)
            }
            Button { model.send(.showAllApps) } label: {
                Label("All apps", systemImage: "square.grid.3x3.fill").frame(width: 36, height: 40).contentShape(.rect)
            }
            .buttonStyle(Springy()).disabled(model.state != .connected)
            AppRow(model: model)
            if model.hasVoice { VoiceKey(model: model).disabled(model.state != .connected) }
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
            if canHidePad {
                Button { model.togglePad() } label: {
                    Label(
                        model.showsPad ? "Hide trackpad" : "Show trackpad",
                        systemImage: model.showsPad ? "chevron.down" : "rectangle.bottomthird.inset.filled")
                        .font(.title3)
                        .frame(width: 44, height: 40)
                        .contentShape(.rect)
                }
            }
        }
        .labelStyle(.iconOnly)
        .tint(.primary)
        .padding(.horizontal, 8)
        .frame(height: SessionLayout.bar)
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

/// The picture. A tap on it clicks there. Two fingers zoom it and move it, or scroll the Mac when all of it shows.
private struct ScreenPicture: UIViewRepresentable {
    let model: ClientModel
    /// How much of the lower part is behind the pad.
    let covered: CGFloat

    func makeUIView(context: Context) -> PictureView { PictureView(model) }
    func updateUIView(_ view: PictureView, context: Context) { view.covered = covered }

    final class PictureView: UIView, UIGestureRecognizerDelegate {
        private var zoom = PictureZoom()
        private let model: ClientModel
        private var video: VideoSink { model.video }
        private var settled: Task<Void, Never>?
        private var isScrolling = false
        private var mayCoast = false
        /// The same as on the trackpad.
        private static let scrollGain: CGFloat = 1.6
        var covered: CGFloat = 0 {
            didSet {
                guard covered != oldValue else { return }
                let layers = [video.layer, model.pointer.layer], before = layers.map(\.frame)
                // All of the Mac shows above the pad when it opens.
                if oldValue == 0 { zoom = PictureZoom() }
                place()
                for (layer, old) in zip(layers, before) { Self.move(layer, from: old) }
            }
        }
        private var lastTap = (time: 0.0, place: CGPoint.zero, spot: CGPoint.zero, count: UInt8(0))

        init(_ model: ClientModel) {
            self.model = model
            super.init(frame: .zero)
            backgroundColor = .black
            clipsToBounds = true
            layer.addSublayer(video.layer)
            layer.addSublayer(model.pointer.layer)
            video.onSize = { [weak self] in Task { @MainActor in self?.place() } }
            model.pointer.onMove = { [weak self] spot in self?.change { $0.reveal(spot) } }
            model.onZoom = { [weak self] factor in
                guard let self else { return }
                // The fingers are elsewhere, so it zooms in on the pointer.
                let spot = model.pointer.spot ?? CGPoint(x: 0.5, y: 0.5)
                change {
                    $0.zoom(by: factor, at: CGPoint(x: $0.frame.minX + spot.x * $0.frame.width, y: $0.frame.minY + spot.y * $0.frame.height))
                    $0.reveal(spot)
                }
            }
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
            let pan = UIPanGestureRecognizer(target: self, action: #selector(panned))
            pan.minimumNumberOfTouches = 2
            pan.maximumNumberOfTouches = 2
            for gesture in [pinch, pan] {
                gesture.delegate = self
                addGestureRecognizer(gesture)
            }
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
            isAccessibilityElement = true
            accessibilityLabel = "Mac screen"
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            place()
            // Folding goes through many sizes. Only the last one is worth a new picture size.
            settled?.cancel()
            let pixels = CGSize(width: bounds.width * traitCollection.displayScale, height: bounds.height * traitCollection.displayScale)
            guard pixels.width > 0, pixels.height > 0 else { return }
            settled = Task { [model] in
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { model.setSpace(pixels) }
            }
        }

        /// For a new size of the picture or of this view.
        private func place() {
            guard let size = video.size, !bounds.isEmpty else {
                CALayer.atOnce { video.layer.frame = bounds }
                model.pointer.picture = .zero
                return
            }
            var seen = bounds
            seen.size.height = max(seen.height - covered, 1)
            zoom.fit(AVMakeRect(aspectRatio: size, insideRect: seen), in: seen)
            show()
        }

        /// The picture and the pointer shrink and grow along with the pad instead of jumping.
        private static func move(_ layer: CALayer, from old: CGRect) {
            let new = layer.frame
            guard old.width > 0, new.width > 0, old != new, !UIAccessibility.isReduceMotionEnabled else { return }
            let place = CABasicAnimation(keyPath: "position"), size = CABasicAnimation(keyPath: "transform.scale")
            place.fromValue = CGPoint(x: old.midX, y: old.midY)
            size.fromValue = old.width / new.width
            for animation in [place, size] {
                animation.duration = 0.25
                animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(animation, forKey: animation.keyPath)
            }
        }

        private func change(_ change: (inout PictureZoom) -> Void) {
            let before = zoom.frame
            change(&zoom)
            if zoom.frame != before { show() }
        }

        private func show() {
            CALayer.atOnce { video.layer.frame = zoom.frame }
            model.pointer.picture = zoom.frame
        }

        @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
            if !zoom.isCut {
                // Fingers that scroll never keep quite the same distance.
                guard abs(log(pinch.scale)) > 0.12 else { return }
                stopScrolling()
            }
            change { $0.zoom(by: pinch.scale, at: pinch.location(in: self)) }
            pinch.scale = 1
        }

        @objc private func panned(_ pan: UIPanGestureRecognizer) {
            let way = pan.translation(in: self), speed = pan.velocity(in: self)
            pan.setTranslation(.zero, in: self)
            if pan.state == .began, !zoom.isCut, let spot = spot(at: pan.location(in: self)) {
                isScrolling = true
                model.send(.pointerTo(x: Float(spot.x), y: Float(spot.y)))
                model.send(.scroll(dx: 0, dy: 0, phase: .began))
            }
            guard isScrolling else { return change { $0.pan(by: way) } }
            func send(_ by: CGPoint, _ phase: SanjayaProtocol.ScrollPhase) {
                model.send(.scroll(dx: Float(by.x * Self.scrollGain), dy: Float(by.y * Self.scrollGain), phase: phase))
            }
            switch pan.state {
            case .began, .changed: send(way, .changed)
            case .ended:
                send(speed, .ended)
                (isScrolling, mayCoast) = (false, true)
            default: stopScrolling()
            }
        }

        private func stopScrolling() {
            guard isScrolling || mayCoast else { return }
            (isScrolling, mayCoast) = (false, false)
            model.send(.scroll(dx: 0, dy: 0, phase: .cancelled))
        }

        /// From 0, 0 to 1, 1 on the picture.
        private func spot(at place: CGPoint) -> CGPoint? {
            let picture = zoom.frame
            guard video.size != nil, picture.contains(place) else { return nil }
            return CGPoint(x: (place.x - picture.minX) / picture.width, y: (place.y - picture.minY) / picture.height)
        }

        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(one is UITapGestureRecognizer) && !(other is UITapGestureRecognizer)
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            let place = tap.location(in: self)
            guard let new = spot(at: place) else { return }
            stopScrolling()
            let now = CACurrentMediaTime()
            let isAgain = now - lastTap.time < 0.4 && hypot(place.x - lastTap.place.x, place.y - lastTap.place.y) < 20
            let count = isAgain ? min(lastTap.count + 1, 3) : 1
            // The second tap of a double click lands on the same spot as the first.
            // Not the same place in the view: the picture may have moved with the first tap.
            let spot = isAgain ? lastTap.spot : new
            lastTap = (now, place, spot, count)
            model.send(.pointerTo(x: Float(spot.x), y: Float(spot.y)))
            model.send(.button(.left, isDown: true, clicks: count))
            model.send(.button(.left, isDown: false, clicks: count))
        }
    }
}
