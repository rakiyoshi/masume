import AppKit
import ApplicationServices
import OSLog
import ZoneCore

/// All Accessibility API calls live here and run on a dedicated queue.
/// Even when an app is not responding, the main thread (overlay and input monitoring) never stalls.
final class WindowMover {
    private let queue = DispatchQueue(label: "masume.ax", qos: .userInteractive)
    private let log = Logger(subsystem: "dev.masume.app", category: "mover")
    private let lock = NSLock()
    private var generation = 0

    init() {
        // The default timeout (about 6 s) is too long, so shorten it for the whole process
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Places a window that has just been dragged
    func snap(_ ref: WindowRef, to rect: CGRect, visible: CGRect) {
        let ticket = supersede()
        // Give the OS a moment to finish its own drag handling. Right after the drag it can overwrite the position.
        queue.asyncAfter(deadline: .now() + 0.05) { [self] in
            guard isLatest(ticket), let frame = WindowList.frame(of: ref.id) else { return }
            let app = AXUIElementCreateApplication(ref.pid)
            guard let window = findWindow(in: app, near: frame) else {
                log.error("window not found pid=\(ref.pid)")
                return
            }
            place(window, id: ref.id, app: app, at: rect, visible: visible, ticket: ticket)
        }
    }

    /// Picks a destination from the focused window's position and places it there
    func moveFocused(pid: pid_t, destination: @escaping @Sendable (CGRect) -> (rect: CGRect, visible: CGRect)?) {
        let ticket = supersede()
        queue.async { [self] in
            let app = AXUIElementCreateApplication(pid)
            guard let value = copy(app, kAXFocusedWindowAttribute),
                  CFGetTypeID(value) == AXUIElementGetTypeID() else { return }
            let window = value as! AXUIElement
            guard let current = frame(of: window), let to = destination(current) else { return }
            place(window, id: nil, app: app, at: to.rect, visible: to.visible, ticket: ticket)
        }
    }

    // MARK: - Everything below runs on `queue`

    private func place(_ window: AXUIElement, id: CGWindowID?, app: AXUIElement,
                       at rect: CGRect, visible: CGRect, ticket: Int) {
        if (copy(window, "AXFullScreen") as? NSNumber)?.boolValue == true { return }

        // With this attribute on, some apps (Chrome, Electron apps and others) animate moves
        // and lose the resize that follows. Turn it off only while placing the window.
        let enhanced = "AXEnhancedUserInterface"
        let wasEnhanced = (copy(app, enhanced) as? NSNumber)?.boolValue == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanFalse) }
        defer {
            if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced as CFString, kCFBooleanTrue) }
        }

        guard apply(window, size: rect.size, origin: rect.origin) else { return }
        var settler = Settler(target: rect, visible: visible)
        while true {
            Thread.sleep(forTimeInterval: Settler.interval)
            // If another operation has started, back off instead of fighting the user
            guard isLatest(ticket) else { return }
            guard let now = id.flatMap(WindowList.frame(of:)) ?? frame(of: window) else { return }
            switch settler.next(now) {
            case .wait:
                continue
            case .fix(let size, let origin):
                log.info("drift: now=\(String(describing: now), privacy: .public) target=\(String(describing: rect), privacy: .public) resize=\(size != nil)")
                guard isLatest(ticket), apply(window, size: size, origin: origin) else { return }
            case .done:
                return
            case .giveUp:
                log.error("did not settle: now=\(String(describing: now), privacy: .public) target=\(String(describing: rect), privacy: .public)")
                return
            }
        }
    }

    /// Always sends the position last. Returns false if the app is not responding
    private func apply(_ window: AXUIElement, size: CGSize?, origin: CGPoint) -> Bool {
        var errors: [AXError] = []
        if let size { errors.append(set(window, size: size)) }
        errors.append(set(window, origin: origin))
        if errors.contains(where: { $0 == .cannotComplete || $0 == .invalidUIElement }) {
            log.error("app not responding, giving up")
            return false
        }
        return true
    }

    /// Stops watching the placement in progress. Call when a new drag or move begins.
    @discardableResult
    func supersede() -> Int {
        lock.lock(); defer { lock.unlock() }
        generation += 1
        return generation
    }

    private func isLatest(_ ticket: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return generation == ticket
    }

    /// Finds the AX window by matching its position, instead of looking up its ID with a private API
    private func findWindow(in app: AXUIElement, near target: CGRect) -> AXUIElement? {
        guard let windows = copy(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        return windows.first { frame(of: $0)?.isClose(to: target, tolerance: 4) == true }
    }

    private func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return error == .success ? value : nil
    }

    private func frame(of window: AXUIElement) -> CGRect? {
        guard let p = copy(window, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = copy(window, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    private func set(_ window: AXUIElement, origin: CGPoint) -> AXError {
        var origin = origin
        guard let value = AXValueCreate(.cgPoint, &origin) else { return .failure }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
    }

    private func set(_ window: AXUIElement, size: CGSize) -> AXError {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return .failure }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
    }
}
