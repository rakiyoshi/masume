#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import XCTest
@testable import ZoneCore

final class ZoneCoreTests: XCTestCase {
    let main = Display(id: "A", name: "A", frame: CGRect(x: 0, y: 0, width: 1200, height: 800),
                       visible: CGRect(x: 0, y: 25, width: 1200, height: 775))
    // An external display on the left, which has negative coordinates
    let left = Display(id: "B", name: "B", frame: CGRect(x: -1000, y: 0, width: 1000, height: 800),
                       visible: CGRect(x: -1000, y: 0, width: 1000, height: 800))
    let three = Layout.presets[1]
    func rects(_ d: Display) -> [CGRect] { Geometry.rects(for: three, in: d.visible, gap: 0) }

    func sample(_ frame: CGRect?, at p: CGPoint, down: Bool = true, snap: Bool = true, span: Bool = false)
        -> DragTracker.Sample {
        .init(buttonDown: down, windowFrame: frame, cursor: p, snapHeld: snap, spanHeld: span)
    }
    let start = CGRect(x: 100, y: 100, width: 300, height: 200)
    var moved: CGRect { start.offsetBy(dx: 50, dy: 10) }
    func run(_ t: inout DragTracker, _ s: DragTracker.Sample) -> DragTracker.Output {
        t.update(s, displays: [main, left], mergeDistance: 20, rects: rects)
    }

    // MARK: Coordinates
    func testGapIsUniform() {
        let r = Geometry.rects(for: Layout.presets[0], in: CGRect(x: 0, y: 0, width: 1000, height: 500), gap: 10)
        XCTAssertEqual(r[0], CGRect(x: 10, y: 10, width: 485, height: 480))
        XCTAssertEqual(r[1], CGRect(x: 505, y: 10, width: 485, height: 480))
    }
    func testThirdsHaveNoSeams() {
        let r = Geometry.rects(for: three, in: CGRect(x: 0, y: 0, width: 1000, height: 500), gap: 0)
        XCTAssertEqual(r[0].maxX, r[1].minX); XCTAssertEqual(r[1].maxX, r[2].minX)
        XCTAssertEqual(r[2].maxX, 1000)
    }
    func testFlipRoundTrips() {
        let r = CGRect(x: -500, y: 900, width: 300, height: 200)
        XCTAssertEqual(r.flipped(primaryHeight: 800).minY, -300)
        XCTAssertEqual(r.flipped(primaryHeight: 800).flipped(primaryHeight: 800), r)
    }

    // MARK: Zone hit testing
    func testHitSingleAndMerge() {
        let r = rects(main)
        XCTAssertEqual(Geometry.hit(CGPoint(x: 200, y: 400), rects: r, mergeDistance: 20), [0])
        XCTAssertEqual(Set(Geometry.hit(CGPoint(x: 395, y: 400), rects: r, mergeDistance: 20)), [0, 1])
    }
    func testHitOnMenuBarUsesNearest() {
        XCTAssertEqual(Geometry.hit(CGPoint(x: 600, y: 2), rects: rects(main), mergeDistance: 20).first, 1)
        XCTAssertEqual(Geometry.hit(CGPoint(x: 600, y: 0), rects: rects(main), mergeDistance: 5), [1])
    }
    func testOverlappingPrefersSmaller() {
        let r = [CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 25, y: 25, width: 50, height: 50)]
        XCTAssertEqual(Geometry.hit(CGPoint(x: 50, y: 50), rects: r, mergeDistance: 10), [1])
    }

    // MARK: Dragging
    func testNormalSnap() {
        var t = DragTracker(windowFrame: start)
        XCTAssertEqual(run(&t, sample(start, at: CGPoint(x: 600, y: 400))), .hidden)
        guard case .show(let target) = run(&t, sample(moved, at: CGPoint(x: 600, y: 400))) else { return XCTFail() }
        XCTAssertEqual(target.zones, [1])
        XCTAssertEqual(run(&t, sample(moved, at: CGPoint(x: 600, y: 400), down: false, snap: false)), .finished(target))
    }
    func testReleasingModifierCancels() {
        var t = DragTracker(windowFrame: start)
        _ = run(&t, sample(moved, at: CGPoint(x: 600, y: 400)))
        XCTAssertEqual(run(&t, sample(moved, at: CGPoint(x: 600, y: 400), snap: false)), .hidden)
        XCTAssertEqual(run(&t, sample(moved, at: CGPoint(x: 600, y: 400), down: false)), .finished(nil))
    }
    func testPlainClickAndClosedWindowDoNothing() {
        var t = DragTracker(windowFrame: start)
        XCTAssertEqual(run(&t, sample(start, at: .zero, down: false)), .finished(nil))
        var u = DragTracker(windowFrame: start)
        _ = run(&u, sample(moved, at: CGPoint(x: 600, y: 400)))
        XCTAssertEqual(run(&u, sample(nil, at: .zero)), .finished(nil))
    }
    func testResizeIsNotADrag() {
        var t = DragTracker(windowFrame: start)
        let r = CGRect(x: 80, y: 100, width: 320, height: 200) // Grow by dragging the left edge
        XCTAssertEqual(run(&t, sample(r, at: CGPoint(x: 80, y: 200))), .finished(nil))
        XCTAssertEqual(DragTracker.classify(from: start, to: start.insetBy(dx: -20, dy: -20)), .resize)
    }
    func testUntilingWhileDraggingIsAMove() {
        XCTAssertEqual(DragTracker.classify(from: CGRect(x: 0, y: 25, width: 600, height: 775),
                                            to: CGRect(x: 150, y: 60, width: 400, height: 300)), .move)
    }
    func testSpan() {
        var t = DragTracker(windowFrame: start)
        _ = run(&t, sample(moved, at: CGPoint(x: 100, y: 400), span: true))
        guard case .show(let a) = run(&t, sample(moved, at: CGPoint(x: 1100, y: 400), span: true)) else { return XCTFail() }
        XCTAssertEqual(a.rect, main.visible)
        // Moving to another display resets the anchor
        guard case .show(let b) = run(&t, sample(moved, at: CGPoint(x: -100, y: 400), span: true)) else { return XCTFail() }
        XCTAssertEqual(b.displayID, "B"); XCTAssertEqual(b.zones, [2])
    }

    // MARK: Keyboard movement
    func go(_ w: CGRect, _ d: Direction) -> (display: Display, rect: CGRect)? {
        Geometry.move(window: w, d, displays: [main, left], rects: rects)
    }
    func testMoveWithinAndAcrossDisplays() {
        let r = rects(main)
        XCTAssertEqual(go(r[0], .right)?.rect, r[1])
        XCTAssertEqual(go(r[0], .left)?.rect, rects(left)[2])
        XCTAssertEqual(go(rects(left)[2], .right)?.rect, r[0])
        XCTAssertNil(go(r[2], .right))
    }
    func testUnsnappedWindowGoesToBestZone() {
        XCTAssertEqual(go(CGRect(x: 450, y: 200, width: 300, height: 200), .right)?.rect, rects(main)[1])
    }
    func testOversizedWindowIsNotStuck() {
        let r = rects(main)
        let w = CGRect(x: r[0].minX, y: r[0].minY, width: 700, height: 775) // An app with a minimum width of 700
        XCTAssertEqual(go(w, .right)?.rect, r[1])
    }
    func testKeepVisible() {
        XCTAssertEqual(Geometry.keepVisible(CGRect(x: 800, y: 25, width: 700, height: 775), in: main.visible),
                       CGPoint(x: 500, y: 25))
    }

    // MARK: Drift after placement
    /// Runs the same steps as the real placement code against a window with the given quirks
    func settle(_ target: CGRect, minWidth: CGFloat = 0, drift: [Int: CGFloat] = [:],
                resizeShifts: CGFloat = 0) -> (frame: CGRect, end: Settler.Action, resizes: Int) {
        var w = CGRect(origin: target.origin, size: CGSize(width: max(target.width, minWidth), height: target.height))
        var s = Settler(target: target, visible: main.visible)
        var resizes = 0
        for step in 1...100 {
            if let d = drift[step] { w.origin.x += d }
            let action = s.next(w)
            switch action {
            case .wait: continue
            case .fix(let size, let origin):
                if let size {
                    resizes += 1
                    w.size = CGSize(width: max(size.width, minWidth), height: size.height)
                    w.origin.x += resizeShifts
                }
                w.origin = origin
            case .done, .giveUp: return (w, action, resizes)
            }
        }
        XCTFail("Never finished"); return (w, .giveUp, resizes)
    }
    func testLateDriftIsCorrectedWithoutResizing() {
        let target = rects(main)[1]
        let r = settle(target, drift: [2: 40, 6: -25]) // Drifts twice after matching once
        XCTAssertEqual(r.frame, target); XCTAssertEqual(r.end, .done); XCTAssertEqual(r.resizes, 0)
    }
    func testMinimumSizeWindowSettlesOnScreen() {
        let r = settle(rects(main)[2], minWidth: 700, drift: [5: 30], resizeShifts: 15)
        XCTAssertEqual(r.frame.origin, CGPoint(x: 500, y: 25)); XCTAssertEqual(r.end, .done)
        XCTAssertEqual(r.resizes, 2)
    }
    func testConstantlyMovingWindowGivesUp() {
        let r = settle(rects(main)[0], drift: Dictionary(uniqueKeysWithValues: (1...100).map { ($0, 50) }))
        XCTAssertEqual(r.end, .giveUp)
    }

    // MARK: Config
    func testConfigRoundTripAndMissingKeys() throws {
        XCTAssertEqual(try Config.parse(Config().encoded()), Config())
        let c = try Config.parse(Data(#"{"gap": 0}"#.utf8))
        XCTAssertEqual(c.gap, 0); XCTAssertEqual(c.layouts, Layout.presets)
    }
    func testBadConfigsAreRejected() {
        for s in ["{", #"{"layouts": []}"#, #"{"gap": -1}"#, #"{"spanModifier": "shift"}"#,
                  #"{"layouts":[{"id":"a","name":"a","zones":[{"x":0.8,"y":0,"width":0.5,"height":1}]}]}"#] {
            XCTAssertThrowsError(try Config.parse(Data(s.utf8)), s)
        }
    }
    func testAssignmentFallsBackWhenLayoutWasDeleted() {
        var c = Config(); c.assignments = ["A": "gone", "B": "grid-2x2"]
        XCTAssertEqual(c.layout(for: "A").id, "columns-3")
        XCTAssertEqual(c.layout(for: "B").id, "grid-2x2")
    }
}
