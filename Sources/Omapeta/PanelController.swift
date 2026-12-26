import AppKit
import OmapetaCore
import SwiftUI

/// 前面のアプリを切り替えずに、キー入力だけを受け取るパネル。
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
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

        model.onSend = { [weak self] entry, paste in self?.send(entry, paste: paste) }
        model.onClose = { [weak self] in self?.hide() }
    }

    func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    func show() {
        model.reset()
        // 閉じている間は画面の中身を持たず、開くたびに作り直す。
        panel.contentView = NSHostingView(rootView: PanelView(model: model))
        centerOnPointerScreen()
        panel.makeKeyAndOrderFront(nil)
    }

    private func hide() {
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    private func centerOnPointerScreen() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.midY - panel.frame.height / 2))
    }

    private func send(_ entry: Entry, paste: Bool) {
        guard model.copy(entry, to: .general) else {
            NSSound.beep()
            return
        }
        hide()
        guard paste else { return }

        guard Paster.isAllowed else {
            Paster.requestPermission()
            return
        }
        // キー入力が前のアプリに戻るのを待つ。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { Paster.pressCommandV() }
    }
}
