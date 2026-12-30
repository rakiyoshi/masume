#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Tracks the state of a drag. Uses no clock and no OS APIs: the result depends only on the samples passed in.
public struct DragTracker {
    public struct Sample {
        public var buttonDown: Bool
        /// Current frame of the dragged window, or nil if it has been closed
        public var windowFrame: CGRect?
        public var cursor: CGPoint
        public var snapHeld: Bool
        public var spanHeld: Bool
        public init(buttonDown: Bool, windowFrame: CGRect?, cursor: CGPoint, snapHeld: Bool, spanHeld: Bool) {
            self.buttonDown = buttonDown; self.windowFrame = windowFrame
            self.cursor = cursor; self.snapHeld = snapHeld; self.spanHeld = spanHeld
        }
    }
    public struct Target: Equatable {
        public var displayID: String
        public var zones: [Int]
        public var rect: CGRect
    }
    public enum Output: Equatable {
        case hidden            // Show nothing (keep tracking)
        case show(Target)
        case finished(Target?) // Tracking is over. Snap if there is a Target
    }

    private let start: CGRect
    private var moving = false
    private var target: Target?
    private var anchor: (display: String, zone: Int)?

    public init(windowFrame: CGRect) { start = windowFrame }

    public mutating func update(_ s: Sample, displays: [Display], mergeDistance: Double,
                                rects: (Display) -> [CGRect]) -> Output {
        guard let frame = s.windowFrame else { return .finished(nil) }
        // The modifier is sometimes released together with the button, so use the last zone that was shown
        guard s.buttonDown else { return .finished(target) }

        if !moving {
            switch Self.classify(from: start, to: frame) {
            case .still: return .hidden
            case .resize: return .finished(nil)
            case .move: moving = true
            }
        }
        guard s.snapHeld, let display = Geometry.display(at: s.cursor, in: displays) else {
            target = nil; anchor = nil
            return .hidden
        }
        let zones = rects(display)
        var hit = Geometry.hit(s.cursor, rects: zones, mergeDistance: mergeDistance)
        guard let primary = hit.first else { target = nil; return .hidden }

        if s.spanHeld {
            if let a = anchor, a.display == display.id, zones.indices.contains(a.zone) {
                hit = a.zone == primary ? [primary] : [a.zone, primary]
            } else {
                anchor = (display.id, primary)
                hit = [primary]
            }
        } else {
            anchor = nil
        }
        let t = Target(displayID: display.id, zones: hit, rect: Geometry.union(hit, rects: zones))
        target = t
        return .show(t)
    }

    enum Change { case still, move, resize }

    static func classify(from a: CGRect, to b: CGRect) -> Change {
        let e: CGFloat = 2
        func same(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) <= e }
        if same(a.width, b.width) && same(a.height, b.height) {
            return same(a.minX, b.minX) && same(a.minY, b.minY) ? .still : .move
        }
        // In a resize, one edge on each axis (or the center, with Option held) stays put.
        // Dragging a window out of native macOS tiling restores its old size while it moves, so the two must be told apart.
        let xFixed = same(a.minX, b.minX) || same(a.maxX, b.maxX) || same(a.midX, b.midX)
        let yFixed = same(a.minY, b.minY) || same(a.maxY, b.maxY) || same(a.midY, b.midY)
        return xFixed && yFixed ? .resize : .move
    }
}
