import AppKit
import ApplicationServices
import OSLog
import ZoneCore

/// Accessibility API の呼び出しはすべてここに集め、専用キューで実行する。
/// 応答しないアプリを相手にしても、メインスレッド(枠の表示や入力監視)は止まらない。
final class WindowMover {
    private let queue = DispatchQueue(label: "masume.ax", qos: .userInteractive)
    private let log = Logger(subsystem: "dev.masume.app", category: "mover")
    private let lock = NSLock()
    private var generation = 0

    init() {
        // 既定の待ち時間(約6秒)は長すぎるので、プロセス全体で短くする
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// ドラッグし終えたウィンドウを配置する
    func snap(_ ref: WindowRef, to rect: CGRect, visible: CGRect) {
        let ticket = supersede()
        // OS側のドラッグ処理が終わるのを少し待つ。直後だと位置を上書きされることがある。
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

    /// 最前面のウィンドウの位置から行き先を決めて配置する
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

    // MARK: - 以下はすべて queue 上で動く

    private func place(_ window: AXUIElement, id: CGWindowID?, app: AXUIElement,
                       at rect: CGRect, visible: CGRect, ticket: Int) {
        if (copy(window, "AXFullScreen") as? NSNumber)?.boolValue == true { return }

        // 一部のアプリ(Chrome、Electron系など)はこの属性が有効だと移動がアニメーションになり、
        // 続けて送るサイズ変更が失われる。配置の間だけ切る。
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
            // 次の操作が始まっていたら、ユーザーの操作と取り合わないよう手を引く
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

    /// 位置を必ず最後に送る。アプリが応答しなければ false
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

    /// 進行中の配置の見届けをやめさせる。新しいドラッグや移動の開始時に呼ぶ。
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

    /// 非公開APIでIDを引く代わりに、位置の一致でAX側のウィンドウを特定する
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
