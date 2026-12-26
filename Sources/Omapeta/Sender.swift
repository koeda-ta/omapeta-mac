import AppKit
import OmapetaCore
import UserNotifications

/// パネルを閉じた後も送り続け、結果を知らせる。
enum Sender {
    static func send(_ payloads: [LocalSend.Payload], to device: LocalSend.Device) {
        let alias = Host.current().localizedName ?? "Mac"

        // 許可のダイアログに返事があるまで終わらないので、送信とは別に進める。
        Task { await requestPermission() }
        Task {
            do {
                try await LocalSend.send(payloads, to: device, as: alias)
                await notify(L("\(device.alias) に送りました", "Sent to \(device.alias)"))
            } catch {
                NSLog("Omapeta: 送れませんでした: \(error)")
                await reportFailure(L("\(device.alias) に送れませんでした: ", "Could not send to \(device.alias): ") + error.localizedDescription)
            }
        }
    }

    private static func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
    }

    /// 通知を出せたら true。
    @discardableResult
    private static func notify(_ message: String) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Omapeta"
        content.body = message
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        return (try? await center.add(request)) != nil
    }

    /// 失敗は、通知が使えなくても知らせる。
    private static func reportFailure(_ message: String) async {
        if await notify(message) { return }

        await MainActor.run {
            let alert = NSAlert()
            alert.messageText = message
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
