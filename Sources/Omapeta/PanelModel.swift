import AppKit
import Observation
import OmapetaCore

enum PanelTab {
    case history, snippets
}

/// 右側に出す画面。
enum Pane: Equatable {
    case preview
    case snippet(Snippet, isNew: Bool)
    case fill(String)
    case send([Entry.Content])
}

/// 一覧の 1 行。
struct Row: Identifiable, Equatable {
    let id: String
    let content: Entry.Content
    let copiedAt: Date?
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
    /// 選んだ順の行。
    private(set) var marks: [Row] = []
    /// 検索欄にキー入力を戻すたびに増やす。
    private(set) var searchFocus = 0
    var selection = 0
    /// nil は探している途中。
    private(set) var devices: [LocalSend.Device]?
    private(set) var deviceIndex = 0
    var query = "" {
        didSet {
            anchor = nil
            reload()
            selection = firstChoice
        }
    }

    @ObservationIgnored private let store: HistoryStore
    /// Shift + ↑↓ の起点と、範囲選択を始める前からの選択。
    @ObservationIgnored private var anchor: (index: Int, base: [Row])?
    @ObservationIgnored var onSend: ([Entry.Content], _ paste: Bool) -> Void = { _, _ in }
    @ObservationIgnored var onClose: () -> Void = {}
    @ObservationIgnored var onDeliver: ([LocalSend.Payload], LocalSend.Device) -> Void = { _, _ in }
    @ObservationIgnored private var search: Task<Void, Never>?

    init(store: HistoryStore) {
        self.store = store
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
        rows = tab == .history ? historyRows() : snippetRows()
        selection = rows.firstIndex { $0.id == selectedID } ?? max(0, min(selection, rows.count - 1))
    }

    func reset() {
        tab = .history
        pane = .preview
        marks = []
        query = ""
    }

    func show(_ newTab: PanelTab) {
        tab = newTab
        marks = []
        closePane()
        query = ""
    }

    /// ピン留めを上に置いたまま、最新の履歴から選び始める。
    private var firstChoice: Int {
        rows.firstIndex { !$0.isPinned } ?? 0
    }

    private func historyRows() -> [Row] {
        let pinned = Set(store.pins.map(\.id))
        let entries = store.pins + store.entries.filter { !pinned.contains($0.id) }

        return entries
            .map { Row(id: $0.id, content: $0.content, copiedAt: $0.copiedAt, imageText: imageText($0.content), isPinned: pinned.contains($0.id)) }
            .filter { Search.matches($0.content, imageText: $0.imageText, query: query) }
    }

    private func snippetRows() -> [Row] {
        store.snippets
            .filter { Search.matches($0.content, label: $0.folder + "\n" + $0.name, imageText: imageText($0.content), query: query) }
            .map { Row(id: $0.id.uuidString, content: $0.content, copiedAt: nil, imageText: imageText($0.content), snippet: $0) }
    }

    private func imageText(_ content: Entry.Content) -> String {
        if case .image(let name) = content { store.text(ofImage: name) ?? "" } else { "" }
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
        let chosen = chosen
        guard !chosen.isEmpty else { return }

        if marks.isEmpty, let template = template(of: chosen[0]) {
            pane = .fill(template)
        } else {
            onSend(chosen.map(\.content), paste)
        }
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

    /// 選んでいる履歴を定型文に登録する。
    func registerSelected() {
        guard tab == .history, let selected else { return }
        if case .files = selected.content { return }
        pane = .snippet(Snippet(content: selected.content), isNew: true)
    }

    func newSnippet() {
        show(.snippets)
        pane = .snippet(Snippet(content: .text("")), isNew: true)
    }

    func editSnippet() {
        if let snippet = selected?.snippet {
            pane = .snippet(snippet, isNew: false)
        }
    }

    func save(_ snippet: Snippet) {
        var named = snippet
        if named.name.trimmingCharacters(in: .whitespaces).isEmpty, case .text(let text) = named.content {
            named.name = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { !$0.isNewline }.prefix(40))
        }
        change { try store.save(named) }
        show(.snippets)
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
