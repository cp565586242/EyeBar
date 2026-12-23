import AppKit

/// 屏幕正中间的 ⌘Tab 切换面板：
/// 与系统自带的应用切换器位置一致（四角圆角、居中、浮在所有窗口之上），
/// 面板内容复用 `SwitcherListView`，排列方式由设置里的“中间排列方式”决定。
final class CenterSwitcherPanel {
    private let panel: NSPanel
    private let backgroundView = NSView()
    let listView = SwitcherListView()

    var onSelectApp: ((AppListProvider.RunningApp) -> Void)? {
        didSet { listView.onSelectApp = onSelectApp }
    }

    var isVisible: Bool { panel.isVisible }

    init() {
        panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = false
        panel.isExcludedFromWindowsMenu = true

        backgroundView.wantsLayer = true
        backgroundView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        backgroundView.layer?.cornerRadius = 18
        backgroundView.layer?.cornerCurve = .continuous
        backgroundView.layer?.borderWidth = 1
        backgroundView.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        panel.contentView = backgroundView

        listView.isHidden = true
        backgroundView.addSubview(listView)
    }

    // MARK: - 显示 / 隐藏

    /// 打开面板并显示应用列表
    func show(apps: [AppListProvider.RunningApp], layout: SwitcherLayout) {
        listView.setLayout(layout)
        let screen = NSScreen.screens.first ?? NSScreen.main
        let screenFrame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let padding = SwitcherMetrics.padding(for: layout)
        let maxWidth = max(200, screenFrame.width - 48 - padding * 2)
        let content = listView.contentSize(for: apps.count, maxWidth: maxWidth)
        let panelSize = NSSize(
            width: SwitcherMetrics.evenWidth(content.width + padding * 2),
            height: content.height + padding * 2
        )
        let target = NSRect(
            x: round(screenFrame.midX - panelSize.width / 2),
            y: round(screenFrame.midY - panelSize.height / 2),
            width: panelSize.width,
            height: panelSize.height
        )

        panel.setFrame(target, display: false)
        backgroundView.frame = NSRect(origin: .zero, size: target.size)
        listView.frame = NSRect(
            x: padding,
            y: padding,
            width: target.width - padding * 2,
            height: target.height - padding * 2
        )
        listView.availableWidth = target.width - padding * 2
        listView.updateApps(apps)
        listView.setExpanded(true)

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        listView.setExpanded(false)
        panel.alphaValue = 1
    }

    /// 排列方式变化后按新样式重排（面板已打开时立即生效）
    func applyLayout(_ layout: SwitcherLayout, apps: [AppListProvider.RunningApp]) {
        guard panel.isVisible else { return }
        show(apps: apps, layout: layout)
    }

    // MARK: - 悬停

    /// 屏幕坐标 → 命中的条目下标
    func itemIndex(atScreenPoint point: NSPoint, current: Int?) -> Int? {
        guard panel.isVisible else { return nil }
        let inWindow = panel.convertPoint(fromScreen: point)
        let inContent = backgroundView.convert(inWindow, from: nil)
        return listView.itemIndex(at: inContent, current: current)
    }

    func setHoveredIndex(_ index: Int?) {
        listView.setHoveredIndex(index)
    }
}
