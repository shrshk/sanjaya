import ApplicationServices
import Foundation
import SanjayaProtocol
import SanjayaTransport

/// Tells the phone when there is something to type into, so that it can bring up its keys. It only asks for the kind of
/// element that has the focus, never for its text. Apps that do not describe themselves to Accessibility stay silent.
final class TextFocusWatcher: @unchecked Sendable {
    /// Apps answer these questions themselves, and a busy one can take long. Everything below happens on this queue.
    private let queue = DispatchQueue(label: "com.shrshk.sanjaya.focus", qos: .userInitiated)
    private var link: Link?
    private var timer: DispatchSourceTimer?
    private var last: AXUIElement?

    func start(_ link: Link) {
        queue.async { [self] in
            self.link = link
            // What had the focus before the session is no reason to show the keys.
            last = focusedText()
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 0.3, repeating: 0.3, leeway: .milliseconds(50))
            timer.setEventHandler { [weak self] in self?.look(afterClick: false) }
            timer.resume()
            self.timer = timer
        }
    }

    func stop() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            link = nil
            last = nil
        }
    }

    /// The click may be in the text that already has the focus. The app needs a moment to react to it.
    func clicked() { queue.asyncAfter(deadline: .now() + 0.12) { self.look(afterClick: true) } }

    private func look(afterClick: Bool) {
        guard let link else { return }
        let now = focusedText()
        if let now, afterClick || last.map({ !CFEqual($0, now) }) ?? true { link.send(.textFocused) }
        last = now
    }

    private func focusedText() -> AXUIElement? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.25)
        guard let focused = value(kAXFocusedUIElementAttribute, of: system), CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.25)
        let role = value(kAXRoleAttribute, of: element) as? String
        return [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) ? element : nil
    }

    private func value(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
