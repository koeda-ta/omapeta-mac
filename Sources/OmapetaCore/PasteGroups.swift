/// まとめて貼るときの区切り方。
public enum PasteGroups {
    /// 続いた文章は改行で、続いたファイルは 1 つにまとめる。画像は 1 枚ずつ。
    public static func make(_ contents: [Entry.Content]) -> [Entry.Content] {
        contents.reduce(into: []) { groups, content in
            switch (groups.last, content) {
            case (.text(let head), .text(let tail)):
                groups[groups.count - 1] = .text(head + "\n" + tail)
            case (.files(let head), .files(let tail)):
                groups[groups.count - 1] = .files(head + tail)
            default:
                groups.append(content)
            }
        }
    }
}
