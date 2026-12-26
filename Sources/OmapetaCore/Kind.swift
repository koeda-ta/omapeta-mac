import Foundation

/// 内容の種類。
public enum Kind: CaseIterable, Sendable {
    case text, url, color, image, file

    public init(_ content: Entry.Content) {
        switch content {
        case .image: self = .image
        case .files: self = .file
        case .text(let text):
            guard text.utf8.count <= 2048 else { self = .text; return }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self = ColorValue(trimmed) != nil ? .color : Self.webURL(trimmed) != nil ? .url : .text
        }
    }

    /// 前後の空白を除いた全体が http(s) の URL なら返す。
    public static func webURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.wholeMatch(of: #/(?i)https?:\/\/[^\s\/]+\S*/#) != nil else { return nil }
        return URL(string: trimmed)
    }
}

/// 種類と文字数での絞り込み。
public struct Filter: Equatable, Sendable {
    public var kind: Kind?
    /// 0 なら文字数では絞らない。
    public var length = 0
    public var isMaximum = false

    public init() {}

    public func passes(_ content: Entry.Content, kind contentKind: Kind) -> Bool {
        if let kind, kind != contentKind { return false }
        guard length > 0 else { return true }
        // 画像とファイルは、文字数の条件では選ばない。
        guard case .text(let text) = content else { return false }

        let count = text.lazy.filter { !$0.isWhitespace }.count
        return isMaximum ? count <= length : count >= length
    }
}
