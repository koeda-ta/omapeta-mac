import AppKit
import OmapetaCore
import SwiftUI

struct PanelView: View {
    static let titleBarHeight: CGFloat = 28
    static let normalSize = CGSize(width: 760, height: 520 + titleBarHeight)
    static let expandedSize = CGSize(width: 1120, height: 800 + titleBarHeight)

    let model: PanelModel

    var body: some View {
        VStack(spacing: 0) {
            // タイトルと閉じるボタンは、ウィンドウが上に重ねて描く。
            Color.primary.opacity(0.08).frame(height: Self.titleBarHeight)
            header.padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
            tabs.padding(.horizontal, 14).padding(.bottom, 8)
            if model.isFilterOpen {
                FilterBar(model: model).padding(.horizontal, 14).padding(.bottom, 8)
            }
            if model.tab == .snippets && !model.snippetFolders.isEmpty {
                FolderBar(model: model).padding(.horizontal, 14).padding(.bottom, 8)
            }
            Divider()
            HStack(spacing: 0) {
                list.frame(width: model.isExpanded ? 500 : 340)
                Divider()
                side.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            Text(hint)
                .font(.caption)
                .foregroundStyle(model.isClearing ? Color.red : Color.secondary)
                .padding(6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
    }

    // MARK: 上の段

    private var header: some View {
        HStack(spacing: 12) {
            SearchField(model: model, focus: model.searchFocus, query: model.query, placeholder: placeholder).frame(height: 26)
            if !model.marks.isEmpty {
                Text(L("\(model.marks.count) 件選択", "\(model.marks.count) selected")).foregroundStyle(.secondary)
            }
            icon("clock.badge.xmark", model.isTemporary ? L("一時的な履歴をやめて消す ⌘L", "End temporary history and erase it ⌘L")
                 : L("一時的な履歴を始める ⌘L", "Start temporary history ⌘L"), isOn: model.isTemporary) { model.setTemporary(!model.isTemporary) }
            icon("text.viewfinder", L("画面の文字を読み取る", "Read text on screen")) { model.onCaptureText() }
            icon("eyedropper", L("画面の色を取る", "Pick a color on screen")) { model.onPickColor() }
            icon("gearshape", L("設定 ⌘,", "Settings ⌘,"), isOn: model.pane == .settings) { model.showSettings() }
        }
    }

    private var placeholder: String {
        switch model.tab {
        case .history: L("履歴を検索（画像内の文字も）", "Search clipboard, including text in images")
        case .snippets: L("定型文を検索", "Search snippets")
        case .files: L("最近のファイルを検索", "Search recent files")
        }
    }

    private var tabs: some View {
        HStack(spacing: 14) {
            tabButton(L("履歴 ⌘1", "History ⌘1"), .history)
            tabButton(L("定型文 ⌘2", "Snippets ⌘2"), .snippets)
            tabButton(L("ファイル ⌘3", "Files ⌘3"), .files)
            if model.tab == .history {
                icon("line.3.horizontal.decrease.circle", L("絞り込み ⌘T", "Filter ⌘T"), isOn: model.isFilterOpen) { model.toggleFilter() }
            }
            if model.tab == .snippets {
                Button(L("新しい定型文", "New snippet")) { model.newSnippet() }.controlSize(.small)
            }
            Spacer()
        }
        .frame(height: 18)
    }

    private func tabButton(_ title: String, _ tab: PanelTab) -> some View {
        Button(title) { model.show(tab) }
            .buttonStyle(.plain)
            .foregroundStyle(model.tab == tab ? Color.accentColor : Color.secondary)
    }

    private func icon(_ name: String, _ label: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name) }
            .buttonStyle(.plain)
            .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
            .help(label)
            .accessibilityLabel(label)
    }

    private var hint: String {
        switch model.pane {
        case .snippet: L("⌘↩ 保存　esc 戻る", "⌘↩ Save   esc Back")
        case .fill, .editText, .editImage: L("⌘↩ 貼り付け　esc 戻る", "⌘↩ Paste   esc Back")
        case .editColor: L("↑↓ 形式を選ぶ　↩ 貼り付け　⇧↩ コピー　esc 戻る", "↑↓ Format   ↩ Paste   ⇧↩ Copy   esc Back")
        case .send: L("↑↓ 端末を選ぶ　↩ 送る　esc 戻る", "↑↓ Device   ↩ Send   esc Back")
        case .settings: L("esc 戻る", "esc Back")
        case .preview: listHint
        }
    }

    private var listHint: String {
        if model.isClearing {
            return L("もう一度 ⇧⌘⌫ を押すと、履歴をすべて消します（ピン留めは残ります）", "Press ⇧⌘⌫ again to erase all history (pins stay)")
        }
        switch model.tab {
        case .history where model.isTemporary:
            return L("一時的な履歴を使用中　普段の履歴とピン留めは隠しています　⌘L やめて消す",
                     "Temporary history is on   Your usual history and pins are hidden   ⌘L End and erase")
        case .history where model.isFilterOpen && model.query.isEmpty:
            return L("T 文章　U URL　C 色　I 画像　F ファイル　A すべて", "T Text   U URL   C Color   I Image   F File   A All")
        case .history:
            return L("↩ 貼り付け　⇥ 複数選択　⌘E 編集　⌘P ピン留め　⌘S 定型文　⌘T 絞り込み　⌘⌫ 削除　space 拡大",
                     "↩ Paste   ⇥ Select   ⌘E Edit   ⌘P Pin   ⌘S Snippet   ⌘T Filter   ⌘⌫ Delete   space Expand")
        case .snippets where model.isManaging:
            return L("↩ 編集　⌘N 新規　esc 閉じる", "↩ Edit   ⌘N New   esc Close")
        case .snippets:
            return L("↩ 貼り付け　←→ フォルダ　⇥ 複数選択　⌘N 新規　⌘E 編集　⌘↩ LocalSend", "↩ Paste   ←→ Folder   ⇥ Select   ⌘N New   ⌘E Edit   ⌘↩ LocalSend")
        case .files:
            return L("↩ 貼り付け　⇥ 複数選択　⌘E 画像を編集　⌘↩ LocalSend", "↩ Paste   ⇥ Select   ⌘E Edit image   ⌘↩ LocalSend")
        }
    }

    // MARK: 一覧

    /// フォルダの最初の定型文の上に出す見出し。
    private func folderTitle(at index: Int) -> String? {
        let rows = model.rows
        guard !model.snippetFolders.isEmpty, model.shownFolder == nil || !model.query.isEmpty,
              let folder = rows[index].snippet?.folder else { return nil }
        if index > 0, rows[index - 1].snippet?.folder == folder { return nil }
        return folder.isEmpty ? L("フォルダなし", "No folder") : folder
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        VStack(alignment: .leading, spacing: 2) {
                            if let title = folderTitle(at: index) {
                                Label(title, systemImage: "folder")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.top, index == 0 ? 2 : 10)
                            }
                            RowView(row: row, model: model, isSelected: index == model.selection)
                                .overlay(RowMouseArea(row: row, model: model) { click(index, withCommand: $0) })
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

    private func click(_ index: Int, withCommand: Bool) {
        let wasOpen = model.pane != .preview
        if wasOpen { model.closePane() }
        model.select(index)

        if withCommand {
            model.toggleMark()
        } else if !wasOpen {
            model.send(paste: true)
        }
    }

    // MARK: 右側

    @ViewBuilder
    private var side: some View {
        switch model.pane {
        case .snippet(let snippet, let isNew):
            SnippetEditor(snippet: snippet, isNew: isNew, model: model).id(snippet.id)
        case .fill(let template):
            FillForm(template: template, model: model).id(template)
        case .send(let contents):
            DeviceList(contents: contents, model: model)
        case .editText(let text):
            TextEditPane(text: text, model: model).id(text)
        case .editColor(let text):
            ColorEditPane(text: text, model: model).id(text)
        case .editImage(let picture):
            ImageEditPane(picture: picture, model: model).id(picture.id)
        case .settings:
            SettingsView(model: model)
        case .preview:
            if let row = model.selected {
                preview(row)
            } else {
                Text(emptyMessage).foregroundStyle(.secondary)
            }
        }
    }

    private func preview(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let info = model.pageInfo(row) { PageInfoView(info: info) }
            PreviewView(content: row.content, model: model, imageFile: model.imageFile(row))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                if model.canEdit(row) {
                    Button(L("編集 ⌘E", "Edit ⌘E")) { model.editSelected() }
                }
                if row.kind == .url {
                    Button(L("ブラウザで開く ⌘R", "Open ⌘R")) { model.openURL() }
                }
                Spacer()
                Button(L("LocalSend で送る ⌘↩", "Send with LocalSend ⌘↩")) { model.openSend() }
            }
        }
        .padding(14)
        .task(id: row.id) { await model.loadPageInfo(row) }
    }

    private var emptyMessage: String {
        if !model.query.isEmpty { return L("見つかりません", "No matches") }
        switch model.tab {
        case .history where model.filter != Filter(): return L("条件に合う履歴はありません", "Nothing matches this filter")
        case .history where model.isTemporary:
            return L("一時的な履歴です。ここでコピーした内容は、やめると消えます", "Temporary history. What you copy now is erased when you end it")
        case .history: return L("コピーすると、ここに残ります", "What you copy appears here")
        case .snippets: return L("⌘N で定型文を作れます", "Press ⌘N to write a snippet")
        case .files: return L("ファイルがありません。設定でフォルダを登録できます", "No files. Add folders in settings")
        }
    }
}

/// 定型文のフォルダの切り替え。
private struct FolderBar: View {
    let model: PanelModel

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    button(L("すべて", "All"), nil)
                    ForEach(model.snippetFolders, id: \.name) { button($0.name, $0.name) }
                }
            }
            .onChange(of: model.shownFolder) { scroller.scrollTo(model.shownFolder) }
        }
    }

    private func button(_ title: String, _ folder: String?) -> some View {
        // 検索中は全部のフォルダから探すので、「すべて」を選んだ形にする。
        let isShown = model.query.isEmpty ? model.shownFolder == folder : folder == nil
        return Button { model.showFolder(folder) } label: {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .foregroundStyle(isShown ? Color.white : Color.primary)
                .background(isShown ? Color.accentColor : Color.primary.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.plain)
        .id(folder)
    }
}

/// 種類と文字数での絞り込み。
private struct FilterBar: View {
    let model: PanelModel

    private var kinds: [(kind: Kind?, name: String)] {
        [(nil, L("すべて", "All")), (.text, L("文章", "Text")), (.url, "URL"), (.color, L("色", "Color")),
         (.image, L("画像", "Image")), (.file, L("ファイル", "File"))]
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(kinds, id: \.name) { item in
                Button(item.name) { model.setFilter { $0.kind = item.kind } }
                    .tint(model.filter.kind == item.kind ? .accentColor : nil)
                    .buttonStyle(.bordered)
                    .fontWeight(model.filter.kind == item.kind ? .bold : .regular)
            }
            // 短い側を細かく選べるよう、値は 2 乗で増やす。
            Slider(value: Binding(get: { Double(model.filter.length).squareRoot() },
                                  set: { value in model.setFilter { $0.length = Int(value.rounded() * value.rounded()) } }), in: 0...45)
                .frame(maxWidth: 150)
            Button(lengthName) { model.setFilter { $0.isMaximum.toggle() } }
        }
        .controlSize(.small)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lengthName: String {
        let length = model.filter.length
        if length == 0 { return L("文字数", "Length") }
        return model.filter.isMaximum ? L("\(length) 文字以下", "Up to \(length) characters") : L("\(length) 文字以上", "\(length)+ characters")
    }
}

private struct PageInfoView: View {
    let info: PageInfo

    var body: some View {
        if !info.title.isEmpty || !info.summary.isEmpty {
            HStack(alignment: .top) {
                if let icon = info.icon.flatMap(NSImage.init(data:)) {
                    Image(nsImage: icon).resizable().scaledToFit().frame(width: 20, height: 20)
                }
                VStack(alignment: .leading) {
                    Text(info.title).bold().lineLimit(3)
                    Text(info.summary).foregroundStyle(.secondary).lineLimit(5)
                }
            }
        }
    }
}
