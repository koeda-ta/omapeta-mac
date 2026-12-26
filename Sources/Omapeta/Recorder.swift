import AppKit
import OmapetaCore

/// NSPasteboard には通知がないので、changeCount を見張って記録する。
final class Recorder {
    private let store: HistoryStore
    private let onChange: () -> Void
    private let pasteboard = NSPasteboard.general
    private var exclusion = Exclusion()
    private var lastChange: Int
    private var timer: Timer?

    init(store: HistoryStore, onChange: @escaping () -> Void) {
        self.store = store
        self.onChange = onChange
        // 起動前からの内容は、どのアプリのものか分からないので記録しない。
        lastChange = pasteboard.changeCount

        followFrontApp()
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func followFrontApp() {
        noteActivation(NSWorkspace.shared.frontmostApplication)
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            self?.noteActivation(notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
    }

    private func noteActivation(_ app: NSRunningApplication?) {
        if let bundleID = app?.bundleIdentifier {
            exclusion.appActivated(bundleID)
        }
    }

    private func poll() {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount

        let rejected = exclusion.rejects(types: Clipboard.types(pasteboard), sourceApp: Clipboard.sourceApp(pasteboard))
        guard !rejected, let item = Clipboard.read(pasteboard) else { return }

        do {
            try record(item)
            onChange()
        } catch {
            NSLog("Omapeta: 記録できませんでした: \(error)")
        }
    }

    private func record(_ item: Clipboard.Item) throws {
        switch item {
        case .text(let text): try store.add(.text(text))
        case .image(let png): try store.addImage(png: png)
        case .files(let paths): try store.add(.files(paths))
        }
    }
}
