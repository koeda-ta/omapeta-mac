import AppKit
import OmapetaCore
import SwiftUI

/// 一覧の 1 行。
struct RowView: View {
    let row: Row
    let model: PanelModel
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 36, height: model.isExpanded ? 72 : isCompact ? 22 : 28)
            VStack(alignment: .leading, spacing: 0) {
                if !caption.isEmpty {
                    Text(caption).font(.caption).lineLimit(1).opacity(0.65)
                }
                Text(title).lineLimit(model.isExpanded ? 5 : 1)
            }
            Spacer(minLength: 0)
            if let number = model.markNumber(row) {
                Text("\(number)")
                    .font(.caption.bold())
                    .foregroundStyle(isSelected ? Color.accentColor : Color.white)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(isSelected ? Color.white : Color.accentColor, in: Capsule())
            }
            if row.isPinned {
                Image(systemName: "pin.fill").font(.caption)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: model.isExpanded ? 96 : isCompact ? 30 : 40)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
    }

    /// 名前だけで選ぶ定型文は、たくさん見えるように詰める。
    private var isCompact: Bool { row.snippet != nil }

    @ViewBuilder
    private var icon: some View {
        switch row.content {
        case .text(let text):
            if row.kind == .color, let color = ColorValue(text) {
                Swatch(color: color).frame(width: 24, height: 24)
            } else {
                Image(systemName: row.kind == .url ? "link" : "text.alignleft")
            }
        case .files(let paths):
            Image(nsImage: NSWorkspace.shared.icon(forFile: paths.first ?? "")).resizable().scaledToFit()
        case .image(let name):
            StoredImage(name: name, model: model)
        }
    }

    private var caption: String {
        row.snippet == nil ? model.pageInfo(row)?.title ?? "" : ""
    }

    private var title: String {
        if let name = row.snippet?.name, !name.isEmpty { return name }

        switch row.content {
        case .text(let text):
            return short(text)
        case .image where !row.imageText.isEmpty:
            return short(row.imageText)
        case .image:
            return L("画像　", "Image  ") + (row.copiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")
        case .files(let paths):
            return paths.count == 1 ? URL(fileURLWithPath: paths[0]).lastPathComponent : L("\(paths.count) 個のファイル", "\(paths.count) files")
        }
    }

    private func short(_ text: String) -> String {
        let head = text.prefix(model.isExpanded ? 800 : 200)
        return model.isExpanded ? head.trimmingCharacters(in: .whitespacesAndNewlines)
            : head.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// 色の見本。
struct Swatch: View {
    let color: ColorValue

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
            .strokeBorder(Color.primary.opacity(0.3))
    }
}

/// 選んだ内容の表示。
struct PreviewView: View {
    let content: Entry.Content
    let model: PanelModel
    var imageFile: URL?

    var body: some View {
        switch content {
        case .text(let text):
            scrollingText(String(text.prefix(Search.textLimit)))
        case .files(let paths):
            if let imageFile, let image = NSImage(contentsOf: imageFile) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                scrollingText(paths.joined(separator: "\n"))
            }
        case .image(let name):
            StoredImage(name: name, model: model)
        }
    }

    private func scrollingText(_ text: String) -> some View {
        ScrollView {
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 暗号化して保存した画像。
struct StoredImage: View {
    private static let cache = NSCache<NSString, NSImage>()

    let name: String
    let model: PanelModel

    var body: some View {
        if let image = load() {
            Image(nsImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: "photo")
        }
    }

    private func load() -> NSImage? {
        if let cached = Self.cache.object(forKey: name as NSString) { return cached }
        guard let image = model.image(name).flatMap(NSImage.init(data:)) else { return nil }
        Self.cache.setObject(image, forKey: name as NSString)
        return image
    }

    /// 一時的な履歴の画像を、表示用にも残さない。
    static func forgetAll() {
        cache.removeAllObjects()
    }
}
