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

    /// If the file cannot be read, keep running with the previous config and leave the file alone.
    func reload() {
        do {
            config = try Config.parse(Data(contentsOf: url))
            error = nil
        } catch ConfigError.invalid(let message) {
            error = message
        } catch {
            self.error = "Could not read the JSON: \(error.localizedDescription)"
        }
    }

    /// Applies a change and writes it out. Returns false, with `error` set, if it could not be saved.
    @discardableResult
    func update(_ change: (inout Config) -> Void) -> Bool {
        // The file may have been edited by hand since it was last read. Start from it so those edits survive.
        if FileManager.default.fileExists(atPath: url.path) { reload() }
        let previous = config
        change(&config)
        if save() { return true }
        config = previous
        return false
    }

    @discardableResult
    private func save() -> Bool {
        let fm = FileManager.default
        do {
            try config.validate()
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if error != nil, fm.fileExists(atPath: url.path) {
                // Move a broken, half-edited file aside before writing so it is not lost
                let backup = url.deletingLastPathComponent()
                    .appendingPathComponent("config.broken-\(Int(Date().timeIntervalSince1970)).json")
                try fm.moveItem(at: url, to: backup)
            }
            try config.encoded().write(to: url, options: .atomic)
            error = nil
            return true
        } catch ConfigError.invalid(let message) {
            error = message
        } catch {
            self.error = "Could not save the config: \(error.localizedDescription)"
        }
        return false
    }
}
