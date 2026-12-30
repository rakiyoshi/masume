import AppKit
import ZoneCore

@MainActor
enum Screens {
    /// 使うたびに取り直す。キャッシュしないので、抜き差し後に古い座標が残らない。
    static func current() -> [Display] {
        let height = primaryHeight
        return NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let id = CGDirectDisplayID(number.uint32Value)
            var name = "display-\(id)"
            if let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
               let string = CFUUIDCreateString(nil, uuid) {
                name = string as String
            }
            return Display(id: name, name: screen.localizedName,
                           frame: screen.frame.flipped(primaryHeight: height),
                           visible: screen.visibleFrame.flipped(primaryHeight: height))
        }
    }

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
}
