import Foundation

/// ほかのアプリに渡すために、復号した画像を一時的に置く場所。起動時と終了時に消す。
enum TemporaryFiles {
    private static let directory = FileManager.default.temporaryDirectory.appendingPathComponent("omapeta-files")

    static func write(_ data: Data, extension suffix: String) throws -> URL {
        let folder = directory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent(name(extension: suffix))
        try data.write(to: file)
        return file
    }

    static func name(extension suffix: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "omapeta-\(formatter.string(from: Date())).\(suffix)"
    }

    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
