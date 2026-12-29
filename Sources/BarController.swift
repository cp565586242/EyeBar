import AppKit
import Carbon
import QuartzCore

/// 浮框控制器：负责定位、时钟、鼠标悬停展开 / 收起、点击切换应用
final class BarController {
    private let panel = BarPanel()
    private let content = BarContentView()
    /// ⌘Tab 用的屏幕正中间切换面板
    private let centerPanel = CenterSwitcherPanel()
    private let provider = AppListProvider()
    private let clipboard = ClipboardStore()
    private let settings = DisplaySettings.shared
    private let appSettings = AppSettings.shared

    private var apps: [AppListProvider.RunningApp] = []
    private var isExpanded = false
    private var isBarVisible = true
    private var hoveredIndex: Int?

    /// 点击应用后鼠标可能仍停留在收起后的浮框里，等鼠标离开后才允许再次展开
    private var suppressUntilMouseExit = false

    /// 鼠标移出展开区域后的起始时间；连续离开超过宽限时间才真正收起，避免边界抖动
    private var outsideSince: CFTimeInterval?
    private let collapseGrace: CFTimeInterval = 0.2

    private var collapsedFrame: NSRect = .zero
    private var expandedFrame: NSRect = .zero

    /// 浮框的固定锚点（顶部中点）：整个动画过程中保持严格不变，避免内容闪动
    private var anchorCenterX: CGFloat = 0
    private var anchorTopY: CGFloat = 0

    private var mouseTimer: Timer?
    private var clockTimer: Timer?
    private var frameTimer: Timer?
    private var frameAnimation: FrameAnimation?
    /// 上一次轮询到的鼠标位置（用于判断鼠标是否真的移动过，避免覆盖键盘选择）
    private var lastPolledMouse: NSPoint?
    /// 上一次检查 ⌘Tab 事件拦截健康状态的时间
    private var lastTapHealthCheck: CFTimeInterval = 0
    /// 上一次看到的剪贴板条目版本（区分「捕获到新条目」与「仅切换分类」）
    private var seenClipboardRevision = -1

    /// 切换面板出现的位置
    private enum SwitcherTarget {
        /// 顶部浮框（⌥Tab、鼠标悬停）
        case top
        /// 屏幕正中间（⌘Tab）
        case center
    }

    /// 通过全局快捷键打开的应用切换会话
    private struct KeyboardSession {
        let apps: [AppListProvider.RunningApp]
        /// 顶部浮框处于剪贴板模式时，条目为剪贴板历史（此时 apps 为空）
        var clipboardItems: [ClipboardItem]?
        var selectedIndex: Int
        let requiredFlags: CGEventFlags
        let usesModifierRelease: Bool
        let startedAt: CFTimeInterval
        let target: SwitcherTarget
        /// 本次会话临时数字键使用的修饰键（切换分类后重新注册用）
        let digitModifiers: UInt32

        var isClipboard: Bool { clipboardItems != nil }
        var count: Int { clipboardItems?.count ?? apps.count }
    }
    private var keyboardSession: KeyboardSession?
    private var keyboardReleaseTimer: Timer?
    private var temporaryHotKeyIDs: [UInt32] = []
    private var didRequestAccessibilityPermission = false
    /// 鼠标悬停展开面板期间注册的数字键 1–9（直接按数字切换对应条目；收起时注销）
    private var hoverDigitHotKeyIDs: [UInt32] = []
    /// 已经触发动作、但对应按键还没松开的临时热键（数字键 / ESC）：保持注册直到收到抬起事件，
    /// 避免在 Carbon 热键回调里同步注销后，按键（按下 / 连发 / 抬起）漏给前台应用（如在聊天框里打出数字）
    private struct LingeringHotKey {
        let keyCode: UInt32
        var deadline: CFTimeInterval
    }
    private var lingeringHotKeys: [UInt32: LingeringHotKey] = [:]
    private var lingeringHotKeyTimer: Timer?
    /// 带修饰键的数字热键触发后，额外注册同键、修饰键为真子集（含无修饰）的「吞键」临时热键：
    /// 用户只要先松开部分修饰键、数字仍按住，后续自动连发无论带哪种剩余修饰键都会被它继续吞掉
    private var digitSwallowCompanions: [UInt32: [UInt32]] = [:]  // 主热键 ID -> 吞键辅助 ID 列表
    private var digitSwallowMainIDs: [UInt32: UInt32] = [:]       // 吞键辅助 ID -> 主热键 ID
    /// 收不到抬起事件（例如焦点变化 / 系统吞掉）时的兜底检查间隔；到期仍按住实体键会继续续期
    private static let lingeringHotKeyTimeout: CFTimeInterval = 1.5
    /// 剪贴板选中后延迟粘贴的代际：再次选择条目 / 切换应用时自增，旧的重试链随之作废
    private var clipboardPasteGeneration = 0
    private var debugHoldKeyboardSession = false
    private static let digitKeyCodes: [UInt32] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]

    /// 顶部浮框当前展开内容对应的条目数量（剪贴板模式取剪贴板历史条数）
    private var topItemCount: Int {
        appSettings.topContent == .clipboard ? clipboard.visibleItems.count : apps.count
    }

    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []

    private struct FrameAnimation {
        enum Curve {
            case expand   // 减速展开：无回弹，避免面板整体晃动
            case collapse // 平滑收起
        }

        let from: NSRect
        let to: NSRect
        let start: CFTimeInterval
        let duration: CFTimeInterval
        let curve: Curve
        let completion: (() -> Void)?
    }

    var isVisible: Bool { isBarVisible }

    private let debugEnabled = ProcessInfo.processInfo.environment["EYEBAR_DEBUG"] != nil
    private let debugHoldExpanded = ProcessInfo.processInfo.environment["EYEBAR_DEBUG_HOLD_EXPANDED"] != nil
    private let debugHoverIndex: Int? = ProcessInfo.processInfo.environment["EYEBAR_DEBUG_HOVER"].flatMap { Int($0) }
    private let debugSwitcherTestMode: String? = ProcessInfo.processInfo.environment["EYEBAR_DEBUG_SWITCHER_TEST"]
    /// 仅用于开发测试：启动时不弹出辅助功能授权提示（调试副本用，避免污染授权列表）
    private let debugSkipPermissionPrompt = ProcessInfo.processInfo.environment["EYEBAR_DEBUG_SKIP_PERMISSION_PROMPT"] != nil

    private func dbg(_ message: @autoclosure () -> String) {
        guard debugEnabled else { return }
        FileHandle.standardError.write(Data(("[EyeBar] " + message() + "\n").utf8))
    }

    init() {
        panel.contentView = content
        content.onSelectApp = { [weak self] app in
            self?.select(app)
        }
        content.onSelectClipboardItem = { [weak self] item in
            self?.selectClipboardItem(item)
        }
        // 点顶部分类栏：切换过滤条件（会触发 clipboard.onChange 重新渲染面板）
        content.onSelectClipboardCategory = { [weak self] category in
            guard let self else { return }
            // 键盘会话里的条目列表已固定：先结束会话（面板保持展开），再按新分类重建
            if self.keyboardSession?.isClipboard == true {
                self.endKeyboardSession()
            }
            self.clipboard.filter = category
        }
        centerPanel.onSelectApp = { [weak self] app in
            self?.select(app, target: .center)
        }
        provider.onChange = { [weak self] in
            self?.appsDidChange()
        }
        clipboard.onChange = { [weak self] in
            self?.clipboardDidChange()
        }

        content.applyDisplay(mode: settings.mode)
        content.applyBackgroundOpacity(settings.backgroundOpacity)
        updateClock()
        rebuildFrames()
        panel.setFrame(collapsedFrame, display: false)
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()

        setupObservers()
        setupHotKeys()
        setupCommandTabInterceptor()
        startClock()
        startMouseTracking()

        panel.orderFrontRegardless()
        panel.invalidateShadow()
        content.setAnimating(true)

        if let mode = debugSwitcherTestMode {
            scheduleDebugSwitcherTest(mode: mode)
        }
        // 仅用于开发截图：启动 5 秒后把分类切到指定值（合成鼠标点击不可靠，改用代码触发）
        if let raw = ProcessInfo.processInfo.environment["EYEBAR_DEBUG_CLIP_CATEGORY"],
           let category = ClipboardCategory(rawValue: raw) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                self?.clipboard.filter = category
            }
        }
    }

    // MARK: - 对外控制

    func setVisible(_ visible: Bool) {
        guard visible != isBarVisible else { return }
        isBarVisible = visible

        if visible {
            rebuildFrames()
            panel.setFrame(collapsedFrame, display: true)
            panel.orderFrontRegardless()
            panel.invalidateShadow()
            updateClock()
            content.setAnimating(true)
        } else {
            resetExpandedState()
            content.setAnimating(false)
            panel.orderOut(nil)
        }
        reconfigureCommandTabInterceptor()
    }

    func refreshAppList() {
        reloadAppsIfNeeded(force: true)
    }

    func shutdown() {
        mouseTimer?.invalidate()
        clockTimer?.invalidate()
        frameTimer?.invalidate()
        endKeyboardSession()
        unregisterHoverDigitHotKeys()
        CommandTabInterceptor.shared.stop()
        HotKeyManager.shared.unregister(action: .appSwitcher)
        content.setAnimating(false)
        clipboard.stop()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        provider.flush()
    }

    // MARK: - 初始化

    private func setupObservers() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenParametersChanged()
        })
        observers.append(nc.addObserver(forName: Notification.Name.NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.updateClock()
        })
        observers.append(nc.addObserver(forName: Notification.Name.NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.updateClock()
        })
        observers.append(nc.addObserver(forName: DisplaySettings.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.displaySettingsChanged()
        })
        observers.append(nc.addObserver(forName: HotKeySettings.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.reconfigureHotKeys()
        })
        observers.append(nc.addObserver(forName: AppSettings.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.appSettingsChanged()
        })
        observers.append(nc.addObserver(forName: AppSettings.interceptorRecheck, object: nil, queue: .main) { [weak self] _ in
            self?.reconfigureCommandTabInterceptor()
        })

        let wc = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(wc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.updateClock()
            self?.screenParametersChanged()
            self?.restoreHotKeysAfterWake()
        })
    }

    // MARK: - 全局快捷键

    private func setupHotKeys() {
        reconfigureHotKeys()
    }

    private func reconfigureHotKeys() {
        let handler: (Bool) -> Void = { [weak self] pressed in
            self?.switcherHotKeyEvent(pressed: pressed)
        }
        HotKeyManager.shared.reconfigure(handlers: [.appSwitcher: handler])
    }

    // MARK: - 接管 ⌘Tab（事件拦截）

    private func setupCommandTabInterceptor() {
        let interceptor = CommandTabInterceptor.shared
        interceptor.shouldIntercept = { [weak self] _ in
            guard let self else { return false }
            // 录制快捷键期间放行，避免 ⌘Tab 被吞掉而录不到
            guard !HotKeyManager.shared.isSuspended else { return false }
            return self.isBarVisible && self.appSettings.takeOverCommandTab
        }
        interceptor.onTabPressed = { [weak self] reverse in
            self?.commandTabPressed(reverse: reverse)
        }
        interceptor.onTabReleased = {}
        reconfigureCommandTabInterceptor()
    }

    /// 按当前开关与权限状态启动 / 停止 ⌘Tab 拦截器
    private func reconfigureCommandTabInterceptor() {
        let interceptor = CommandTabInterceptor.shared
        guard appSettings.takeOverCommandTab, isBarVisible else {
            interceptor.stop()
            return
        }
        guard CommandTabInterceptor.isTrusted else {
            interceptor.stop()
            if !didRequestAccessibilityPermission, !debugSkipPermissionPrompt {
                didRequestAccessibilityPermission = true
                dbg("command tab: 请求辅助功能权限")
                CommandTabInterceptor.requestPermission()
            }
            return
        }
        interceptor.start()
    }

    /// 每 2 秒检查一次 ⌘Tab 事件拦截是否仍有效：睡眠/锁屏/会话切换后系统可能停用或失效 tap，
    /// 失效后不会再有任何回调，如果不主动检查，⌘Tab 就再也打不开切换面板
    private func checkCommandTabTapHealthIfNeeded() {
        let now = CACurrentMediaTime()
        guard now - lastTapHealthCheck >= 2 else { return }
        lastTapHealthCheck = now
        guard appSettings.takeOverCommandTab, CommandTabInterceptor.shared.isRunning else { return }
        CommandTabInterceptor.shared.ensureRunning()
    }

    /// 睡眠唤醒后重新注册全局热键并重新配置 ⌘Tab 拦截器（此前未启动 / 已停止的 tap 也会补启动），
    /// 随后立即检查 tap 健康状态，避免系统回收或权限变化后快捷键打不开
    private func restoreHotKeysAfterWake() {
        reconfigureHotKeys()
        reconfigureCommandTabInterceptor()
        lastTapHealthCheck = 0
        checkCommandTabTapHealthIfNeeded()
    }

    private func commandTabPressed(reverse: Bool) {
        if let session = keyboardSession, session.target == .center {
            if reverse {
                retreatKeyboardSelection()
            } else {
                advanceKeyboardSelection()
            }
            return
        }
        // 顶部面板正在切换时按 ⌘Tab：关掉顶部面板，改用屏幕正中间的面板
        if keyboardSession != nil { cancelKeyboardSwitcher() }
        beginCommandTabSwitcher()
    }

    private func beginCommandTabSwitcher() {
        guard isBarVisible else { return }
        let newApps = provider.currentApps()
        guard !newApps.isEmpty else { return }
        openSwitcherSession(
            apps: newApps,
            clipboardItems: nil,
            requiredFlags: [.maskCommand],
            usesModifierRelease: !debugHoldKeyboardSession,
            digitModifiers: UInt32(cmdKey),
            target: .center,
            logKey: "⌘Tab"
        )
    }

    // MARK: - 定位

    private func primaryScreen() -> NSScreen? {
        NSScreen.screens.first ?? NSScreen.main
    }

    /// 顶部留白：普通屏幕完全紧贴屏幕顶部；带刘海屏幕则下移到刘海/菜单栏下方，避免被刘海遮挡
    private func topInset(for screen: NSScreen) -> CGFloat {
        if #available(macOS 12.0, *),
           screen.safeAreaInsets.top > 0 || screen.auxiliaryTopLeftArea != nil || screen.auxiliaryTopRightArea != nil {
            // 带刘海的屏幕：放到刘海 (菜单栏) 下方
            return max(screen.safeAreaInsets.top, screen.auxiliaryTopLeftArea?.height ?? 24) + 4
        }
        return 0
    }

    private func rebuildFrames() {
        guard let screen = primaryScreen() else { return }
        let screenFrame = screen.frame

        // 顶部中点锚点取整数值；配合偶数宽度 / 整数高度，窗口在动画每一帧都严格居中且顶部不动
        anchorCenterX = round(screenFrame.midX)
        anchorTopY = screenFrame.maxY - topInset(for: screen)

        let collapsedW = BarContentView.collapsedWidth(for: settings.mode, showSeconds: settings.showSeconds)
        let collapsedH = BarContentView.Metrics.collapsedHeight
        collapsedFrame = NSRect(
            x: anchorCenterX - collapsedW / 2,
            y: anchorTopY - collapsedH,
            width: collapsedW,
            height: collapsedH
        )

        // 展开尺寸按当前展开内容计算：应用模式看“顶部排列方式”，剪贴板模式是固定宽度列表
        let maxWidth = screenFrame.width - 48
        let expandedW: CGFloat
        let expandedH: CGFloat

        switch appSettings.topContent {
        case .clipboard:
            let padding = ClipboardMetrics.padding
            let idealWidth = ClipboardMetrics.listWidth + padding * 2
            let rawW = min(max(idealWidth, collapsedW), maxWidth)
            expandedW = max(collapsedW, ClipboardMetrics.evenWidth(rawW))
            expandedH = BarContentView.Metrics.clipboardExpandedHeight(for: clipboard.visibleItems)
        case .apps:
            let layout = appSettings.topLayout
            let padding = SwitcherMetrics.padding(for: layout)
            let count = max(apps.count, 1)
            let contentWidth: CGFloat
            switch layout {
            case .horizontal:
                contentWidth = CGFloat(count) * SwitcherMetrics.cellWidth
            case .vertical:
                contentWidth = SwitcherMetrics.verticalListWidth
            }
            let idealWidth = contentWidth + padding * 2
            let rawW = min(max(idealWidth, collapsedW), maxWidth)
            expandedW = max(collapsedW, SwitcherMetrics.evenWidth(rawW))
            content.iconRowWidth = max(0, expandedW - padding * 2)
            expandedH = BarContentView.Metrics.expandedHeight(for: layout, count: count)
        }

        expandedFrame = NSRect(
            x: anchorCenterX - expandedW / 2,
            y: anchorTopY - expandedH,
            width: expandedW,
            height: expandedH
        )
    }

    private func displaySettingsChanged() {
        rebuildFrames()
        content.applyDisplay(mode: settings.mode)
        content.applyBackgroundOpacity(settings.backgroundOpacity)
        content.setAnimating(isBarVisible)
        content.needsLayout = true
        content.layoutSubtreeIfNeeded()
        updateClock()

        let target = isExpanded ? expandedFrame : collapsedFrame
        if !panel.frame.equalTo(target) {
            animateFrame(to: target, duration: 0.22, curve: .expand)
        }
    }

    /// 接管开关 / 排列方式 / 展开内容变化
    private func appSettingsChanged() {
        reconfigureCommandTabInterceptor()
        rebuildFrames()

        if isExpanded {
            applyTopContent()
            if !panel.frame.equalTo(expandedFrame) {
                animateFrame(to: expandedFrame, duration: 0.22, curve: .expand)
            }
        }
        if keyboardSession?.target == .center {
            let selected = keyboardSession?.selectedIndex
            centerPanel.applyLayout(appSettings.centerLayout, apps: apps)
            applySelection(selected)
        }
    }

    /// 把当前设置（后台应用 / 剪贴板）对应的数据与样式应用到顶部浮框
    private func applyTopContent() {
        switch appSettings.topContent {
        case .apps:
            content.applyLayout(appSettings.topLayout, apps: apps)
        case .clipboard:
            content.updateClipboardItems(clipboard.visibleItems, category: clipboard.filter)
        }
        content.applyContent(appSettings.topContent)
        hoveredIndex = nil
        content.setHoveredIndex(nil)
    }

    private func screenParametersChanged() {
        frameAnimation = nil
        stopFrameTimer()
        rebuildFrames()
        panel.setFrame(isExpanded ? expandedFrame : collapsedFrame, display: true)
        panel.invalidateShadow()
        if keyboardSession?.target == .center {
            centerPanel.applyLayout(appSettings.centerLayout, apps: apps)
        }
    }

    // MARK: - 时钟

    private static let minutesFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let secondsFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private func updateClock() {
        guard settings.mode == .time else { return }
        let formatter = settings.showSeconds ? Self.secondsFormatter : Self.minutesFormatter
        let text = formatter.string(from: Date())
        if content.clockLabel.stringValue != text {
            content.clockLabel.stringValue = text
        }
    }

    private func startClock() {
        updateClock()
        let now = Date()
        let delay = 1.0 - now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1.0) + 0.005

        let first = Timer(timeInterval: max(0.05, delay), repeats: false) { [weak self] _ in
            self?.updateClock()
            self?.startRepeatingClockTimer()
        }
        RunLoop.main.add(first, forMode: .common)
        clockTimer = first
    }

    private func startRepeatingClockTimer() {
        clockTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.updateClock()
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        clockTimer = timer
    }

    // MARK: - 鼠标悬停轮询

    /// 浮框紧贴屏幕顶部时，鼠标顶到屏幕最上沿的坐标正好等于 `screen.maxY`，
    /// 而 `NSRect.contains` 不包含上边界，这里用四边闭合判断，避免贴顶时无法触发或误收起。
    private static func containsInclusive(_ rect: NSRect, _ point: NSPoint) -> Bool {
        point.x >= rect.minX && point.x <= rect.maxX && point.y >= rect.minY && point.y <= rect.maxY
    }

    private func startMouseTracking() {
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.pollMouse()
        }
        timer.tolerance = 0.012
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer
    }

    private func pollMouse() {
        guard isBarVisible else { return }
        checkCommandTabTapHealthIfNeeded()
        let mouse = NSEvent.mouseLocation
        let mouseMoved = mouse != lastPolledMouse
        lastPolledMouse = mouse

        // ⌘Tab 居中面板会话：鼠标在面板里移动时跟随高亮（鼠标不动时不覆盖键盘选择）
        if let session = keyboardSession, session.target == .center {
            guard mouseMoved else { return }
            if let index = centerPanel.itemIndex(atScreenPoint: mouse, current: hoveredIndex),
               index != hoveredIndex {
                applySelection(index, updateSession: true)
                dbg("center hover index=\(index)")
            }
            return
        }

        // 顶部浮框的快捷键会话期间由键盘控制选择与收起，鼠标轮询不参与
        guard keyboardSession == nil else { return }

        // 仅用于开发调试截图：强制保持展开 / 指定高亮图标
        if debugHoldExpanded {
            if !isExpanded {
                expand()
            } else if let idx = debugHoverIndex, idx != hoveredIndex, idx >= 0, idx < topItemCount {
                hoveredIndex = idx
                content.setHoveredIndex(idx)
            }
            return
        }
        let now = CACurrentMediaTime()

        if isExpanded {
            // 关键：用展开后的最终区域判断，而不是动画中不断变化的 window.frame，
            // 否则面板还没长到最终大小时鼠标正常移动就会被误判为“移出”，导致展开/收起反复抖动
            if Self.containsInclusive(expandedFrame, mouse) {
                outsideSince = nil
            } else {
                if outsideSince == nil {
                    outsideSince = now
                    dbg("mouse left expanded area: mouse=\(mouse)")
                }
                guard let since = outsideSince, now - since >= collapseGrace else { return }
                outsideSince = nil
                dbg("collapse after grace")
                collapse()
                return
            }

            // 等尺寸动画结束后再更新图标高亮，避免展开过程中图标位置滑动造成闪烁
            guard frameAnimation == nil else { return }
            // NSEvent.mouseLocation 是屏幕坐标，必须先转成窗口坐标再转成内容视图坐标
            // （convert(_:from: nil) 的 from: nil 表示窗口坐标系，直接传屏幕坐标会算错位置）
            let point = content.convert(panel.convertPoint(fromScreen: mouse), from: nil)
            let index = content.iconIndex(at: point, current: hoveredIndex)
            if index != hoveredIndex {
                hoveredIndex = index
                content.setHoveredIndex(index)
                dbg("hover index=\(index.map(String.init) ?? "nil")")
            }
        } else {
            // 收起状态（包括收起动画中）用最终胶囊区域判断，避免收缩中的大窗口误触再次展开
            guard Self.containsInclusive(collapsedFrame, mouse) else {
                suppressUntilMouseExit = false
                return
            }
            if suppressUntilMouseExit { return }
            dbg("mouse inside collapsed: mouse=\(mouse)")
            expand()
        }
    }

    // MARK: - 快捷键应用切换（默认 ⌥Tab，逻辑类似系统 Cmd+Tab）

    private func switcherHotKeyEvent(pressed: Bool) {
        if pressed {
            // 残留的会话若面板已不在展开状态（异常状态），直接结束并重新打开，避免快捷键看起来没反应
            if let session = keyboardSession, session.target == .top, isExpanded {
                if session.isClipboard {
                    // 剪贴板面板：再按 Tab 在顶部分类之间循环切换
                    cycleClipboardCategory()
                } else {
                    advanceKeyboardSelection()
                }
            } else {
                // ⌘Tab 居中面板正在切换时按 ⌥Tab：关掉居中面板，改用顶部浮框
                if keyboardSession != nil { cancelKeyboardSwitcher() }
                beginKeyboardSwitcher()
            }
        } else if let session = keyboardSession, !session.usesModifierRelease {
            // 无修饰键的快捷键（F1–F20）：松开主键即确认
            commitKeyboardSelection()
        }
    }

    private func beginKeyboardSwitcher() {
        guard isBarVisible else { return }

        let config = HotKeySettings.shared.config(for: .appSwitcher)
        let requiredFlags = cgFlags(fromCarbonModifiers: config.modifiers)
        let usesModifierRelease = config.modifiers != 0 && !debugHoldKeyboardSession
        let digitModifiers = config.modifiers != 0 ? config.modifiers : UInt32(optionKey)

        // 顶部浮框处于剪贴板模式时，⌥Tab 打开的是剪贴板历史而不是应用列表
        if appSettings.topContent == .clipboard {
            // 每次用快捷键打开都从「全部」分类开始，不沿用上次会话切到的分类
            clipboard.resetFilterSilently()
            // 会话以当前列表为基准：之后仅当后台捕获到新条目（itemsRevision 变化）才同步进会话
            seenClipboardRevision = clipboard.itemsRevision
            // 剪贴板历史为空时也打开面板显示占位文案（与鼠标移入展开一致）；
            // 捕获是后台异步完成的，刚复制就按快捷键时条目到达后会自动同步进当前会话
            let items = clipboard.visibleItems
            openSwitcherSession(
                apps: [],
                clipboardItems: items,
                requiredFlags: requiredFlags,
                usesModifierRelease: usesModifierRelease,
                digitModifiers: digitModifiers,
                target: .top,
                logKey: displayString(for: config)
            )
            return
        }

        let newApps = provider.currentApps()
        guard !newApps.isEmpty else { return }
        openSwitcherSession(
            apps: newApps,
            clipboardItems: nil,
            requiredFlags: requiredFlags,
            usesModifierRelease: usesModifierRelease,
            digitModifiers: digitModifiers,
            target: .top,
            logKey: displayString(for: config)
        )
    }

    /// 打开一次键盘切换会话（顶部浮框 ⌥Tab 与屏幕正中间 ⌘Tab 共用）
    private func openSwitcherSession(
        apps newApps: [AppListProvider.RunningApp],
        clipboardItems: [ClipboardItem]?,
        requiredFlags: CGEventFlags,
        usesModifierRelease: Bool,
        digitModifiers: UInt32,
        target: SwitcherTarget,
        logKey: String
    ) {
        // 快捷键会话接管数字键：先注销鼠标悬停模式的普通数字键
        unregisterHoverDigitHotKeys()

        if !newApps.isEmpty { apps = newApps }
        hoveredIndex = nil

        switch target {
        case .top:
            centerPanel.hide()
            outsideSince = nil
            if !isExpanded { isExpanded = true }
            rebuildFrames()
            applyTopContent()
            content.setExpanded(true)
            animateFrame(to: expandedFrame, duration: 0.30, curve: .expand)
        case .center:
            // 顶部浮框若处于展开状态先收起，避免两个面板同时显示
            if isExpanded { collapse() }
            centerPanel.show(apps: apps, layout: appSettings.centerLayout)
        }

        let sessionApps = target == .center ? apps : newApps
        let count = clipboardItems?.count ?? sessionApps.count
        // ⌘Tab 接管面板默认选中第 2 个应用：第 1 个通常是当前前台应用，与系统 ⌘Tab 一致，
        // 按下后直接松开即可切回上一个应用；顶部浮框的快捷键面板仍从第 1 个开始
        let initialIndex: Int
        if target == .center, clipboardItems == nil, count > 1 {
            initialIndex = 1
        } else {
            initialIndex = 0
        }
        keyboardSession = KeyboardSession(
            apps: sessionApps,
            clipboardItems: clipboardItems,
            selectedIndex: initialIndex,
            requiredFlags: requiredFlags,
            usesModifierRelease: usesModifierRelease,
            startedAt: CACurrentMediaTime(),
            target: target,
            digitModifiers: digitModifiers
        )
        // 默认选中第 1 个（⌘Tab 面板为第 2 个；列表为空时不高亮任何条目）
        applySelection(count > 0 ? initialIndex : nil)
        registerSwitcherTemporaryHotKeys(itemCount: count, modifiers: digitModifiers)
        if usesModifierRelease { startKeyboardReleaseTimer() }
        dbg("keyboard switcher open items=\(count) key=\(logKey) target=\(target) selected=\(count > 0 ? initialIndex : -1)")
    }

    /// 统一更新高亮（按当前会话所在面板路由）；updateSession 为 true 时同步键盘会话的选择下标
    private func applySelection(_ index: Int?, updateSession: Bool = false) {
        hoveredIndex = index
        if updateSession, let index { keyboardSession?.selectedIndex = index }
        switch keyboardSession?.target {
        case .center:
            centerPanel.setHoveredIndex(index)
        case .top, .none:
            content.setHoveredIndex(index)
        }
    }

    private func advanceKeyboardSelection() {
        guard var session = keyboardSession, session.count > 0 else { return }
        let next = (session.selectedIndex + 1) % session.count
        session.selectedIndex = next
        keyboardSession = session
        applySelection(next)
        dbg("keyboard next selected=\(next)")
    }

    /// ⌥Tab 打开剪贴板面板时，再按 Tab 在顶部分类间循环切换（全部 → 文本 → 图像 → 文件 → 全部）
    private func cycleClipboardCategory() {
        guard var session = keyboardSession, session.isClipboard else { return }
        let categories = ClipboardCategory.allCases
        guard let current = categories.firstIndex(of: clipboard.filter) else { return }
        let next = categories[(current + 1) % categories.count]
        // 写入 filter 会触发 onChange，但键盘会话期间由本函数负责刷新
        clipboard.filter = next
        let items = clipboard.visibleItems
        session.clipboardItems = items
        session.selectedIndex = 0
        keyboardSession = session
        hoveredIndex = nil
        rebuildFrames()
        content.updateClipboardItems(items, category: next)
        content.applyContent(.clipboard)
        applySelection(items.isEmpty ? nil : 0)
        registerSwitcherTemporaryHotKeys(itemCount: items.count, modifiers: session.digitModifiers)
        if !panel.frame.equalTo(expandedFrame) {
            animateFrame(to: expandedFrame, duration: 0.22, curve: .expand)
        }
        dbg("clipboard category next=\(next.rawValue) items=\(items.count)")
    }

    /// ⌘⇧Tab：向前选择（到第 1 个后回到最后一个）
    private func retreatKeyboardSelection() {
        guard var session = keyboardSession, session.count > 0 else { return }
        let previous = (session.selectedIndex - 1 + session.count) % session.count
        session.selectedIndex = previous
        keyboardSession = session
        applySelection(previous)
        dbg("keyboard previous selected=\(previous)")
    }

    private func keyboardDigitPressed(_ index: Int) {
        guard let session = keyboardSession, index >= 0, index < session.count else { return }
        keyboardSession?.selectedIndex = index
        applySelection(index)
        dbg("keyboard digit selected=\(index)")
        // ⌥数字 / ⌘数字 立即切换，不需要松开修饰键
        commitKeyboardSelection()
    }

    private func commitKeyboardSelection() {
        guard let session = keyboardSession,
              session.selectedIndex >= 0, session.selectedIndex < session.count
        else {
            cancelKeyboardSwitcher()
            return
        }

        if let items = session.clipboardItems {
            let item = items[session.selectedIndex]
            dbg("keyboard commit selected=\(session.selectedIndex) clipboard")
            endKeyboardSession()
            selectClipboardItem(item)
            return
        }

        let app = session.apps[session.selectedIndex]
        dbg("keyboard commit selected=\(session.selectedIndex) app=\(app.name)")
        endKeyboardSession()
        select(app, target: session.target)
    }

    private func cancelKeyboardSwitcher() {
        guard let session = keyboardSession else { return }
        dbg("keyboard cancel")
        endKeyboardSession()
        if session.target == .top, isExpanded {
            collapse()
        } else {
            applySelection(nil)
        }
    }

    private func endKeyboardSession() {
        keyboardSession = nil
        keyboardReleaseTimer?.invalidate()
        keyboardReleaseTimer = nil
        unregisterSwitcherTemporaryHotKeys()
        // 幂等：面板没显示时什么也不做
        centerPanel.hide()
    }

    private func startKeyboardReleaseTimer() {
        keyboardReleaseTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.checkKeyboardModifierRelease()
        }
        timer.tolerance = 0.004
        RunLoop.main.add(timer, forMode: .common)
        keyboardReleaseTimer = timer
    }

    /// 轮询物理修饰键状态：修饰键松开即跳转到当前选中的应用
    private func checkKeyboardModifierRelease() {
        guard let session = keyboardSession else {
            keyboardReleaseTimer?.invalidate()
            keyboardReleaseTimer = nil
            return
        }
        guard session.usesModifierRelease else { return }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let required = session.requiredFlags
        if flags.intersection(required) == required { return }
        // 刚按下时修饰键状态可能尚未同步，给一点宽限
        if CACurrentMediaTime() - session.startedAt < 0.08 { return }
        dbg("keyboard modifiers released")
        commitKeyboardSelection()
    }

    private func registerSwitcherTemporaryHotKeys(itemCount: Int, modifiers: UInt32) {
        unregisterSwitcherTemporaryHotKeys()
        // 新会话要重新注册同一批数字键 / ESC：先强制清掉上一轮仍在等待按键抬起的残留热键，避免注册冲突
        forceReleaseLingeringHotKeys()
        // 数字键跟随本次会话的修饰键（⌥Tab → ⌥数字，⌘Tab → ⌘数字）
        let digitModifiers = modifiers != 0 ? modifiers : UInt32(optionKey)
        for i in 0..<min(itemCount, Self.digitKeyCodes.count) {
            let index = i
            if let id = registerTemporaryHotKey(
                keyCode: Self.digitKeyCodes[i],
                modifiers: digitModifiers,
                action: { [weak self] in self?.keyboardDigitPressed(index) }
            ) {
                temporaryHotKeyIDs.append(id)
            }
        }
        // ESC 取消本次切换
        if let escID = registerTemporaryHotKey(
            keyCode: KeyCode.escape,
            modifiers: 0,
            action: { [weak self] in self?.cancelKeyboardSwitcher() }
        ) {
            temporaryHotKeyIDs.append(escID)
        }
    }

    private func unregisterSwitcherTemporaryHotKeys() {
        for id in Array(temporaryHotKeyIDs) {
            if deferUnregisterIfKeyStillHeld(id) { continue }
            unregisterTemporaryWithCompanion(id, deferred: false)
        }
        temporaryHotKeyIDs.removeAll()
    }

    // MARK: - 临时热键的延迟注销（避免按键漏给前台应用）

    /// 注册一个临时热键：首次按下时执行 action，并保持热键注册直到对应按键抬起（或超时），
    /// 让 Carbon 继续吞掉这次按键的连发与抬起事件；抬起后自动注销
    private func registerTemporaryHotKey(
        keyCode: UInt32,
        modifiers: UInt32,
        action: @escaping () -> Void
    ) -> UInt32? {
        var registeredID: UInt32?
        let id = HotKeyManager.shared.registerTemporary(
            keyCode: keyCode,
            modifiers: modifiers,
            handler: { [weak self] pressed in
                guard let self else { return }
                if let hotKeyID = registeredID, self.isLingeringHotKey(hotKeyID) {
                    // 已经触发过动作：后续连发只续期，抬起时注销；期间不再重复执行动作
                    if pressed {
                        self.refreshLingeringHotKey(hotKeyID)
                    } else {
                        self.releaseLingeringHotKey(hotKeyID)
                    }
                    return
                }
                guard pressed else {
                    // 该 ID 若曾被旧会话当作主热键并带有无修饰吞键辅助，新会话接管后旧辅助不再需要；
                    // 松开时顺手清理，避免残留在新会话之外
                    if let hotKeyID = registeredID {
                        self.removeDigitSwallowCompanion(for: hotKeyID, deferred: true)
                    }
                    return
                }
                if let hotKeyID = registeredID {
                    self.holdTemporaryHotKeyUntilRelease(
                        hotKeyID,
                        keyCode: keyCode,
                        modifiers: modifiers
                    )
                }
                action()
            }
        )
        registeredID = id
        if let id {
            // 这个 ID 若是旧主热键留下的吞键辅助，现在被提升为新主热键：解除旧映射
            if let oldMainID = digitSwallowMainIDs.removeValue(forKey: id),
               var companions = digitSwallowCompanions[oldMainID] {
                companions.removeAll { $0 == id }
                if companions.isEmpty {
                    digitSwallowCompanions.removeValue(forKey: oldMainID)
                } else {
                    digitSwallowCompanions[oldMainID] = companions
                }
            }
        }
        if let id, lingeringHotKeys.removeValue(forKey: id) != nil {
            // HotKeyManager 复用了上一轮仍按住的临时热键并替换了 handler：
            // 把该 ID 的控制权交给新会话，清掉旧的延迟注销状态，后续抬起事件由新 handler 忽略
            stopLingeringHotKeyTimerIfIdle()
            dbg("temp hotkey reused from lingering id=\(id) keyCode=\(keyCode)")
        }
        return id
    }

    private func isLingeringHotKey(_ id: UInt32) -> Bool {
        lingeringHotKeys[id] != nil
    }

    /// 标记为「等待按键抬起」：从待注销列表移出，保留 HotKeyManager 里的注册
    private func holdTemporaryHotKeyUntilRelease(_ id: UInt32, keyCode: UInt32, modifiers: UInt32) {
        temporaryHotKeyIDs.removeAll { $0 == id }
        hoverDigitHotKeyIDs.removeAll { $0 == id }
        lingeringHotKeys[id] = LingeringHotKey(
            keyCode: keyCode,
            deadline: CACurrentMediaTime() + Self.lingeringHotKeyTimeout
        )
        startLingeringHotKeyTimerIfNeeded()
        registerDigitSwallowCompanionsIfNeeded(for: id, keyCode: keyCode, modifiers: modifiers)
        dbg("temp hotkey hold until release id=\(id) keyCode=\(keyCode)")
    }

    /// 带修饰键的数字热键（如 ⌥1、⌘⌥1）触发后，附注册同键、修饰键为所有真子集的吞键热键：
    /// 用户先松开全部或部分修饰键、数字仍按住时，后续自动连发会被对应子集组合吞掉，不会漏进前台输入框
    private func registerDigitSwallowCompanionsIfNeeded(for mainID: UInt32, keyCode: UInt32, modifiers: UInt32) {
        guard modifiers != 0, Self.digitKeyCodes.contains(keyCode) else { return }
        var companions = digitSwallowCompanions[mainID] ?? []
        // 枚举 modifiers 的所有真子集（含 0），例如 ⌘⌥ → ⌥、⌘、无修饰
        var subset = (modifiers - 1) & modifiers
        while true {
            // 该子集组合已有临时热键（例如上一轮悬停数字仍按住或已注册过）：它已经在吞这个键，不重复注册
            if !HotKeyManager.shared.hasTemporary(keyCode: keyCode, modifiers: subset) {
                var companionID: UInt32?
                let id = HotKeyManager.shared.registerTemporary(
                    keyCode: keyCode,
                    modifiers: subset,
                    handler: { [weak self] pressed in
                        guard let self, let companionID else { return }
                        guard !pressed else { return }  // 只吞键，不执行任何动作
                        self.digitSwallowCompanionReleased(companionID)
                    }
                )
                companionID = id
                if let id {
                    companions.append(id)
                    digitSwallowMainIDs[id] = mainID
                    dbg("digit swallow companion registered main=\(mainID) companion=\(id) keyCode=\(keyCode) modifiers=\(subset)")
                }
            }
            if subset == 0 { break }
            subset = (subset - 1) & modifiers
        }
        if !companions.isEmpty {
            digitSwallowCompanions[mainID] = companions
        }
    }

    /// 解除主热键与吞键辅助的映射；按需注销辅助热键
    private func removeDigitSwallowCompanion(for mainID: UInt32, deferred: Bool) {
        guard let companionIDs = digitSwallowCompanions.removeValue(forKey: mainID) else { return }
        for companionID in companionIDs {
            digitSwallowMainIDs.removeValue(forKey: companionID)
            if deferred {
                HotKeyManager.shared.unregisterTemporaryDeferred(companionID)
            } else {
                HotKeyManager.shared.unregisterTemporary(companionID)
            }
        }
        dbg("digit swallow companion removed main=\(mainID) count=\(companionIDs.count)")
    }

    /// 吞键辅助收到抬起：说明用户已松开这个数字，清理全部辅助；若主热键仍在 lingering，一并释放
    private func digitSwallowCompanionReleased(_ companionID: UInt32) {
        guard let mainID = digitSwallowMainIDs.removeValue(forKey: companionID) else { return }
        if var companions = digitSwallowCompanions[mainID] {
            companions.removeAll { $0 == companionID }
            if companions.isEmpty {
                digitSwallowCompanions.removeValue(forKey: mainID)
            } else {
                digitSwallowCompanions[mainID] = companions
            }
        }
        HotKeyManager.shared.unregisterTemporaryDeferred(companionID)
        dbg("digit swallow companion released companion=\(companionID) main=\(mainID)")
        if lingeringHotKeys[mainID] != nil {
            releaseLingeringHotKey(mainID)
        }
    }

    /// 会话结束要注销临时热键时，若物理按键仍按住（例如新会话复用了上一轮按住的数字键，
    /// 或切换分类 / 收起面板时按键还没松），不能直接注销，转回 lingering 等松开后再注销，避免漏键
    private func deferUnregisterIfKeyStillHeld(_ id: UInt32) -> Bool {
        guard let info = HotKeyManager.shared.temporaryHotKeyInfo(for: id),
              Self.isKeyPhysicallyDown(info.keyCode) else { return false }
        if lingeringHotKeys[id] == nil {
            holdTemporaryHotKeyUntilRelease(id, keyCode: info.keyCode, modifiers: info.modifiers)
            dbg("temp hotkey still held at unregister, deferred id=\(id) keyCode=\(info.keyCode)")
        }
        return true
    }

    /// 统一注销一个临时热键及其吞键辅助
    private func unregisterTemporaryWithCompanion(_ id: UInt32, deferred: Bool) {
        removeDigitSwallowCompanion(for: id, deferred: deferred)
        if deferred {
            HotKeyManager.shared.unregisterTemporaryDeferred(id)
        } else {
            HotKeyManager.shared.unregisterTemporary(id)
        }
    }

    /// 收到按键抬起：等这次抬起事件分发完（下一轮主循环）再注销该临时热键，
    /// 保证抬起事件同样被 Carbon 热键吞掉，不会漏给前台应用
    private func releaseLingeringHotKey(_ id: UInt32) {
        guard lingeringHotKeys.removeValue(forKey: id) != nil else { return }
        unregisterTemporaryWithCompanion(id, deferred: true)
        stopLingeringHotKeyTimerIfIdle()
        dbg("temp hotkey released id=\(id)")
    }

    /// 按键连发（长按）时刷新超时截止时间
    private func refreshLingeringHotKey(_ id: UInt32) {
        guard lingeringHotKeys[id] != nil else { return }
        lingeringHotKeys[id]?.deadline = CACurrentMediaTime() + Self.lingeringHotKeyTimeout
    }

    /// 直接读取物理按键状态：Carbon 热键按下只派发一次，不能指望连发事件续期；
    /// 到期时若按键仍实际按着，必须继续保有热键，否则随后松手前的自动连发会漏给前台应用
    private static func isKeyPhysicallyDown(_ keyCode: UInt32) -> Bool {
        let key = CGKeyCode(keyCode)
        return CGEventSource.keyState(.hidSystemState, key: key)
            || CGEventSource.keyState(.combinedSessionState, key: key)
    }

    private func startLingeringHotKeyTimerIfNeeded() {
        guard lingeringHotKeyTimer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.pruneExpiredLingeringHotKeys()
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        lingeringHotKeyTimer = timer
    }

    private func stopLingeringHotKeyTimerIfIdle() {
        guard lingeringHotKeys.isEmpty else { return }
        lingeringHotKeyTimer?.invalidate()
        lingeringHotKeyTimer = nil
    }

    private func pruneExpiredLingeringHotKeys() {
        let now = CACurrentMediaTime()
        let expired = lingeringHotKeys.filter { $0.value.deadline <= now }
        for (id, entry) in expired {
            if Self.isKeyPhysicallyDown(entry.keyCode) {
                lingeringHotKeys[id]?.deadline = now + Self.lingeringHotKeyTimeout
                dbg("temp hotkey still held, extend id=\(id) keyCode=\(entry.keyCode)")
                continue
            }
            lingeringHotKeys.removeValue(forKey: id)
            unregisterTemporaryWithCompanion(id, deferred: false)
            dbg("temp hotkey lingering expired id=\(id)")
        }
        stopLingeringHotKeyTimerIfIdle()
    }

    /// 注销所有已松开但仍等待抬起的临时热键（新会话需要重新注册同一批按键时调用）；
    /// 仍被物理按住的键不能注销，保留注册并续期，由定时器在松开后清理
    private func forceReleaseLingeringHotKeys() {
        guard !lingeringHotKeys.isEmpty else { return }
        let now = CACurrentMediaTime()
        var skipped = 0
        for (id, entry) in Array(lingeringHotKeys) {
            if Self.isKeyPhysicallyDown(entry.keyCode) {
                lingeringHotKeys[id]?.deadline = now + Self.lingeringHotKeyTimeout
                skipped += 1
                continue
            }
            lingeringHotKeys.removeValue(forKey: id)
            unregisterTemporaryWithCompanion(id, deferred: false)
        }
        if skipped > 0 {
            startLingeringHotKeyTimerIfNeeded()
            dbg("temp hotkeys force release skipped held=\(skipped)")
        } else {
            lingeringHotKeyTimer?.invalidate()
            lingeringHotKeyTimer = nil
            dbg("temp hotkeys force released")
        }
    }

    // MARK: - 鼠标悬停展开时的数字键切换

    /// 面板因鼠标悬停展开期间，临时注册普通数字键 1–9：按对应数字直接选中该条目。
    /// 面板收起时注销，因此隐藏状态下按数字不会触发任何操作。
    private func registerHoverDigitHotKeys() {
        unregisterHoverDigitHotKeys()
        forceReleaseLingeringHotKeys()
        let count = topItemCount
        guard isExpanded, isBarVisible, keyboardSession == nil, count > 0 else { return }
        for i in 0..<min(count, Self.digitKeyCodes.count) {
            let index = i
            if let id = registerTemporaryHotKey(
                keyCode: Self.digitKeyCodes[i],
                modifiers: 0,
                action: { [weak self] in self?.hoverDigitPressed(index) }
            ) {
                hoverDigitHotKeyIDs.append(id)
            }
        }
        dbg("hover digit hotkeys registered count=\(hoverDigitHotKeyIDs.count)")
    }

    private func unregisterHoverDigitHotKeys() {
        guard !hoverDigitHotKeyIDs.isEmpty else { return }
        for id in Array(hoverDigitHotKeyIDs) {
            if deferUnregisterIfKeyStillHeld(id) { continue }
            unregisterTemporaryWithCompanion(id, deferred: false)
        }
        hoverDigitHotKeyIDs.removeAll()
        dbg("hover digit hotkeys unregistered")
    }

    private func hoverDigitPressed(_ index: Int) {
        guard isBarVisible, isExpanded, keyboardSession == nil else { return }

        if appSettings.topContent == .clipboard {
            let visible = clipboard.visibleItems
            guard index >= 0, index < visible.count else { return }
            let item = visible[index]
            dbg("hover digit select=\(index) clipboard")
            selectClipboardItem(item)
            return
        }

        guard index >= 0, index < apps.count else { return }
        let app = apps[index]
        dbg("hover digit select=\(index) app=\(app.name)")
        select(app, target: .top)
    }

    /// 开发测试：
    /// - EYEBAR_DEBUG_SWITCHER_TEST=cycle：自动打开切换面板、循环选择 2 次后取消
    /// - EYEBAR_DEBUG_SWITCHER_TEST=digit：自动打开切换面板并按数字键 3 立即切换
    /// - EYEBAR_DEBUG_SWITCHER_TEST=hoverdigit：鼠标悬停展开后按数字键 2 立即切换
    /// - EYEBAR_DEBUG_SWITCHER_TEST=cmdtab：模拟 ⌘Tab 打开居中面板、向后 2 次、向前 1 次后取消
    /// - EYEBAR_DEBUG_SWITCHER_TEST=centerhold：打开居中面板并保持（截图用，不自动取消）
    /// - EYEBAR_DEBUG_SWITCHER_TEST=clipdigit：等 4 秒（期间可手动复制内容）后打开剪贴板面板并按数字键 3
    /// - EYEBAR_DEBUG_SWITCHER_TEST=cliptab：打开剪贴板面板后按 2 次 Tab 循环分类并保持展开（截图用）
    private func scheduleDebugSwitcherTest(mode: String) {
        let startDelay: TimeInterval = mode == "cliptab" ? 6.0 : (mode == "clipdigit" ? 4.0 : 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + startDelay) { [weak self] in
            guard let self else { return }
            if mode == "hoverdigit" {
                self.expand()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.hoverDigitPressed(1)
                    self?.dbg("debug hover digit test done")
                }
                return
            }
            if mode == "centerhold" {
                self.debugHoldKeyboardSession = true
                self.beginCommandTabSwitcher()
                self.advanceKeyboardSelection()
                self.dbg("debug center hold ready")
                return
            }
            self.debugHoldKeyboardSession = true
            if mode == "cmdtab" {
                self.beginCommandTabSwitcher()
            } else {
                self.beginKeyboardSwitcher()
            }
            if mode == "cliptab" {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self else { return }
                    self.switcherHotKeyEvent(pressed: true)
                    self.switcherHotKeyEvent(pressed: true)
                    self.dbg("debug clip tab test done")
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self else { return }
                if mode == "digit" || mode == "clipdigit" {
                    self.keyboardDigitPressed(2)
                } else if mode == "cmdtab" {
                    self.advanceKeyboardSelection()
                    self.advanceKeyboardSelection()
                    self.retreatKeyboardSelection()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.cancelKeyboardSwitcher()
                        self?.dbg("debug cmdtab test done")
                    }
                } else {
                    self.advanceKeyboardSelection()
                    self.advanceKeyboardSelection()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        self?.cancelKeyboardSwitcher()
                        self?.dbg("debug switcher test done")
                    }
                }
            }
        }
    }

    // MARK: - 展开 / 收起

    private func expand() {
        guard !isExpanded, isBarVisible else { return }

        // 剪贴板模式：没有历史也允许展开（显示占位文案），避免复制前完全看不到面板
        if appSettings.topContent == .clipboard {
            // 每次鼠标移入展开都从「全部」分类开始，不沿用上次展开时切到的分类（与 ⌥Tab 打开一致）
            clipboard.resetFilterSilently()
            isExpanded = true
            hoveredIndex = nil
            outsideSince = nil
            rebuildFrames()
            dbg("expand clipboard items=\(clipboard.visibleItems.count) target=\(expandedFrame)")
            applyTopContent()
            content.setExpanded(true)
            registerHoverDigitHotKeys()
            animateFrame(to: expandedFrame, duration: 0.32, curve: .expand)
            return
        }

        let newApps = provider.currentApps()
        guard !newApps.isEmpty else { return }

        apps = newApps
        isExpanded = true
        hoveredIndex = nil
        outsideSince = nil
        rebuildFrames()

        dbg("expand apps=\(apps.count) target=\(expandedFrame)")
        applyTopContent()
        content.setExpanded(true)
        registerHoverDigitHotKeys()
        animateFrame(to: expandedFrame, duration: 0.32, curve: .expand)
    }

    private func collapse() {
        endKeyboardSession()
        unregisterHoverDigitHotKeys()
        guard isExpanded else { return }
        isExpanded = false
        hoveredIndex = nil
        outsideSince = nil
        dbg("collapse current=\(panel.frame)")
        content.setHoveredIndex(nil)
        content.setExpanded(false)
        animateFrame(to: collapsedFrame, duration: 0.20, curve: .collapse)
    }

    private func resetExpandedState() {
        endKeyboardSession()
        unregisterHoverDigitHotKeys()
        frameAnimation = nil
        stopFrameTimer()
        isExpanded = false
        hoveredIndex = nil
        outsideSince = nil
        content.setHoveredIndex(nil)
        content.setExpanded(false)
        panel.setFrame(collapsedFrame, display: false)
    }

    private func select(_ app: AppListProvider.RunningApp, target: SwitcherTarget = .top) {
        // 取消尚未发出的剪贴板自动粘贴，避免切换应用后旧粘贴落到新前台应用
        clipboardPasteGeneration += 1
        endKeyboardSession()
        AppActivator.activate(app.runningApp)
        if target == .top {
            suppressUntilMouseExit = true
            collapse()
        }
    }

    /// 选中一条剪贴板历史：写回系统剪贴板，收起面板，再向前台应用模拟 ⌘V 粘贴
    private func selectClipboardItem(_ item: ClipboardItem) {
        endKeyboardSession()
        clipboard.write(item)
        suppressUntilMouseExit = true
        collapse()
        // 每次选中开启新的粘贴代际：上一次尚未执行的重试链随之失效，避免连续选择时重复粘贴
        clipboardPasteGeneration += 1
        let generation = clipboardPasteGeneration
        // 等面板收起动画结束后再发按键；浮框不激活应用，焦点始终留在原应用上
        scheduleClipboardPaste(after: 0.24, attempt: 0, generation: generation)
    }

    /// 延迟发送模拟 ⌘V：若此时仍按着 ⌥ / ⌃ / ⇧（例如刚用 ⌥数字 选中条目还没松手），
    /// 先等修饰键松开再粘贴，避免前台应用把 ⌥⌘V 当成别的快捷键或忽略粘贴；
    /// 最多等待约 0.8 秒，超时仍按着修饰键则放弃本次自动粘贴（条目已写回剪贴板，可手动粘贴）
    private func scheduleClipboardPaste(after delay: TimeInterval, attempt: Int, generation: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.clipboardPasteGeneration == generation else { return }
            let blocking: CGEventFlags = [.maskAlternate, .maskControl, .maskShift]
            let flags = CGEventSource.flagsState(.combinedSessionState)
            if !flags.intersection(blocking).isEmpty {
                if attempt < 8 {
                    self.scheduleClipboardPaste(after: 0.08, attempt: attempt + 1, generation: generation)
                } else {
                    self.dbg("clipboard paste aborted: modifiers still held")
                }
                return
            }
            let pasted = ClipboardPaster.paste()
            self.dbg("clipboard paste=\(pasted) attempt=\(attempt)")
        }
    }

    // MARK: - 列表变化

    private func appsDidChange() {
        reloadAppsIfNeeded(force: false)
    }

    private func clipboardDidChange() {
        // 剪贴板模式下面板正开着：实时刷新列表（内容可能变高或变矮）
        guard isExpanded, appSettings.topContent == .clipboard else { return }
        let revision = clipboard.itemsRevision
        let hasNewItems = revision != seenClipboardRevision
        seenClipboardRevision = revision

        // 快捷键会话（⌥Tab）打开剪贴板时列表由会话接管：若期间后台捕获到新条目
        // （例如刚复制就马上按快捷键，面板先打开、条目稍后到达），同步进会话并选中最新一条；
        // 仅切换分类时 itemsRevision 不变，由 cycleClipboardCategory 自行刷新，这里不打断
        if keyboardSession != nil {
            if hasNewItems { syncOpenClipboardSessionItems() }
            return
        }
        hoveredIndex = nil
        content.setHoveredIndex(nil)
        rebuildFrames()
        content.updateClipboardItems(clipboard.visibleItems, category: clipboard.filter)
        content.applyContent(.clipboard)
        registerHoverDigitHotKeys()
        if !panel.frame.equalTo(expandedFrame) {
            animateFrame(to: expandedFrame, duration: 0.22, curve: .expand)
        }
    }

    /// 剪贴板快捷键会话期间后台捕获到新条目：把最新列表同步进会话并回到第 1 条
    private func syncOpenClipboardSessionItems() {
        guard let session = keyboardSession, session.target == .top, session.isClipboard else { return }
        let items = clipboard.visibleItems
        var updated = session
        updated.clipboardItems = items
        updated.selectedIndex = 0
        keyboardSession = updated
        hoveredIndex = nil
        rebuildFrames()
        content.updateClipboardItems(items, category: clipboard.filter)
        content.applyContent(.clipboard)
        applySelection(items.isEmpty ? nil : 0)
        registerSwitcherTemporaryHotKeys(itemCount: items.count, modifiers: session.digitModifiers)
        if !panel.frame.equalTo(expandedFrame) {
            animateFrame(to: expandedFrame, duration: 0.22, curve: .expand)
        }
        dbg("clipboard session synced items=\(items.count)")
    }

    private func reloadAppsIfNeeded(force: Bool) {
        guard isExpanded, keyboardSession == nil else { return }
        guard appSettings.topContent == .apps else { return }
        let newApps = provider.currentApps()
        guard force || !Self.sameApps(newApps, apps) else { return }

        if newApps.isEmpty {
            collapse()
            return
        }

        apps = newApps
        hoveredIndex = nil
        content.setHoveredIndex(nil)
        rebuildFrames()
        content.applyLayout(appSettings.topLayout, apps: apps)
        registerHoverDigitHotKeys()
        animateFrame(to: expandedFrame, duration: 0.22, curve: .expand)
    }

    private static func sameApps(_ lhs: [AppListProvider.RunningApp], _ rhs: [AppListProvider.RunningApp]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) where a.key != b.key || a.name != b.name || a.windowID != b.windowID {
            return false
        }
        return true
    }

    // MARK: - 窗口尺寸动画

    private func animateFrame(to target: NSRect, duration: CFTimeInterval, curve: FrameAnimation.Curve, completion: (() -> Void)? = nil) {
        stopFrameTimer()
        let from = panel.frame
        if from.equalTo(target) {
            panel.setFrame(target, display: true)
            frameAnimation = nil
            completion?()
            return
        }
        frameAnimation = FrameAnimation(
            from: from,
            to: target,
            start: CACurrentMediaTime(),
            duration: duration,
            curve: curve,
            completion: completion
        )
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tickFrameAnimation()
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
        tickFrameAnimation()
    }

    private func tickFrameAnimation() {
        guard let animation = frameAnimation else {
            stopFrameTimer()
            return
        }
        let raw = (CACurrentMediaTime() - animation.start) / animation.duration
        let t = max(0, min(1, raw))
        let eased: CGFloat
        switch animation.curve {
        case .expand:
            eased = Self.easeOutQuint(t)
        case .collapse:
            eased = Self.easeOutCubic(t)
        }
        let rawFrame = Self.interpolate(animation.from, animation.to, eased)
        let frame = Self.alignedFrame(rawFrame, centerX: anchorCenterX, topY: anchorTopY)
        panel.setFrame(frame, display: true)

        guard t >= 1 else { return }
        panel.setFrame(animation.to, display: true)
        frameAnimation = nil
        stopFrameTimer()
        panel.invalidateShadow()
        animation.completion?()
    }

    private func stopFrameTimer() {
        frameTimer?.invalidate()
        frameTimer = nil
    }

    private static func interpolate(_ a: NSRect, _ b: NSRect, _ t: CGFloat) -> NSRect {
        NSRect(
            x: a.origin.x + (b.origin.x - a.origin.x) * t,
            y: a.origin.y + (b.origin.y - a.origin.y) * t,
            width: a.size.width + (b.size.width - a.size.width) * t,
            height: a.size.height + (b.size.height - a.size.height) * t
        )
    }

    /// 让动画中间帧的宽度为偶数、高度为整数，并让顶部中点严格对齐固定锚点。
    /// 否则 NSWindow 会对每帧坐标分别取整，导致窗口中心 ±0.5pt 摆动，时钟文字看起来在闪动。
    private static func alignedFrame(_ frame: NSRect, centerX: CGFloat, topY: CGFloat) -> NSRect {
        let width = max(2, (frame.width / 2).rounded() * 2)
        let height = max(1, frame.height.rounded())
        return NSRect(x: centerX - width / 2, y: topY - height, width: width, height: height)
    }

    private static func easeOutCubic(_ t: CFTimeInterval) -> CGFloat {
        let x = CGFloat(t)
        return 1 - pow(1 - x, 3)
    }

    /// 先快后慢的减速曲线（无回弹/过冲）
    private static func easeOutQuint(_ t: CFTimeInterval) -> CGFloat {
        let x = CGFloat(t)
        return 1 - pow(1 - x, 5)
    }
}
