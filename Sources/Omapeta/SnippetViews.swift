import OmapetaCore
import SwiftUI

/// 定型文の登録と編集。
struct SnippetEditor: View {
    @State private var snippet: Snippet
    @State private var text: String
    @State private var isDeleting = false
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
            TextField(L("名前", "Name"), text: $snippet.name).focused($nameFocused)
            TextField(L("フォルダ", "Folder"), text: $snippet.folder)
            if isText {
                TextEditor(text: $text).font(.body)
                Text(L("{{宛名}} のように書くと、貼る前に入力できます。{{日付}} と {{時刻}} には今の値が入ります。",
                       "Write {{name}} to be asked for it before pasting. {{date}} and {{time}} start with the current value."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                PreviewView(content: snippet.content, model: model).frame(maxHeight: .infinity)
            }
            HStack {
                if !isNew {
                    Button(isDeleting ? L("もう一度押すと削除", "Press again to delete") : L("削除", "Delete"), role: .destructive) {
                        if isDeleting { model.delete(snippet) } else { isDeleting = true }
                    }
                }
                Spacer()
                Button(L("保存", "Save")) { save() }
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

    private let names: [String]
    @State private var values: [String: String]
    @FocusState private var focused: String?

    init(template: String, model: PanelModel) {
        self.template = template
        self.model = model
        names = Placeholders.names(in: template)
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: names.map { ($0, Placeholders.preset($0)) }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(names, id: \.self) { name in
                TextField(name, text: value(name)).focused($focused, equals: name).onSubmit { moveOn(from: name) }
            }
            ScrollView {
                Text(Placeholders.fill(template, with: values.filter { !$0.value.isEmpty }))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            SendButtons { send(paste: $0) }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(14)
        .onAppear { focused = names.first }
    }

    private func value(_ name: String) -> Binding<String> {
        Binding(get: { values[name] ?? "" }, set: { values[name] = $0 })
    }

    /// 空のままの所は、空にして貼る。
    private func send(paste: Bool) {
        model.sendFilled(template, values: values, paste: paste)
    }

    /// 次の欄へ進み、最後の欄なら貼る。
    private func moveOn(from name: String) {
        let next = names.firstIndex(of: name)! + 1
        if next < names.count { focused = names[next] } else { send(paste: true) }
    }
}
