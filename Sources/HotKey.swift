import Carbon
import AppKit
import CoreGraphics

// MARK: - 快捷键配置模型

/// 单个快捷键 = 虚拟键码 + 修饰键位掩码（与 SnapBar 的快捷键模型保持一致）
struct HotKeyConfig: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    /// 哨兵值：表示该功能未绑定快捷键（关闭全局热键）
    static let unbound = HotKeyConfig(keyCode: UInt32.max, modifiers: 0)
    var isUnbound: Bool { keyCode == UInt32.max }
}

/// 可绑定的功能动作
enum HotKeyAction: String, CaseIterable, Codable {
    case appSwitcher

    var displayName: String {
        switch self {
        case .appSwitcher: return "顶部浮框快捷键"
        }
    }

    /// 默认快捷键：⌥Tab
    var defaultConfig: HotKeyConfig {
        switch self {
        case .appSwitcher:
            return HotKeyConfig(keyCode: KeyCode.tab, modifiers: UInt32(optionKey))
        }
    }
}

// MARK: - 配置持久化 + 冲突检测

/// 快捷键设置中心：负责持久化、读取、冲突检测、恢复默认
final class HotKeySettings {
    static let shared = HotKeySettings()
    static let didChange = Notification.Name("EyeBar.hotKeySettingsDidChange")

    private let fileURL: URL
    private(set) var configs: [HotKeyAction: HotKeyConfig] = [:]

    enum SetResult {
        case success
        case conflict(with: HotKeyAction)
        case invalid
    }

    private init() {
        // 与 SnapBar 相同的存储方式：~/Library/Application Support/EyeBar/hotkeys.json
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("EyeBar", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("hotkeys.json")
        load()
    }

    func config(for action: HotKeyAction) -> HotKeyConfig {
        configs[action] ?? action.defaultConfig
    }

    /// 尝试设置某个功能的快捷键，带冲突检测
    @discardableResult
    func setConfig(_ newConfig: HotKeyConfig, for action: HotKeyAction) -> SetResult {
        if newConfig.isUnbound {
            configs[action] = .unbound
            save()
            notifyChange()
            return .success
        }
        // 普通按键必须带修饰键；F1–F20 允许单键使用（与 SnapBar 一致）
        guard newConfig.modifiers != 0 || isFunctionKeyCode(newConfig.keyCode) else { return .invalid }

        for other in HotKeyAction.allCases where other != action {
            let otherConfig = config(for: other)
            if !otherConfig.isUnbound && otherConfig == newConfig {
                return .conflict(with: other)
            }
        }

        configs[action] = newConfig
        save()
        notifyChange()
        return .success
    }

    /// 清除快捷键（关闭全局热键，仍可通过鼠标悬停/点击使用）
    func clearConfig(for action: HotKeyAction) {
        configs[action] = .unbound
        save()
        notifyChange()
    }

    /// 恢复所有快捷键为默认值
    func resetAll() {
        fillDefaults()
        save()
        notifyChange()
    }

    private func fillDefaults() {
        configs.removeAll()
        for action in HotKeyAction.allCases {
            configs[action] = action.defaultConfig
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: HotKeyConfig].self, from: data)
        else {
            // 初始化阶段只写入默认值，不发送通知（避免在单例初始化过程中回调重入）
            fillDefaults()
            save()
            return
        }
        for action in HotKeyAction.allCases {
            configs[action] = decoded[action.rawValue] ?? action.defaultConfig
        }
    }

    private func save() {
        var raw: [String: HotKeyConfig] = [:]
        for (action, config) in configs { raw[action.rawValue] = config }
        guard let data = try? JSONEncoder().encode(raw) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}

// MARK: - 快捷键显示工具

/// F1–F20 的虚拟键码（这些功能键允许不带修饰键单独作为快捷键）
private let functionKeyCodes: Set<UInt32> = [
    0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D,
    0x6F, 0x69, 0x6B, 0x71, 0x6A, 0x40, 0x4F, 0x50, 0x5A, 0x67
]

func isFunctionKeyCode(_ keyCode: UInt32) -> Bool {
    functionKeyCodes.contains(keyCode)
}

/// 虚拟键码 → 可读名称
func keyName(for keyCode: UInt32) -> String {
    let map: [UInt32: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G",
        0x06: "Z", 0x07: "X", 0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q",
        0x0D: "W", 0x0E: "E", 0x0F: "R", 0x10: "Y", 0x11: "T",
        0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x17: "5", 0x16: "6",
        0x18: "=", 0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0",
        0x1E: "]", 0x1F: "O", 0x20: "U", 0x21: "[", 0x22: "I", 0x23: "P",
        0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K", 0x29: ";", 0x2A: "\\",
        0x2B: ",", 0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".",
        0x30: "Tab", 0x31: "Space", 0x32: "`", 0x33: "⌫", 0x35: "Esc",
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6",
        0x62: "F7", 0x64: "F8", 0x65: "F9", 0x6D: "F10", 0x6F: "F11", 0x69: "F12",
        0x6B: "F13", 0x71: "F14", 0x6A: "F15", 0x40: "F16", 0x4F: "F17",
        0x50: "F18", 0x5A: "F19", 0x67: "F20",
        0x7D: "↓", 0x7E: "↑", 0x7B: "←", 0x7C: "→",
    ]
    return map[keyCode] ?? "键码\(keyCode)"
}

/// 快捷键配置 → 可读字符串，如 "⌥Tab"；未绑定显示 "未设置"
func displayString(for config: HotKeyConfig) -> String {
    if config.isUnbound { return "未设置" }
    var parts: [String] = []
    let m = config.modifiers
    if m & UInt32(controlKey) != 0 { parts.append("⌃") }
    if m & UInt32(optionKey) != 0 { parts.append("⌥") }
    if m & UInt32(shiftKey) != 0 { parts.append("⇧") }
    if m & UInt32(cmdKey) != 0 { parts.append("⌘") }
    parts.append(keyName(for: config.keyCode))
    return parts.joined()
}

/// NSEvent 修饰键 → Carbon 修饰键位掩码
func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
    let f = flags.intersection(.deviceIndependentFlagsMask)
    var result: UInt32 = 0
    if f.contains(.command) { result |= UInt32(cmdKey) }
    if f.contains(.shift)   { result |= UInt32(shiftKey) }
    if f.contains(.option)  { result |= UInt32(optionKey) }
    if f.contains(.control) { result |= UInt32(controlKey) }
    return result
}

/// Carbon 修饰键位掩码 → CGEventFlags（用于查询物理修饰键是否仍被按住）
func cgFlags(fromCarbonModifiers modifiers: UInt32) -> CGEventFlags {
    var flags: CGEventFlags = []
    if modifiers & UInt32(cmdKey) != 0 { flags.insert(.maskCommand) }
    if modifiers & UInt32(shiftKey) != 0 { flags.insert(.maskShift) }
    if modifiers & UInt32(optionKey) != 0 { flags.insert(.maskAlternate) }
    if modifiers & UInt32(controlKey) != 0 { flags.insert(.maskControl) }
    return flags
}

// MARK: - 全局热键管理器

/// 基于 Carbon Event HotKey，无需辅助功能权限（与 SnapBar 一致）
final class HotKeyManager {
    static let shared = HotKeyManager()

    private var handlers: [UInt32: (Bool) -> Void] = [:]      // id -> 回调（true=按下，false=抬起）
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var actionIDs: [HotKeyAction: UInt32] = [:]
    private var tempRefs: [UInt32: EventHotKeyRef] = [:]
    /// 临时热键的组合与版本：同一组合（例如上一轮仍按住、尚未注销的数字键）再次注册时复用已有 ID，
    /// 只替换 handler，避免 Carbon 对重复组合返回 eventHotKeyExistsErr；版本用于丢弃过期的延迟注销
    private struct TempCombo: Equatable {
        let keyCode: UInt32
        let modifiers: UInt32
    }
    private var tempCombos: [UInt32: TempCombo] = [:]
    private var tempVersions: [UInt32: UInt64] = [:]
    private var nextTempVersion: UInt64 = 1
    private var lastHandlers: [HotKeyAction: (Bool) -> Void] = [:]
    private var eventHandlerRef: EventHandlerRef?
    private var nextID: UInt32 = 1
    private var installed = false
    private var suspended = false

    /// 是否处于“录制快捷键”暂停状态（此时 ⌘Tab 拦截也应放行，避免录制时被切换面板打断）
    var isSuspended: Bool { suspended }

    private static let signature = OSType(0x45594542) // 'EYEB'

    private init() {}

    private func debugLog(_ message: String) {
        guard ProcessInfo.processInfo.environment["EYEBAR_DEBUG"] != nil else { return }
        FileHandle.standardError.write(Data(("[EyeBar] " + message + "\n").utf8))
    }

    /// 注册/更新某个动作的热键（自动注销旧热键）；config 为未绑定时只注销不注册
    @discardableResult
    func register(action: HotKeyAction, config: HotKeyConfig, handler: @escaping (Bool) -> Void) -> Bool {
        unregister(action: action)
        if config.isUnbound {
            debugLog("hotkey \(action.rawValue): 未设置")
            return true
        }
        if !installed {
            installEventHandler()
            installed = true
        }

        let id = nextID
        nextID += 1
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            config.keyCode, config.modifiers, hotKeyID,
            GetEventDispatcherTarget(), OptionBits(0), &ref
        )

        guard status == noErr, let ref = ref else {
            debugLog("注册热键失败 \(action.displayName): \(displayString(for: config)) status=\(status)")
            return false
        }
        handlers[id] = handler
        refs[id] = ref
        actionIDs[action] = id
        debugLog("hotkey registered \(action.rawValue)=\(displayString(for: config)) id=\(id)")
        return true
    }

    func unregister(action: HotKeyAction) {
        guard let id = actionIDs.removeValue(forKey: action) else { return }
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers.removeValue(forKey: id)
    }

    /// 注册临时全局热键（仅应用切换面板打开期间使用，如 ⌥数字 / ESC）。
    /// 若同一 keyCode + modifiers 已存在临时注册（上一轮触发的键还按着未注销），复用该 ID 并替换 handler。
    @discardableResult
    func registerTemporary(keyCode: UInt32, modifiers: UInt32, handler: @escaping (Bool) -> Void) -> UInt32? {
        if !installed {
            installEventHandler()
            installed = true
        }
        let combo = TempCombo(keyCode: keyCode, modifiers: modifiers)
        if let existingID = tempCombos.first(where: { $0.value == combo })?.key,
           tempRefs[existingID] != nil {
            handlers[existingID] = handler
            tempVersions[existingID] = nextTempVersion
            nextTempVersion += 1
            debugLog("temp hotkey reused keyCode=\(keyCode) modifiers=\(modifiers) id=\(existingID)")
            return existingID
        }
        let id = nextID
        nextID += 1
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                         GetEventDispatcherTarget(), OptionBits(0), &ref)
        guard status == noErr, let ref = ref else {
            debugLog("注册临时热键失败 keyCode=\(keyCode) modifiers=\(modifiers) status=\(status)")
            return nil
        }
        handlers[id] = handler
        tempRefs[id] = ref
        tempCombos[id] = combo
        tempVersions[id] = nextTempVersion
        nextTempVersion += 1
        debugLog("temp hotkey registered keyCode=\(keyCode) modifiers=\(modifiers) id=\(id)")
        return id
    }

    func unregisterTemporary(_ id: UInt32) {
        tempCombos.removeValue(forKey: id)
        tempVersions.removeValue(forKey: id)
        if let ref = tempRefs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers.removeValue(forKey: id)
        debugLog("temp hotkey unregistered id=\(id)")
    }

    /// 该 keyCode + modifiers 是否已有临时注册（用于判断无修饰数字吞键辅助是否已存在，避免替换别人的 handler）
    func hasTemporary(keyCode: UInt32, modifiers: UInt32) -> Bool {
        let combo = TempCombo(keyCode: keyCode, modifiers: modifiers)
        return tempCombos.contains { $0.value == combo }
    }

    /// 查询临时热键对应的组合（会话结束时用于检查物理按键是否仍按住）
    func temporaryHotKeyInfo(for id: UInt32) -> (keyCode: UInt32, modifiers: UInt32)? {
        guard let combo = tempCombos[id] else { return nil }
        return (combo.keyCode, combo.modifiers)
    }

    /// 下一轮主循环再注销临时热键：让 Carbon 先分发完当前抬起事件。
    /// 若期间该 ID 被重新注册/复用（版本已变化），跳过这次过期注销，避免误伤新会话的热键
    func unregisterTemporaryDeferred(_ id: UInt32) {
        guard let version = tempVersions[id] else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.tempVersions[id] == version else { return }
            self.unregisterTemporary(id)
        }
    }

    /// 配置变化后按最新配置全部重新注册
    func reconfigure(handlers newHandlers: [HotKeyAction: (Bool) -> Void]) {
        lastHandlers = newHandlers
        if suspended { return }
        for action in HotKeyAction.allCases {
            if let handler = lastHandlers[action] {
                register(action: action, config: HotKeySettings.shared.config(for: action), handler: handler)
            }
        }
    }

    /// 录制快捷键期间临时注销所有全局热键
    func suspend() {
        guard !suspended else { return }
        suspended = true
        for action in HotKeyAction.allCases { unregister(action: action) }
    }

    /// 录制结束后按当前配置恢复全局热键
    func resume() {
        guard suspended else { return }
        suspended = false
        for action in HotKeyAction.allCases {
            if let handler = lastHandlers[action] {
                register(action: action, config: HotKeySettings.shared.config(for: action), handler: handler)
            }
        }
    }

    private func installEventHandler() {
        let handler: EventHandlerUPP = { _, event, _ in
            guard let event = event else { return noErr }
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard hotKeyID.signature == HotKeyManager.signature else { return noErr }
            let kind = GetEventKind(event)
            let pressed = (kind == UInt32(kEventHotKeyPressed))
            let callback: () -> Void = {
                _ = HotKeyManager.shared.handlers[hotKeyID.id]?(pressed)
            }
            if Thread.isMainThread {
                callback()
            } else {
                DispatchQueue.main.async(execute: callback)
            }
            return noErr
        }
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetEventDispatcherTarget(), handler, eventTypes.count,
                            &eventTypes, nil, &eventHandlerRef)
    }
}

// MARK: - 虚拟键码常量

enum KeyCode {
    static let tab: UInt32 = 0x30
    static let escape: UInt32 = 0x35
    static let a: UInt32 = 0x00, s: UInt32 = 0x01, d: UInt32 = 0x02, f: UInt32 = 0x03
    static let h: UInt32 = 0x04, g: UInt32 = 0x05, z: UInt32 = 0x06, x: UInt32 = 0x07
    static let c: UInt32 = 0x08, v: UInt32 = 0x09, b: UInt32 = 0x0B, q: UInt32 = 0x0C
    static let w: UInt32 = 0x0D, e: UInt32 = 0x0E, r: UInt32 = 0x0F, y: UInt32 = 0x10
    static let t: UInt32 = 0x11, o: UInt32 = 0x1F, u: UInt32 = 0x20, i: UInt32 = 0x22
    static let p: UInt32 = 0x23, l: UInt32 = 0x25, j: UInt32 = 0x26, k: UInt32 = 0x28
    static let m: UInt32 = 0x2E, n: UInt32 = 0x2D
}

enum Modifiers {
    static let command       = UInt32(cmdKey)
    static let shift         = UInt32(shiftKey)
    static let option        = UInt32(optionKey)
    static let control       = UInt32(controlKey)
    static let commandOption = command | option
}
