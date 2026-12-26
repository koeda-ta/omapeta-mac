import AppKit
import OmapetaCore

/// 画面から文字や色を取り込む。
final class ScreenTools {
    private var sampler: NSColorSampler?

    /// 囲んだ範囲の文字を読み取って、コピーする。
    func captureText() {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            return
        }

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("omapeta-\(UUID().uuidString).png")
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-i", "-x", file.path]
        capture.terminationHandler = { _ in
            let image = try? Data(contentsOf: file)
            try? FileManager.default.removeItem(at: file)
            // Esc でやめたときは、ファイルができない。
            guard let image else { return }
            let text = (try? TextReader.read(image)) ?? ""
            DispatchQueue.main.async { Self.copy(text) }
        }
        do {
            try capture.run()
        } catch {
            NSLog("Omapeta: 画面を撮れませんでした: \(error)")
            NSSound.beep()
        }
    }

    private static func copy(_ text: String) {
        guard !text.isEmpty else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func pickColor(_ completion: @escaping (String) -> Void) {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            self?.sampler = nil
            guard let color = color?.usingColorSpace(.sRGB) else { return }
            completion(ColorValue(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent).text(.hex))
        }
    }
}
