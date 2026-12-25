import AppKit

// MARK: - 快捷键录制按钮

/// 点击后进入录制状态，按下组合键即录入；带冲突检测提示（交互与 SnapBar 一致）
private final class ShortcutRecorderButton: NSButton {
    let hotKeyAction: HotKeyAction
    var onChanged: (() -> Void)?

    private var isRecording = false
    private var monitor: Any?
    /// 当前正在录制的按钮（同一时间只允许一个）
    private static weak var activeRecorder: ShortcutRecorderButton?

    init(hotKeyAction: HotKeyAction) {
        self.hotKeyAction = hotKeyAction
        super.init(frame: NSRect(x: 0, y: 0, width: 150, height: 28))
        bezelStyle = .rounded
        font = .systemFont(ofSize: 12)
        target = self
        action = #selector(beginRecording)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refresh() {
        if isRecording {
            title = "按下组合键…"
        } else {
            let cfg = HotKeySettings.shared.config(for: hotKeyAction)
            title = cfg.isUnbound ? "未设置" : displayString(for: cfg)
        }
    }

    /// 外部点击「清除」或窗口失焦时退出录制状态
    func cancelRecording() { stop() }

    @objc private func beginRecording() {
        guard !isRecording else { return }
        ShortcutRecorderButton.activeRecorder?.cancelRecording()
        isRecording = true
        refresh()
        window?.makeKeyAndOrderFront(nil)
        // 录制期间暂停所有全局热键：再次按下已绑定的键应被录制，而不是触发功能
        HotKeyManager.shared.suspend()
        ShortcutRecorderButton.activeRecorder = self

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self = self else { return event }
            guard event.type == .keyDown else { return event }

            let keyCode = UInt32(event.keyCode)
            let mods = carbonModifiers(from: event.modifierFlags)

            // ESC 取消
            if keyCode == 53 && mods == 0 { self.stop(); return nil }
            // Delete / 前向删除：清除快捷键
            if (keyCode == 51 || keyCode == 117) && mods == 0 {
                HotKeySettings.shared.clearConfig(for: self.hotKeyAction)
                self.onChanged?()
                self.stop()
                return nil
            }
            // 普通按键必须带修饰键；F1–F20 允许单独作为快捷键
            guard mods != 0 || isFunctionKeyCode(keyCode) else { return nil }

            let config = HotKeyConfig(keyCode: keyCode, modifiers: mods)
            let result = HotKeySettings.shared.setConfig(config, for: self.hotKeyAction)
            switch result {
            case .success:
                self.onChanged?()
                self.stop()
            case .conflict(let other):
                self.stop(resuming: false)
                self.showConflict(with: other)
                HotKeyManager.shared.resume()
                self.onChanged?()
            case .invalid:
                break
            }
            return nil
        }
    }

    private func showConflict(with other: HotKeyAction) {
        let alert = NSAlert()
        alert.messageText = "快捷键冲突"
        alert.informativeText = "该组合已被「\(other.displayName)」占用，请选择其他组合。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "确定")
        alert.runModal()
    }

    private func stop(resuming: Bool = true) {
        guard isRecording || monitor != nil else { return }
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        isRecording = false
        if ShortcutRecorderButton.activeRecorder === self {
            ShortcutRecorderButton.activeRecorder = nil
        }
        refresh()
        if resuming { HotKeyManager.shared.resume() }
    }

    deinit {
        if let m = monitor { NSEvent.removeMonitor(m) }
    }
}

// MARK: - 设置窗口

/// EyeBar 设置窗口，按功能分为四组：界面外观、快捷键、权限、通用
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let settings = DisplaySettings.shared

    private var modeControl: NSSegmentedControl!
    private var secondsCheck: NSButton!
    private var opacitySlider: NSSlider!
    private var opacityValueLabel: NSTextField!
    private var recorder: ShortcutRecorderButton!
    private var clearHotKeyButton: NSButton!
    private var commandTabCheck: NSButton!
    private var accessibilityStatusLabel: NSTextField!
    private var loginItemCheck: NSButton!
    private var topLayoutControl: NSSegmentedControl!
    private var centerLayoutControl: NSSegmentedControl!
    private var topContentControl: NSSegmentedControl!
    private var topLayoutRow: NSStackView!
    private var topLayoutHint: NSTextField!
    private var previewStatusLabel: NSTextField!

    private let hotKeyAction: HotKeyAction = .appSwitcher

    /// 内容区宽度（窗口 400，左右各留 32）
    private let contentWidth: CGFloat = 336

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 380),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "EyeBar 设置"
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        super.init(window: window)
        window.delegate = self
        buildUI()
        syncFromSettings()
        centerOnPrimaryScreen()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        syncFromSettings()
        if let window, !window.isVisible {
            centerOnPrimaryScreen()
        }
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.makeKeyAndOrderFront(nil)
    }

    // 设置窗口失去焦点（点到别的应用）时取消录制，并恢复全局热键
    func windowDidResignKey(_ notification: Notification) {
        recorder?.cancelRecording()
    }

    func windowWillClose(_ notification: Notification) {
        recorder?.cancelRecording()
    }

    private func centerOnPrimaryScreen() {
        guard let window, let screen = NSScreen.screens.first ?? NSScreen.main else { return }
        let screenFrame = screen.frame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(
            x: round(screenFrame.midX - size.width / 2),
            y: round(screenFrame.midY - size.height / 2)
        ))
    }

    // MARK: - 界面

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -32),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
        ])

        buildAppearanceSection(in: stack)
        buildShortcutSection(in: stack)
        buildPermissionSection(in: stack)
        buildGeneralSection(in: stack)

        updateWindowHeight()
        refreshHotKeyUI()
        refreshAccessibilityUI()
        refreshPreviewPermissionUI()
    }

    /// 根据内容自动调整窗口高度（隐藏的分组行不占高度）
    private func updateWindowHeight() {
        guard let content = window?.contentView,
              let stack = content.subviews.compactMap({ $0 as? NSStackView }).first
        else { return }
        content.layoutSubtreeIfNeeded()
        let neededHeight = ceil(stack.fittingSize.height) + 22 + 20
        guard let window else { return }
        let current = window.contentView?.frame.height ?? 0
        guard abs(current - neededHeight) > 0.5 else { return }
        window.setContentSize(NSSize(width: 400, height: neededHeight))
    }

    // MARK: - 界面外观

    private func buildAppearanceSection(in stack: NSStackView) {
        stack.addArrangedSubview(makeSectionTitle("界面外观"))

        modeControl = NSSegmentedControl(
            labels: ["时间", "动态小眼睛"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(modeChanged(_:))
        )
        modeControl.segmentStyle = .rounded
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        modeControl.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        stack.addArrangedSubview(modeControl)

        secondsCheck = NSButton(
            checkboxWithTitle: "显示秒数（HH:mm:ss，关闭时显示 HH:mm）",
            target: self,
            action: #selector(secondsChanged(_:))
        )
        stack.addArrangedSubview(secondsCheck)

        // 背景不透明度
        let opacityRow = NSStackView()
        opacityRow.orientation = .horizontal
        opacityRow.alignment = .centerY
        opacityRow.spacing = 8

        let opacityTitle = NSTextField(labelWithString: "背景不透明度")
        opacityTitle.font = .systemFont(ofSize: 12)
        opacityTitle.translatesAutoresizingMaskIntoConstraints = false
        opacityTitle.widthAnchor.constraint(equalToConstant: 90).isActive = true

        opacitySlider = NSSlider(
            value: settings.backgroundOpacity,
            minValue: DisplaySettings.minBackgroundOpacity,
            maxValue: 1.0,
            target: self,
            action: #selector(opacityChanged(_:))
        )
        opacitySlider.isContinuous = true
        opacitySlider.translatesAutoresizingMaskIntoConstraints = false
        opacitySlider.widthAnchor.constraint(equalToConstant: 190).isActive = true

        opacityValueLabel = NSTextField(labelWithString: "85%")
        opacityValueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        opacityValueLabel.alignment = .right
        opacityValueLabel.translatesAutoresizingMaskIntoConstraints = false
        opacityValueLabel.widthAnchor.constraint(equalToConstant: 40).isActive = true

        opacityRow.addArrangedSubview(opacityTitle)
        opacityRow.addArrangedSubview(opacitySlider)
        opacityRow.addArrangedSubview(opacityValueLabel)
        stack.addArrangedSubview(opacityRow)

        stack.addArrangedSubview(makeHint(
            "100% 为纯黑，调低后背景更透明；修改立即生效并自动保存。"
        ))

        stack.addArrangedSubview(makeHint(
            "选择“动态小眼睛”后浮框不再显示时间，而是两个会眨眼、左右看、偶尔转圈并变成圆角长方形的小眼睛。"
        ))

        // 展开内容：后台应用 / 剪贴板
        stack.addArrangedSubview(makeSubTitle("顶部浮框展开内容"))

        topContentControl = makeLayoutControl(
            labels: TopContent.allCases.map { $0.displayName },
            action: #selector(topContentChanged(_:))
        )
        stack.addArrangedSubview(makeLayoutRow(title: "显示内容", control: topContentControl))

        stack.addArrangedSubview(makeHint(
            "剪贴板：鼠标悬停或按顶部浮框快捷键展开后显示最近 9 条剪贴板历史；点击某条会写回剪贴板并自动粘贴到当前应用（需要「辅助功能」权限，未授权时只复制）。历史只保存在内存里，退出 EyeBar 后清空。后台应用：显示正在运行的应用，⌘Tab 面板始终显示后台应用。"
        ))

        // 排列方式
        stack.addArrangedSubview(makeSubTitle("排列方式"))

        topLayoutControl = makeLayoutControl(
            labels: SwitcherLayout.allCases.map { $0.displayName },
            action: #selector(topLayoutChanged(_:))
        )
        topLayoutRow = makeLayoutRow(title: "顶部浮框", control: topLayoutControl)
        stack.addArrangedSubview(topLayoutRow)

        centerLayoutControl = makeLayoutControl(
            labels: SwitcherLayout.allCases.map { $0.displayName },
            action: #selector(centerLayoutChanged(_:))
        )
        stack.addArrangedSubview(makeLayoutRow(title: "⌘Tab 面板", control: centerLayoutControl))

        topLayoutHint = makeHint(
            "横向：一排预览卡片（预览图 + 居中图标 + 左上角编号）。纵向：每行左侧是预览缩略图（左上角编号 + 居中图标），右侧是应用名称。⌘Tab 面板显示在屏幕正中间。"
        )
        stack.addArrangedSubview(topLayoutHint)
    }

    // MARK: - 快捷键

    private func buildShortcutSection(in stack: NSStackView) {
        stack.addArrangedSubview(makeSeparator())

        stack.addArrangedSubview(makeSectionTitle("快捷键"))

        stack.addArrangedSubview(makeSubTitle("顶部浮框快捷键"))

        recorder = ShortcutRecorderButton(hotKeyAction: hotKeyAction)
        recorder.onChanged = { [weak self] in
            self?.refreshHotKeyUI()
        }
        recorder.translatesAutoresizingMaskIntoConstraints = false
        recorder.widthAnchor.constraint(equalToConstant: 150).isActive = true
        recorder.heightAnchor.constraint(equalToConstant: 28).isActive = true

        clearHotKeyButton = NSButton(title: "清除", target: self, action: #selector(clearHotKey))
        clearHotKeyButton.bezelStyle = .rounded
        clearHotKeyButton.font = .systemFont(ofSize: 11)
        clearHotKeyButton.translatesAutoresizingMaskIntoConstraints = false
        clearHotKeyButton.widthAnchor.constraint(equalToConstant: 56).isActive = true
        clearHotKeyButton.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let hotKeyRow = NSStackView(views: [recorder, clearHotKeyButton])
        hotKeyRow.orientation = .horizontal
        hotKeyRow.alignment = .centerY
        hotKeyRow.spacing = 8
        stack.addArrangedSubview(hotKeyRow)

        stack.addArrangedSubview(makeHint(
            "默认 ⌥Tab：按住 ⌥ 连按 Tab 依次向后选择，松开 ⌥ 即切换；面板打开时按 ⌥+数字，或鼠标悬停展开时直接按数字 1–9 都可立即切换。"
        ))
        stack.addArrangedSubview(makeHint(
            "点击按钮后按下组合键，Delete 清除，ESC 取消；普通按键需搭配 ⌘⌥⌃⇧，F1–F20 可单键使用。"
        ))

        // 接管 ⌘Tab
        stack.addArrangedSubview(makeSubTitle("⌘Tab 接管"))

        commandTabCheck = NSButton(
            checkboxWithTitle: "接管 ⌘Tab（用 EyeBar 代替系统应用切换器）",
            target: self,
            action: #selector(commandTabChanged(_:))
        )
        stack.addArrangedSubview(commandTabCheck)

        stack.addArrangedSubview(makeHint(
            "开启后按 ⌘Tab 会在屏幕正中间打开 EyeBar 的切换面板并吞掉该按键，系统自带的切换器不再弹出；⌘⇧Tab 向前选择。按住 ⌘ 连按 Tab 依次选择，松开 ⌘ 即切换，⌘+数字 直接切换。需要「辅助功能」权限，未授权时只能用 ⌥Tab。"
        ))

        let resetButton = NSButton(title: "恢复默认快捷键", target: self, action: #selector(resetHotKeys))
        resetButton.bezelStyle = .rounded
        resetButton.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(resetButton)
    }

    // MARK: - 权限

    private func buildPermissionSection(in stack: NSStackView) {
        stack.addArrangedSubview(makeSeparator())

        stack.addArrangedSubview(makeSectionTitle("权限"))

        accessibilityStatusLabel = NSTextField(labelWithString: "辅助功能权限：未授权")
        accessibilityStatusLabel.font = .systemFont(ofSize: 12)
        accessibilityStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(makePermissionRow(
            label: accessibilityStatusLabel,
            openAction: #selector(openAccessibilitySettings),
            recheckAction: #selector(recheckAccessibilityPermission)
        ))

        previewStatusLabel = NSTextField(labelWithString: "屏幕录制权限：未授权")
        previewStatusLabel.font = .systemFont(ofSize: 12)
        previewStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(makePermissionRow(
            label: previewStatusLabel,
            openAction: #selector(openScreenRecordingSettings),
            recheckAction: #selector(recheckPreviewPermission)
        ))

        stack.addArrangedSubview(makeHint(
            "辅助功能：接管 ⌘Tab 与选中剪贴板条目后模拟 ⌘V 粘贴必需；未授权时只能用 ⌥Tab，选中剪贴板条目也只写回剪贴板、不会自动粘贴。屏幕录制：展开面板时显示每个应用的窗口预览图，应用图标居中叠放在预览图上；未授权时卡片里只有应用图标。两项权限在系统设置里开启后，点“重新检查”即可生效（屏幕录制需重启 EyeBar）。"
        ))
    }

    // MARK: - 通用

    private func buildGeneralSection(in stack: NSStackView) {
        stack.addArrangedSubview(makeSeparator())

        stack.addArrangedSubview(makeSectionTitle("通用"))

        loginItemCheck = NSButton(
            checkboxWithTitle: "登录时自动启动 EyeBar",
            target: self,
            action: #selector(loginItemChanged(_:))
        )
        stack.addArrangedSubview(loginItemCheck)
    }

    // MARK: - 小组件

    private func makeSectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        return label
    }

    private func makeSubTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func makeHint(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        return label
    }

    private func makeSeparator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true
        return box
    }

    private func makePermissionRow(
        label: NSTextField,
        openAction: Selector,
        recheckAction: Selector
    ) -> NSStackView {
        let openButton = NSButton(title: "打开系统设置", target: self, action: openAction)
        openButton.bezelStyle = .rounded
        openButton.font = .systemFont(ofSize: 11)
        openButton.translatesAutoresizingMaskIntoConstraints = false
        openButton.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let recheckButton = NSButton(title: "重新检查", target: self, action: recheckAction)
        recheckButton.bezelStyle = .rounded
        recheckButton.font = .systemFont(ofSize: 11)
        recheckButton.translatesAutoresizingMaskIntoConstraints = false
        recheckButton.heightAnchor.constraint(equalToConstant: 26).isActive = true

        let row = NSStackView(views: [label, openButton, recheckButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func syncFromSettings() {
        modeControl?.selectedSegment = settings.mode == .time ? 0 : 1
        secondsCheck?.state = settings.showSeconds ? .on : .off
        secondsCheck?.isEnabled = settings.mode == .time
        opacitySlider?.doubleValue = settings.backgroundOpacity
        updateOpacityLabel()
        commandTabCheck?.state = AppSettings.shared.takeOverCommandTab ? .on : .off
        loginItemCheck?.state = LoginItem.isEnabled ? .on : .off
        refreshHotKeyUI()
        refreshAccessibilityUI()
        refreshLayoutUI()
        refreshPreviewPermissionUI()
    }

    private func updateOpacityLabel() {
        let value = opacitySlider?.doubleValue ?? settings.backgroundOpacity
        opacityValueLabel?.stringValue = "\(Int(round(value * 100)))%"
    }

    // MARK: - 排列方式

    private func makeLayoutControl(labels: [String], action: Selector) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: labels,
            trackingMode: .selectOne,
            target: self,
            action: action
        )
        control.segmentStyle = .rounded
        control.translatesAutoresizingMaskIntoConstraints = false
        control.widthAnchor.constraint(equalToConstant: 200).isActive = true
        return control
    }

    private func makeLayoutRow(title: String, control: NSSegmentedControl) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 12)
        label.translatesAutoresizingMaskIntoConstraints = false
        label.widthAnchor.constraint(equalToConstant: 90).isActive = true

        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func refreshLayoutUI() {
        let layouts = SwitcherLayout.allCases
        topLayoutControl?.selectedSegment = layouts.firstIndex(of: AppSettings.shared.topLayout) ?? 0
        centerLayoutControl?.selectedSegment = layouts.firstIndex(of: AppSettings.shared.centerLayout) ?? 0

        let contents = TopContent.allCases
        topContentControl?.selectedSegment = contents.firstIndex(of: AppSettings.shared.topContent) ?? 0
        // 「顶部浮框」的排列方式只在后台应用模式下有意义
        let showApps = AppSettings.shared.topContent == .apps
        topLayoutRow?.isHidden = !showApps
        topLayoutHint?.isHidden = !showApps
        updateWindowHeight()
    }

    @objc private func topContentChanged(_ sender: NSSegmentedControl) {
        let contents = TopContent.allCases
        guard contents.indices.contains(sender.selectedSegment) else { return }
        AppSettings.shared.topContent = contents[sender.selectedSegment]
        refreshLayoutUI()
    }

    @objc private func topLayoutChanged(_ sender: NSSegmentedControl) {
        let layouts = SwitcherLayout.allCases
        guard layouts.indices.contains(sender.selectedSegment) else { return }
        AppSettings.shared.topLayout = layouts[sender.selectedSegment]
    }

    @objc private func centerLayoutChanged(_ sender: NSSegmentedControl) {
        let layouts = SwitcherLayout.allCases
        guard layouts.indices.contains(sender.selectedSegment) else { return }
        AppSettings.shared.centerLayout = layouts[sender.selectedSegment]
    }

    private func refreshHotKeyUI() {
        recorder?.refresh()
        let config = HotKeySettings.shared.config(for: hotKeyAction)
        clearHotKeyButton?.isEnabled = !config.isUnbound
    }

    // MARK: - 操作

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        settings.mode = sender.selectedSegment == 0 ? .time : .eyes
        secondsCheck.isEnabled = settings.mode == .time
    }

    @objc private func secondsChanged(_ sender: NSButton) {
        settings.showSeconds = sender.state == .on
    }

    @objc private func opacityChanged(_ sender: NSSlider) {
        settings.backgroundOpacity = sender.doubleValue
        updateOpacityLabel()
    }

    @objc private func clearHotKey() {
        recorder.cancelRecording()
        HotKeySettings.shared.clearConfig(for: hotKeyAction)
        refreshHotKeyUI()
    }

    @objc private func resetHotKeys() {
        recorder.cancelRecording()
        HotKeySettings.shared.resetAll()
        refreshHotKeyUI()
    }

    @objc private func commandTabChanged(_ sender: NSButton) {
        AppSettings.shared.takeOverCommandTab = sender.state == .on
        refreshAccessibilityUI()
    }

    @objc private func loginItemChanged(_ sender: NSButton) {
        let wantEnabled = sender.state == .on
        let result = LoginItem.setEnabled(wantEnabled)
        // 无论成败都以系统实际状态为准
        sender.state = LoginItem.isEnabled ? .on : .off

        switch result {
        case .success:
            return
        case .requiresApproval:
            let alert = NSAlert()
            alert.messageText = "需要在系统设置里允许"
            alert.informativeText = "系统已登记 EyeBar 为登录项，但需要你在“系统设置 → 通用 → 登录项与扩展”里把它设为允许。点“打开系统设置”即可前往。"
            alert.addButton(withTitle: "打开系统设置")
            alert.addButton(withTitle: "稍后")
            if alert.runModal() == .alertFirstButtonReturn {
                openLoginItemsSettings()
            }
        case .failed(let message):
            let alert = NSAlert()
            alert.messageText = "登录自启设置失败"
            alert.informativeText = "\(message)\n\n请确认 EyeBar 已安装在 /Applications 目录，然后重试。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "确定")
            alert.runModal()
        }
    }

    @objc private func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshAccessibilityUI() {
        let trusted = CommandTabInterceptor.isTrusted
        let running = CommandTabInterceptor.shared.isRunning
        if trusted && running {
            accessibilityStatusLabel?.stringValue = "辅助功能权限：已授权，⌘Tab 已接管"
            accessibilityStatusLabel?.textColor = .systemGreen
        } else if trusted {
            accessibilityStatusLabel?.stringValue = "辅助功能权限：已授权，点击“重新检查”生效"
            accessibilityStatusLabel?.textColor = .systemOrange
        } else {
            accessibilityStatusLabel?.stringValue = "辅助功能权限：未授权"
            accessibilityStatusLabel?.textColor = .systemOrange
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func recheckAccessibilityPermission() {
        // 刚授权时无需重启应用：重新尝试启动拦截器
        NotificationCenter.default.post(name: AppSettings.interceptorRecheck, object: nil)
        refreshAccessibilityUI()
    }

    private func refreshPreviewPermissionUI() {
        let authorized = WindowPreviewProvider.isAuthorized
        previewStatusLabel?.stringValue = authorized ? "屏幕录制权限：已授权" : "屏幕录制权限：未授权"
        previewStatusLabel?.textColor = authorized ? .systemGreen : .systemOrange
    }

    @objc private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func recheckPreviewPermission() {
        refreshPreviewPermissionUI()
    }
}
