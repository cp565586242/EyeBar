import AppKit
import CoreGraphics

/// 用事件拦截（CGEventTap）接管 ⌘Tab。
///
/// macOS 的原生应用切换器由系统（WindowServer / Dock）直接处理，Carbon 热键
/// （RegisterEventHotKey）无法抢占它，只有在事件送达系统之前把它吞掉才能接管。
/// 这需要「辅助功能」权限（AXIsProcessTrusted）；未授权时 tap 创建失败，
/// EyeBar 会自动回退为只用 ⌥Tab 打开切换面板。
final class CommandTabInterceptor {
    static let shared = CommandTabInterceptor()

    /// 该事件是否应被接管（由 BarController 决定：浮框可见且开关开启）
    var shouldIntercept: ((CGEventFlags) -> Bool)?
    /// ⌘Tab 被按下（事件已被吞掉，原生切换器不会弹出）；参数表示是否带 ⇧（反向切换）
    var onTabPressed: ((_ reverse: Bool) -> Void)?
    /// ⌘Tab 被松开
    var onTabReleased: (() -> Void)?

    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Tab 的虚拟键码
    private static let tabKeyCode: Int64 = 0x30

    /// 是否已获得辅助功能权限（没有权限时无法创建可修改事件的事件拦截）
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// 是否已获得输入监控权限（macOS 15 起接收键盘事件还需要它）
    static var hasListenAccess: Bool { CGPreflightListenEventAccess() }

    var isRunning: Bool { tap != nil }

    private let debugEnabled = ProcessInfo.processInfo.environment["EYEBAR_DEBUG"] != nil

    private init() {}

    private func dbg(_ message: @autoclosure () -> String) {
        guard debugEnabled else { return }
        FileHandle.standardError.write(Data(("[EyeBar] " + message() + "\n").utf8))
    }

    /// 请求辅助功能 + 输入监控权限（弹出系统授权提示，每个进程只应调用一次）
    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
    }

    /// 启动拦截器；返回是否成功启动（权限不足或系统拒绝时返回 false）
    @discardableResult
    func start() -> Bool {
        if tap != nil {
            ensureRunning()
            return tap != nil
        }
        guard Self.isTrusted else {
            dbg("command tab tap: 未获得辅助功能权限，无法接管 ⌘Tab")
            return false
        }
        if !Self.hasListenAccess {
            dbg("command tab tap: 未获得输入监控权限，⌘Tab 可能拦截不到")
        }

        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: refcon
        ) else {
            dbg("command tab tap: 创建失败")
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.tap = tap
        self.runLoopSource = source
        dbg("command tab tap: started")
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        CFMachPortInvalidate(tap)
        self.tap = nil
        self.runLoopSource = nil
        dbg("command tab tap: stopped")
    }

    /// 检查事件拦截是否仍然有效：睡眠 / 锁屏 / 会话切换后 tap 可能被系统停用甚至失效（端口失效后
    /// 不会再收到任何回调），这里重新启用或重建，避免 ⌘Tab 悄悄失效
    func ensureRunning() {
        guard let tap else { return }
        if !CFMachPortIsValid(tap) {
            dbg("command tab tap: invalidated, restarting")
            stop()
            _ = start()
            return
        }
        if !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            dbg("command tab tap: re-enabled by health check")
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let interceptor = Unmanaged<CommandTabInterceptor>.fromOpaque(refcon).takeUnretainedValue()
        return interceptor.handle(type: type, event: event)
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // 拦截器被系统临时禁用（超时 / 用户输入）时立即重新启用，否则 ⌘Tab 会重新弹原生切换器
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
                dbg("command tab tap: re-enabled after \(type.rawValue)")
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown || type == .keyUp else { return Unmanaged.passUnretained(event) }
        guard event.getIntegerValueField(.keyboardEventKeycode) == Self.tabKeyCode else {
            return Unmanaged.passUnretained(event)
        }

        let flags = event.flags
        // 只接管 ⌘Tab / ⌘⇧Tab；带 ⌃ 或 ⌥ 的组合留给其它应用
        guard flags.contains(.maskCommand),
              !flags.contains(.maskControl),
              !flags.contains(.maskAlternate)
        else { return Unmanaged.passUnretained(event) }

        guard shouldIntercept?(flags) ?? false else { return Unmanaged.passUnretained(event) }

        if type == .keyDown {
            // 不在拦截回调里直接操作界面（回调超时会被系统禁用），派发到主队列
            let reverse = flags.contains(.maskShift)
            DispatchQueue.main.async { [weak self] in
                self?.onTabPressed?(reverse)
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.onTabReleased?()
            }
        }
        // 返回 nil：事件被吞掉，不再传给系统，原生切换器因此不会弹出
        return nil
    }
}
