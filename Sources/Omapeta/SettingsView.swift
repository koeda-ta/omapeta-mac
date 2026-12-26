import AppKit
import OmapetaCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: PanelModel
    @State private var opensAtLogin = LoginItem.isEnabled
    @State private var loginMessage = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                option(L("Mac の起動時に開く", "Open at login"),
                       loginMessage.isEmpty ? L("ログインすると自動で動き、コピーを記録します。", "Starts when you log in and records what you copy.") : loginMessage,
                       Binding(get: { opensAtLogin }, set: setOpensAtLogin))
                option(L("2 回コピーで編集を開く", "Copy twice to edit"),
                       L("同じ内容を続けて 2 回コピーすると、編集画面が開きます。", "Copying the same thing twice in a row opens the editor."),
                       $model.settings.editsOnDoubleCopy)
                option(L("URL のタイトルと説明を表示", "Show page titles and descriptions for URLs"),
                       L("選んだ URL のページに接続します。オフのときは接続しません。", "Connects to the page of the URL you select. When off, it does not connect."),
                       $model.settings.showsPageInfo)
                folders
                apps
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        // 検索欄にキー入力を残すと、Return で貼り付けになる。
        .background(KeyCatcher { _ in })
    }

    private func setOpensAtLogin(_ on: Bool) {
        loginMessage = LoginItem.set(on) ?? ""
        opensAtLogin = LoginItem.isEnabled
    }

    private func option(_ title: String, _ note: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).bold()
            Text(note).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var folders: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("ファイルを探すフォルダ", "Folders to list files from")).bold()
            ForEach(model.settings.folders, id: \.self) { folder in
                HStack {
                    Text((folder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L("外す", "Remove")) { model.settings.folders.removeAll { $0 == folder } }
                }
            }
            Button(L("追加…", "Add…")) {
                model.onChooseFolder { if !model.settings.folders.contains($0) { model.settings.folders.append($0) } }
            }
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("記録しないアプリ", "Apps not to record")).bold()
            Text(L("選んだアプリでコピーした内容は残しません。開いているアプリも並びます。",
                   "Nothing copied in the selected apps is kept. Open apps are listed too."))
                .font(.caption).foregroundStyle(.secondary)
            ForEach(listedApps, id: \.id) { app in
                Toggle(app.name, isOn: Binding(
                    get: { model.settings.excludedApps.contains(app.id) },
                    set: { if $0 { model.settings.excludedApps.insert(app.id) } else { model.settings.excludedApps.remove(app.id) } }))
            }
        }
    }

    /// 入っているアプリだけを、名前の順に並べる。
    private var listedApps: [(id: String, name: String)] {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier)
        return model.settings.excludedApps.union(Exclusion.passwordManagers).union(running)
            .compactMap { id in
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map {
                    (id, FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: ""))
                }
            }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
    }
}
