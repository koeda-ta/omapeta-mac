import Foundation

public enum Search {
    /// 巨大なコピーで画面が固まらないよう、検索と表示は先頭だけを使う。貼り付けには全文を使う。
    public static let textLimit = 8192

    /// 空白で区切ったすべての語を含むものに絞る。全角・半角と大文字・小文字は区別しない。
    public static func filter(_ entries: [Entry], query: String) -> [Entry] {
        let terms = fold(query).split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return entries }

        return entries.filter { entry in
            let text = fold(searchableText(entry))
            return terms.allSatisfy { text.contains($0) }
        }
    }

    private static func searchableText(_ entry: Entry) -> String {
        switch entry.content {
        case .text(let text): String(text.prefix(textLimit))
        case .image: ""
        case .files(let paths): paths.joined(separator: "\n")
        }
    }

    private static func fold(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
    }
}
