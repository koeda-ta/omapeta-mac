import AppKit
import OmapetaCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var recorder: Recorder?
    private var indexer: ImageIndexer?
    private var panel: PanelController?
    private var hotKey: HotKey?
    private let screenTools = ScreenTools()

    func applicationDidFinishLaunching(_ notification: Notification) {
        TemporaryFiles.removeAll()
        do {
            let store = try openStore()
            let model = PanelModel(store: store, settingsFile: dataDirectory().appendingPathComponent("settings.json"))
            panel = PanelController(model: model)
            model.onCaptureText = { [weak self] in self?.captureText() }
            model.onPickColor = { [weak self] in self?.pickColor() }
            let indexer = ImageIndexer(store: store) { model.reload() }
            recorder = Recorder(store: store, settings: { model.settings }, onChange: {
                model.reload()
                indexer.readNext()
            }, onDoubleCopy: { [weak self] in
                self?.panel?.show { $0.editNewest() }
            })
            indexer.readNext()
            self.indexer = indexer
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }

        NSApp.mainMenu = editMenu()
        statusItem = makeStatusItem()
        hotKey = HotKey { [weak self] in self?.panel?.hotKeyPressed() }
        if hotKey == nil { warnHotKeyUnavailable() }
        // データの場所を変えて試すときは、許可を求めない。
        if ProcessInfo.processInfo.environment["OMAPETA_DIR"] == nil { Paster.requestPermission() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        TemporaryFiles.removeAll()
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
        menu.addItem(withTitle: L("開く（⌃⌥V）", "Open (⌃⌥V)"), action: #selector(openPanel), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("定型文を編集", "Edit snippets"), action: #selector(manageSnippets), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("画面の文字を読み取る", "Read text on screen"), action: #selector(captureText), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("画面の色を取る", "Pick a color on screen"), action: #selector(pickColor), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("設定…", "Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Omapeta を終了", "Quit Omapeta"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        return item
    }

    /// メニューバーに出ないアプリでも、検索欄で ⌘C や ⌘V を使えるようにする。
    private func editMenu() -> NSMenu {
        let edit = NSMenu(title: L("編集", "Edit"))
        edit.addItem(withTitle: L("取り消す", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("やり直す", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: L("カット", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("コピー", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("ペースト", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("すべてを選択", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let item = NSMenuItem()
        item.submenu = edit
        let menu = NSMenu()
        menu.addItem(item)
        return menu
    }

    private func warnHotKeyUnavailable() {
        let alert = NSAlert()
        alert.messageText = L("⌃⌥V を登録できませんでした", "⌃⌥V could not be registered")
        alert.informativeText = L("ほかのアプリが使っている可能性があります。メニューバーのアイコンからは開けます。",
                                  "Another app may be using it. You can still open Omapeta from the menu bar.")
        alert.runModal()
    }

    @objc private func openPanel() {
        panel?.show()
    }

    @objc private func manageSnippets() {
        panel?.manageSnippets()
    }

    @objc private func showSettings() {
        panel?.show { $0.showSettings() }
    }

    @objc private func captureText() {
        panel?.close()
        screenTools.captureText()
    }

    @objc private func pickColor() {
        panel?.close()
        screenTools.pickColor { [weak self] color in
            self?.panel?.show { $0.editColor(color) }
        }
    }
}
