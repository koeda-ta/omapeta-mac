import AppKit
import Carbon.HIToolbox
import OmapetaCore
import SwiftUI
import UniformTypeIdentifiers

/// 前面のアプリを切り替えずに、キー入力だけを受け取るパネル。
private final class KeyPanel: NSPanel {
    var model: PanelModel?

    override var canBecomeKey: Bool { true }

    /// ⌘ と組み合わせるキー。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard let model, model.pane == .preview, event.type == .keyDown else {
            return super.performKeyEquivalent(with: event)
        }
        if modifiers == [.command, .shift], event.keyCode == kVK_Delete {
            model.clearHistory()
            return true
        }
        guard modifiers == .command else { return super.performKeyEquivalent(with: event) }
        model.cancelClearing()

        switch event.charactersIgnoringModifiers?.lowercased() {
        case "1": model.show(.history)
        case "2": model.show(.snippets)
        case "3": model.show(.files)
        case "t": model.toggleFilter()
        case "l": model.setTemporary(!model.isTemporary)
        case "r": model.openURL()
        case ",": model.showSettings()
        case "p": model.togglePin()
        case "s": model.registerSelected()
        case "n": model.newSnippet()
        case "e": model.editSelected()
        case "\r": model.openSend()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    var onTitleDoubleClick: () -> Void = {}

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, event.clickCount == 2, event.locationInWindow.y >= contentLayoutRect.maxY {
            onTitleDoubleClick()
            return
        }
        // 編集中の Esc は、パネルではなく右側の画面を閉じる。変換中の Esc は入力方式に渡す。
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if event.type == .keyDown, !isComposing, let model, handle(event, model) { return }
        super.sendEvent(event)
    }

    private func handle(_ event: NSEvent, _ model: PanelModel) -> Bool {
        guard model.pane == .preview else {
            if event.keyCode == kVK_Escape { model.closePane() }
            return event.keyCode == kVK_Escape
        }
        model.cancelClearing()

        // 検索欄が空の間だけ、文字のキーを操作に使う。日本語入力がオンでも効くよう、入力方式より先に見る。
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard model.query.isEmpty, modifiers.isEmpty else { return false }
        if event.keyCode == kVK_Space {
            model.toggleExpanded()
            return true
        }
        return model.pickFilter(event.charactersIgnoringModifiers?.lowercased() ?? "")
    }
}

final class PanelController: NSObject, NSWindowDelegate {
    private let model: PanelModel
    private let panel = KeyPanel(
        contentRect: NSRect(origin: .zero, size: PanelView.normalSize),
        styleMask: [.nonactivatingPanel, .titled, .closable, .fullSizeContentView],
        backing: .buffered, defer: true)
    /// タイトルバーで動かした、画面の中央からのずれ。アプリを終了するまで覚えておく。
    private var offset = NSPoint.zero
    private var isPlacing = false
    private var isDragging = false
    /// 開いたときのショートカットの ⇧⌘ や ⌃⌥ が、まだ離されていない間だけ動く。
    private var holdTimer: Timer?
    private var hasCycled = false

    init(model: PanelModel) {
        self.model = model
        super.init()

        panel.model = model
        panel.title = "Omapeta"
        panel.onTitleDoubleClick = { [weak self] in self?.returnToCenter() }
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        model.onSend = { [weak self] contents, paste in self?.send(contents, paste: paste) }
        model.onSendImage = { [weak self] data, type, paste in
            self?.deliver([{ Clipboard.write(data, type: type, to: .general) }], paste: paste)
        }
        model.onClose = { [weak self] in self?.hide() }
        model.onResize = { [weak self] in self?.resize() }
        model.onDrag = { [weak self] in self?.setDragging($0) }
        model.onChooseFolder = { [weak self] in self?.chooseFolder($0) }
        model.onDeliver = { [weak self] payloads, device in
            self?.hide()
            Sender.send(payloads, to: device)
        }
    }

    /// 履歴（⇧⌘V、⌃⌥V）か定型文（⇧⌘B、⌃⌥S）のショートカットが押されるたびに呼ばれる。
    /// ⇧⌘ や ⌃⌥ を押したまま同じキーを続けると選び、離すと貼る。
    func hotKeyPressed(_ tab: PanelTab) {
        if !panel.isVisible {
            show()
            model.show(tab)
            startHolding()
        } else if isEditing {
            show()
        } else if model.tab != tab {
            hasCycled = false
            model.show(tab)
        } else if holdTimer != nil {
            hasCycled = true
            model.step(1)
        } else {
            hide()
        }
    }

    private func startHolding() {
        hasCycled = false
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in self?.checkHold() }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func checkHold() {
        // すべて離れてから貼る。押されたままだと、⌘V が別のショートカットになる。
        guard NSEvent.modifierFlags.isDisjoint(with: [.control, .option, .command, .shift]) else { return }
        stopHolding()
        if hasCycled { model.send(paste: true) }
    }

    private func stopHolding() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    func show() {
        // 編集中の内容を、開くキーで消してしまわない。
        if panel.isVisible && isEditing {
            panel.makeKeyAndOrderFront(nil)
            return
        }
        model.reset()
        // 閉じている間は画面の中身を持たず、開くたびに作り直す。
        let content = NSHostingView(rootView: PanelView(model: model))
        // タイトルバーの分は PanelView が自分で空ける。
        content.safeAreaRegions = []
        content.sizingOptions = []
        panel.contentView = content
        place(on: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)
        panel.makeKeyAndOrderFront(nil)
    }

    func manageSnippets() {
        show { $0.manageSnippets() }
    }

    /// メニューから選んだ定型文を、前面のアプリに貼る。
    func paste(_ snippet: Snippet) {
        if model.needsInput(snippet) {
            show { $0.fill(snippet) }
        } else {
            send([snippet.content], paste: true)
        }
    }

    /// 定型文ではなく、色や最新の履歴をすぐ編集する状態で開く。
    func show(then action: (PanelModel) -> Void) {
        let wasEditing = panel.isVisible && isEditing
        show()
        if !wasEditing { action(model) }
    }

    func close() {
        hide()
    }

    private func hide() {
        stopHolding()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }

    func windowDidResignKey(_ notification: Notification) {
        if !isEditing && !isDragging { hide() }
    }

    private var isEditing: Bool {
        model.pane.staysOpen
    }

    /// ドラッグ中はパネルを見えなくして、下のアプリに落とせるようにする。
    private func setDragging(_ on: Bool) {
        isDragging = on
        if !on { hide() }
        panel.alphaValue = on ? 0 : 1
        panel.ignoresMouseEvents = on
    }

    private func chooseFolder(_ completion: @escaping (String) -> Void) {
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = false
        chooser.canChooseDirectories = true
        chooser.beginSheetModal(for: panel) { response in
            if response == .OK, let url = chooser.url { completion(url.path) }
        }
    }

    // MARK: 位置

    func windowDidMove(_ notification: Notification) {
        guard !isPlacing, let area = panel.screen?.visibleFrame else { return }
        offset = NSPoint(x: panel.frame.midX - area.midX, y: panel.frame.midY - area.midY)
    }

    private func returnToCenter() {
        offset = .zero
        place(on: panel.screen)
    }

    private func resize() {
        place(on: panel.screen)
    }

    /// 前に動かした位置に置く。画面の大きさが違っても、外にはみ出さないようにする。
    private func place(on screen: NSScreen?) {
        guard let area = screen?.visibleFrame else { return }
        let wanted = model.isExpanded ? PanelView.expandedSize : PanelView.normalSize
        isPlacing = true
        defer { isPlacing = false }
        panel.setContentSize(NSSize(width: min(wanted.width, area.width), height: min(wanted.height, area.height)))

        let rangeX = max(0, (area.width - panel.frame.width) / 2)
        let rangeY = max(0, (area.height - panel.frame.height) / 2)
        let center = NSPoint(x: area.midX + max(-rangeX, min(rangeX, offset.x)),
                             y: area.midY + max(-rangeY, min(rangeY, offset.y)))

        panel.setFrameOrigin(NSPoint(x: center.x - panel.frame.width / 2, y: center.y - panel.frame.height / 2))
    }

    private func send(_ contents: [Entry.Content], paste: Bool) {
        deliver(PasteGroups.make(contents).map { content in
            { [model] in Clipboard.write(content, image: model.image, to: .general) }
        }, paste: paste)
    }

    /// copies は、クリップボードに 1 つずつ入れる操作。
    private func deliver(_ copies: [() -> Bool], paste: Bool) {
        hide()

        guard paste, Paster.isAllowed else {
            // クリップボードは 1 つしか持てないので、混在するときは最後のまとまりが残る。
            if let last = copies.last, !last() { NSSound.beep() }
            if paste { Paster.requestPermission() }
            return
        }
        pasteInTurn(copies[...], delay: 0.1)
    }

    /// 前のアプリがキー入力を受け取り、前の貼り付けを読み終えるのを待ちながら順に貼る。
    private func pasteInTurn(_ copies: ArraySlice<() -> Bool>, delay: TimeInterval) {
        guard let copy = copies.first else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard copy() else { return NSSound.beep() }
            Paster.pressCommandV()
            self?.pasteInTurn(copies.dropFirst(), delay: 0.4)
        }
    }
}
