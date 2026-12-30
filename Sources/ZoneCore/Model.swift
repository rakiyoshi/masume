import Foundation

// 座標はすべて「左上原点・下向きが正」(Accessibility / CGWindow と同じ)で扱う。

public struct Zone: Codable, Equatable, Sendable {
    /// 画面の作業領域に対する 0...1 の割合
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
        Layout(id: "columns-2", name: "2列", zones: [Zone(0, 0, 0.5, 1), Zone(0.5, 0, 0.5, 1)]),
        Layout(id: "columns-3", name: "3列", zones: (0..<3).map { Zone(Double($0) / 3, 0, 1.0 / 3, 1) }),
        Layout(id: "focus", name: "中央重視 (1:2:1)",
               zones: [Zone(0, 0, 0.25, 1), Zone(0.25, 0, 0.5, 1), Zone(0.75, 0, 0.25, 1)]),
        Layout(id: "grid-2x2", name: "2×2",
               zones: [Zone(0, 0, 0.5, 0.5), Zone(0.5, 0, 0.5, 0.5),
                       Zone(0, 0.5, 0.5, 0.5), Zone(0.5, 0.5, 0.5, 0.5)]),
        Layout(id: "main-stack", name: "メイン + 右2段",
               zones: [Zone(0, 0, 0.65, 1), Zone(0.65, 0, 0.35, 0.5), Zone(0.65, 0.5, 0.35, 0.5)]),
    ]
}

public struct Display: Equatable, Sendable {
    /// 再接続や再起動をまたいで同じ値になるUUID
    public var id: String
    public var name: String
    public var frame: CGRect
    /// メニューバーとDockを除いた領域
    public var visible: CGRect
    public init(id: String, name: String, frame: CGRect, visible: CGRect) {
        self.id = id; self.name = name; self.frame = frame; self.visible = visible
    }
}

public enum ConfigError: Error, Equatable { case invalid(String) }

public struct Config: Codable, Equatable, Sendable {
    public enum Modifier: String, Codable, Sendable { case shift, option, control, command }

    public var layouts: [Layout] = Layout.presets
    /// ディスプレイUUID → レイアウトID
    public var assignments: [String: String] = [:]
    public var defaultLayout = "columns-3"
    public var gap: Double = 8
    /// 境界からこの距離以内なら隣のゾーンと結合する
    public var mergeDistance: Double = 20
    public var snapModifier: Modifier = .shift
    public var spanModifier: Modifier = .control

    public init() {}

    enum CodingKeys: String, CodingKey {
        case layouts, assignments, defaultLayout, gap, mergeDistance, snapModifier, spanModifier
    }
    // 項目が欠けていても既定値で補い、旧バージョンの設定を読めるようにする。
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
        guard !layouts.isEmpty else { throw ConfigError.invalid("layouts が空です") }
        guard Set(layouts.map(\.id)).count == layouts.count else {
            throw ConfigError.invalid("レイアウトの id が重複しています")
        }
        for l in layouts where l.zones.isEmpty || !l.zones.allSatisfy(\.isValid) {
            throw ConfigError.invalid("レイアウト「\(l.name)」のゾーンが空か、0〜1の範囲外です")
        }
        guard (0...200).contains(gap), (0...200).contains(mergeDistance) else {
            throw ConfigError.invalid("gap と mergeDistance は 0〜200 にしてください")
        }
        guard snapModifier != spanModifier else {
            throw ConfigError.invalid("snapModifier と spanModifier は別のキーにしてください")
        }
    }

    public func layout(for displayID: String) -> Layout {
        let find = { (id: String?) in layouts.first { $0.id == id } }
        return find(assignments[displayID]) ?? find(defaultLayout) ?? layouts.first ?? Layout.presets[0]
    }
}
