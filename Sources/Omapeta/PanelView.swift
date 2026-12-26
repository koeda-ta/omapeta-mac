import AppKit
import OmapetaCore
import SwiftUI

struct PanelView: View {
    let model: PanelModel

    var body: some View {
        VStack(spacing: 0) {
            SearchField(model: model)
                .frame(height: 26)
                .padding(14)
            Divider()
            HStack(spacing: 0) {
                list.frame(width: 340)
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            Text("↩ 貼り付け　⇧↩ コピー　⌘⌫ 削除　esc 閉じる")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(6)
        }
        .frame(width: 760, height: 480)
        .background(.regularMaterial)
        .ignoresSafeArea()
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, entry in
                        RowView(entry: entry, model: model, isSelected: index == model.selection)
                            .onTapGesture {
                                model.selection = index
                                model.send(paste: true)
                            }
                    }
                }
                .padding(6)
            }
            .onChange(of: model.selection) {
                if let id = model.selected?.id { scroller.scrollTo(id) }
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        if let entry = model.selected {
            PreviewView(entry: entry, model: model).padding(14)
        } else {
            Text(model.query.isEmpty ? "コピーすると、ここに残ります" : "見つかりません")
                .foregroundStyle(.secondary)
        }
    }
}

private struct RowView: View {
    let entry: Entry
    let model: PanelModel
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 36, height: 28)
            Text(title).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var icon: some View {
        switch entry.content {
        case .text: Image(systemName: "text.alignleft")
        case .files: Image(systemName: "doc")
        case .image(let name): Thumbnail(url: model.imageURL(name))
        }
    }

    private var title: String {
        switch entry.content {
        case .text(let text):
            text.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        case .image:
            "画像　" + entry.copiedAt.formatted(date: .abbreviated, time: .shortened)
        case .files(let paths):
            paths.count == 1 ? URL(fileURLWithPath: paths[0]).lastPathComponent : "\(paths.count) 個のファイル"
        }
    }
}

private struct PreviewView: View {
    let entry: Entry
    let model: PanelModel

    var body: some View {
        switch entry.content {
        case .text(let text):
            scrollingText(String(text.prefix(Search.textLimit)))
        case .files(let paths):
            scrollingText(paths.joined(separator: "\n"))
        case .image(let name):
            Thumbnail(url: model.imageURL(name))
        }
    }

    private func scrollingText(_ text: String) -> some View {
        ScrollView {
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Thumbnail: View {
    private static let cache = NSCache<NSURL, NSImage>()

    let url: URL

    var body: some View {
        if let image = load() {
            Image(nsImage: image).resizable().scaledToFit()
        } else {
            Image(systemName: "photo")
        }
    }

    private func load() -> NSImage? {
        if let cached = Self.cache.object(forKey: url as NSURL) { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        Self.cache.setObject(image, forKey: url as NSURL)
        return image
    }
}
