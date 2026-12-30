import AppKit
import ZoneCore

/// Watches drags. Only the trigger (mouseDown) comes from an event; after that a timer checks the actual state.
/// A missed mouseUp therefore cannot leave the overlay on screen or prevent a snap.
@MainActor
final class DragMonitor: NSObject {
    private let config: () -> Config
    private let mover: WindowMover
    private let overlay = Overlay()
    private var monitor: Any?
    private var timer: Timer?
    private var tracker: DragTracker?
    private var window: WindowRef?
    private var displays: [Display] = []

    init(config: @escaping () -> Config, mover: WindowMover) {
        self.config = config
        self.mover = mover
        super.init()
    }

    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            self?.begin()
        }
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        tracker = nil
        window = nil
        overlay.hide()
    }

    private func begin() {
        cancel()
        mover.supersede()
        guard WindowMover.isTrusted, let cursor = CGEvent(source: nil)?.location,
              let ref = WindowList.window(at: cursor) else { return }
        window = ref
        displays = Screens.current()
        tracker = DragTracker(windowFrame: ref.frame)
        let t = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func tick() {
        guard let window, var tracker, let cursor = CGEvent(source: nil)?.location else { return cancel() }
        let config = self.config()
        let rects = { (d: Display) in
            Geometry.rects(for: config.layout(for: d.id), in: d.visible, gap: config.gap)
        }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let sample = DragTracker.Sample(
            buttonDown: CGEventSource.buttonState(.combinedSessionState, button: .left),
            windowFrame: WindowList.frame(of: window.id),
            cursor: cursor,
            snapHeld: flags.contains(config.snapModifier.flag),
            spanHeld: flags.contains(config.spanModifier.flag))
        let output = tracker.update(sample, displays: displays, mergeDistance: config.mergeDistance, rects: rects)
        self.tracker = tracker

        switch output {
        case .hidden:
            overlay.hide()
        case .show(let target):
            guard let display = displays.first(where: { $0.id == target.displayID }) else { return }
            overlay.show(display, rects: rects(display), highlighted: target.zones)
        case .finished(let target):
            let display = displays.first { $0.id == target?.displayID }
            cancel()
            if let target, let display { mover.snap(window, to: target.rect, visible: display.visible) }
        }
    }
}

extension Config.Modifier {
    var flag: CGEventFlags {
        switch self {
        case .shift: return .maskShift
        case .option: return .maskAlternate
        case .control: return .maskControl
        case .command: return .maskCommand
        }
    }
}
