import Foundation
import OmapetaCore

/// 履歴とピン留めと定型文の画像から、裏で 1 枚ずつ文字を読む。
final class ImageIndexer {
    private let store: HistoryStore
    private let onChange: () -> Void
    private let queue = DispatchQueue(label: "omapeta.image-text", qos: .utility)
    private var isReading = false
    /// 読めなかった画像。次に起動するまで試さない。
    private var failed: Set<String> = []

    init(store: HistoryStore, onChange: @escaping () -> Void) {
        self.store = store
        self.onChange = onChange
    }

    /// まだ読んでいない画像があれば読む。メインスレッドから呼ぶ。
    func readNext() {
        guard !isReading, let name = store.unreadImages.first(where: { !failed.contains($0) }) else { return }
        guard let image = store.image(name) else {
            failed.insert(name)
            return readNext()
        }

        isReading = true
        queue.async { [weak self] in
            let result = Result { try autoreleasepool { try TextReader.read(image) } }
            DispatchQueue.main.async { self?.finish(name, result) }
        }
    }

    private func finish(_ name: String, _ result: Result<String, Error>) {
        isReading = false
        do {
            try store.setText(result.get(), ofImage: name)
            onChange()
        } catch {
            NSLog("Omapeta: 画像の文字を読めませんでした: \(error)")
            failed.insert(name)
        }
        readNext()
    }
}
