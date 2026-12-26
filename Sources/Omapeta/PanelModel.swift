import AppKit
import Observation
import OmapetaCore

/// パネルに出す行と、選んでいる行。
@Observable
final class PanelModel {
    private(set) var rows: [Entry] = []
    var selection = 0
    var query = "" {
        didSet {
            selection = 0
            reload()
        }
    }

    @ObservationIgnored private let store: HistoryStore
    @ObservationIgnored var onSend: (Entry, _ paste: Bool) -> Void = { _, _ in }
    @ObservationIgnored var onClose: () -> Void = {}

    init(store: HistoryStore) {
        self.store = store
        reload()
    }

    var selected: Entry? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func imageURL(_ name: String) -> URL {
        store.imageURL(name)
    }

    func reload() {
        rows = Search.filter(store.entries, query: query)
        selection = max(0, min(selection, rows.count - 1))
    }

    func reset() {
        query = ""
    }

    func step(_ delta: Int) {
        guard !rows.isEmpty else { return }
        selection = (selection + delta + rows.count) % rows.count
    }

    func send(paste: Bool) {
        if let selected { onSend(selected, paste) }
    }

    func removeSelected() {
        guard let selected else { return }
        do {
            try store.remove(selected)
        } catch {
            NSLog("Omapeta: 消せませんでした: \(error)")
        }
        reload()
    }

    func copy(_ entry: Entry, to pasteboard: NSPasteboard) -> Bool {
        Clipboard.write(entry.content, imageURL: store.imageURL, to: pasteboard)
    }
}
