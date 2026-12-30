import Foundation

/// 配置が「落ち着いた」かを判断する。
/// サイズ変更の後やドラッグ終了の後で、アプリやOSが遅れて位置を動かすことがある。
/// 一度一致しただけでは終わらせず、一定回数続けて一致するまで見届ける。
public struct Settler {
    public enum Action: Equatable {
        case wait
        /// size があればサイズ → 位置の順で送る。位置は必ず最後。
        case fix(size: CGSize?, origin: CGPoint)
        case done
        case giveUp
    }
    public static let interval = 0.05
    static let stableChecks = 6   // 約0.3秒
    static let maxChecks = 30     // 約1.5秒
    static let maxSizeAttempts = 3

    private let target: CGRect
    private let visible: CGRect
    private var checks = 0
    private var stable = 0
    private var sizeAttempts = 1 // 最初の配置で1回送っている

    public init(target: CGRect, visible: CGRect) { self.target = target; self.visible = visible }

    public mutating func next(_ now: CGRect) -> Action {
        checks += 1
        let e: CGFloat = 2
        let sizeOK = abs(now.width - target.width) <= e && abs(now.height - target.height) <= e
        let retrySize = !sizeOK && sizeAttempts < Self.maxSizeAttempts
        // サイズを受け付けないアプリは、画面内に収まる位置を目標にする
        let origin = sizeOK || retrySize
            ? target.origin
            : Geometry.keepVisible(CGRect(origin: target.origin, size: now.size), in: visible)
        let originOK = abs(now.minX - origin.x) <= e && abs(now.minY - origin.y) <= e

        if originOK && !retrySize {
            stable += 1
            if stable >= Self.stableChecks { return .done }
            return checks >= Self.maxChecks ? .giveUp : .wait
        }
        stable = 0
        guard checks < Self.maxChecks else { return .giveUp }
        if retrySize { sizeAttempts += 1 }
        // 位置だけのズレではサイズを送り直さない(それが新たなズレの原因になるため)
        return .fix(size: retrySize ? target.size : nil, origin: origin)
    }
}
