import CryptoKit
import Foundation

/// 履歴を新しい順に持ち、ディスクに保存する。
public final class HistoryStore {
    public private(set) var entries: [Entry] = []

    private let directory: URL
    private let limit: Int
    private let imageBudget: Int
    private var historyFile: URL { directory.appendingPathComponent("history.json") }
    private var imageDirectory: URL { directory.appendingPathComponent("images") }

    public init(directory: URL, limit: Int = 500, imageBudget: Int = 200 * 1024 * 1024) throws {
        self.directory = directory
        self.limit = limit
        self.imageBudget = imageBudget

        try createPrivateDirectory(directory)
        try createPrivateDirectory(imageDirectory)
        try load()
    }

    public func imageURL(_ name: String) -> URL {
        imageDirectory.appendingPathComponent(name)
    }

    public func add(_ content: Entry.Content) throws {
        let entry = Entry(content: content)
        try replace(with: trimmed([entry] + entries.filter { $0.id != entry.id }))
    }

    public func addImage(png: Data) throws {
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        let name = hash + ".png"

        try writePrivately(png, to: imageURL(name))
        try add(.image(name))
    }

    public func remove(_ entry: Entry) throws {
        try replace(with: entries.filter { $0.id != entry.id })
    }

    private func load() throws {
        guard FileManager.default.fileExists(atPath: historyFile.path) else { return }

        let data = try Data(contentsOf: historyFile)
        do {
            entries = try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            // 読めない履歴を空とみなして上書きしないよう、よけておく。
            let backup = directory.appendingPathComponent("history.broken-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: historyFile, to: backup)
        }
    }

    private func replace(with newEntries: [Entry]) throws {
        try writePrivately(JSONEncoder().encode(newEntries), to: historyFile)

        let dropped = imageNames(entries).subtracting(imageNames(newEntries))
        entries = newEntries
        for name in dropped {
            try? FileManager.default.removeItem(at: imageURL(name))
        }
    }

    /// 件数の上限と、画像の合計サイズの上限を超えた古いものを落とす。最新の 1 件は残す。
    private func trimmed(_ candidates: [Entry]) -> [Entry] {
        var kept: [Entry] = []
        var usedBytes = 0

        for entry in candidates.prefix(limit) {
            if case .image(let name) = entry.content {
                usedBytes += fileSize(imageURL(name))
                if usedBytes > imageBudget && !kept.isEmpty { continue }
            }
            kept.append(entry)
        }
        return kept
    }

    private func imageNames(_ list: [Entry]) -> Set<String> {
        Set(list.compactMap { if case .image(let name) = $0.content { name } else { nil } })
    }

    private func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private func createPrivateDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func writePrivately(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
