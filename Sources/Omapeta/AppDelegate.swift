import AppKit
import OmapetaCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var recorder: Recorder?
    private var indexer: ImageIndexer?
    private var panel: PanelController?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let store = try openStore()
            let model = PanelModel(store: store)
            panel = PanelController(model: model)
            let indexer = ImageIndexer(store: store) { model.reload() }
            recorder = Recorder(store: store) {
                model.reload()
                indexer.readNext()
            }
            indexer.readNext()
            self.indexer = indexer
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }

        NSApp.mainMenu = editMenu()
        statusItem = makeStatusItem()
        hotKey = HotKey { [weak self] in self?.panel?.toggle() }
        if hotKey == nil { warnHotKeyUnavailable() }
        // データの場所を変えて試すときは、許可を求めない。
        if ProcessInfo.processInfo.environment["OMAPETA_DIR"] == nil { Paster.requestPermission() }
    }

    private func openStore() throws -> HistoryStore {
        let directory = dataDirectory()
        // データの場所を変えて試すときは、普段の鍵に触れない。
        let service = ProcessInfo.processInfo.environment["OMAPETA_DIR"] == nil ? "Omapeta" : "Omapeta (test)"
        let key = try KeychainKey.load(service: service, canCreate: !HistoryStore.hasSealedFiles(in: directory))
        return try HistoryStore(directory: directory, vault: Vault(key: key))
    }

    private func dataDirectory() -> URL {
        if let path = ProcessInfo.processInfo.environment["OMAPETA_DIR"] {
            return URL(fileURLWithPath: path)
        }
        return URL.applicationSupportDirectory.appendingPathComponent("omapeta")
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "Omapeta")

        let menu = NSMenu()
        menu.addItem(withTitle: "開く（⌃⌥V）", action: #selector(openPanel), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Omapeta を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        return item
    }

    /// メニューバーに出ないアプリでも、検索欄で ⌘C や ⌘V を使えるようにする。
    private func editMenu() -> NSMenu {
        let edit = NSMenu(title: "編集")
        edit.addItem(withTitle: "取り消す", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "やり直す", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "カット", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "コピー", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "ペースト", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "すべてを選択", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        return menu
    }

    private func warnHotKeyUnavailable() {
        let alert = NSAlert()
        alert.messageText = "⌃⌥V を登録できませんでした"
        alert.informativeText = "ほかのアプリが使っている可能性があります。メニューバーのアイコンからは開けます。"
        alert.runModal()
    }

    @objc private func openPanel() {
        panel?.show()
    }
}
