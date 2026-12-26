import AppKit
import OmapetaCore

/// NSPasteboard には通知がないので、changeCount を見張って記録する。
final class Recorder {
    private let store: HistoryStore
    private let settings: () -> Settings
    private let onChange: () -> Void
    private let onDoubleCopy: () -> Void
    private let pasteboard: NSPasteboard
    private var exclusion = Exclusion()
    private var lastChange: Int
    private var timer: Timer?
    private var previous: (item: Clipboard.Item, date: Date)?

    init(store: HistoryStore, pasteboard: NSPasteboard = .general, settings: @escaping () -> Settings,
         onChange: @escaping () -> Void, onDoubleCopy: @escaping () -> Void) {
        self.pasteboard = pasteboard
        self.store = store
        self.settings = settings
        self.onChange = onChange
        self.onDoubleCopy = onDoubleCopy
        // 起動前からの内容は、どのアプリのものか分からないので記録しない。
        lastChange = pasteboard.changeCount

        followFrontApp()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.poll() }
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

        let rejected = exclusion.rejects(types: Clipboard.types(pasteboard), sourceApp: Clipboard.sourceApp(pasteboard),
                                         excluded: settings().excludedApps)
        guard !rejected, let item = Clipboard.read(pasteboard) else {
            previous = nil
            return
        }

        do {
            try record(item)
            onChange()
            if isDoubleCopy(item) { onDoubleCopy() }
        } catch {
            NSLog("Omapeta: 記録できませんでした: \(error)")
        }
    }

    /// 同じ内容が、短い間に 2 回コピーされたか。
    private func isDoubleCopy(_ item: Clipboard.Item) -> Bool {
        let now = Date()
        let isDouble = settings().editsOnDoubleCopy && previous.map { $0.item == item && now.timeIntervalSince($0.date) < 0.7 } ?? false
        // 3 回目で、もう一度開かないようにする。
        previous = isDouble ? nil : (item, now)
        return isDouble
    }

    private func record(_ item: Clipboard.Item) throws {
        switch item {
        case .text(let text): try store.add(.text(text))
        case .image(let png): try store.addImage(png: png)
        case .files(let paths): try store.add(.files(paths))
        }
    }
}
