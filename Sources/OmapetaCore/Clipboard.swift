import AppKit

/// NSPasteboard の読み書き。
public enum Clipboard {
    public enum Item: Equatable {
        case text(String)
        case image(Data)
        case files([String])
    }

    static let maxBytes = 50 * 1024 * 1024
    static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")

    public static func types(_ pasteboard: NSPasteboard) -> [String] {
        pasteboard.types?.map(\.rawValue) ?? []
    }

    public static func sourceApp(_ pasteboard: NSPasteboard) -> String? {
        pasteboard.string(forType: sourceType)
    }

    public static func read(_ pasteboard: NSPasteboard) -> Item? {
        // Finder でファイルをコピーすると名前の文字列やアイコンも入るので、ファイルを先に見る。
        let paths = filePaths(pasteboard)
        if !paths.isEmpty { return .files(paths) }

        let text = readableText(pasteboard)
        // 表計算ソフトは文字と画像の両方を入れる。画像のコピーは URL を添えることがある。
        if let text, !isURL(text) { return .text(text) }
        if let png = pngImage(pasteboard) { return .image(png) }
        return text.map(Item.text)
    }

    public static func write(_ content: Entry.Content, imageURL: (String) -> URL, to pasteboard: NSPasteboard) -> Bool {
        switch content {
        case .text(let text):
            pasteboard.clearContents()
            return pasteboard.setString(text, forType: .string)
        case .image(let name):
            guard let data = try? Data(contentsOf: imageURL(name)) else { return false }
            pasteboard.clearContents()
            return pasteboard.setData(data, forType: .png)
        case .files(let paths):
            pasteboard.clearContents()
            return pasteboard.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        }
    }

    private static func filePaths(_ pasteboard: NSPasteboard) -> [String] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
        return urls.map(\.path)
    }

    private static func readableText(_ pasteboard: NSPasteboard) -> String? {
        guard let text = pasteboard.string(forType: .string),
              text.utf8.count <= maxBytes,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return text
    }

    private static func isURL(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("http") && !trimmed.contains(where: \.isWhitespace)
    }

    private static func pngImage(_ pasteboard: NSPasteboard) -> Data? {
        let png = pasteboard.data(forType: .png)
            ?? pasteboard.data(forType: .tiff).flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        guard let png, png.count <= maxBytes else { return nil }
        return png
    }
}
