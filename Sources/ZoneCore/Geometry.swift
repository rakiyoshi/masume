import Foundation

public enum Direction: CaseIterable, Sendable { case left, right, up, down }

extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
    var area: Double { isNull ? 0 : Double(width * height) }

    func distance(to p: CGPoint) -> Double {
        let dx = max(minX - p.x, 0, p.x - maxX)
        let dy = max(minY - p.y, 0, p.y - maxY)
        return Double((dx * dx + dy * dy).squareRoot())
    }
    public func isClose(to o: CGRect, tolerance: CGFloat) -> Bool {
        abs(minX - o.minX) <= tolerance && abs(minY - o.minY) <= tolerance
            && abs(width - o.width) <= tolerance && abs(height - o.height) <= tolerance
    }
    func iou(_ o: CGRect) -> Double {
        let i = intersection(o).area
        let u = area + o.area - i
        return u > 0 ? i / u : 0
    }
    /// Cocoa(左下原点)と AX/CG(左上原点)の相互変換。どちら向きにも同じ式。
    public func flipped(primaryHeight: CGFloat) -> CGRect {
        CGRect(x: minX, y: primaryHeight - maxY, width: width, height: height)
    }
}

public enum Geometry {
    /// 外周とゾーン間がどちらも `gap` になるように、ゾーンを実座標へ変換する。
    public static func rects(for layout: Layout, in visible: CGRect, gap: Double) -> [CGRect] {
        let half = CGFloat(gap) / 2
        let area = visible.insetBy(dx: half, dy: half)
        return layout.zones.map { z in
            // 端の座標ごとに丸め、隣り合うゾーンの間に1ptのずれを作らない
            let l = (area.minX + area.width * CGFloat(z.x) + half).rounded()
            let t = (area.minY + area.height * CGFloat(z.y) + half).rounded()
            let r = (area.minX + area.width * CGFloat(z.x + z.width) - half).rounded()
            let b = (area.minY + area.height * CGFloat(z.y + z.height) - half).rounded()
            return CGRect(x: l, y: t, width: max(r - l, 1), height: max(b - t, 1))
        }
    }

    /// カーソル位置のゾーン。境界付近では隣も含む。先頭が主ゾーン。
    public static func hit(_ p: CGPoint, rects: [CGRect], mergeDistance: Double) -> [Int] {
        let near = rects.indices.filter { rects[$0].distance(to: p) <= mergeDistance }
        let inside = near.filter { rects[$0].distance(to: p) == 0 }
        // 重なっているゾーンでは小さいほうを優先する
        guard let primary = inside.min(by: { rects[$0].area < rects[$1].area })
            ?? rects.indices.min(by: { rects[$0].distance(to: p) < rects[$1].distance(to: p) })
        else { return [] }
        let others = near.filter {
            $0 != primary && rects[$0].intersection(rects[primary]).area == 0
        }
        return [primary] + others
    }

    public static func union(_ ids: [Int], rects: [CGRect]) -> CGRect {
        ids.reduce(CGRect.null) { $0.union(rects[$1]) }
    }

    public static func display(at p: CGPoint, in displays: [Display]) -> Display? {
        displays.first { $0.frame.contains(p) }
            ?? displays.min { $0.frame.distance(to: p) < $1.frame.distance(to: p) }
    }

    public static func display(for window: CGRect, in displays: [Display]) -> Display? {
        let best = displays.max { $0.frame.intersection(window).area < $1.frame.intersection(window).area }
        if let best, best.frame.intersection(window).area > 0 { return best }
        return display(at: window.center, in: displays)
    }

    /// ウィンドウが今どのゾーンに入っているか
    static func currentZone(of w: CGRect, rects: [CGRect]) -> Int? {
        guard let best = rects.indices.max(by: { rects[$0].iou(w) < rects[$1].iou(w) }) else { return nil }
        if rects[best].iou(w) > 0.8 { return best }
        // 最小サイズなどでぴったり収まらないアプリは左上の一致で判断する。
        // これがないと、同じゾーンへ何度も置き直すだけで先へ進めない。
        return rects.indices
            .filter { abs(rects[$0].minX - w.minX) <= 10 && abs(rects[$0].minY - w.minY) <= 10 }
            .max { rects[$0].iou(w) < rects[$1].iou(w) }
    }

    static func neighbor(of r: CGRect, _ d: Direction, among rects: [CGRect]) -> Int? {
        let horizontal = d == .left || d == .right
        let sign: CGFloat = (d == .right || d == .down) ? 1 : -1
        func score(_ c: CGRect) -> CGFloat? {
            let forward = sign * (horizontal ? c.midX - r.midX : c.midY - r.midY)
            let overlap = horizontal
                ? min(c.maxY, r.maxY) - max(c.minY, r.minY)
                : min(c.maxX, r.maxX) - max(c.minX, r.minX)
            guard forward > 1, overlap > 0 else { return nil }
            return forward + abs(horizontal ? c.midY - r.midY : c.midX - r.midX)
        }
        return rects.indices
            .compactMap { i in score(rects[i]).map { (i, $0) } }
            .min { $0.1 < $1.1 }?.0
    }

    /// 矢印キーでの移動先。端まで来たら隣のディスプレイへ移る。
    public static func move(window: CGRect, _ d: Direction, displays: [Display],
                            rects: (Display) -> [CGRect]) -> (display: Display, rect: CGRect)? {
        guard let here = display(for: window, in: displays) else { return nil }
        let zones = rects(here)
        guard let current = currentZone(of: window, rects: zones) else {
            // まだどのゾーンにもいなければ、一番重なっているゾーンに入れる
            return zones.max { $0.intersection(window).area < $1.intersection(window).area }
                .map { (here, $0) }
        }
        let from = zones[current]
        if let n = neighbor(of: from, d, among: zones) { return (here, zones[n]) }

        guard let n = neighbor(of: here.frame, d, among: displays.map(\.frame)) else { return nil }
        let next = displays[n]
        func entry(_ r: CGRect) -> CGFloat {
            switch d {
            case .right: return abs(r.minX - next.frame.minX) + abs(r.midY - from.midY)
            case .left: return abs(r.maxX - next.frame.maxX) + abs(r.midY - from.midY)
            case .down: return abs(r.minY - next.frame.minY) + abs(r.midX - from.midX)
            case .up: return abs(r.maxY - next.frame.maxY) + abs(r.midX - from.midX)
            }
        }
        return rects(next).min { entry($0) < entry($1) }.map { (next, $0) }
    }

    /// サイズを変えられないアプリが画面外へはみ出さないよう、位置だけ戻す。
    public static func keepVisible(_ w: CGRect, in area: CGRect) -> CGPoint {
        CGPoint(x: max(area.minX, min(w.minX, area.maxX - w.width)),
                y: max(area.minY, min(w.minY, area.maxY - w.height)))
    }
}
