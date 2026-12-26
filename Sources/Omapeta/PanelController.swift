import AppKit
import Carbon.HIToolbox
import OmapetaCore
import SwiftUI

/// 前面のアプリを切り替えずに、キー入力だけを受け取るパネル。
private final class KeyPanel: NSPanel {
    var model: PanelModel?

    override var canBecomeKey: Bool { true }

    /// ⌘ と組み合わせるキー。
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard let model, model.pane == .preview, modifiers == .command else {
            return super.performKeyEquivalent(with: event)
        }

        switch event.charactersIgnoringModifiers?.lowercased() {
        case "1": model.show(.history)
        case "2": model.show(.snippets)
        case "p": model.togglePin()
        case "s": model.registerSelected()
        case "n": model.newSnippet()
        case "e": model.editSnippet()
        case "\r": model.openSend()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    /// 編集中の Esc は、パネルではなく右側の画面を閉じる。変換中の Esc は入力方式に渡す。
    override func sendEvent(_ event: NSEvent) {
        let isComposing = (firstResponder as? NSTextView)?.hasMarkedText() ?? false
        if event.type == .keyDown, event.keyCode == kVK_Escape, !isComposing, let model, model.pane != .preview {
            model.closePane()
            return
        }
        super.sendEvent(event)
    }
}

final class PanelController: NSObject, NSWindowDelegate {
    private let model: PanelModel
    private let panel = KeyPanel(
        contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
        styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
        backing: .buffered, defer: true)

    init(model: PanelModel) {
        self.model = model
        super.init()

        panel.model = model
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }

        model.onSend = { [weak self] contents, paste in self?.send(contents, paste: paste) }
        model.onClose = { [weak self] in self?.hide() }
        model.onDeliver = { [weak self] payloads, device in
            self?.hide()
            Sender.send(payloads, to: device)
        }
    }

    func toggle() {
        if panel.isVisible && !isEditing { hide() } else { show() }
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
        // 隠したタイトルバーの分を空けると、下に帯ができる。
        content.safeAreaRegions = []
        panel.contentView = content
        panel.setContentSize(NSSize(width: 760, height: 480))
        centerOnPointerScreen()
        panel.makeKeyAndOrderFront(nil)
    }

    private func hide() {
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        // 編集中の内容は、ほかのアプリを見に行っても消さない。
        if !isEditing { hide() }
    }

    private var isEditing: Bool {
        if case .snippet = model.pane { true } else { false }
    }

    private func centerOnPointerScreen() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.midY - panel.frame.height / 2))
    }

    private func send(_ contents: [Entry.Content], paste: Bool) {
        let groups = PasteGroups.make(contents)
        hide()

        guard paste, Paster.isAllowed else {
            // クリップボードは 1 つしか持てないので、混在するときは最後のまとまりが残る。
            if let last = groups.last { copy(last) }
            if paste { Paster.requestPermission() }
            return
        }
        pasteInTurn(groups[...], delay: 0.1)
    }

    /// 前のアプリがキー入力を受け取り、前の貼り付けを読み終えるのを待ちながら順に貼る。
    private func pasteInTurn(_ groups: ArraySlice<Entry.Content>, delay: TimeInterval) {
        guard let next = groups.first else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, copy(next) else { return }
            Paster.pressCommandV()
            pasteInTurn(groups.dropFirst(), delay: 0.4)
        }
    }

    @discardableResult
    private func copy(_ content: Entry.Content) -> Bool {
        let copied = Clipboard.write(content, imageURL: model.imageURL, to: .general)
        if !copied { NSSound.beep() }
        return copied
    }
}
