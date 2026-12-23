import AppKit

/// 提供与 Command+Tab 一致的“最近使用”应用顺序。
///
/// 说明：
/// - 系统没有公开 API 直接读取 Command+Tab 的排序，这里通过 NSWorkspace 的
///   “应用被激活”通知维护一份 MRU（最近使用优先）列表；
/// - 启动时结合当前屏幕可见窗口的前后顺序 + 上次保存的 MRU 列表做种子排序；
/// - 应用列表变化（启动/退出/激活）时通知外部刷新。
final class AppListProvider {
    struct RunningApp {
        let key: String
        let pid: pid_t
        let name: String
        let icon: NSImage
        let runningApp: NSRunningApplication
        /// 该应用在当前屏幕最前面的可见窗口（用于抓取预览图）
        let windowID: CGWindowID?
    }

    private struct VisibleWindow {
        let windowID: CGWindowID
        let bounds: CGRect
    }

    /// 面板最多显示的应用数量（与 ⌥数字 1–9 对应）
    static let maxSwitcherApps = 9

    var onChange: (() -> Void)?

    private let defaultsKey = "mru.applicationKeys"
    private let defaults: UserDefaults
    private var history: [String] = []
    private var observers: [NSObjectProtocol] = []
    private var saveWorkItem: DispatchWorkItem?
    private var iconCache: [String: NSImage] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.stringArray(forKey: defaultsKey) {
            history = saved
        }
        seedFromVisibleWindows()
        observeWorkspace()
    }

    // MARK: - 对外接口

    /// 当前可以切换的应用（按最近使用顺序，最多 9 个）。
    /// 所有正在运行的普通应用都会显示；其中有可见窗口的应用会带上窗口 ID，用于抓取预览图，
    /// 没有可见窗口的应用则卡片里只有应用图标。
    func currentApps() -> [RunningApp] {
        let allApps = regularApps()
        let windows = visibleWindows() ?? [:]
        var byKey: [String: NSRunningApplication] = [:]
        var discoveryOrder: [String] = []
        for app in allApps {
            let k = key(for: app)
            if byKey[k] == nil {
                byKey[k] = app
                discoveryOrder.append(k)
            }
        }

        var result: [RunningApp] = []
        var used = Set<String>()

        // 1) MRU 历史顺序
        for k in history {
            if let app = byKey[k], used.insert(k).inserted {
                result.append(makeRunningApp(app, windowID: windows[app.processIdentifier]?.windowID))
            }
        }

        // 2) 其余应用（按启动时间倒序兜底）
        let remaining = discoveryOrder
            .filter { !used.contains($0) }
            .compactMap { byKey[$0] }
            .sorted { ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast) }
        for app in remaining {
            result.append(makeRunningApp(app, windowID: windows[app.processIdentifier]?.windowID))
        }
        return Array(result.prefix(Self.maxSwitcherApps))
    }

    /// 当前屏幕上可见的普通应用窗口：每个进程取最前面的一个窗口（仅用于抓取预览图，不再用于过滤应用）
    private func visibleWindows() -> [pid_t: VisibleWindow]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let myPid = ProcessInfo.processInfo.processIdentifier
        var result: [pid_t: VisibleWindow] = [:]
        for window in list {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != myPid,
                  let windowNumber = (window[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let boundsDict = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.width >= 60, rect.height >= 40,
                  let alpha = window[kCGWindowAlpha as String] as? Double, alpha > 0.01
            else { continue }
            // CGWindowListCopyWindowInfo 按从前到后的顺序返回，每个进程保留第一个（最前面的）窗口
            if result[pid] == nil {
                result[pid] = VisibleWindow(windowID: windowNumber, bounds: rect)
            }
        }
        return result
    }

    func flush() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        saveNow()
    }

    // MARK: - 数据构建

    private func regularApps() -> [NSRunningApplication] {
        let myPid = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
                && !$0.isTerminated
                && $0.processIdentifier != myPid
        }
    }

    private func key(for app: NSRunningApplication) -> String {
        if let bundleID = app.bundleIdentifier, !bundleID.isEmpty {
            return "bundle:" + bundleID
        }
        return "pid:\(app.processIdentifier):\(app.localizedName ?? "")"
    }

    private func makeRunningApp(_ app: NSRunningApplication, windowID: CGWindowID? = nil) -> RunningApp {
        let name = app.localizedName
            ?? app.bundleURL?.deletingPathExtension().lastPathComponent
            ?? "应用"

        let icon: NSImage
        if let url = app.bundleURL {
            if let cached = iconCache[url.path] {
                icon = cached
            } else {
                let loaded = NSWorkspace.shared.icon(forFile: url.path)
                iconCache[url.path] = loaded
                icon = loaded
            }
        } else if let appIcon = app.icon {
            icon = appIcon
        } else {
            icon = NSImage(named: NSImage.applicationIconName) ?? NSImage()
        }

        return RunningApp(
            key: key(for: app),
            pid: app.processIdentifier,
            name: name,
            icon: icon,
            runningApp: app,
            windowID: windowID
        )
    }

    // MARK: - 初始化排序

    private func seedFromVisibleWindows() {
        let apps = regularApps()
        var byPid: [pid_t: NSRunningApplication] = [:]
        var aliveKeys = Set<String>()
        for app in apps {
            byPid[app.processIdentifier] = app
            aliveKeys.insert(key(for: app))
        }

        // 当前空间内可见窗口的前后顺序（最前面的应用在最前）
        var visibleKeys: [String] = []
        let myPid = ProcessInfo.processInfo.processIdentifier
        if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
            for window in list {
                guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                      let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != myPid,
                      let boundsDict = window[kCGWindowBounds as String] as? [String: Any],
                      let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                      rect.width >= 100, rect.height >= 80,
                      let alpha = window[kCGWindowAlpha as String] as? Double, alpha > 0.01,
                      let app = byPid[pid]
                else { continue }
                let k = key(for: app)
                if !visibleKeys.contains(k) { visibleKeys.append(k) }
            }
        }

        var newHistory = visibleKeys
        // 已保存的 MRU 历史
        for k in history where aliveKeys.contains(k) && !newHistory.contains(k) {
            newHistory.append(k)
        }
        // 其余仍在运行的应用按启动时间倒序补齐
        let rest = apps
            .map { key(for: $0) }
            .filter { aliveKeys.contains($0) && !newHistory.contains($0) }
        let restApps = rest.compactMap { k in apps.first { key(for: $0) == k } }
            .sorted { ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast) }
        for app in restApps {
            let k = key(for: app)
            if !newHistory.contains(k) { newHistory.append(k) }
        }

        history = newHistory
        saveNow()
    }

    // MARK: - 监听系统事件

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        let myPid = ProcessInfo.processInfo.processIdentifier

        // 哪个应用成为前台 → 移到 MRU 最前
        observers.append(nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular,
                  app.processIdentifier != myPid
            else { return }
            self.promote(app)
        })

        // 新应用启动
        observers.append(nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular,
                  app.processIdentifier != myPid
            else { return }
            self.notifyChange()
        })

        // 应用退出 → 从历史中清理
        observers.append(nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            let k = self.key(for: app)
            if let index = self.history.firstIndex(of: k) {
                self.history.remove(at: index)
                self.scheduleSave()
            }
            self.notifyChange()
        })
    }

    private func promote(_ app: NSRunningApplication) {
        let k = key(for: app)
        history.removeAll { $0 == k }
        history.insert(k, at: 0)
        scheduleSave()
        notifyChange()
    }

    private func notifyChange() {
        onChange?()
    }

    // MARK: - 持久化

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func saveNow() {
        let aliveKeys = Set(regularApps().map { key(for: $0) })
        history = history.filter { aliveKeys.contains($0) }
        defaults.set(history, forKey: defaultsKey)
    }
}
