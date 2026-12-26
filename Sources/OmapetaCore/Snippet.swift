import Foundation

/// フォルダ名と名前を付けて取っておく、文章か画像。
public struct Snippet: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var folder: String
    public var name: String
    public var content: Entry.Content

    public init(id: UUID = UUID(), folder: String = "", name: String = "", content: Entry.Content) {
        self.id = id
        self.folder = folder
        self.name = name
        self.content = content
    }
}

/// 定型文の {{宛名}} のような、貼る前に入力する所。
public enum Placeholders {
    private static var pattern: Regex<(Substring, Substring)> { #/\{\{([^{}\n]{1,40})\}\}/# }

    /// 出てきた順に、重複なく名前を返す。
    public static func names(in text: String) -> [String] {
        var names: [String] = []
        for match in text.matches(of: pattern) {
            let name = match.1.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty && !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// 日付と時刻には、今の値を最初から入れておく。
    public static func preset(_ name: String, now: Date = Date()) -> String {
        switch name.lowercased() {
        case "日付", "今日", "date", "today": now.formatted(date: .numeric, time: .omitted)
        case "時刻", "time": now.formatted(date: .omitted, time: .shortened)
        default: ""
        }
    }

    public static func fill(_ text: String, with values: [String: String]) -> String {
        text.replacing(pattern) { match in
            values[match.1.trimmingCharacters(in: .whitespaces)] ?? String(match.0)
        }
    }
}
