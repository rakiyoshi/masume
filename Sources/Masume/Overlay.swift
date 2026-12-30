import AppKit
import ZoneCore

@MainActor
final class Overlay {
    private var panel: NSPanel?
    private let view = ZoneView()
    private var shown: (display: Display, highlighted: Set<Int>)?

    func show(_ display: Display, rects: [CGRect], highlighted: [Int]) {
        let set = Set(highlighted)
        if let shown, shown.display == display, shown.highlighted == set { return }

        let panel = self.panel ?? makePanel()
        self.panel = panel
        if shown?.display != display {
            panel.setFrame(display.frame.flipped(primaryHeight: Screens.primaryHeight), display: false)
        }
        view.rects = rects.map { $0.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY) }
        view.highlighted = set
        view.needsDisplay = true
        if shown == nil { panel.orderFrontRegardless() }
        shown = (display, set)
    }

    func hide() {
        guard shown != nil else { return }
        shown = nil
        panel?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = view
        return p
    }
}

private final class ZoneView: NSView {
    var rects: [CGRect] = []
    var highlighted: Set<Int> = []
    override var isFlipped: Bool { true } // Draw with a top-left origin, like ZoneCore

    override func draw(_ dirtyRect: NSRect) {
        for (i, rect) in rects.enumerated() {
            let on = highlighted.contains(i)
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: 10, yRadius: 10)
            path.lineWidth = on ? 3 : 1.5
            (on ? NSColor.controlAccentColor.withAlphaComponent(0.4)
                : NSColor.black.withAlphaComponent(0.2)).setFill()
            path.fill()
            (on ? NSColor.controlAccentColor : NSColor.white.withAlphaComponent(0.7)).setStroke()
            path.stroke()
        }
    }
}
