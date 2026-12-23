import Foundation

enum BarDisplayMode: String {
    case time
    case eyes
}

/// 浮框显示设置（持久化到 UserDefaults，修改后立即通知界面刷新）
final class DisplaySettings {
    static let didChange = Notification.Name("EyeBar.displaySettingsDidChange")
    static let shared = DisplaySettings()

    private enum Key {
        static let mode = "display.mode"
        static let showSeconds = "display.showSeconds"
        static let backgroundOpacity = "display.backgroundOpacity"
    }

    /// 背景不透明度默认值：85%（略微透出桌面）; 1.0 表示纯黑
    static let defaultBackgroundOpacity: Double = 0.85
    static let minBackgroundOpacity: Double = 0.3

    private let defaults: UserDefaults

    /// 浮框显示内容：时间 / 动态小眼睛（默认时间）
    var mode: BarDisplayMode {
        didSet {
            guard mode != oldValue else { return }
            defaults.set(mode.rawValue, forKey: Key.mode)
            notifyChange()
        }
    }

    /// 时间模式下是否显示秒数（默认关闭，只显示 时:分）
    var showSeconds: Bool {
        didSet {
            guard showSeconds != oldValue else { return }
            defaults.set(showSeconds, forKey: Key.showSeconds)
            notifyChange()
        }
    }

    /// 面板背景不透明度：1.0 = 纯黑，默认 0.85（略微透出桌面）
    var backgroundOpacity: Double {
        didSet {
            guard backgroundOpacity != oldValue else { return }
            defaults.set(backgroundOpacity, forKey: Key.backgroundOpacity)
            notifyChange()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.mode = defaults.string(forKey: Key.mode).flatMap { BarDisplayMode(rawValue: $0) } ?? .time
        self.showSeconds = defaults.object(forKey: Key.showSeconds) as? Bool ?? false
        let savedOpacity = defaults.object(forKey: Key.backgroundOpacity) as? Double ?? Self.defaultBackgroundOpacity
        self.backgroundOpacity = min(max(savedOpacity, Self.minBackgroundOpacity), 1.0)
    }

    private func notifyChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }
}
