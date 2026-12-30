import CoreGraphics
import Foundation
import os

/// Lets a page roll on after the fingers have lifted, as with a real trackpad. It runs on the Mac, so no network is in
/// between and it stays smooth. Safe to use from any thread.
final class Coasting: @unchecked Sendable {
    /// After this many seconds a little more than a third of the speed is left.
    private static let fade = 0.325
    private static let slowest = 15.0
    private static let step = 1.0 / 60

    private let queue = DispatchQueue(label: "sanjaya.coasting", qos: .userInteractive)
    private let source = CGEventSource(stateID: .combinedSessionState)
    // Only touched on `queue`.
    private var timer: DispatchSourceTimer?
    private var speed = (x: 0.0, y: 0.0)
    private var rest = (x: 0.0, y: 0.0)

    func start(_ x: Double, _ y: Double) {
        // The numbers come from the network.
        guard x.isFinite, y.isFinite else { return }
        queue.async { [self] in
            finish()
            speed = (min(max(x, -8000), 8000), min(max(y, -8000), 8000))
            guard hypot(speed.x, speed.y) > Self.slowest else { return }
            rest = (0, 0)
            post(0, 0, .begin)
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            timer.schedule(deadline: .now() + Self.step, repeating: Self.step, leeway: .milliseconds(1))
            timer.setEventHandler { [weak self] in self?.roll() }
            self.timer = timer
            timer.resume()
        }
    }

    func stop() { queue.async { [self] in finish() } }

    private func roll() {
        rest = (rest.x + speed.x * Self.step, rest.y + speed.y * Self.step)
        let x = rest.x.rounded(.towardZero), y = rest.y.rounded(.towardZero)
        rest = (rest.x - x, rest.y - y)
        if x != 0 || y != 0 { post(x, y, .continuous) }
        let left = exp(-Self.step / Self.fade)
        speed = (speed.x * left, speed.y * left)
        if hypot(speed.x, speed.y) < Self.slowest { finish() }
    }

    private func finish() {
        guard let timer else { return }
        timer.cancel()
        self.timer = nil
        post(0, 0, .end)
    }

    private func post(_ x: Double, _ y: Double, _ phase: CGMomentumScrollPhase) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(phase.rawValue))
        event.flags = []
        event.post(tap: .cghidEventTap)
    }
}
