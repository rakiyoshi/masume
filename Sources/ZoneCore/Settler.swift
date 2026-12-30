#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Decides whether a placement has settled.
/// Apps and the OS sometimes move a window late, after a resize or after a drag ends.
/// One match is not enough: keep watching until the frame matches several times in a row.
public struct Settler {
    public enum Action: Equatable {
        case wait
        /// If there is a size, send size, then position. Position always goes last.
        case fix(size: CGSize?, origin: CGPoint)
        case done
        case giveUp
    }
    public static let interval = 0.05
    static let stableChecks = 6   // about 0.3 s
    static let maxChecks = 30     // about 1.5 s
    static let maxSizeAttempts = 3

    private let target: CGRect
    private let visible: CGRect
    private var checks = 0
    private var stable = 0
    private var sizeAttempts = 1 // The initial placement already sent it once

    public init(target: CGRect, visible: CGRect) { self.target = target; self.visible = visible }

    public mutating func next(_ now: CGRect) -> Action {
        checks += 1
        let e: CGFloat = 2
        let sizeOK = abs(now.width - target.width) <= e && abs(now.height - target.height) <= e
        let retrySize = !sizeOK && sizeAttempts < Self.maxSizeAttempts
        // For apps that refuse the size, aim for a position that keeps the window on screen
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
        // Do not resend the size when only the position is off, because that can cause more drift
        return .fix(size: retrySize ? target.size : nil, origin: origin)
    }
}
