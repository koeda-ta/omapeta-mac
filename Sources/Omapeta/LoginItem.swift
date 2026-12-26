import OmapetaCore
import ServiceManagement

/// Mac にログインしたときの自動起動。状態は macOS が持つので、設定のファイルには書かない。
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// うまくいかなければ、その理由を返す。
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            return error.localizedDescription
        }
        guard SMAppService.mainApp.status == .requiresApproval else { return nil }
        SMAppService.openSystemSettingsLoginItems()
        return L("システム設定のログイン項目で、Omapeta を許可してください。", "Allow Omapeta in Login Items in System Settings.")
    }
}
