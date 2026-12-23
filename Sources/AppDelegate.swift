import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var barController: BarController?
    private var statusItem: NSStatusItem?
    private var toggleItem: NSMenuItem?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if terminateIfAlreadyRunning() { return }

        // 首次启动默认开启登录自启；之后尊重用户在设置里的选择
        LoginItem.enableOnFirstLaunchIfNeeded()

        barController = BarController()
        setupStatusItem()

        // 仅用于开发截图/测试：启动时直接打开设置窗口
        if ProcessInfo.processInfo.environment["EYEBAR_DEBUG_OPEN_SETTINGS"] != nil {
            openSettings(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        barController?.shutdown()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    /// 避免重复启动多个浮框实例
    private func terminateIfAlreadyRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let selfPid = ProcessInfo.processInfo.processIdentifier
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != selfPid }
        if !others.isEmpty {
            NSApp.terminate(nil)
            return true
        }
        return false
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "eye.fill", accessibilityDescription: "EyeBar")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "EyeBar"
        }

        let menu = NSMenu()
        let toggle = NSMenuItem(title: "隐藏浮框", action: #selector(toggleVisibility(_:)), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)
        toggleItem = toggle

        let refresh = NSMenuItem(title: "刷新应用列表", action: #selector(refreshApps(_:)), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出 EyeBar", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
    }

    @objc private func toggleVisibility(_ sender: Any?) {
        guard let barController else { return }
        let newVisible = !barController.isVisible
        barController.setVisible(newVisible)
        toggleItem?.title = newVisible ? "隐藏浮框" : "显示浮框"
    }

    @objc private func refreshApps(_ sender: Any?) {
        barController?.refreshAppList()
    }

    @objc private func openSettings(_ sender: Any?) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        settingsWindowController?.show()
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }
}
