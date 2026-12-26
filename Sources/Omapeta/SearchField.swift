import AppKit
import SwiftUI

/// 検索欄。移動や決定のキーもここで受ける。
/// 日本語入力の変換中のキーは入力方式が使うので、ここには届かない。
struct SearchField: NSViewRepresentable {
    let model: PanelModel
    /// 値が変わると、検索欄を空にしてキー入力を戻す。
    let focus: Int
    let query: String
    let placeholder: String

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingTextField()
        field.font = .systemFont(ofSize: 20)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        field.placeholderString = placeholder
        if field.stringValue != query {
            field.stringValue = query
        }
        if context.coordinator.focus != focus {
            context.coordinator.focus = focus
            DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        }
    }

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
        var focus = 0

        init(model: PanelModel) {
            self.model = model
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField {
                model.query = field.stringValue
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if case .send = model.pane { return chooseDevice(command) }

            switch command {
            case #selector(NSResponder.moveUp(_:)):
                model.step(-1)
            case #selector(NSResponder.moveDown(_:)):
                model.step(1)
            case #selector(NSResponder.moveUpAndModifySelection(_:)):
                model.extendSelection(-1)
            case #selector(NSResponder.moveDownAndModifySelection(_:)):
                model.extendSelection(1)
            // 検索欄が空の間は、← → で定型文のフォルダを切り替える。
            case #selector(NSResponder.moveRight(_:)) where textView.string.isEmpty && model.tab == .snippets:
                model.stepFolder(1)
            case #selector(NSResponder.moveLeft(_:)) where textView.string.isEmpty && model.tab == .snippets:
                model.stepFolder(-1)
            case #selector(NSResponder.insertTab(_:)):
                model.toggleMark()
                model.step(1)
            case #selector(NSResponder.insertBacktab(_:)):
                model.toggleMark()
                model.step(-1)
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

        /// 送り先を出している間は、キーで端末を選ぶ。
        private func chooseDevice(_ command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.moveUp(_:)): model.stepDevice(-1)
            case #selector(NSResponder.moveDown(_:)): model.stepDevice(1)
            case #selector(NSResponder.insertNewline(_:)): model.deliver()
            default: return false
            }
            return true
        }

        private func cancel(_ textView: NSTextView) {
            if !model.marks.isEmpty {
                model.clearMarks()
            } else if textView.string.isEmpty && model.isFilterOpen {
                model.closeFilter()
            } else if textView.string.isEmpty {
                if model.shownFolder != nil { model.showFolder(nil) } else { model.onClose() }
            } else {
                textView.string = ""
                model.query = ""
            }
        }
    }
}
