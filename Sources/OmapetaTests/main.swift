import AppKit
import CryptoKit
@testable import OmapetaCore

var failures = 0

func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok   \(name)" : "NG   \(name)")
    if !condition { failures += 1 }
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("omapeta-tests-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: root) }

let vault = Vault(key: SymmetricKey(size: .bits256))

func store(_ name: String, limit: Int = 500, imageBudget: Int = 1_000_000) throws -> HistoryStore {
    try HistoryStore(directory: root.appendingPathComponent(name), vault: vault, limit: limit, imageBudget: imageBudget)
}

func imageExists(_ store: String, _ name: String) -> Bool {
    FileManager.default.fileExists(atPath: root.appendingPathComponent("\(store)/images/\(name)").path)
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

let images = try store("images", imageBudget: 60)
try images.addImage(png: Data(repeating: 1, count: 8))
let first = images.entries[0]
try images.addImage(png: Data(repeating: 2, count: 8))
check(images.entries.count == 1, "画像の合計が上限を超えたら古いものを落とす")
if case .image(let name) = first.content {
    check(!imageExists("images", name), "落とした画像はファイルも消す")
}

_ = try store("broken")
try Data("{".utf8).write(to: root.appendingPathComponent("broken/history.json"))
check(try store("broken").entries.isEmpty, "壊れた履歴でも起動する")
let kept = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("broken").path)
check(kept.contains { $0.hasPrefix("history.broken-") }, "壊れた履歴はよけて残す")

// 暗号化
let secret = try store("secret")
try secret.add(.text("ひみつの文章"))
try secret.addImage(png: Data("ひみつの画像".utf8))
func rawFiles(_ name: String) -> [Data] {
    let files = FileManager.default.enumerator(at: root.appendingPathComponent(name), includingPropertiesForKeys: nil)!
    return files.compactMap { ($0 as? URL).flatMap { try? Data(contentsOf: $0) } }
}
func isPlain(_ name: String) -> Bool { rawFiles(name).contains { !Vault.isSealed($0) || $0.range(of: Data("ひみつ".utf8)) != nil } }
check(rawFiles("secret").count == 2 && !isPlain("secret"), "文章も画像も平文で残らない")
check(HistoryStore.hasSealedFiles(in: root.appendingPathComponent("secret")), "暗号化したファイルがあると分かる")
let before = rawFiles("secret")
do {
    _ = try HistoryStore(directory: root.appendingPathComponent("secret"), vault: Vault(key: SymmetricKey(size: .bits256)))
    check(false, "違う鍵では開かない")
} catch {
    check(Set(rawFiles("secret")) == Set(before), "違う鍵では開かず、ファイルにも触れない")
}

// 暗号化する前の版の保存形式
let old = root.appendingPathComponent("old")
try FileManager.default.createDirectory(at: old.appendingPathComponent("images"), withIntermediateDirectories: true)
let oldPicture = Entry(content: .image("abc.png")), oldText = Entry(content: .text("ひみつの昔の文章"))
let oldSnippet = Snippet(name: "ひみつの印", content: .image("abc.png"))
try Data("ひみつの昔の画像".utf8).write(to: old.appendingPathComponent("images/abc.png"))
try Data("ひみつの迷子".utf8).write(to: old.appendingPathComponent("images/lost.png"))
try JSONEncoder().encode([oldText, oldPicture]).write(to: old.appendingPathComponent("history.json"))
try JSONEncoder().encode([oldPicture]).write(to: old.appendingPathComponent("pins.json"))
try JSONEncoder().encode([oldSnippet]).write(to: old.appendingPathComponent("snippets.json"))
check(!HistoryStore.hasSealedFiles(in: old), "昔の形式は暗号化なしと分かる")
for round in ["移行", "移行後の読み直し"] {
    let moved = try store("old")
    guard case .image(let name) = moved.pins[0].content else { fatalError("画像がない") }
    check(moved.entries.count == 2 && moved.entries[0] == oldText && moved.entries[1].content == .image(name)
          && moved.entries[1].copiedAt == oldPicture.copiedAt && moved.snippets[0].content == .image(name)
          && moved.snippets[0].id == oldSnippet.id && moved.image(name) == Data("ひみつの昔の画像".utf8), "\(round): 中身が変わらない")
    check(!isPlain("old") && rawFiles("old").count == 4, "\(round): 平文が残らない")
}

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
func pictureExists() -> Bool { imageExists("pins", pictureName) }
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

// 色
check(ColorValue("#F80")?.text(.hex) == "#ff8800" && ColorValue("#11223380")?.text(.rgb) == "rgb(17 34 51 / 0.5)", "HEX を読める")
check(ColorValue("rgb(255, 136, 0)")?.text(.hsl) == "hsl(32 100% 50%)" && ColorValue("hsl(32 100% 50%)")?.text(.hex) == "#ff8800", "RGB と HSL を変換できる")
check(ColorValue("#ff0000")?.text(.oklch) == "oklch(62.8% 0.258 29.2)" && ColorValue("oklch(62.8% 0.258 29.23)")?.text(.hex) == "#ff0000", "OKLCH を変換できる")
check(["#12", "#ggg", "rgb(1 2)", "red", "rgb(a b c)"].allSatisfy { ColorValue($0) == nil }, "色でないものは読まない")

// 種類と絞り込み
check([Kind(.text(" #ff8800\n")), Kind(.text("https://example.com/a?b=1")), Kind(.text("見て https://example.com")), Kind(.image("x")), Kind(.files(["/a"]))]
      == [.color, .url, .text, .image, .file], "種類を見分ける")
var filter = Filter()
filter.length = 3
check(filter.passes(.text("a b c"), kind: .text) && !filter.passes(.text("a b"), kind: .text) && !filter.passes(.image("x"), kind: .image), "空白を除いた文字数以上で絞る")
filter.isMaximum = true
filter.kind = .url
check(!filter.passes(.text("ab"), kind: .text), "種類が違えば選ばない")

// 一時的な履歴
let usual = try store("temporary")
try usual.add(.text("普段"))
try usual.togglePin(usual.entries[0])
usual.setTemporary(true)
try usual.add(.text("ひみつ"))
try usual.addImage(png: Data("ひみつ1".utf8))
try usual.addImage(png: Data("ひみつ2".utf8))
check(usual.shownPins.isEmpty && usual.shownEntries.count == 3 && usual.unreadImages.isEmpty, "一時的な履歴の間は、普段の履歴を隠す")
check(try store("temporary").entries.map(\.content) == [.text("普段")]
      && FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("temporary/images").path).isEmpty, "一時的な履歴はディスクに書かない")
let keptImage = usual.shownEntries[0]
try usual.togglePin(keptImage)
usual.setTemporary(false)
guard case .image(let keptName) = keptImage.content else { fatalError("画像がない") }
check(usual.shownEntries.map(\.content) == [.text("普段")] && usual.pins.count == 2 && usual.image(keptName) == Data("ひみつ2".utf8), "やめると消え、ピン留めしたものは残る")
try usual.removeAll()
check(usual.entries.isEmpty && usual.pins.count == 2 && usual.image(keptName) != nil, "すべて消しても、ピン留めは残る")

// 設定と最近のファイル
let settingsFile = root.appendingPathComponent("settings.json")
var settings = Settings.load(from: settingsFile)
check(settings.folders.count == 3 && !settings.showsPageInfo && settings.excludedApps.contains("com.bitwarden.desktop"), "最初の設定")
settings.excludedApps = ["com.example.app"]
try settings.save(to: settingsFile)
check(Settings.load(from: settingsFile) == settings, "設定を保存できる")
check(Exclusion().rejects(types: [], sourceApp: "com.example.app", excluded: settings.excludedApps), "設定したアプリは記録しない")
let folder = root.appendingPathComponent("files")
try FileManager.default.createDirectory(at: folder.appendingPathComponent("dir"), withIntermediateDirectories: true)
for (index, name) in ["old.txt", "new.png", ".hidden", "x.crdownload"].enumerated() {
    let file = folder.appendingPathComponent(name)
    try Data().write(to: file)
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index))], ofItemAtPath: file.path)
}
check(RecentFiles.list(in: [folder.path, "/ない"]).map { ($0 as NSString).lastPathComponent } == ["new.png", "old.txt"], "新しいファイルから並べる")

// 画像の変換
let original = drawn("変換", size: 40)
let originalSize = ImageConverter.size(of: original)!
for format in ImageConverter.Format.available {
    var options = ImageConverter.Options(width: originalSize.width / 2, height: originalSize.height / 2)
    options.format = format
    let converted = try ImageConverter.convert(original, options)
    let source = CGImageSourceCreateWithData(converted as CFData, nil)!
    let size = ImageConverter.size(of: converted)!
    check(CGImageSourceGetType(source) as String? == format.type.identifier && size == (options.width, options.height), "\(format.rawValue) に縮小して変換")
}
do {
    _ = try ImageConverter.convert(Data("x".utf8), .init(width: 1, height: 1))
    check(false, "画像でなければ変換しない")
} catch {
    check(true, "画像でなければ変換しない")
}

// URL の情報
let page = PageInfo(html: "<html><head><TITLE>\n A &amp; B </TITLE><meta property='og:description' content=\"説明 &lt;1&gt;\"><link rel=\"shortcut icon\" href=/i.png></head>")
check(page.title == "A & B" && page.summary == "説明 <1>" && PageInfo.iconLink(in: "<link rel=\"shortcut icon\" href=/i.png>") == "/i.png", "タイトルと説明を読む")
check(["http://127.0.0.1/", "http://192.168.0.1/", "http://localhost/", "http://[::1]/", "http://[::ffff:10.0.0.1]/", "http://169.254.169.254/", "file:///etc/hosts", "http://u@8.8.8.8/"]
      .allSatisfy { !PageInfo.isPublic(URL(string: $0)!) } && PageInfo.isPublic(URL(string: "http://8.8.8.8/")!), "家や社内の機器には接続しない")
check(Placeholders.preset("日付") != "" && Placeholders.preset("time") != "" && Placeholders.preset("宛名") == "", "日付と時刻は最初から入れる")

// 画像内の文字
func drawn(_ text: String, size: CGFloat) -> Data {
    let string = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.black])
    let bounds = NSSize(width: string.size().width + 40, height: string.size().height + 40)
    let image = NSImage(size: bounds, flipped: false) { rect in
        NSColor.white.setFill()
        rect.fill()
        string.draw(at: NSPoint(x: 20, y: 20))
        return true
    }
    return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
}

let reading = try store("reading", limit: 1)
try reading.addImage(png: drawn("ご請求書\n請求番号 48213\nOmarchy Clipboard", size: 24))
let unread = reading.unreadImages
check(unread.count == 1 && reading.text(ofImage: unread[0]) == nil, "読んでいない画像が分かる")
let readText = try TextReader.read(reading.image(unread[0])!)
try reading.setText(readText, ofImage: unread[0])
let written = reading.entries[0].content
check(["請求書", "48213", "clipboard", "請求番号48213"].allSatisfy { Search.matches(written, imageText: readText, query: $0) }, "写った日本語、番号、英語で探せる")
check(!Search.matches(written, imageText: readText, query: "領収書"), "写っていない文字では見つからない")
let reopened = try store("reading", limit: 1)
check(reopened.unreadImages.isEmpty && reopened.text(ofImage: unread[0]) == readText, "読み取った文字を保存する")
check(!rawFiles("reading").contains { !Vault.isSealed($0) }, "読み取った文字も暗号化する")
try reopened.add(.text("押し出す"))
check(try store("reading").text(ofImage: unread[0]) == nil, "画像と一緒に、読み取った文字も消す")

// LocalSend
let around = LocalSend.neighbors(of: ["192.168.1.10", "8.8.8.8"])
check(around.count == 253 && around.first == "192.168.1.1" && !around.contains("192.168.1.10"), "自分の周りの 253 台を調べる")
check(try LocalSend.payloads([.text("a"), .image("x.png"), .text("b"), .files(["/f"])], image: { Data($0.utf8) })
      == [.text("a\nb"), .image(Data("x.png".utf8)), .file(URL(fileURLWithPath: "/f"))], "文章はまとめ、ファイルは 1 つずつ送る")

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
let noImage: (String) -> Data? = { _ in nil }

func roundTrip(_ content: Entry.Content) -> Clipboard.Item? {
    _ = Clipboard.write(content, image: noImage, to: pasteboard)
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
