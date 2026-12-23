import AppKit

/// 切换前台应用。
/// macOS 14+ 更推荐使用 NSWorkspace.openApplication(configuration.activates = true)，
/// 旧系统回退到 NSRunningApplication.activate。
enum AppActivator {
    static func activate(_ app: NSRunningApplication) {
        if app.isHidden {
            app.unhide()
        }

        if #available(macOS 14.0, *), let url = app.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                if error != nil {
                    DispatchQueue.main.async {
                        legacyActivate(app)
                    }
                }
            }
        } else {
            legacyActivate(app)
        }
    }

    private static func legacyActivate(_ app: NSRunningApplication) {
        _ = app.activate(options: [.activateAllWindows])
    }
}
