import AppKit
import SwiftUI

/// 検索欄。移動や決定のキーもここで受ける。
/// 日本語入力の変換中のキーは入力方式が使うので、ここには届かない。
struct SearchField: NSViewRepresentable {
    let model: PanelModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingTextField()
        field.placeholderString = "履歴を検索"
        field.font = .systemFont(ofSize: 20)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {}

    private final class FocusingTextField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private let model: PanelModel

        init(model: PanelModel) {
            self.model = model
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField {
                model.query = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp(_:)):
                model.step(-1)
            case #selector(NSResponder.moveDown(_:)):
                model.step(1)
            case #selector(NSResponder.insertNewline(_:)):
                let shift = NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false
                model.send(paste: !shift)
            case #selector(NSResponder.cancelOperation(_:)):
                cancel(textView)
            case #selector(NSResponder.deleteToBeginningOfLine(_:)):
                model.removeSelected()
            // fn + delete は、カーソルより後ろに文字がないときだけ履歴を消す。
            case #selector(NSResponder.deleteForward(_:)) where textView.selectedRange().location == textView.string.utf16.count:
                model.removeSelected()
            default:
                return false
            }
            return true
        }

        private func cancel(_ textView: NSTextView) {
            if textView.string.isEmpty {
                model.onClose()
            } else {
                textView.string = ""
                model.query = ""
            }
        }
    }
}
