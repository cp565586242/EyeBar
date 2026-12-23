import AppKit

/// 顶部居中的黑色浮框窗口：
/// - 无边框、透明背景
/// - 不激活应用（点击图标不会抢走当前应用焦点）
/// - 在所有空间 / 全屏应用上方显示
final class BarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isOpaque = false
        backgroundColor = .clear
        // 关闭窗口阴影：贴顶时系统阴影会在窗口顶部露出 1pt 灰色亮线，破坏纯黑贴顶效果
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isMovable = false
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = false
        isExcludedFromWindowsMenu = true
    }
}
