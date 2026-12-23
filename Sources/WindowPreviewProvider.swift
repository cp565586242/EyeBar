import AppKit
import CoreGraphics
import ScreenCaptureKit

/// 应用窗口预览图抓取器
/// - 使用 ScreenCaptureKit 抓取指定窗口的缩略图（macOS 14+）
/// - 需要“屏幕录制”权限；未授权时触发一次系统授权提示
/// - 内存中缓存最近抓取的缩略图：展开面板时先显示缓存，再异步刷新
final class WindowPreviewProvider {
    static let shared = WindowPreviewProvider()

    /// 缩略图最大像素尺寸（展开卡片约 132×88 pt，按 2x 抓取足够清晰）
    private let maxPixelWidth: CGFloat = 264
    private let maxPixelHeight: CGFloat = 176

    private let stateQueue = DispatchQueue(label: "com.eyebar.windowPreview.state")
    private var cache: [CGWindowID: NSImage] = [:]
    private var latestToken: [CGWindowID: Int] = [:]
    private var nextToken = 0
    private var permissionRequested = false

    private init() {}

    private func debugLog(_ message: @autoclosure () -> String) {
        guard ProcessInfo.processInfo.environment["EYEBAR_DEBUG"] != nil else { return }
        FileHandle.standardError.write(Data(("[EyeBar] " + message() + "\n").utf8))
    }

    /// 是否已获得“屏幕录制”权限
    static var isAuthorized: Bool { CGPreflightScreenCaptureAccess() }

    func cachedPreview(for windowID: CGWindowID?) -> NSImage? {
        guard let windowID else { return nil }
        return stateQueue.sync { cache[windowID] }
    }

    /// 异步刷新一组窗口的预览图；每张抓取完成后在主线程回调。
    /// 若尚未授权，会触发一次系统授权提示并直接返回（调用方继续显示占位图）。
    func refreshPreviews(for windowIDs: [CGWindowID], completion: @escaping (CGWindowID, NSImage) -> Void) {
        guard #available(macOS 14.0, *) else { return }
        let ids = Array(Set(windowIDs))
        guard !ids.isEmpty else { return }

        if !CGPreflightScreenCaptureAccess() {
            debugLog("preview: screen capture not authorized, requesting permission")
            DispatchQueue.main.async { [weak self] in
                self?.requestPermissionIfNeeded()
            }
            return
        }

        let token = stateQueue.sync { () -> Int in
            nextToken += 1
            let current = nextToken
            for id in ids { latestToken[id] = current }
            return current
        }
        debugLog("preview: refresh \(ids.count) window(s)")

        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            guard let self else { return }
            guard let content, error == nil else {
                self.debugLog("preview: shareable content failed: \(error?.localizedDescription ?? "unknown")")
                return
            }
            var windowsByID: [CGWindowID: SCWindow] = [:]
            for window in content.windows { windowsByID[window.windowID] = window }

            for id in ids {
                guard let window = windowsByID[id] else {
                    self.debugLog("preview: window \(id) not shareable")
                    continue
                }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let configuration = self.makeConfiguration(for: window)
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration) { [weak self] image, error in
                    guard let self else { return }
                    guard let image, error == nil else {
                        self.debugLog("preview: capture window \(id) failed: \(error?.localizedDescription ?? "unknown")")
                        return
                    }
                    let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
                    self.debugLog("preview: captured window \(id) \(image.width)x\(image.height)")
                    self.stateQueue.async {
                        // 若已有更新的抓取请求，不让旧结果覆盖缓存
                        if let latest = self.latestToken[id], latest <= token {
                            self.cache[id] = nsImage
                        }
                    }
                    DispatchQueue.main.async {
                        completion(id, nsImage)
                    }
                }
            }
        }
    }

    /// 触发系统“屏幕录制”授权提示（每个进程只触发一次）
    private func requestPermissionIfNeeded() {
        guard !permissionRequested else { return }
        permissionRequested = true
        _ = CGRequestScreenCaptureAccess()
    }

    @available(macOS 14.0, *)
    private func makeConfiguration(for window: SCWindow) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let width = max(1, window.frame.width)
        let height = max(1, window.frame.height)
        let scale = min(maxPixelWidth / width, maxPixelHeight / height)
        configuration.width = max(32, Int((width * scale).rounded()))
        configuration.height = max(32, Int((height * scale).rounded()))
        configuration.showsCursor = false
        configuration.scalesToFit = true
        return configuration
    }
}
