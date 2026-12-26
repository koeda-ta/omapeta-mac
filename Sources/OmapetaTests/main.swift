import AppKit
import OmapetaCore

var failures = 0

func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok   \(name)" : "NG   \(name)")
    if !condition { failures += 1 }
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("omapeta-tests-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: root) }

func store(_ name: String, limit: Int = 500, imageBudget: Int = 1_000_000) throws -> HistoryStore {
    try HistoryStore(directory: root.appendingPathComponent(name), limit: limit, imageBudget: imageBudget)
}

func texts(_ history: HistoryStore) -> [Entry.Content] {
    history.entries.map(\.content)
}

// 保存
let history = try store("basic", limit: 3)
for text in ["a", "b", "a", "c", "d"] { try history.add(.text(text)) }
check(texts(history) == [.text("d"), .text("c"), .text("a")], "新しい順・重複は先頭へ・上限で落とす")
check(try store("basic").entries == history.entries, "読み直しても同じ")

let mode = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("basic/history.json").path)[.posixPermissions] as? Int
check(mode == 0o600, "履歴は自分だけが読める")

try history.remove(history.entries[0])
check(texts(history) == [.text("c"), .text("a")], "1 件消す")

let images = try store("images", imageBudget: 10)
try images.addImage(png: Data(repeating: 1, count: 8))
let first = images.entries[0]
try images.addImage(png: Data(repeating: 2, count: 8))
check(images.entries.count == 1, "画像の合計が上限を超えたら古いものを落とす")
if case .image(let name) = first.content {
    check(!FileManager.default.fileExists(atPath: images.imageURL(name).path), "落とした画像はファイルも消す")
}

_ = try store("broken")
try Data("{".utf8).write(to: root.appendingPathComponent("broken/history.json"))
check(try store("broken").entries.isEmpty, "壊れた履歴でも起動する")
let kept = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("broken").path)
check(kept.contains { $0.hasPrefix("history.broken-") }, "壊れた履歴はよけて残す")

// 検索
let entries = [Entry(content: .text("Hello ＡＢＣ 世界")), Entry(content: .files(["/tmp/請求書.pdf"])), Entry(content: .image("x.png"))]
check(Search.filter(entries, query: "").count == 3, "空の検索はすべて")
check(Search.filter(entries, query: "abc hello") == [entries[0]], "全角半角と大小を無視し、すべての語で絞る")
check(Search.filter(entries, query: "請求") == [entries[1]], "ファイル名でも探せる")

// 除外
let now = Date()
var exclusion = Exclusion()
exclusion.appActivated("com.apple.Safari", at: now.addingTimeInterval(-60))
check(!exclusion.rejects(types: ["public.utf8-plain-text"], sourceApp: nil, at: now), "ふつうのコピーは記録する")
check(exclusion.rejects(types: ["org.nspasteboard.ConcealedType"], sourceApp: nil, at: now), "隠す印があれば記録しない")
check(exclusion.rejects(types: [], sourceApp: "com.bitwarden.desktop", at: now), "コピー元がパスワード管理なら記録しない")
exclusion.appActivated("com.1password.1password", at: now.addingTimeInterval(-10))
exclusion.appActivated("com.apple.Safari", at: now.addingTimeInterval(-0.5))
check(exclusion.rejects(types: [], sourceApp: nil, at: now), "離れて 1 秒以内は記録しない")
check(!exclusion.rejects(types: [], sourceApp: nil, at: now.addingTimeInterval(2)), "1 秒を過ぎたら記録する")

// クリップボード（ユーザーのものに触れないよう、専用の名前を使う）
let pasteboard = NSPasteboard(name: NSPasteboard.Name("omapeta-tests-\(UUID().uuidString)"))
defer { pasteboard.releaseGlobally() }
let noImage: (String) -> URL = { root.appendingPathComponent($0) }

func roundTrip(_ content: Entry.Content) -> Clipboard.Item? {
    _ = Clipboard.write(content, imageURL: noImage, to: pasteboard)
    return Clipboard.read(pasteboard)
}

check(roundTrip(.text("貼る")) == .text("貼る"), "文章を書いて読める")
check(roundTrip(.files(["/etc/hosts"])) == .files(["/etc/hosts"]), "ファイルを書いて読める")

let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8, samplesPerPixel: 4,
                              hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let png = bitmap.representation(using: .png, properties: [:])!
pasteboard.clearContents()
pasteboard.setData(png, forType: .png)
pasteboard.setString("https://example.com/a.png", forType: .string)
check(Clipboard.read(pasteboard) == .image(png), "URL を添えた画像は画像として記録する")

pasteboard.clearContents()
pasteboard.setString("   \n", forType: .string)
check(Clipboard.read(pasteboard) == nil, "空白だけは記録しない")

print(failures == 0 ? "すべて成功" : "\(failures) 件失敗")
exit(failures == 0 ? 0 : 1)
