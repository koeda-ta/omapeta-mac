import AppKit
import OmapetaCore
import SwiftUI

/// 貼り付けとコピーのボタン。
struct SendButtons: View {
    var isDisabled = false
    let send: (_ paste: Bool) -> Void

    var body: some View {
        HStack {
            Button(L("コピー", "Copy")) { send(false) }
            Button(L("貼り付け", "Paste")) { send(true) }.keyboardShortcut(.return, modifiers: .command)
        }
        .disabled(isDisabled)
    }
}

/// 貼る前に文章を直す。元の履歴は変えない。
struct TextEditPane: View {
    let model: PanelModel
    @State private var text: String
    @FocusState private var isFocused: Bool

    init(text: String, model: PanelModel) {
        _text = State(initialValue: text)
        self.model = model
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: $text).font(.body).focused($isFocused)
            SendButtons(isDisabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { model.onSend([.text(text)], $0) }
        }
        .padding(14)
        .onAppear { isFocused = true }
    }
}

/// 色味を直し、選んだ形式で貼る。
struct ColorEditPane: View {
    let model: PanelModel
    /// 動かすまでは元の値を使い、変換の丸めで色を変えない。
    @State private var exact: ColorValue?
    @State private var hue: Double
    @State private var saturation: Double
    @State private var lightness: Double
    @State private var format = ColorValue.Format.hex
    private let alpha: Double

    init(text: String, model: PanelModel) {
        let color = ColorValue(text) ?? ColorValue(red: 0, green: 0, blue: 0)
        let hsl = color.hsl
        _exact = State(initialValue: color)
        _hue = State(initialValue: hsl.hue)
        _saturation = State(initialValue: hsl.saturation)
        _lightness = State(initialValue: hsl.lightness)
        alpha = color.alpha
        self.model = model
    }

    private var color: ColorValue {
        exact ?? ColorValue(hue: hue, saturation: saturation, lightness: lightness, alpha: alpha)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Swatch(color: color).frame(height: 80)
            Grid(alignment: .leading) {
                channel(L("色相", "Hue"), $hue, 0...360)
                channel(L("彩度", "Saturation"), $saturation, 0...1)
                channel(L("明るさ", "Lightness"), $lightness, 0...1)
            }
            Picker("", selection: $format) {
                ForEach(ColorValue.Format.allCases, id: \.self) { Text(color.text($0)).font(.body.monospaced()).tag($0) }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Spacer()
            SendButtons { model.onSend([.text(color.text(format))], $0) }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(14)
        .background(KeyCatcher { key in
            switch key {
            case .up: move(-1)
            case .down: move(1)
            case .enter(let shift): model.onSend([.text(color.text(format))], !shift)
            }
        })
    }

    private func channel(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        GridRow {
            Text(name)
            Slider(value: Binding(get: { value.wrappedValue }, set: {
                exact = nil
                value.wrappedValue = $0
            }), in: range)
        }
    }

    private func move(_ delta: Int) {
        let all = ColorValue.Format.allCases
        format = all[(all.firstIndex(of: format)! + delta + all.count) % all.count]
    }
}

/// 文字の入力欄がない画面で、↑↓ と Return を受ける。
struct KeyCatcher: NSViewRepresentable {
    enum Key {
        case up, down
        case enter(shift: Bool)
    }

    let onKey: (Key) -> Void

    func makeNSView(context: Context) -> CatcherView { CatcherView() }
    func updateNSView(_ view: CatcherView, context: Context) { view.onKey = onKey }

    final class CatcherView: NSView {
        var onKey: (Key) -> Void = { _ in }

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            switch Int(event.keyCode) {
            case 126: onKey(.up)
            case 125: onKey(.down)
            case 36, 76: onKey(.enter(shift: event.modifierFlags.contains(.shift)))
            default: super.keyDown(with: event)
            }
        }
    }
}

/// 画像の大きさと形式を変える。
struct ImageEditPane: View {
    let picture: EditableImage
    let model: PanelModel
    private let original: (width: Int, height: Int)
    @State private var options: ImageConverter.Options
    @State private var percent = 100.0
    /// 今の指定で変換した結果。変換中は nil。
    @State private var output: Data?
    @State private var message = ""

    init(picture: EditableImage, model: PanelModel) {
        self.picture = picture
        self.model = model
        original = ImageConverter.size(of: picture.data) ?? (1, 1)
        _options = State(initialValue: .init(width: original.width, height: original.height))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let image = NSImage(data: picture.data) {
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Slider(value: Binding(get: { percent }, set: resize), in: 5...100, step: 5)
            HStack {
                TextField("", value: Binding(get: { options.width }, set: setWidth), format: .number.grouping(.never)).frame(width: 70)
                Text("×")
                TextField("", value: Binding(get: { options.height }, set: setHeight), format: .number.grouping(.never)).frame(width: 70)
                Text("px")
            }
            Picker("", selection: $options.format) {
                ForEach(ImageConverter.Format.available, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if options.format != .png {
                HStack {
                    Text(L("画質 \(Int(options.quality))", "Quality \(Int(options.quality))")).frame(width: 90, alignment: .leading)
                    Slider(value: $options.quality, in: 10...100, step: 5)
                }
            }
            Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            HStack {
                Button(L("保存", "Save")) { save() }.disabled(output == nil)
                Button(L("プレビューで描き込む", "Annotate in Preview")) { annotate() }.disabled(output == nil)
                Spacer()
                SendButtons(isDisabled: output == nil, send: send)
            }
        }
        .padding(14)
        .background(KeyCatcher { key in
            if case .enter(let shift) = key { send(paste: !shift) }
        })
        .task(id: options) { await convert() }
    }

    private func send(paste: Bool) {
        if let output { model.onSendImage(output, options.format.type, paste) }
    }

    private func resize(_ value: Double) {
        percent = value
        options.width = max(1, Int((Double(original.width) * value / 100).rounded()))
        options.height = max(1, Int((Double(original.height) * value / 100).rounded()))
    }

    private func setWidth(_ width: Int) {
        options.width = max(1, min(20000, width))
        options.height = max(1, min(20000, options.width * original.height / original.width))
    }

    private func setHeight(_ height: Int) {
        options.height = max(1, min(20000, height))
        options.width = max(1, min(20000, options.height * original.width / original.height))
    }

    private func convert() async {
        output = nil
        message = L("変換しています…", "Converting…")
        // 動かしている間は、変換を始めない。
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }

        let (data, options) = (picture.data, options)
        let result = await Task.detached { try? ImageConverter.convert(data, options) }.value
        if Task.isCancelled { return }
        output = result
        message = result.map { L("約 \(max(1, $0.count / 1024)) KB", "About \(max(1, $0.count / 1024)) KB") }
            ?? L("この画像は変換できませんでした", "Could not convert this image")
    }

    private func save() {
        guard let output else { return }
        do {
            let file = URL.picturesDirectory.appendingPathComponent(TemporaryFiles.name(extension: options.format.fileExtension))
            try output.write(to: file, options: .withoutOverwriting)
            message = L("保存しました：\(file.path)", "Saved to \(file.path)")
        } catch {
            message = error.localizedDescription
        }
    }

    /// 元のファイルを書き換えないよう、写しを開く。
    private func annotate() {
        guard let output, let file = try? TemporaryFiles.write(output, extension: options.format.fileExtension) else { return NSSound.beep() }
        model.onClose()
        let preview = URL(fileURLWithPath: "/System/Applications/Preview.app")
        NSWorkspace.shared.open([file], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
    }
}
