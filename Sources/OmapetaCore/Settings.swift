import Foundation

/// 設定。秘密の内容は含まないので、暗号化しない。
public struct Settings: Codable, Equatable, Sendable {
    /// 最近のファイルを探すフォルダ。
    public var folders: [String]
    /// 選んだ URL のページに接続して、タイトルと説明を出す。
    public var showsPageInfo = false
    /// 同じ内容を続けて 2 回コピーしたら、編集を開く。
    public var editsOnDoubleCopy = false
    /// 記録しないアプリの bundle ID。
    public var excludedApps = Exclusion.passwordManagers

    public init() {
        folders = [FileManager.SearchPathDirectory.downloadsDirectory, .desktopDirectory, .picturesDirectory]
            .compactMap { FileManager.default.urls(for: $0, in: .userDomainMask).first?.path }
    }

    public static func load(from file: URL) -> Settings {
        guard let data = try? Data(contentsOf: file), let settings = try? JSONDecoder().decode(Settings.self, from: data) else {
            return Settings()
        }
        return settings
    }

    public func save(to file: URL) throws {
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
