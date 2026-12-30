import AppKit

struct WindowRef {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
}

/// Queries the window server. It never talks to the target app,
/// so a frozen app cannot make us wait.
enum WindowList {
    static func window(at point: CGPoint) -> WindowRef? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        return query(options, 0).first { $0.frame.contains(point) && $0.pid != getpid() }
    }

    static func frame(of id: CGWindowID) -> CGRect? {
        query(.optionIncludingWindow, id).first { $0.id == id }?.frame
    }

    private static func query(_ options: CGWindowListOption, _ id: CGWindowID) -> [WindowRef] {
        let list = CGWindowListCopyWindowInfo(options, id) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let number = info[kCGWindowNumber as String] as? NSNumber,
                  let pid = info[kCGWindowOwnerPID as String] as? NSNumber,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return nil }
            return WindowRef(id: number.uint32Value, pid: pid.int32Value, frame: frame)
        }
    }
}
