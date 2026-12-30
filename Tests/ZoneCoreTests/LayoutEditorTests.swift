#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import XCTest
@testable import ZoneCore

final class LayoutEditorTests: XCTestCase {
    let none = CGSize.zero
    let near = CGSize(width: 0.01, height: 0.01)
    func editor(_ preset: String) -> LayoutEditor {
        LayoutEditor(zones: Layout.presets.first { $0.id == preset }!.zones)
    }

    /// The zones cover the whole area, with no gaps and no overlaps
    func assertTiled(_ zones: [Zone], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(zones.reduce(0) { $0 + $1.width * $1.height }, 1, accuracy: 1e-6, file: file, line: line)
        for i in zones.indices {
            for j in zones.indices where i < j {
                XCTAssertFalse(zones[i].overlap(zones[j], .x) > 1e-9 && zones[i].overlap(zones[j], .y) > 1e-9,
                               "\(i) overlaps \(j)", file: file, line: line)
            }
        }
    }

    // MARK: Split
    func testSplitAndUndoRedo() {
        var e = LayoutEditor(zones: [Zone(0, 0, 1, 1)])
        e.split(zone: 0, axis: .x, at: 0.25)
        XCTAssertEqual(e.zones, [Zone(0, 0, 0.25, 1), Zone(0.25, 0, 0.75, 1)])
        e.split(zone: 1, axis: .y, at: 0.5)
        XCTAssertEqual(e.zones.count, 3); assertTiled(e.zones)
        e.undo(); e.undo()
        XCTAssertEqual(e.zones, [Zone(0, 0, 1, 1)]); XCTAssertFalse(e.canUndo); XCTAssertFalse(e.hasChanges)
        e.redo(); e.redo()
        XCTAssertEqual(e.zones.count, 3); XCTAssertFalse(e.canRedo)
        e.undo(); e.split(zone: 0, axis: .y, at: 0.5)
        XCTAssertFalse(e.canRedo)
    }
    func testSplitKeepsMinimumSize() {
        var e = LayoutEditor(zones: [Zone(0, 0, 1, 1)])
        e.split(zone: 0, axis: .x, at: 0.01)
        XCTAssertEqual(e.zones.count, 1); XCTAssertFalse(e.canUndo)
        // Near an edge, the target moves in far enough to be valid
        guard case .split(_, _, let p) = e.target(at: CGPoint(x: 0.01, y: 0.5), splitting: .x, grab: none, snap: none)
        else { return XCTFail() }
        e.split(zone: 0, axis: .x, at: p)
        XCTAssertEqual(e.zones.count, 2)
        // A zone that is too small cannot be split any further
        XCTAssertNil(e.target(at: CGPoint(x: 0.02, y: 0.5), splitting: .x, grab: none, snap: none))
    }
    func testSplitSnapsToCommonFractions() {
        let e = LayoutEditor(zones: [Zone(0, 0, 1, 1)])
        XCTAssertEqual(e.target(at: CGPoint(x: 0.496, y: 0.2), splitting: .x, grab: none, snap: near),
                       .split(zone: 0, axis: .x, position: 0.5))
    }

    // MARK: Dividers
    func testGridRowsMoveSeparatelyUntilTheyMustMoveTogether() {
        var e = editor("grid-2x2")
        XCTAssertEqual(e.dividers().count, 4)
        guard case .divider(let top) = e.target(at: CGPoint(x: 0.5, y: 0.2), splitting: .x, grab: near, snap: near)
        else { return XCTFail() }
        XCTAssertEqual(top.end, 0.5)
        e.drag(top, to: 0.4, snap: none); e.endDrag()
        assertTiled(e.zones)
        // The columns no longer line up, so the horizontal border is now one piece
        let horizontal = e.dividers().filter { $0.axis == .y }
        XCTAssertEqual(horizontal.count, 1)
        e.drag(horizontal[0], to: 0.7, snap: none); e.endDrag()
        assertTiled(e.zones)
        XCTAssertEqual(e.zones[3].y, 0.7, accuracy: 1e-9)
    }
    func testDragIsOneUndoStepAndStopsAtNeighbors() {
        var e = editor("columns-3")
        let before = e.zones
        let d = e.dividers()[0]
        for p in [0.4, 0.5, 5.0] { e.drag(d, to: p, snap: none) }
        e.endDrag()
        XCTAssertEqual(e.zones[1].width, LayoutEditor.minimumSize, accuracy: 1e-9)
        assertTiled(e.zones)
        e.undo()
        XCTAssertEqual(e.zones, before); XCTAssertFalse(e.canUndo)
    }
    func testDragBackToStartIsNotAChange() {
        var e = editor("columns-2")
        let d = e.dividers()[0]
        e.drag(d, to: 0.7, snap: none); e.drag(d, to: 0.5, snap: none); e.endDrag()
        XCTAssertFalse(e.canUndo); XCTAssertFalse(e.hasChanges)
    }
    func testDividerSnapsToOtherZones() {
        var e = LayoutEditor(zones: [Zone(0, 0, 0.4, 0.5), Zone(0.4, 0, 0.6, 0.5),
                                     Zone(0, 0.5, 0.6, 0.5), Zone(0.6, 0.5, 0.4, 0.5)])
        let top = e.dividers().first { $0.axis == .x && $0.start == 0 }!
        e.drag(top, to: 0.594, snap: near)
        XCTAssertEqual(e.zones[1].x, 0.6)
    }
    func testRoundedHandWrittenValuesStillHaveDividers() {
        var e = LayoutEditor(zones: [Zone(0, 0, 0.333, 1), Zone(0.334, 0, 0.666, 1)])
        assertTiled(e.zones); XCTAssertFalse(e.hasChanges)
        XCTAssertEqual(e.dividers().count, 1)
        e.drag(e.dividers()[0], to: 0.6, snap: none)
        assertTiled(e.zones)
    }

    // MARK: Merge
    func testMergeGrowsToARectangle() {
        var e = editor("main-stack")
        XCTAssertEqual(e.mergeSelection(from: 1, to: 2), [1, 2])
        XCTAssertEqual(e.mergeSelection(from: 0, to: 1), [0, 1, 2])
        e.merge([1, 2])
        XCTAssertEqual(e.zones.count, 2); assertTiled(e.zones)
        e.merge([0]) // merging a single zone does nothing
        XCTAssertEqual(e.zones.count, 2)
        e.undo()
        XCTAssertEqual(e.zones, editor("main-stack").zones)
    }

    /// Whatever the user does, a tiled layout stays tiled and can be saved
    func testRandomEditsStayValid() throws {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            var e = LayoutEditor(zones: [Zone(0, 0, 1, 1)])
            for _ in 0..<30 {
                let p = CGPoint(x: Double.random(in: 0...1, using: &rng), y: Double.random(in: 0...1, using: &rng))
                switch Int.random(in: 0..<6, using: &rng) {
                case 0...2:
                    if case .split(let z, let a, let at) = e.target(at: p, splitting: Bool.random() ? .x : .y,
                                                                    grab: none, snap: near) {
                        e.split(zone: z, axis: a, at: at)
                    }
                case 3...4:
                    if let d = e.dividers().randomElement() { e.drag(d, to: Double(p.x), snap: near); e.endDrag() }
                default:
                    let i = e.zones.indices.randomElement()!, j = e.zones.indices.randomElement()!
                    if e.zones.count > 6 { e.merge(e.mergeSelection(from: i, to: j)) }
                }
                assertTiled(e.zones)
            }
            var c = Config()
            c.store(Layout(id: "x", name: "x", zones: e.zones))
            XCTAssertNoThrow(try Config.parse(c.encoded()))
            while e.canUndo { e.undo() }
            XCTAssertEqual(e.zones, [Zone(0, 0, 1, 1)])
        }
    }

    // MARK: Config and coordinates
    func testFractionMatchesRects() {
        let visible = CGRect(x: -1000, y: 25, width: 1000, height: 775)
        let l = Layout(id: "a", name: "a", zones: [Zone(0, 0, 0.5, 1), Zone(0.5, 0, 0.5, 1)])
        let r = Geometry.rects(for: l, in: visible, gap: 10)
        let middle = CGPoint(x: (r[0].maxX + r[1].minX) / 2, y: 400)
        XCTAssertEqual(Double(Geometry.fraction(of: middle, in: visible, gap: 10).x), 0.5, accuracy: 0.001)
    }
    func testStoreAndRemoveLayouts() {
        var c = Config()
        XCTAssertEqual(c.newLayoutID(), "custom-1")
        c.store(Layout(id: "custom-1", name: "A", zones: [Zone(0, 0, 1, 1)]))
        XCTAssertEqual(c.newLayoutID(), "custom-2")
        c.store(Layout(id: "custom-1", name: "B", zones: [Zone(0, 0, 1, 1)]))
        XCTAssertEqual(c.layouts.filter { $0.id == "custom-1" }.map(\.name), ["B"])

        c.assignments = ["D": "custom-1"]; c.defaultLayout = "custom-1"
        c.removeLayout(id: "custom-1")
        XCTAssertNil(c.assignments["D"]); XCTAssertEqual(c.layout(for: "D").id, c.layouts[0].id)
        for l in c.layouts { c.removeLayout(id: l.id) }
        XCTAssertEqual(c.layouts.count, 1); XCTAssertNoThrow(try c.validate())
    }
}
