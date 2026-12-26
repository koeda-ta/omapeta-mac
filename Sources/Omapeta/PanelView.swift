import AppKit
import OmapetaCore
import SwiftUI

struct PanelView: View {
    let model: PanelModel

    var body: some View {
        VStack(spacing: 0) {
            header.padding(14)
            Divider()
            HStack(spacing: 0) {
                list.frame(width: 340)
                Divider()
                side.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(6)
        }
        .frame(width: 760, height: 480)
        .background(.regularMaterial)
    }

    private var header: some View {
        HStack(spacing: 12) {
            SearchField(model: model, focus: model.searchFocus, query: model.query)
                .frame(height: 26)
            if !model.marks.isEmpty {
                Text("\(model.marks.count) 件選択").foregroundStyle(.secondary)
            }
            tabButton("履歴 ⌘1", .history)
            tabButton("定型文 ⌘2", .snippets)
        }
    }

    private func tabButton(_ title: String, _ tab: PanelTab) -> some View {
        Button(title) { model.show(tab) }
            .buttonStyle(.plain)
            .foregroundStyle(model.tab == tab ? Color.accentColor : Color.secondary)
    }

    private var hint: String {
        switch model.pane {
        case .snippet: "⌘↩ 保存　esc 戻る"
        case .fill: "⌘↩ 貼り付け　esc 戻る"
        case .send: "↑↓ 端末を選ぶ　↩ 送る　esc 戻る"
        case .preview where model.tab == .snippets: "↩ 貼り付け　⇥ 複数選択　⌘N 新規　⌘E 編集　⌘↩ LocalSend"
        case .preview: "↩ 貼り付け　⇧↩ コピー　⇥ 複数選択　⌘P ピン留め　⌘S 定型文　⌘↩ LocalSend　⌘⌫ 削除"
        }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        RowView(row: row, model: model, isSelected: index == model.selection)
                            .onTapGesture { click(index) }
                    }
                }
                .padding(6)
            }
            .onChange(of: model.selection) {
                if let id = model.selected?.id { scroller.scrollTo(id) }
            }
        }
    }

    private func click(_ index: Int) {
        if model.pane != .preview { model.closePane() }
        model.select(index)

        if NSEvent.modifierFlags.contains(.command) {
            model.toggleMark()
        } else {
            model.send(paste: true)
        }
    }

    @ViewBuilder
    private var side: some View {
        switch model.pane {
        case .snippet(let snippet, let isNew):
            SnippetEditor(snippet: snippet, isNew: isNew, model: model).id(snippet.id)
        case .fill(let template):
            FillForm(template: template, model: model).id(template)
        case .send(let contents):
            DeviceList(contents: contents, model: model)
        case .preview:
            if let row = model.selected {
                VStack(alignment: .trailing, spacing: 8) {
                    PreviewView(content: row.content, model: model)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    Button("LocalSend で送る ⌘↩") { model.openSend() }
                }
                .padding(14)
            } else {
                Text(emptyMessage).foregroundStyle(.secondary)
            }
        }
    }

    private var emptyMessage: String {
        if !model.query.isEmpty { return "見つかりません" }
        return model.tab == .history ? "コピーすると、ここに残ります" : "⌘N で定型文を作れます"
    }
}

private struct RowView: View {
    let row: Row
    let model: PanelModel
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            icon.frame(width: 36, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                if let folder = row.snippet?.folder, !folder.isEmpty {
                    Text(folder).font(.caption).opacity(0.65)
                }
                Text(title).lineLimit(1)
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
        .frame(height: 40)
        .foregroundStyle(isSelected ? Color.white : Color.primary)
        .background(isSelected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var icon: some View {
        switch row.content {
        case .text: Image(systemName: "text.alignleft")
        case .files: Image(systemName: "doc")
        case .image(let name): Thumbnail(name: name, model: model)
        }
    }

    private var title: String {
        if let name = row.snippet?.name, !name.isEmpty { return name }

        switch row.content {
        case .text(let text):
            return oneLine(text)
        case .image where !row.imageText.isEmpty:
            return oneLine(row.imageText)
        case .image:
            return "画像　" + (row.copiedAt?.formatted(date: .abbreviated, time: .shortened) ?? "")
        case .files(let paths):
            return paths.count == 1 ? URL(fileURLWithPath: paths[0]).lastPathComponent : "\(paths.count) 個のファイル"
        }
    }

    private func oneLine(_ text: String) -> String {
        text.prefix(200).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

struct PreviewView: View {
    let content: Entry.Content
    let model: PanelModel

    var body: some View {
        switch content {
        case .text(let text):
            scrollingText(String(text.prefix(Search.textLimit)))
        case .files(let paths):
            scrollingText(paths.joined(separator: "\n"))
        case .image(let name):
            Thumbnail(name: name, model: model)
        }
    }

    private func scrollingText(_ text: String) -> some View {
        ScrollView {
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct Thumbnail: View {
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
}
