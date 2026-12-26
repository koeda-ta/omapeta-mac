import Foundation

public enum Search {
    /// 巨大なコピーで画面が固まらないよう、検索と表示は先頭だけを使う。貼り付けには全文を使う。
    public static let textLimit = 8192

    /// 空白で区切ったすべての語を含むかを返す。全角・半角と大文字・小文字は区別しない。
    /// label には定型文のフォルダ名と名前、imageText には画像から読み取った文字を渡す。
    public static func matches(_ content: Entry.Content, label: String = "", imageText: String = "", query: String) -> Bool {
        let text = fold(label + "\n" + searchableText(content))
        // 読み取った文字には、写真の中の位置によって空白や改行が入るので、除いて比べる。
        let inImage = fold(imageText).filter { !$0.isWhitespace }
        return fold(query).split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) || inImage.contains($0) }
    }

    private static func searchableText(_ content: Entry.Content) -> String {
        switch content {
        case .text(let text): String(text.prefix(textLimit))
        case .image: ""
        case .files(let paths): paths.joined(separator: "\n")
        }
    }

    private static func fold(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.lowercased()
    }
}
