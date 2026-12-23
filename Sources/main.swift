import AppKit

// EyeBar 入口：无 Dock 图标的菜单栏小工具（LSUIElement）
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
