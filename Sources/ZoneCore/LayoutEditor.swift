#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum Axis: Sendable {
    case x // a vertical line: zones sit to its left and right
    case y // a horizontal line: zones sit above and below it
}

extension Zone {
    func low(_ a: Axis) -> Double { a == .x ? x : y }
    func high(_ a: Axis) -> Double { a == .x ? x + width : y + height }
    mutating func set(_ a: Axis, low: Double, high: Double) {
        if a == .x { x = low; width = high - low } else { y = low; height = high - low }
    }
    func overlap(_ o: Zone, _ a: Axis) -> Double { min(high(a), o.high(a)) - max(low(a), o.low(a)) }
}

extension Axis {
    var other: Axis { self == .x ? .y : .x }
    func of(_ p: CGPoint) -> Double { Double(self == .x ? p.x : p.y) }
    func of(_ s: CGSize) -> Double { Double(self == .x ? s.width : s.height) }
}

/// Editing operations on a layout. Points and tolerances are fractions (0...1) of the usable screen area.
public struct LayoutEditor {
    /// A border that can be dragged. It moves every zone that touches it, so no gaps or overlaps appear.
    public struct Divider: Equatable {
        public var axis: Axis
        public var position: Double
        public var start: Double
        public var end: Double
        var before: Set<Int>
        var after: Set<Int>
    }
    public enum Target: Equatable {
        case divider(Divider)
        case split(zone: Int, axis: Axis, position: Double)
    }

    public static let minimumSize = 0.05
    /// Only absorbs floating-point error. A larger value would let small gaps and overlaps build up.
    static let epsilon = 1e-6

    public private(set) var zones: [Zone]
    private let original: [Zone]
    private var undoStack: [[Zone]] = []
    private var redoStack: [[Zone]] = []
    private var dragStart: [Zone]?

    public init(zones: [Zone]) {
        self.zones = Self.aligned(zones)
        original = self.zones
    }

    /// Hand-written configs contain values such as 0.333, so edges that nearly touch are lined up once, at the start.
    private static func aligned(_ zones: [Zone]) -> [Zone] {
        var result = zones
        for axis in [Axis.x, .y] {
            var groups: [[Double]] = []
            for edge in (zones.flatMap { [$0.low(axis), $0.high(axis)] } + [0, 1]).sorted() {
                if let first = groups.last?.first, edge - first <= 0.005 {
                    groups[groups.count - 1].append(edge)
                } else {
                    groups.append([edge])
                }
            }
            func align(_ edge: Double) -> Double {
                guard let g = groups.first(where: { $0.contains(edge) }) else { return edge }
                return g.contains(0) ? 0 : g.contains(1) ? 1 : g[g.count / 2]
            }
            for i in result.indices {
                result[i].set(axis, low: align(zones[i].low(axis)), high: align(zones[i].high(axis)))
            }
        }
        return result.allSatisfy { $0.width > 0 && $0.height > 0 } ? result : zones
    }

    public var hasChanges: Bool { zones != original }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    // MARK: Finding things

    public func zone(at p: CGPoint) -> Int? {
        zones.indices
            .filter { i in
                [Axis.x, .y].allSatisfy { zones[i].low($0) <= $0.of(p) && $0.of(p) <= zones[i].high($0) }
            }
            .min { zones[$0].width * zones[$0].height < zones[$1].width * zones[$1].height }
    }

    /// What a click or drag at this point would act on
    public func target(at p: CGPoint, splitting axis: Axis, grab: CGSize, snap: CGSize) -> Target? {
        let near = dividers().filter {
            abs($0.axis.of(p) - $0.position) <= $0.axis.of(grab)
                && $0.start <= $0.axis.other.of(p) && $0.axis.other.of(p) <= $0.end
        }
        if let d = near.min(by: {
            abs($0.axis.of(p) - $0.position) < abs($1.axis.of(p) - $1.position)
        }) { return .divider(d) }

        guard let i = zone(at: p) else { return nil }
        let range = (zones[i].low(axis) + Self.minimumSize, zones[i].high(axis) - Self.minimumSize)
        guard range.0 <= range.1 else { return nil }
        let position = snapped(axis.of(p), axis, tolerance: axis.of(snap), ignoring: [])
        return .split(zone: i, axis: axis, position: min(max(position, range.0), range.1))
    }

    public func dividers() -> [Divider] {
        [Axis.x, .y].flatMap { axis -> [Divider] in
            var found: [Divider] = []
            for a in zones.indices {
                for b in zones.indices where a != b
                    && abs(zones[a].high(axis) - zones[b].low(axis)) <= Self.epsilon
                    && zones[a].overlap(zones[b], axis.other) > Self.epsilon {
                    var d = Divider(axis: axis, position: zones[a].high(axis), start: 1, end: 0,
                                    before: [a], after: [b])
                    // Join borders that share a zone: they can only move together
                    for o in found where !o.before.isDisjoint(with: d.before) || !o.after.isDisjoint(with: d.after) {
                        d.before.formUnion(o.before)
                        d.after.formUnion(o.after)
                    }
                    found.removeAll { $0.before.isSubset(of: d.before) && $0.after.isSubset(of: d.after) }
                    let touching = d.before.union(d.after).map { zones[$0] }
                    d.start = touching.map { $0.low(axis.other) }.min() ?? 0
                    d.end = touching.map { $0.high(axis.other) }.max() ?? 1
                    found.append(d)
                }
            }
            return found
        }
    }

    /// The zones that dragging from `a` to `b` would merge. Grows until they form a rectangle.
    public func mergeSelection(from a: Int, to b: Int) -> Set<Int> {
        var selected: Set<Int> = [a, b]
        while true {
            let box = bounds(selected)
            let grown = selected.union(zones.indices.filter {
                zones[$0].overlap(box, .x) > Self.epsilon && zones[$0].overlap(box, .y) > Self.epsilon
            })
            if grown == selected { return selected }
            selected = grown
        }
    }

    // MARK: Changing the layout

    public mutating func split(zone i: Int, axis: Axis, at position: Double) {
        guard zones.indices.contains(i),
              position - zones[i].low(axis) >= Self.minimumSize - 1e-9,
              zones[i].high(axis) - position >= Self.minimumSize - 1e-9 else { return }
        record(zones)
        var second = zones[i]
        second.set(axis, low: position, high: zones[i].high(axis))
        zones[i].set(axis, low: zones[i].low(axis), high: position)
        zones.insert(second, at: i + 1)
    }

    public mutating func merge(_ selection: Set<Int>) {
        guard selection.count > 1, selection.allSatisfy(zones.indices.contains), let first = selection.min()
        else { return }
        record(zones)
        let box = bounds(selection)
        zones[first] = box
        zones = zones.indices.filter { $0 == first || !selection.contains($0) }.map { zones[$0] }
    }

    /// Moves a divider. Call `endDrag` when done, so that one drag is one undo step.
    public mutating func drag(_ d: Divider, to position: Double, snap: CGSize) {
        guard d.before.union(d.after).allSatisfy(zones.indices.contains) else { return }
        let low = (d.before.map { zones[$0].low(d.axis) }.max() ?? 0) + Self.minimumSize
        let high = (d.after.map { zones[$0].high(d.axis) }.min() ?? 1) - Self.minimumSize
        guard low <= high else { return }
        if dragStart == nil { dragStart = zones }
        let wanted = snapped(position, d.axis, tolerance: d.axis.of(snap), ignoring: d.before.union(d.after))
        let p = min(max(wanted, low), high)
        for i in d.before { zones[i].set(d.axis, low: zones[i].low(d.axis), high: p) }
        for i in d.after { zones[i].set(d.axis, low: p, high: zones[i].high(d.axis)) }
    }

    public mutating func endDrag() {
        if let dragStart, dragStart != zones { record(dragStart) }
        dragStart = nil
    }

    public mutating func undo() {
        guard dragStart == nil, let previous = undoStack.popLast() else { return }
        redoStack.append(zones)
        zones = previous
    }

    public mutating func redo() {
        guard dragStart == nil, let next = redoStack.popLast() else { return }
        undoStack.append(zones)
        zones = next
    }

    private mutating func record(_ before: [Zone]) {
        undoStack.append(before)
        redoStack = []
    }

    private func bounds(_ ids: Set<Int>) -> Zone {
        let z = ids.map { zones[$0] }
        let x = z.map(\.x).min() ?? 0, y = z.map(\.y).min() ?? 0
        return Zone(x, y, (z.map { $0.high(.x) }.max() ?? 1) - x, (z.map { $0.high(.y) }.max() ?? 1) - y)
    }

    /// Pulls a position to common fractions and to the edges of other zones
    private func snapped(_ p: Double, _ axis: Axis, tolerance: Double, ignoring: Set<Int>) -> Double {
        let edges = zones.indices.filter { !ignoring.contains($0) }
            .flatMap { [zones[$0].low(axis), zones[$0].high(axis)] }
        let best = ([1.0 / 4, 1.0 / 3, 1.0 / 2, 2.0 / 3, 3.0 / 4] + edges).min { abs($0 - p) < abs($1 - p) }
        if let best, abs(best - p) <= tolerance { return best }
        return p
    }
}

extension Geometry {
    /// Converts a point to fractions of the usable area. The inverse of `rects(for:in:gap:)`.
    public static func fraction(of p: CGPoint, in visible: CGRect, gap: Double) -> CGPoint {
        let area = visible.insetBy(dx: CGFloat(gap) / 2, dy: CGFloat(gap) / 2)
        return CGPoint(x: (p.x - area.minX) / area.width, y: (p.y - area.minY) / area.height)
    }
}

extension Config {
    /// An unused id for a layout made in the editor
    public func newLayoutID() -> String {
        let used = Set(layouts.map(\.id))
        var n = 1
        while used.contains("custom-\(n)") { n += 1 }
        return "custom-\(n)"
    }

    /// Replaces the layout with the same id, or adds it
    public mutating func store(_ layout: Layout) {
        if let i = layouts.firstIndex(where: { $0.id == layout.id }) {
            layouts[i] = layout
        } else {
            layouts.append(layout)
        }
    }

    /// Displays that used the layout fall back to the default. The last layout is never removed.
    public mutating func removeLayout(id: String) {
        guard layouts.count > 1 else { return }
        layouts.removeAll { $0.id == id }
        assignments = assignments.filter { $0.value != id }
        if defaultLayout == id { defaultLayout = layouts[0].id }
    }
}
