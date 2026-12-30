#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

// All coordinates use a top-left origin with y pointing down, like Accessibility and CGWindow.

public struct Zone: Codable, Equatable, Sendable {
    /// Fractions (0...1) of the usable screen area
    public var x, y, width, height: Double
    public init(_ x: Double, _ y: Double, _ width: Double, _ height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    var isValid: Bool {
        let e = 0.001
        return [x, y, width, height].allSatisfy(\.isFinite)
            && x >= -e && y >= -e && width > 0 && height > 0
            && x + width <= 1 + e && y + height <= 1 + e
    }
}

public struct Layout: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var zones: [Zone]
    public init(id: String, name: String, zones: [Zone]) {
        self.id = id; self.name = name; self.zones = zones
    }

    public static let presets: [Layout] = [
        Layout(id: "columns-2", name: "2 columns", zones: [Zone(0, 0, 0.5, 1), Zone(0.5, 0, 0.5, 1)]),
        Layout(id: "columns-3", name: "3 columns", zones: (0..<3).map { Zone(Double($0) / 3, 0, 1.0 / 3, 1) }),
        Layout(id: "focus", name: "Center focus (1:2:1)",
               zones: [Zone(0, 0, 0.25, 1), Zone(0.25, 0, 0.5, 1), Zone(0.75, 0, 0.25, 1)]),
        Layout(id: "grid-2x2", name: "2x2",
               zones: [Zone(0, 0, 0.5, 0.5), Zone(0.5, 0, 0.5, 0.5),
                       Zone(0, 0.5, 0.5, 0.5), Zone(0.5, 0.5, 0.5, 0.5)]),
        Layout(id: "main-stack", name: "Main + right stack",
               zones: [Zone(0, 0, 0.65, 1), Zone(0.65, 0, 0.35, 0.5), Zone(0.65, 0.5, 0.35, 0.5)]),
    ]
}

public struct Display: Equatable, Sendable {
    /// UUID that stays the same across reconnects and restarts
    public var id: String
    public var name: String
    public var frame: CGRect
    /// The area excluding the menu bar and the Dock
    public var visible: CGRect
    public init(id: String, name: String, frame: CGRect, visible: CGRect) {
        self.id = id; self.name = name; self.frame = frame; self.visible = visible
    }
}

public enum ConfigError: Error, Equatable { case invalid(String) }

public struct Config: Codable, Equatable, Sendable {
    public enum Modifier: String, Codable, Sendable { case shift, option, control, command }

    public var layouts: [Layout] = Layout.presets
    /// Display UUID -> layout ID
    public var assignments: [String: String] = [:]
    public var defaultLayout = "columns-3"
    public var gap: Double = 8
    /// Merge with a neighboring zone when the cursor is within this distance of it
    public var mergeDistance: Double = 20
    public var snapModifier: Modifier = .shift
    public var spanModifier: Modifier = .control

    public init() {}

    enum CodingKeys: String, CodingKey {
        case layouts, assignments, defaultLayout, gap, mergeDistance, snapModifier, spanModifier
    }
    // Fill in missing keys with defaults so configs from older versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        layouts = try c.decodeIfPresent([Layout].self, forKey: .layouts) ?? d.layouts
        assignments = try c.decodeIfPresent([String: String].self, forKey: .assignments) ?? d.assignments
        defaultLayout = try c.decodeIfPresent(String.self, forKey: .defaultLayout) ?? d.defaultLayout
        gap = try c.decodeIfPresent(Double.self, forKey: .gap) ?? d.gap
        mergeDistance = try c.decodeIfPresent(Double.self, forKey: .mergeDistance) ?? d.mergeDistance
        snapModifier = try c.decodeIfPresent(Modifier.self, forKey: .snapModifier) ?? d.snapModifier
        spanModifier = try c.decodeIfPresent(Modifier.self, forKey: .spanModifier) ?? d.spanModifier
    }

    public static func parse(_ data: Data) throws -> Config {
        let config = try JSONDecoder().decode(Config.self, from: data)
        try config.validate()
        return config
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    public func validate() throws {
        guard !layouts.isEmpty else { throw ConfigError.invalid("layouts is empty") }
        guard Set(layouts.map(\.id)).count == layouts.count else {
            throw ConfigError.invalid("Layout ids must be unique")
        }
        for l in layouts where l.zones.isEmpty || !l.zones.allSatisfy(\.isValid) {
            throw ConfigError.invalid("Layout \"\(l.name)\" has no zones, or has zones outside 0 to 1")
        }
        guard (0...200).contains(gap), (0...200).contains(mergeDistance) else {
            throw ConfigError.invalid("gap and mergeDistance must be between 0 and 200")
        }
        guard snapModifier != spanModifier else {
            throw ConfigError.invalid("snapModifier and spanModifier must be different keys")
        }
    }

    public func layout(for displayID: String) -> Layout {
        let find = { (id: String?) in layouts.first { $0.id == id } }
        return find(assignments[displayID]) ?? find(defaultLayout) ?? layouts.first ?? Layout.presets[0]
    }
}
