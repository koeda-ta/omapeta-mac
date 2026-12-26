import AppKit
import Carbon.HIToolbox
import OmapetaCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var recorder: Recorder?
    private var indexer: ImageIndexer?
    private var panel: PanelController?
    private var model: PanelModel?
    private var hotKeys: [HotKey] = []
    private let screenTools = ScreenTools()

    func applicationDidFinishLaunching(_ notification: Notification) {
        TemporaryFiles.removeAll()
        do {
            let store = try openStore()
            let model = PanelModel(store: store, settingsFile: dataDirectory().appendingPathComponent("settings.json"))
            panel = PanelController(model: model)
            self.model = model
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
        registerHotKeys()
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

    /// メニューを開くたびに、今の定型文で作り直す。
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fillStatusMenu(menu)
    }

    private func addSnippets(to menu: NSMenu) {
        guard let model, !model.snippets.isEmpty else { return }
        menu.addItem(.sectionHeader(title: L("定型文", "Snippets")))
        for folder in model.snippetFolders {
            let item = NSMenuItem(title: folder.name, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            let submenu = NSMenu()
            folder.snippets.forEach { submenu.addItem(snippetItem($0)) }
            item.submenu = submenu
            menu.addItem(item)
        }
        model.snippets.filter(\.folder.isEmpty).forEach { menu.addItem(snippetItem($0)) }
        menu.addItem(.separator())
    }

    private func snippetItem(_ snippet: Snippet) -> NSMenuItem {
        let item = NSMenuItem(title: String(snippet.name.prefix(40)), action: #selector(pasteSnippet), keyEquivalent: "")
        item.target = self
        item.representedObject = snippet
        if case .text(let text) = snippet.content { item.toolTip = String(text.prefix(500)) }
        return item
    }

    @objc private func pasteSnippet(_ item: NSMenuItem) {
        if let snippet = item.representedObject as? Snippet { panel?.paste(snippet) }
    }

    private func makeStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "Omapeta")

        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        return item
    }

    private func fillStatusMenu(_ menu: NSMenu) {
        menu.addItem(withTitle: L("開く（⇧⌘V）", "Open (⇧⌘V)"), action: #selector(openPanel), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("定型文を開く（⇧⌘B）", "Open snippets (⇧⌘B)"), action: #selector(openSnippets), keyEquivalent: "").target = self
        menu.addItem(.separator())
        addSnippets(to: menu)
        menu.addItem(withTitle: L("定型文を編集", "Edit snippets"), action: #selector(manageSnippets), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("画面の文字を読み取る", "Read text on screen"), action: #selector(captureText), keyEquivalent: "").target = self
        menu.addItem(withTitle: L("画面の色を取る", "Pick a color on screen"), action: #selector(pickColor), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("設定…", "Settings…"), action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L("Omapeta を終了", "Quit Omapeta"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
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

    private func registerHotKeys() {
        let keys: [(name: String, code: Int, modifiers: Int, tab: PanelTab)] = [
            ("⇧⌘V", kVK_ANSI_V, cmdKey | shiftKey, .history),
            ("⇧⌘B", kVK_ANSI_B, cmdKey | shiftKey, .snippets),
            ("⌃⌥V", kVK_ANSI_V, controlKey | optionKey, .history),
            ("⌃⌥S", kVK_ANSI_S, controlKey | optionKey, .snippets),
        ]
        for (index, key) in keys.enumerated() {
            if let hotKey = HotKey(id: UInt32(index + 1), keyCode: key.code, modifiers: key.modifiers, action: { [weak self] in self?.panel?.hotKeyPressed(key.tab) }) {
                hotKeys.append(hotKey)
            } else {
                warnHotKeyUnavailable(key.name)
            }
        }
    }

    private func warnHotKeyUnavailable(_ name: String) {
        let alert = NSAlert()
        alert.messageText = L("\(name) を登録できませんでした", "\(name) could not be registered")
        alert.informativeText = L("ほかのアプリが使っている可能性があります。メニューバーのアイコンからは開けます。",
                                  "Another app may be using it. You can still open Omapeta from the menu bar.")
        alert.runModal()
    }

    @objc private func openPanel() {
        panel?.show()
    }

    @objc private func openSnippets() {
        panel?.show { $0.show(.snippets) }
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
