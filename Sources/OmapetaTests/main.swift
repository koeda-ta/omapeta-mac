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
let contents: [Entry.Content] = [.text("Hello ＡＢＣ 世界"), .files(["/tmp/請求書.pdf"]), .image("x.png")]
func found(_ query: String) -> [Entry.Content] { contents.filter { Search.matches($0, query: query) } }
check(found("").count == 3, "空の検索はすべて")
check(found("abc hello") == [contents[0]], "全角半角と大小を無視し、すべての語で絞る")
check(found("請求") == [contents[1]], "ファイル名でも探せる")
check(Search.matches(.text("本文"), label: "仕事\n挨拶", query: "挨拶"), "定型文は名前でも探せる")

// ピン留めと定型文
let pinned = try store("pins", limit: 1)
try pinned.addImage(png: Data([1]))
let picture = pinned.entries[0]
guard case .image(let pictureName) = picture.content else { fatalError("画像がない") }
func pictureExists() -> Bool { FileManager.default.fileExists(atPath: pinned.imageURL(pictureName).path) }
try pinned.togglePin(picture)
try pinned.add(.text("新しい"))
check(pinned.pins == [picture] && pictureExists(), "ピン留めは履歴から押し出されても残る")
check(try store("pins").pins == [picture], "ピン留めを読み直せる")
var snippet = Snippet(folder: "仕事", name: "印", content: picture.content)
try pinned.save(snippet)
try pinned.togglePin(picture)
check(pinned.pins.isEmpty && pictureExists(), "定型文が使う画像は残す")
snippet.name = "社印"
try pinned.save(snippet)
check(try store("pins").snippets == [snippet], "定型文は同じ id を置き換えて保存する")
try pinned.delete(snippet)
check(!pictureExists(), "どこからも使わない画像は消す")

check(Placeholders.names(in: "{{宛名}} 様 {{ 日付 }} {{宛名}}") == ["宛名", "日付"], "入力する所を順に重複なく拾う")
check(Placeholders.fill("{{宛名}} 様 {{日付}}", with: ["宛名": "山田"]) == "山田 様 {{日付}}", "入力した所だけ置き換える")
check(PasteGroups.make([.text("a"), .text("b"), .image("1"), .image("2"), .files(["/a"]), .files(["/b"])])
      == [.text("a\nb"), .image("1"), .image("2"), .files(["/a", "/b"])], "文章とファイルはまとめ、画像は分ける")

// LocalSend
let around = LocalSend.neighbors(of: ["192.168.1.10", "8.8.8.8"])
check(around.count == 253 && around.first == "192.168.1.1" && !around.contains("192.168.1.10"), "自分の周りの 253 台を調べる")
check(LocalSend.payloads([.text("a"), .image("x.png"), .text("b"), .files(["/f"])], imageURL: { URL(fileURLWithPath: "/i/" + $0) })
      == [.text("a\nb"), .file(URL(fileURLWithPath: "/i/x.png")), .file(URL(fileURLWithPath: "/f"))], "文章はまとめ、ファイルは 1 つずつ送る")

check(ClientIdentity.shared.isUsable, "送る側の証明書を作れる")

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
