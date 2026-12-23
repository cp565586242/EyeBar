import AppKit
import Carbon

/// 把剪贴板历史写回系统剪贴板后，向当前前台应用模拟按下 ⌘V 完成粘贴。
/// 模拟按键需要「辅助功能」权限；未授权时只复制不粘贴。
enum ClipboardPaster {
    /// 向前台应用模拟 ⌘V；返回是否成功发出按键
    @discardableResult
    static func paste() -> Bool {
        guard CommandTabInterceptor.isTrusted else { return false }

        let source = CGEventSource(stateID: .hidSystemState)
        let vKeyCode: CGKeyCode = 0x09
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        else { return false }

        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
