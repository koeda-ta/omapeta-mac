import CryptoKit
import Foundation

/// 履歴（新しい順）とピン留めと定型文を持ち、ディスクに保存する。
public final class HistoryStore {
    public private(set) var entries: [Entry] = []

    public private(set) var pins: [Entry] = []
    public private(set) var snippets: [Snippet] = []

    private let directory: URL
    private let limit: Int
    private let imageBudget: Int
    private var historyFile: URL { directory.appendingPathComponent("history.json") }
    private var pinsFile: URL { directory.appendingPathComponent("pins.json") }
    private var snippetsFile: URL { directory.appendingPathComponent("snippets.json") }
    private var imageDirectory: URL { directory.appendingPathComponent("images") }

    public init(directory: URL, limit: Int = 500, imageBudget: Int = 200 * 1024 * 1024) throws {
        self.directory = directory
        self.limit = limit
        self.imageBudget = imageBudget

        try createPrivateDirectory(directory)
        try createPrivateDirectory(imageDirectory)
        entries = try load(historyFile)
        pins = try load(pinsFile)
        snippets = try load(snippetsFile)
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

    public func togglePin(_ entry: Entry) throws {
        let others = pins.filter { $0.id != entry.id }
        let updated = others.count < pins.count ? others : [entry] + pins

        try keepingImages {
            try save(updated, to: pinsFile)
            pins = updated
        }
    }

    /// 同じ id があれば置き換える。
    public func save(_ snippet: Snippet) throws {
        var updated = snippets.filter { $0.id != snippet.id }
        updated.append(snippet)
        updated.sort { ($0.folder, $0.name) < ($1.folder, $1.name) }
        try replaceSnippets(with: updated)
    }

    public func delete(_ snippet: Snippet) throws {
        try replaceSnippets(with: snippets.filter { $0.id != snippet.id })
    }

    private func replaceSnippets(with updated: [Snippet]) throws {
        try keepingImages {
            try save(updated, to: snippetsFile)
            snippets = updated
        }
    }

    private func load<Item: Decodable>(_ file: URL) throws -> [Item] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }

        let data = try Data(contentsOf: file)
        do {
            return try JSONDecoder().decode([Item].self, from: data)
        } catch {
            // 読めないファイルを空とみなして上書きしないよう、よけておく。
            let name = file.deletingPathExtension().lastPathComponent
            let backup = directory.appendingPathComponent("\(name).broken-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: file, to: backup)
            return []
        }
    }

    private func save<Item: Encodable>(_ items: [Item], to file: URL) throws {
        try writePrivately(JSONEncoder().encode(items), to: file)
    }

    private func replace(with newEntries: [Entry]) throws {
        try keepingImages {
            try save(newEntries, to: historyFile)
            entries = newEntries
        }
    }

    /// 変更の結果、どこからも使われなくなった画像を消す。
    private func keepingImages(_ change: () throws -> Void) throws {
        let before = usedImages()
        try change()
        for name in before.subtracting(usedImages()) {
            try? FileManager.default.removeItem(at: imageURL(name))
        }
    }

    private func usedImages() -> Set<String> {
        let contents = (entries + pins).map(\.content) + snippets.map(\.content)
        return Set(contents.compactMap { if case .image(let name) = $0 { name } else { nil } })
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
