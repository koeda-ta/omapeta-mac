import AppKit
import Observation
import OmapetaCore
import UniformTypeIdentifiers

enum PanelTab {
    case history, snippets, files
}

/// 編集する画像。
struct EditableImage: Equatable {
    let id: String
    let data: Data

    static func == (left: Self, right: Self) -> Bool { left.id == right.id }
}

/// 右側に出す画面。
enum Pane: Equatable {
    case preview
    case snippet(Snippet, isNew: Bool)
    case fill(String)
    case send([Entry.Content])
    case editText(String)
    case editColor(String)
    case editImage(EditableImage)
    case settings

    /// 入力中の内容を失わないよう、ほかのアプリを見に行っても閉じない。
    var staysOpen: Bool {
        switch self {
        case .preview, .send: false
        default: true
        }
    }
}

/// 一覧の 1 行。
struct Row: Identifiable, Equatable {
    let id: String
    let content: Entry.Content
    let copiedAt: Date?
    let kind: Kind
    /// 画像から読み取った文字。
    var imageText = ""
    var isPinned = false
    var snippet: Snippet?
}

/// パネルの状態と、その操作。
@Observable
final class PanelModel {
    private(set) var rows: [Row] = []
    private(set) var tab = PanelTab.history
    private(set) var pane = Pane.preview
    /// メニューバーから定型文の編集で開いたとき。定型文を選んでも貼り付けず、編集する。
    private(set) var isManaging = false
    /// 絞り込んでいる定型文のフォルダ。nil ならすべて。
    private(set) var shownFolder: String?
    /// 選んだ順の行。
    private(set) var marks: [Row] = []
    /// 検索欄にキー入力を戻すたびに増やす。
    private(set) var searchFocus = 0
    var selection = 0
    private(set) var filter = Filter()
    private(set) var isFilterOpen = false
    private(set) var isExpanded = false
    private(set) var isTemporary = false
    /// 履歴をすべて消す操作は、もう一度押されるまで実行しない。
    private(set) var isClearing = false
    private(set) var pageInfos: [URL: PageInfo] = [:]
    @ObservationIgnored private var files: [String] = []
    var settings: Settings {
        didSet { saveSettings() }
    }
    /// nil は探している途中。
    private(set) var devices: [LocalSend.Device]?
    private(set) var deviceIndex = 0
    var query = "" {
        didSet {
            restart()
        }
    }

    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored private let settingsFile: URL
    /// Shift + ↑↓ の起点と、範囲選択を始める前からの選択。
    @ObservationIgnored private var anchor: (index: Int, base: [Row])?
    @ObservationIgnored var onSend: ([Entry.Content], _ paste: Bool) -> Void = { _, _ in }
    @ObservationIgnored var onSendImage: (Data, UTType, _ paste: Bool) -> Void = { _, _, _ in }
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored var onCaptureText: () -> Void = {}
    @ObservationIgnored var onPickColor: () -> Void = {}
    @ObservationIgnored var onResize: () -> Void = {}
    @ObservationIgnored var onDrag: (_ isDragging: Bool) -> Void = { _ in }
    @ObservationIgnored var onChooseFolder: (@escaping (String) -> Void) -> Void = { _ in }
    @ObservationIgnored var onDeliver: ([LocalSend.Payload], LocalSend.Device) -> Void = { _, _ in }
    @ObservationIgnored private var search: Task<Void, Never>?

    init(store: HistoryStore, settingsFile: URL) {
        self.store = store
        self.settingsFile = settingsFile
        settings = Settings.load(from: settingsFile)
        reload()
    }

    var selected: Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func image(_ name: String) -> Data? {
        store.image(name)
    }

    func markNumber(_ row: Row) -> Int? {
        marks.firstIndex { $0.id == row.id }.map { $0 + 1 }
    }

    // MARK: 一覧

    func reload() {
        let selectedID = selected?.id
        rows = switch tab {
        case .history: historyRows()
        case .snippets: snippetRows()
        case .files: fileRows()
        }
        selection = rows.firstIndex { $0.id == selectedID } ?? max(0, min(selection, rows.count - 1))
    }

    func reset() {
        tab = .history
        isManaging = false
        isClearing = false
        shownFolder = nil
        pane = .preview
        marks = []
        clearFilter()
        query = ""
    }

    func show(_ newTab: PanelTab) {
        tab = newTab
        shownFolder = nil
        marks = []
        clearFilter()
        if newTab == .files { loadFiles() }
        closePane()
        query = ""
    }

    func manageSnippets() {
        show(.snippets)
        isManaging = true
    }

    /// ピン留めを上に置いたまま、最新の履歴から選び始める。
    private var firstChoice: Int {
        rows.firstIndex { !$0.isPinned } ?? 0
    }

    private func historyRows() -> [Row] {
        let pinned = Set(store.shownPins.map(\.id))
        let entries = store.shownPins + store.shownEntries.filter { !pinned.contains($0.id) }

        return entries
            .map {
                Row(id: $0.id, content: $0.content, copiedAt: $0.copiedAt, kind: Kind($0.content),
                    imageText: imageText($0.content), isPinned: pinned.contains($0.id))
            }
            .filter { filter.passes($0.content, kind: $0.kind) && Search.matches($0.content, imageText: $0.imageText, query: query) }
    }

    // MARK: 定型文のフォルダ

    var snippets: [Snippet] { store.snippets }

    /// フォルダの名前と、その中の定型文。フォルダのないものは含まない。
    var snippetFolders: [(name: String, snippets: [Snippet])] {
        Dictionary(grouping: store.snippets.filter { !$0.folder.isEmpty }, by: \.folder)
            .map { ($0.key, $0.value) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    /// ← → で、すべてと各フォルダを順に切り替える。
    func stepFolder(_ delta: Int) {
        let choices = [nil] + snippetFolders.map { Optional($0.name) }
        let current = choices.firstIndex(of: shownFolder) ?? 0
        showFolder(choices[(current + delta + choices.count) % choices.count])
    }

    func showFolder(_ folder: String?) {
        shownFolder = folder
        restart()
    }

    /// フォルダごとに並べ、フォルダのないものは最後に置く。検索中は全部のフォルダから探す。
    private func snippetRows() -> [Row] {
        if !snippetFolders.contains(where: { $0.name == shownFolder }) { shownFolder = nil }

        let sorted = snippetFolders.flatMap(\.snippets) + store.snippets.filter(\.folder.isEmpty)
        let isAll = shownFolder == nil || !query.isEmpty
        return snippetRows(in: isAll ? sorted : sorted.filter { $0.folder == shownFolder })
    }

    private func snippetRows(in snippets: [Snippet]) -> [Row] {
        snippets
            .filter { Search.matches($0.content, label: $0.folder + "\n" + $0.name, imageText: imageText($0.content), query: query) }
            .map { Row(id: $0.id.uuidString, content: $0.content, copiedAt: nil, kind: Kind($0.content), imageText: imageText($0.content), snippet: $0) }
    }

    private func fileRows() -> [Row] {
        files
            .filter { Search.matches(.text(($0 as NSString).lastPathComponent), query: query) }
            .map { Row(id: "file:" + $0, content: .files([$0]), copiedAt: nil, kind: .file) }
    }

    /// フォルダへのアクセスの許可を待つことがあるので、裏で探す。
    private func loadFiles() {
        let folders = settings.folders
        Task { @MainActor [weak self] in
            let found = await Task.detached { RecentFiles.list(in: folders) }.value
            self?.files = found
            self?.reload()
        }
    }

    private func imageText(_ content: Entry.Content) -> String {
        if case .image(let name) = content { store.text(ofImage: name) ?? "" } else { "" }
    }

    // MARK: 絞り込みと表示

    func toggleFilter() {
        guard tab == .history else { return }
        if isFilterOpen { clearFilter() } else { isFilterOpen = true }
        restart()
    }

    func closeFilter() {
        clearFilter()
        restart()
    }

    func setFilter(_ change: (inout Filter) -> Void) {
        change(&filter)
        restart()
    }

    /// 絞り込みを開いている間の 1 文字のキー。使ったら true。
    func pickFilter(_ letter: String) -> Bool {
        let kinds: [String: Kind] = ["t": .text, "u": .url, "c": .color, "i": .image, "f": .file]
        guard isFilterOpen, letter == "a" || kinds[letter] != nil else { return false }
        setFilter { $0.kind = kinds[letter] }
        return true
    }

    private func clearFilter() {
        isFilterOpen = false
        filter = Filter()
    }

    private func restart() {
        anchor = nil
        reload()
        selection = firstChoice
    }

    func toggleExpanded() {
        isExpanded.toggle()
        onResize()
    }

    // MARK: 選択

    func select(_ index: Int) {
        anchor = nil
        selection = index
    }

    func step(_ delta: Int) {
        guard !rows.isEmpty else { return }
        anchor = nil
        selection = (selection + delta + rows.count) % rows.count
    }

    func toggleMark() {
        guard let selected else { return }
        anchor = nil
        if markNumber(selected) != nil {
            marks.removeAll { $0.id == selected.id }
        } else {
            marks.append(selected)
        }
    }

    func clearMarks() {
        marks = []
        anchor = nil
    }

    func extendSelection(_ delta: Int) {
        guard !rows.isEmpty else { return }
        let start = anchor ?? (selection, marks)
        anchor = start
        selection = max(0, min(selection + delta, rows.count - 1))

        let range = rows[min(start.index, selection)...max(start.index, selection)]
        marks = start.base + range.filter { row in !start.base.contains { $0.id == row.id } }
    }

    // MARK: 操作

    /// 選んだ順の行。選択がなければ、今の行。
    private var chosen: [Row] {
        marks.isEmpty ? [selected].compactMap { $0 } : marks
    }

    func send(paste: Bool) {
        if isManaging && tab == .snippets && paste { return editSelected() }

        let chosen = chosen
        guard !chosen.isEmpty else { return }

        if marks.isEmpty, let template = template(of: chosen[0]) {
            pane = .fill(template)
        } else {
            onSend(chosen.map(\.content), paste)
        }
    }

    /// メニューから選んだ定型文を貼る。入力する所があれば、パネルで入力してもらう。
    func needsInput(_ snippet: Snippet) -> Bool {
        if case .text(let text) = snippet.content { !Placeholders.names(in: text).isEmpty } else { false }
    }

    func fill(_ snippet: Snippet) {
        show(.snippets)
        if case .text(let text) = snippet.content { pane = .fill(text) }
    }

    func sendFilled(_ template: String, values: [String: String], paste: Bool) {
        onSend([.text(Placeholders.fill(template, with: values))], paste)
    }

    /// 入力する所がある定型文なら、その本文を返す。
    private func template(of row: Row) -> String? {
        guard row.snippet != nil, case .text(let text) = row.content, !Placeholders.names(in: text).isEmpty else { return nil }
        return text
    }

    // MARK: LocalSend

    /// 右側に送り先を出す。開くたびに端末を探し直す。
    func openSend() {
        guard !chosen.isEmpty else { return }
        pane = .send(chosen.map(\.content))
        searchFocus += 1
        devices = nil
        deviceIndex = 0

        search?.cancel()
        search = Task { @MainActor [weak self] in
            let found = await LocalSend.discover(hosts: LocalSend.neighbors(of: LocalSend.ownAddresses()))
            if !Task.isCancelled { self?.devices = found }
        }
    }

    func stepDevice(_ delta: Int) {
        guard let count = devices?.count, count > 0 else { return }
        deviceIndex = (deviceIndex + delta + count) % count
    }

    func deliver(to index: Int? = nil) {
        let index = index ?? deviceIndex
        guard case .send(let contents) = pane, let devices, devices.indices.contains(index) else { return }
        do {
            onDeliver(try LocalSend.payloads(contents, image: store.image), devices[index])
        } catch {
            NSLog("Omapeta: 送れませんでした: \(error)")
            NSSound.beep()
        }
    }

    func togglePin() {
        guard tab == .history, let selected, let copiedAt = selected.copiedAt else { return }
        change { try store.togglePin(Entry(content: selected.content, copiedAt: copiedAt)) }
    }

    func removeSelected() {
        guard tab == .history, let selected, !selected.isPinned, let copiedAt = selected.copiedAt else { return }
        marks.removeAll { $0.id == selected.id }
        change { try store.remove(Entry(content: selected.content, copiedAt: copiedAt)) }
    }

    func setTemporary(_ on: Bool) {
        store.setTemporary(on)
        isTemporary = on
        StoredImage.forgetAll()
        marks = []
        restart()
    }

    /// 続けて 2 回押されたら、履歴をすべて消す。
    func clearHistory() {
        guard tab == .history else { return }
        guard isClearing else {
            isClearing = true
            return
        }
        isClearing = false
        marks = []
        change { try store.removeAll() }
    }

    func cancelClearing() {
        if isClearing { isClearing = false }
    }

    /// 選んでいる履歴を定型文に登録する。
    func registerSelected() {
        guard tab == .history, let selected else { return }
        if case .files = selected.content { return }
        pane = .snippet(Snippet(content: selected.content), isNew: true)
    }

    func newSnippet() {
        let folder = tab == .snippets ? shownFolder : nil
        show(.snippets)
        showFolder(folder)
        pane = .snippet(Snippet(folder: folder ?? "", content: .text("")), isNew: true)
    }

    /// 種類に合った編集の画面を出す。
    func editSelected() {
        guard let selected else { return }
        if let snippet = selected.snippet {
            pane = .snippet(snippet, isNew: false)
        } else if let picture = picture(of: selected) {
            pane = .editImage(EditableImage(id: selected.id, data: picture))
        } else if case .text(let text) = selected.content {
            pane = selected.kind == .color ? .editColor(text) : .editText(text)
        }
    }

    func canEdit(_ row: Row) -> Bool {
        row.kind != .file || imageFile(row) != nil
    }

    func editColor(_ text: String) {
        pane = .editColor(text)
    }

    /// 最新の履歴を編集する。
    func editNewest() {
        selection = firstChoice
        editSelected()
    }

    func showSettings() {
        if pane == .settings { closePane() } else { pane = .settings }
    }

    private func picture(of row: Row) -> Data? {
        if case .image(let name) = row.content { return store.image(name) }
        return imageFile(row).flatMap { try? Data(contentsOf: $0) }
    }

    /// 1 つだけの画像ファイル。
    func imageFile(_ row: Row) -> URL? {
        guard case .files(let paths) = row.content, paths.count == 1 else { return nil }
        let url = URL(fileURLWithPath: paths[0])
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true ? url : nil
    }

    // MARK: URL

    func openURL() {
        guard let selected, selected.kind == .url, case .text(let text) = selected.content, let url = Kind.webURL(text) else { return }
        onClose()
        NSWorkspace.shared.open(url)
    }

    /// 設定でオンのときだけ、選んだまま少し止まった URL を調べる。
    @MainActor
    func loadPageInfo(_ row: Row) async {
        guard settings.showsPageInfo, case .text(let text) = row.content, let url = Kind.webURL(text), pageInfos[url] == nil else { return }
        try? await Task.sleep(for: .milliseconds(500))
        if Task.isCancelled { return }
        pageInfos[url] = await PageInfo.load(url)
    }

    func pageInfo(_ row: Row) -> PageInfo? {
        guard settings.showsPageInfo, row.kind == .url, case .text(let text) = row.content else { return nil }
        return Kind.webURL(text).flatMap { pageInfos[$0] }
    }

    private func saveSettings() {
        do {
            try settings.save(to: settingsFile)
        } catch {
            NSLog("Omapeta: 設定を保存できませんでした: \(error)")
            NSSound.beep()
        }
    }

    func save(_ snippet: Snippet) {
        var named = snippet
        if named.name.trimmingCharacters(in: .whitespaces).isEmpty, case .text(let text) = named.content {
            named.name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { !$0.isNewline }.prefix(40))
        }
        change { try store.save(named) }
        // 絞り込んだまま別のフォルダに移したときは、移した先を出す。
        let folder = shownFolder == nil ? nil : named.folder
        show(.snippets)
        showFolder(folder)
        selection = rows.firstIndex { $0.snippet?.id == named.id } ?? 0
    }

    func delete(_ snippet: Snippet) {
        change { try store.delete(snippet) }
        closePane()
    }

    func closePane() {
        pane = .preview
        searchFocus += 1
    }

    private func change(_ operation: () throws -> Void) {
        do {
            try operation()
        } catch {
            NSLog("Omapeta: 保存できませんでした: \(error)")
            NSSound.beep()
        }
        reload()
    }
}
