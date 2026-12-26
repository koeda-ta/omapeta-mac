import Foundation

/// 履歴（新しい順）とピン留めと定型文を持ち、暗号化してディスクに保存する。
public final class HistoryStore {
    public private(set) var entries: [Entry] = []
    public private(set) var pins: [Entry] = []
    public private(set) var snippets: [Snippet] = []
    private var imageTexts: [String: ImageText] = [:]
    /// 一時的な履歴。メモリの中だけに置くので、やめるか終了すると消える。
    private var temporary: Temporary?

    private struct Temporary {
        var entries: [Entry] = []
        var images: [String: Data] = [:]
    }

    private let directory: URL
    private let vault: Vault
    private let limit: Int
    private let imageBudget: Int
    private var historyFile: URL { directory.appendingPathComponent("history.json") }
    private var pinsFile: URL { directory.appendingPathComponent("pins.json") }
    private var snippetsFile: URL { directory.appendingPathComponent("snippets.json") }
    private var imageTextsFile: URL { directory.appendingPathComponent("image-texts.json") }
    private var listFiles: [URL] { [historyFile, pinsFile, snippetsFile] }
    private var imageDirectory: URL { directory.appendingPathComponent("images") }

    public init(directory: URL, vault: Vault, limit: Int = 500, imageBudget: Int = 200 * 1024 * 1024) throws {
        self.directory = directory
        self.vault = vault
        self.limit = limit
        self.imageBudget = imageBudget

        try createPrivateDirectory(directory)
        try createPrivateDirectory(imageDirectory)
        entries = try load(historyFile)
        pins = try load(pinsFile)
        snippets = try load(snippetsFile)
        let texts: [ImageText] = try load(imageTextsFile)
        imageTexts = Dictionary(texts.map { ($0.image, $0) }) { first, _ in first }
        try encryptPlainFiles()
    }

    /// 暗号化したファイルがあるか。あるのに鍵がなければ、鍵を作り直してはいけない。
    public static func hasSealedFiles(in directory: URL) -> Bool {
        let images = directory.appendingPathComponent("images")
        return (files(in: directory) + files(in: images)).contains(where: isSealedFile)
    }

    // MARK: 履歴

    public func add(_ content: Entry.Content) throws {
        let entry = Entry(content: content)
        if temporary != nil {
            replaceTemporary(with: [entry] + shownEntries.filter { $0.id != entry.id }.prefix(limit - 1))
            return
        }
        try replace(with: trimmed([entry] + entries.filter { $0.id != entry.id }))
    }

    public func addImage(png: Data) throws {
        if temporary != nil {
            let name = imageName(png)
            temporary?.images[name] = png
            return try add(.image(name))
        }
        try add(.image(storeImage(png)))
    }

    public func remove(_ entry: Entry) throws {
        if temporary != nil {
            replaceTemporary(with: shownEntries.filter { $0.id != entry.id })
        } else {
            try replace(with: entries.filter { $0.id != entry.id })
        }
    }

    /// 履歴をすべて消す。ピン留めと定型文は残す。
    public func removeAll() throws {
        if temporary != nil {
            replaceTemporary(with: [])
        } else {
            try replace(with: [])
        }
    }

    // MARK: 一時的な履歴

    public var isTemporary: Bool { temporary != nil }

    /// 一時的な履歴の間は、普段の履歴とピン留めを隠す。
    public var shownEntries: [Entry] { temporary?.entries ?? entries }
    public var shownPins: [Entry] { temporary == nil ? pins : [] }

    public func setTemporary(_ on: Bool) {
        temporary = on ? temporary ?? Temporary() : nil
    }

    private func replaceTemporary(with updated: [Entry]) {
        let used = Set(updated.compactMap { if case .image(let name) = $0.content { name } else { nil } })
        let images = temporary?.images.filter { used.contains($0.key) } ?? [:]
        temporary = Temporary(entries: updated, images: images)
    }

    /// 一時的な履歴の画像でも、自分でピン留めや登録をしたものは保存する。
    private func keep(_ content: Entry.Content) throws {
        if case .image(let name) = content, let png = temporary?.images[name] { _ = try storeImage(png) }
    }

    // MARK: ピン留めと定型文

    public func togglePin(_ entry: Entry) throws {
        try keep(entry.content)
        let others = pins.filter { $0.id != entry.id }
        let updated = others.count < pins.count ? others : [entry] + pins

        try removingUnusedImages {
            try save(updated, to: pinsFile)
            pins = updated
        }
    }

    /// 同じ id があれば置き換える。
    public func save(_ snippet: Snippet) throws {
        try keep(snippet.content)
        var updated = snippets.filter { $0.id != snippet.id }
        updated.append(snippet)
        updated.sort { ($0.folder, $0.name) < ($1.folder, $1.name) }
        try replaceSnippets(with: updated)
    }

    public func delete(_ snippet: Snippet) throws {
        try replaceSnippets(with: snippets.filter { $0.id != snippet.id })
    }

    // MARK: 画像

    /// 復号した PNG。
    public func image(_ name: String) -> Data? {
        if let png = temporary?.images[name] { return png }
        guard let data = try? Data(contentsOf: imageURL(name)) else { return nil }
        return Vault.isSealed(data) ? try? vault.open(data, name: name) : data
    }

    /// 画像から読み取った文字。まだ読んでいなければ nil。
    public func text(ofImage name: String) -> String? {
        imageTexts[name]?.text
    }

    /// 文字をまだ読んでいない画像。
    public var unreadImages: [String] {
        usedImages().filter { imageTexts[$0]?.method != TextReader.method }.sorted()
    }

    public func setText(_ text: String, ofImage name: String) throws {
        // 読んでいる間に履歴から消えた画像の文字は残さない。
        guard usedImages().contains(name) else { return }
        imageTexts[name] = ImageText(image: name, text: text, method: TextReader.method)
        try saveImageTexts()
    }

    private func saveImageTexts() throws {
        try save(imageTexts.values.sorted { $0.image < $1.image }, to: imageTextsFile)
    }

    private func storeImage(_ png: Data) throws -> String {
        let name = imageName(png)
        try writePrivately(vault.seal(png, name: name), to: imageURL(name))
        return name
    }

    private func imageName(_ png: Data) -> String {
        vault.digest(png) + ".png"
    }

    private func imageURL(_ name: String) -> URL {
        imageDirectory.appendingPathComponent(name)
    }

    // MARK: 暗号化する前の版からの移行

    /// 暗号化したものを読み戻して確かめてから、元のファイルを消す。途中で止まっても、次の起動で続きから行える。
    private func encryptPlainFiles() throws {
        let plainImages = Self.files(in: imageDirectory).filter { !Self.isSealedFile($0) }
        let hasPlainList = listFiles.contains { Self.exists($0) && !Self.isSealedFile($0) }
        guard hasPlainList || !plainImages.isEmpty else { return }

        var renamed: [String: String] = [:]
        for name in usedImages() where plainImages.contains(where: { $0.lastPathComponent == name }) {
            let png = try Data(contentsOf: imageURL(name))
            let newName = try storeImage(png)
            guard image(newName) == png else { throw Vault.Failure.damaged(newName) }
            renamed[name] = newName
        }

        func moved(_ content: Entry.Content) -> Entry.Content {
            if case .image(let name) = content, let newName = renamed[name] { .image(newName) } else { content }
        }
        entries = entries.map { Entry(content: moved($0.content), copiedAt: $0.copiedAt) }
        pins = pins.map { Entry(content: moved($0.content), copiedAt: $0.copiedAt) }
        snippets = snippets.map { Snippet(id: $0.id, folder: $0.folder, name: $0.name, content: moved($0.content)) }

        // 履歴のファイルは、書き込みと同時に暗号化したものへ置き換わる。
        try saveVerified(entries, to: historyFile)
        try saveVerified(pins, to: pinsFile)
        try saveVerified(snippets, to: snippetsFile)
        for image in plainImages {
            try FileManager.default.removeItem(at: image)
        }
    }

    private func saveVerified<Item: Codable & Equatable>(_ items: [Item], to file: URL) throws {
        let name = file.lastPathComponent
        let sealed = try vault.seal(JSONEncoder().encode(items), name: name)
        guard try JSONDecoder().decode([Item].self, from: vault.open(sealed, name: name)) == items else {
            throw Vault.Failure.damaged(name)
        }
        try writePrivately(sealed, to: file)
    }

    // MARK: 読み書き

    private func load<Item: Decodable>(_ file: URL) throws -> [Item] {
        guard Self.exists(file) else { return [] }

        let data = try Data(contentsOf: file)
        // 復号できないときは止める。空とみなすと、次の保存で失われる。
        let isSealed = Vault.isSealed(data)
        let json = isSealed ? try vault.open(data, name: file.lastPathComponent) : data
        do {
            return try JSONDecoder().decode([Item].self, from: json)
        } catch {
            // 読めないファイルを空とみなして上書きしないよう、よけておく。
            let name = file.deletingPathExtension().lastPathComponent
            let backup = directory.appendingPathComponent("\(name).broken-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: file, to: backup)
            return []
        }
    }

    private func save<Item: Encodable>(_ items: [Item], to file: URL) throws {
        try writePrivately(vault.seal(JSONEncoder().encode(items), name: file.lastPathComponent), to: file)
    }

    private func replace(with newEntries: [Entry]) throws {
        try removingUnusedImages {
            try save(newEntries, to: historyFile)
            entries = newEntries
        }
    }

    private func replaceSnippets(with updated: [Snippet]) throws {
        try removingUnusedImages {
            try save(updated, to: snippetsFile)
            snippets = updated
        }
    }

    /// 変更の結果、どこからも使われなくなった画像と、その文字を消す。
    private func removingUnusedImages(_ change: () throws -> Void) throws {
        let before = usedImages()
        try change()
        let unused = before.subtracting(usedImages())
        for name in unused {
            try? FileManager.default.removeItem(at: imageURL(name))
        }

        let read = unused.filter { imageTexts.removeValue(forKey: $0) != nil }
        if !read.isEmpty { try saveImageTexts() }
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

    // MARK: ファイル

    private static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    private static func files(in directory: URL) -> [URL] {
        let found = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        return (found ?? []).filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }

    private static func isSealedFile(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        return Vault.isSealed((try? file.read(upToCount: 8)) ?? Data())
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
