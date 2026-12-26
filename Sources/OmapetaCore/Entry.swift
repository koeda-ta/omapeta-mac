import Foundation

/// 履歴の 1 件。
public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public enum Content: Codable, Equatable, Sendable {
        case text(String)
        /// 画像フォルダの中のファイル名。内容のハッシュなので、同じ画像は同じ名前になる。
        case image(String)
        case files([String])
    }

    public let content: Content
    public let copiedAt: Date

    public init(content: Content, copiedAt: Date = Date()) {
        self.content = content
        self.copiedAt = copiedAt
    }

    public var id: String {
        switch content {
        case .text(let text): "text:" + text
        case .image(let name): "image:" + name
        case .files(let paths): "files:" + paths.joined(separator: "\n")
        }
    }
}
