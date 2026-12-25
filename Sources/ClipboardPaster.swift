import AppKit
import Carbon

/// 把剪贴板历史写回系统剪贴板后，向当前前台应用模拟按下 ⌘V 完成粘贴。
/// 模拟按键需要「辅助功能」权限；未授权时只复制不粘贴。
enum ClipboardPaster {
    /// 向前台应用模拟 ⌘V；返回是否成功发出按键
    @discardableResult
    static func paste() -> Bool {
        // 发送合成事件需要辅助功能（或系统授予的事件发送权限）；未授权时不发送，避免静默失败
        guard CommandTabInterceptor.isTrusted || CGPreflightPostEventAccess() else { return false }

        // 使用会话级事件源（与常见剪贴板工具一致）：相比 .hidSystemState，
        // 微信等自定义输入控件也能稳定响应；抑制间隔内允许本地鼠标与系统事件通过
        let source = CGEventSource(stateID: .combinedSessionState)
        source?.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateSuppressionInterval
        )
        let vKeyCode: CGKeyCode = 0x09
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        else { return false }

        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        // 按下与抬起之间留一点间隔：部分应用（如微信输入框）会忽略同一时刻到达的按键对；
        // 异步发送抬起，避免在主线程 sleep 阻塞
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            up.post(tap: .cghidEventTap)
        }
        return true
    }
}
