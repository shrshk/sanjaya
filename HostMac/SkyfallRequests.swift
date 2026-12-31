import AppKit
import SanjayaInput
import SanjayaProtocol
import os

/// Hands what was said on the phone to Skyfall on this Mac. Skyfall has no other way in than its text field, so this opens
/// the field with Skyfall's own shortcut and types there. The keys go to Skyfall's process and nowhere else, and Return only
/// follows once the field says exactly the request. The request is never logged.
final class SkyfallRequests: Sendable {
    static let appID = "io.github.pyckamil.skyfall"
    static var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID) != nil }
    private let queue = DispatchQueue(label: "com.shrshk.sanjaya.skyfall", qos: .userInitiated)

    // Only touched on `queue`.
    nonisolated(unsafe) private let translator = makeTranslator()
    nonisolated(unsafe) private var talks = 0

    private static func makeTranslator() -> Translator? {
        Bundle.main.resourceURL.flatMap { Translator(folder: $0.appending(path: "Translate")) }
    }
    /// False in an app built without Tools/get-translation.sh.
    static let canTranslate = makeTranslator() != nil

    /// Frees the language model's memory.
    func letGo() { queue.async { [self] in translator?.stop() } }

    /// Loads the language model while the person still talks, and lets go of it when nobody has for two minutes.
    func getReady() {
        queue.async { [self] in
            translator?.start()
            talks += 1
            let talk = talks
            queue.asyncAfter(deadline: .now() + 120) { [self] in if talks == talk { translator?.stop() } }
        }
    }

    /// For a request that is not in English. `understood` gets the English before Skyfall does.
    func take(
        _ request: String, in language: SpokenLanguage, understood: @escaping @Sendable (String) -> Void,
        answer: @escaping @Sendable (RequestResult) -> Void
    ) {
        getReady()
        queue.async { [self] in
            guard let english = translator?.english(for: request, language: language == .hindi ? "hi" : "te") else { return answer(.unsure) }
            understood(english)
            answer(TranslatedRequest.keepsNot(request, in: english) ? Self.hand(over: english) : .unsure)
        }
    }

    func take(_ request: String, answer: @escaping @Sendable (RequestResult) -> Void) {
        queue.async { answer(Self.hand(over: request)) }
    }

    /// `presses` is false only for a check that must not start anything.
    static func hand(over request: String, presses: Bool = true) -> RequestResult {
        // A line break would send the first line alone.
        let text = request.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .refused }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: appID).first else { return .notRunning }
        guard let flags = shortcut, let source = CGEventSource(stateID: .privateState) else { return .refused }
        let pid = app.processIdentifier
        press(49, flags, source) { $0.post(tap: .cghidEventTap) }
        guard let field = wait(seconds: 2, for: { focusedField(of: pid) }) else { return .refused }
        // Something may be left from before. What is typed takes its place.
        if let old = value(of: field), !old.isEmpty {
            var all = CFRange(location: 0, length: old.utf16.count)
            guard let range = AXValueCreate(.cfRange, &all),
                AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, range) == .success
            else { return .refused }
        }
        for event in InputInjector.events(typing: text, source) { event.postToPid(pid) }
        guard wait(seconds: 2, for: { value(of: field) == text ? true : nil }) != nil else { return .refused }
        if presses { press(36, [], source) { $0.postToPid(pid) } }
        return .taken
    }

    /// The shortcut chosen in Skyfall's settings; nil when it is off.
    private static var shortcut: CGEventFlags? {
        CFPreferencesAppSynchronize(appID as CFString)
        return switch CFPreferencesCopyAppValue("skyfall.typeShortcut" as CFString, appID as CFString) as? String {
        case nil, "controlSpace": .maskControl
        case "controlShiftSpace": [.maskControl, .maskShift]
        case "commandShiftSpace": [.maskCommand, .maskShift]
        default: nil
        }
    }

    private static func press(_ key: CGKeyCode, _ flags: CGEventFlags, _ source: CGEventSource, post: (CGEvent) -> Void) {
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: isDown) else { continue }
            event.flags = flags
            post(event)
        }
    }

    private static func wait<T>(seconds: Double, for look: () -> T?) -> T? {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end {
            if let found = look() { return found }
            usleep(30_000)
        }
        return nil
    }

    private static func focusedField(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var found: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &found) == .success, let found,
            CFGetTypeID(found) == AXUIElementGetTypeID()
        else { return nil }
        let element = found as! AXUIElement
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        return [kAXTextFieldRole, kAXTextAreaRole].contains(role as? String) ? element : nil
    }

    private static func value(of field: AXUIElement) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(field, kAXValueAttribute as CFString, &value)
        return value as? String
    }
}
