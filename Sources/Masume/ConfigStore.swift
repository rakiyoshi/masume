import Foundation
import ZoneCore

@MainActor
final class ConfigStore {
    private(set) var config = Config()
    private(set) var error: String?
    let url: URL

    init() {
        url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Masume/config.json")
        if FileManager.default.fileExists(atPath: url.path) { reload() } else { save() }
    }

    /// 読めなければ直前の設定のまま動き続ける。ファイルには触らない。
    func reload() {
        do {
            config = try Config.parse(Data(contentsOf: url))
            error = nil
        } catch ConfigError.invalid(let message) {
            error = message
        } catch {
            self.error = "JSONを読み込めません: \(error.localizedDescription)"
        }
    }

    func assign(layout: String, to display: String) {
        config.assignments[display] = layout
        save()
    }

    private func save() {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if error != nil, fm.fileExists(atPath: url.path) {
                // 編集途中の壊れたファイルを上書きで失わないよう、退避してから書く
                let backup = url.deletingLastPathComponent()
                    .appendingPathComponent("config.broken-\(Int(Date().timeIntervalSince1970)).json")
                try fm.moveItem(at: url, to: backup)
            }
            try config.encoded().write(to: url, options: .atomic)
            error = nil
        } catch {
            self.error = "設定を保存できません: \(error.localizedDescription)"
        }
    }
}
