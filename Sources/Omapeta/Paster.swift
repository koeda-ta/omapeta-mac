import AppKit
import Carbon.HIToolbox

/// 前面のアプリに ⌘V を送る。
enum Paster {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// 許可がなければ、システム設定へ案内するダイアログを出す。
    static func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    static func pressCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: isDown)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }
}
