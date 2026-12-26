import OmapetaCore
import SwiftUI

/// 定型文の登録と編集。
struct SnippetEditor: View {
    @State private var snippet: Snippet
    @State private var text: String
    @FocusState private var nameFocused: Bool
    private let isNew: Bool
    private let model: PanelModel

    init(snippet: Snippet, isNew: Bool, model: PanelModel) {
        _snippet = State(initialValue: snippet)
        if case .text(let text) = snippet.content {
            _text = State(initialValue: text)
        } else {
            _text = State(initialValue: "")
        }
        self.isNew = isNew
        self.model = model
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("名前", text: $snippet.name).focused($nameFocused)
            TextField("フォルダ", text: $snippet.folder)
            if isText {
                TextEditor(text: $text).font(.body)
                Text("{{宛名}} のように書くと、貼る前に入力できます")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                PreviewView(content: snippet.content, model: model).frame(maxHeight: .infinity)
            }
            HStack {
                if !isNew {
                    Button("削除", role: .destructive) { model.delete(snippet) }
                }
                Spacer()
                Button("保存") { save() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(isText && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .onAppear { nameFocused = true }
    }

    private var isText: Bool {
        if case .text = snippet.content { true } else { false }
    }

    private func save() {
        var edited = snippet
        if isText { edited.content = .text(text) }
        model.save(edited)
    }
}

/// {{宛名}} などを入力してから貼る。
struct FillForm: View {
    let template: String
    let model: PanelModel

    @State private var values: [String: String] = [:]
    @FocusState private var focused: String?

    var body: some View {
        let names = Placeholders.names(in: template)

        VStack(alignment: .leading, spacing: 8) {
            ForEach(names, id: \.self) { name in
                TextField(name, text: value(name)).focused($focused, equals: name)
            }
            ScrollView {
                Text(Placeholders.fill(template, with: values.filter { !$0.value.isEmpty }))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("コピー") { send(paste: false) }
                Button("貼り付け") { send(paste: true) }.keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(14)
        .onAppear { focused = names.first }
    }

    private func value(_ name: String) -> Binding<String> {
        Binding(get: { values[name] ?? "" }, set: { values[name] = $0 })
    }

    /// 空のままの所は、空にして貼る。
    private func send(paste: Bool) {
        let all = Dictionary(uniqueKeysWithValues: Placeholders.names(in: template).map { ($0, values[$0] ?? "") })
        model.sendFilled(template, values: all, paste: paste)
    }
}
