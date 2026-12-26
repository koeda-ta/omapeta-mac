import Foundation

public enum RecentFiles {
    static let limit = 100
    private static let unfinished = ["part", "crdownload", "download"]

    /// フォルダの直下にあるファイルを、新しい順に返す。
    public static func list(in folders: [String]) -> [String] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        let files = folders.flatMap { folder -> [(date: Date, path: String)] in
            let found = try? FileManager.default.contentsOfDirectory(
                at: URL(fileURLWithPath: folder), includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            return (found ?? []).compactMap { url in
                guard !unfinished.contains(url.pathExtension), let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true, let date = values.contentModificationDate else { return nil }
                return (date, url.path)
            }
        }
        return files.sorted { $0.date > $1.date }.prefix(limit).map(\.path)
    }
}
