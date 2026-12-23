import AppKit
import ServiceManagement

/// 应用列表的排列方式
enum SwitcherLayout: String, CaseIterable {
    /// 横向：一排预览卡片
    case horizontal
    /// 纵向：每行一个预览缩略图（左上角序号 + 居中图标）+ 应用名称
    case vertical

    var displayName: String {
        switch self {
        case .horizontal: return "横向"
        case .vertical: return "纵向"
        }
    }
}

/// 顶部浮框展开后显示的内容
enum TopContent: String, CaseIterable {
    /// 后台应用列表（预览卡片 / 纵向列表）
    case apps
    /// 剪贴板历史
    case clipboard

    var displayName: String {
        switch self {
        case .apps: return "后台应用"
        case .clipboard: return "剪贴板"
        }
    }
}

/// 通用偏好开关（持久化到 UserDefaults，修改后立即通知界面刷新）
final class AppSettings {
    static let didChange = Notification.Name("EyeBar.appSettingsDidChange")
    /// 设置页点「重新检查」时发出：重新尝试启动 ⌘Tab 拦截器（刚授权后无需重启应用）
    static let interceptorRecheck = Notification.Name("EyeBar.recheckCommandTabInterceptor")
    static let shared = AppSettings()

    private enum Key {
        static let takeOverCommandTab = "switcher.takeOverCommandTab"
        static let topLayout = "switcher.topLayout"
        static let centerLayout = "switcher.centerLayout"
        static let topContent = "switcher.topContent"
    }

    private let defaults: UserDefaults

    /// 是否用事件拦截接管 ⌘Tab（默认开启；需要辅助功能权限，未授权时自动回退为 ⌥Tab）
    var takeOverCommandTab: Bool {
        didSet {
            guard takeOverCommandTab != oldValue else { return }
            defaults.set(takeOverCommandTab, forKey: Key.takeOverCommandTab)
            notifyChange()
        }
    }

    /// 顶部浮框（鼠标悬停 / ⌥Tab 展开）的排列方式，默认横向
    var topLayout: SwitcherLayout {
        didSet {
            guard topLayout != oldValue else { return }
            defaults.set(topLayout.rawValue, forKey: Key.topLayout)
            notifyChange()
        }
    }

    /// 屏幕正中间 ⌘Tab 面板的排列方式，默认横向
    var centerLayout: SwitcherLayout {
        didSet {
            guard centerLayout != oldValue else { return }
            defaults.set(centerLayout.rawValue, forKey: Key.centerLayout)
            notifyChange()
        }
    }

    /// 顶部浮框展开后显示后台应用还是剪贴板历史，默认剪贴板
    var topContent: TopContent {
        didSet {
            guard topContent != oldValue else { return }
            defaults.set(topContent.rawValue, forKey: Key.topContent)
            notifyChange()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.takeOverCommandTab = defaults.object(forKey: Key.takeOverCommandTab) as? Bool ?? true
        self.topLayout = defaults.string(forKey: Key.topLayout).flatMap { SwitcherLayout(rawValue: $0) } ?? .horizontal
        self.centerLayout = defaults.string(forKey: Key.centerLayout).flatMap { SwitcherLayout(rawValue: $0) } ?? .horizontal
        self.topContent = defaults.string(forKey: Key.topContent).flatMap { TopContent(rawValue: $0) } ?? .clipboard
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

/// 登录时自动启动（macOS 13+ 的 SMAppService，状态以系统为准）
enum LoginItem {
    private static let defaults = UserDefaults.standard
    private static let initializedKey = "loginItem.initialized"

    /// 登录项设置结果
    enum Result {
        case success
        /// 系统要求用户在“系统设置 → 通用 → 登录项与扩展”里手动允许
        case requiresApproval
        /// 注册失败，附带系统错误描述
        case failed(String)
    }

    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// 只有安装在 /Applications 时才注册登录项（从构建目录直接运行时注册没有意义）
    static var isInstalledInApplications: Bool {
        Bundle.main.bundleURL.path.hasPrefix("/Applications/")
    }

    /// 首次启动时默认开启登录自启；之后尊重用户在设置里或系统设置里的选择
    static func enableOnFirstLaunchIfNeeded() {
        guard !defaults.bool(forKey: initializedKey) else { return }
        defaults.set(true, forKey: initializedKey)
        guard isInstalledInApplications else {
            log("首次启动：未安装在 /Applications，跳过登录项注册")
            return
        }
        let status = SMAppService.mainApp.status
        log("首次启动：当前登录项状态=\(describe(status))")
        // 从未注册过是 .notRegistered 或 .notFound，两者都要尝试注册
        guard status == .notRegistered || status == .notFound else { return }
        let result = setEnabled(true)
        log("首次启动：注册结果=\(describe(result))，注册后状态=\(describe(SMAppService.mainApp.status))")
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Result {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            let status = SMAppService.mainApp.status
            log("\(enabled ? "注册" : "取消注册")登录项成功，当前状态=\(describe(status))")
            if enabled && status == .requiresApproval { return .requiresApproval }
            return .success
        } catch {
            let nsError = error as NSError
            let message = "\(nsError.localizedDescription)（\(nsError.domain) \(nsError.code)）"
            log("\(enabled ? "注册" : "取消注册")登录项失败：\(message)")
            return .failed(nsError.localizedDescription)
        }
    }

    // MARK: - 诊断日志

    /// 仅在 EYEBAR_DEBUG 下记录：写 stderr，并追加到 ~/Library/Application Support/EyeBar/loginitem.log
    private static func log(_ message: String) {
        guard ProcessInfo.processInfo.environment["EYEBAR_DEBUG"] != nil else { return }
        let line = "[EyeBar] 登录项：\(message)\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("EyeBar", isDirectory: true) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("loginitem.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }

    private static func describe(_ status: SMAppService.Status) -> String {
        switch status {
        case .notRegistered: return "未注册"
        case .enabled: return "已启用"
        case .requiresApproval: return "需要用户批准"
        case .notFound: return "未找到"
        @unknown default: return "未知(\(status.rawValue))"
        }
    }

    private static func describe(_ result: Result) -> String {
        switch result {
        case .success: return "成功"
        case .requiresApproval: return "需要用户批准"
        case .failed(let message): return "失败(\(message))"
        }
    }
}
