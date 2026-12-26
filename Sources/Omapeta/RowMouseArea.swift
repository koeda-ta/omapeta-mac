import AppKit
import OmapetaCore
import SwiftUI
import UniformTypeIdentifiers

/// 行のクリックと、ほかのアプリへのドラッグを受ける。
struct RowMouseArea: NSViewRepresentable {
    let row: Row
    let model: PanelModel
    let onClick: (_ withCommand: Bool) -> Void

    func makeNSView(context: Context) -> MouseView { MouseView() }

    func updateNSView(_ view: MouseView, context: Context) {
        view.onClick = onClick
        view.content = row.content
        view.model = model
    }

    final class MouseView: NSView, NSDraggingSource, NSPasteboardItemDataProvider {
        var onClick: (Bool) -> Void = { _ in }
        var content = Entry.Content.text("")
        var model: PanelModel?
        private var origin: NSPoint?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            origin = event.locationInWindow
        }

        override func mouseUp(with event: NSEvent) {
            if origin != nil { onClick(event.modifierFlags.contains(.command)) }
            origin = nil
        }

        override func mouseDragged(with event: NSEvent) {
            guard let origin, hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) > 4 else { return }
            self.origin = nil

            let start = convert(event.locationInWindow, from: nil)
            let items = writers().map { writer in
                let item = NSDraggingItem(pasteboardWriter: writer)
                item.setDraggingFrame(NSRect(x: start.x - 16, y: start.y - 16, width: 32, height: 32), contents: icon())
                return item
            }
            if !items.isEmpty { beginDraggingSession(with: items, event: event, source: self) }
        }

        private func writers() -> [NSPasteboardWriting] {
            switch content {
            case .text(let text):
                return [text as NSString]
            case .files(let paths):
                return paths.map { URL(fileURLWithPath: $0) as NSURL }
            case .image:
                // ファイルとしてほしいアプリに落としたときだけ、一時的な場所に書き出す。
                let item = NSPasteboardItem()
                item.setDataProvider(self, forTypes: [.fileURL, .png])
                return [item]
            }
        }

        private func icon() -> NSImage {
            switch content {
            case .text: NSWorkspace.shared.icon(for: .plainText)
            case .image: NSWorkspace.shared.icon(for: .png)
            case .files(let paths): NSWorkspace.shared.icon(forFile: paths[0])
            }
        }

        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
            guard case .image(let name) = content, let png = model?.image(name) else { return }
            if type == .png {
                item.setData(png, forType: .png)
            } else if let file = try? TemporaryFiles.write(png, extension: "png") {
                item.setString(file.absoluteString, forType: .fileURL)
            }
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

        func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
            model?.onDrag(true)
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            model?.onDrag(false)
        }
    }
}
