import AppKit

/// 一条剪贴板历史记录
struct ClipboardItem {
    enum Kind {
        case text
        case image
        case file
        case other
    }

    let id = UUID()
    let kind: Kind
    /// 主标题（文本内容 / 文件名 / 类型名）
    let title: String
    /// 右侧副信息（“N 字符” / “宽 × 高” / “文件”）
    let meta: String
    let createdAt: Date
    /// 图片缩略图（仅图片类型有值，已按最大边缩放）
    let thumbnail: NSImage?
    /// 写回剪贴板用的原始数据（按类型保存，保证粘贴结果与原来一致）
    let payload: [(type: NSPasteboard.PasteboardType, data: Data)]

    var hasPreview: Bool { thumbnail != nil }
}

/// 剪贴板面板顶部的分类
enum ClipboardCategory: String, CaseIterable {
    case all
    case text
    case image
    case file

    var displayName: String {
        switch self {
        case .all: return "全部"
        case .text: return "文本"
        case .image: return "图像"
        case .file: return "文件"
        }
    }

    /// SF Symbol 名称（系统没有该符号时返回 nil，界面只显示文字）
    var symbolName: String? {
        switch self {
        case .all: return "doc.on.clipboard"
        case .text: return "text.alignleft"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    /// 空列表时的占位文案
    var emptyText: String {
        switch self {
        case .all: return "剪贴板暂无内容，复制点什么试试"
        case .text: return "还没有复制过文本"
        case .image: return "还没有复制过图片"
        case .file: return "还没有复制过文件"
        }
    }

    func matches(_ item: ClipboardItem) -> Bool {
        switch self {
        case .all: return true
        case .text: return item.kind == .text
        case .image: return item.kind == .image
        case .file: return item.kind == .file
        }
    }
}

/// 剪贴板历史：轮询系统剪贴板变化，只存在内存里（退出即清空，不落盘）
final class ClipboardStore {
    /// 最多保留最近 9 条
    static let maxItems = 9

    private(set) var items: [ClipboardItem] = []
    /// 当前分类（切换后触发 onChange，界面按新分类重新渲染）
    var filter: ClipboardCategory = .all {
        didSet {
            guard filter != oldValue else { return }
            onChange?()
        }
    }
    /// 按当前分类过滤后的列表（面板实际显示的条目）
    var visibleItems: [ClipboardItem] {
        filter == .all ? items : items.filter { filter.matches($0) }
    }
    /// 历史变化回调（主线程）
    var onChange: (() -> Void)?

    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?

    /// 单个类型的数据上限，避免超大文件把内存撑爆
    private static let maxPayloadBytes = 64 * 1024 * 1024
    private static let thumbnailMaxDimension: CGFloat = 640

    private static let textTypes: [NSPasteboard.PasteboardType] = [
        .string,
        NSPasteboard.PasteboardType("public.utf8-plain-text"),
        .rtf,
        .html,
    ]
    private static let imageTypeNames: [String] = [
        "public.png", "public.tiff", "public.jpeg", "com.compuserve.gif",
        "public.heic", "org.webmproject.webp",
    ]

    init() {
        lastChangeCount = pasteboard.changeCount
        // 启动时先把当前剪贴板里的内容记为第一条，否则面板一开始是空的
        capture()
        start()
    }

    deinit { stop() }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.35, repeats: true) { [weak self] _ in
            self?.poll()
        }
        t.tolerance = 0.05
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - 轮询

    private func poll() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        capture()
    }

    private func capture() {
        guard let first = pasteboard.pasteboardItems?.first else { return }

        var payload: [(type: NSPasteboard.PasteboardType, data: Data)] = []
        for type in first.types {
            guard let data = first.data(forType: type), data.count <= Self.maxPayloadBytes else { continue }
            payload.append((type: type, data: data))
        }
        guard !payload.isEmpty else { return }

        guard let item = makeItem(from: payload) else { return }

        // 与已有记录完全相同：不新增，只把它挪到最前面并刷新时间
        if let index = items.firstIndex(where: { Self.samePayload($0.payload, item.payload) }) {
            var moved = items.remove(at: index)
            moved = ClipboardItem(
                kind: moved.kind,
                title: moved.title,
                meta: moved.meta,
                createdAt: item.createdAt,
                thumbnail: moved.thumbnail,
                payload: moved.payload
            )
            items.insert(moved, at: 0)
        } else {
            items.insert(item, at: 0)
        }

        if items.count > Self.maxItems {
            items.removeLast(items.count - Self.maxItems)
        }
        onChange?()
    }

    private func makeItem(from payload: [(type: NSPasteboard.PasteboardType, data: Data)]) -> ClipboardItem? {
        let types = payload.map { $0.type }

        // 文本
        if let text = plainText(from: payload, types: types) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let single = text.replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
            return ClipboardItem(
                kind: .text,
                title: single,
                meta: "\(text.count) 字符",
                createdAt: Date(),
                thumbnail: nil,
                payload: payload
            )
        }

        // 图片
        if let raw = types.first(where: { Self.imageTypeNames.contains($0.rawValue) }),
           let data = payload.first(where: { $0.type == raw })?.data,
           let image = NSImage(data: data) {
            let size = Self.pixelSize(of: image)
            return ClipboardItem(
                kind: .image,
                title: "图片",
                meta: "\(size.width) × \(size.height)",
                createdAt: Date(),
                thumbnail: Self.downscale(image),
                payload: payload
            )
        }

        // 文件
        if let urlData = payload.first(where: { $0.type == .fileURL })?.data,
           let url = URL(dataRepresentation: urlData, relativeTo: nil) {
            return ClipboardItem(
                kind: .file,
                title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                meta: "文件",
                createdAt: Date(),
                thumbnail: nil,
                payload: payload
            )
        }

        // 其他无法预览的类型
        let name = types.first?.rawValue ?? "未知类型"
        return ClipboardItem(
            kind: .other,
            title: "无法预览的内容",
            meta: name,
            createdAt: Date(),
            thumbnail: nil,
            payload: payload
        )
    }

    private func plainText(from payload: [(type: NSPasteboard.PasteboardType, data: Data)], types: [NSPasteboard.PasteboardType]) -> String? {
        for type in Self.textTypes where types.contains(type) {
            guard let data = payload.first(where: { $0.type == type })?.data else { continue }
            switch type {
            case .rtf:
                if let attr = try? NSAttributedString(
                    data: data,
                    options: [.documentType: NSAttributedString.DocumentType.rtf],
                    documentAttributes: nil
                ), !attr.string.isEmpty {
                    return attr.string
                }
            case .html:
                if let attr = try? NSAttributedString(
                    data: data,
                    options: [.documentType: NSAttributedString.DocumentType.html],
                    documentAttributes: nil
                ), !attr.string.isEmpty {
                    return attr.string
                }
            default:
                if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    // MARK: - 写回

    /// 把某条历史写回系统剪贴板；不会因此新增一条历史
    func write(_ item: ClipboardItem) {
        pasteboard.clearContents()
        for entry in item.payload {
            pasteboard.setData(entry.data, forType: entry.type)
        }
        lastChangeCount = pasteboard.changeCount
    }

    // MARK: - 辅助

    private static func samePayload(
        _ lhs: [(type: NSPasteboard.PasteboardType, data: Data)],
        _ rhs: [(type: NSPasteboard.PasteboardType, data: Data)]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) where a.type != b.type || a.data != b.data {
            return false
        }
        return true
    }

    private static func pixelSize(of image: NSImage) -> (width: Int, height: Int) {
        if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            return (rep.pixelsWide, rep.pixelsHigh)
        }
        return (Int(image.size.width), Int(image.size.height))
    }

    /// 按最大边缩放，避免把原始大图直接挂到界面上
    private static func downscale(_ image: NSImage) -> NSImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > thumbnailMaxDimension else { return image }
        let scale = thumbnailMaxDimension / longest
        let newSize = NSSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
        let output = NSImage(size: newSize)
        output.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: NSRect(origin: .zero, size: newSize),
            from: NSRect(origin: .zero, size: size),
            operation: .copy,
            fraction: 1
        )
        output.unlockFocus()
        return output
    }
}

/// 相对时间文案（“刚刚 / N 分钟前”）
enum ClipboardRelativeTime {
    static func string(from date: Date, now: Date = Date()) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        if seconds < 10 { return "刚刚" }
        if seconds < 60 { return "\(seconds) 秒前" }
        if seconds < 3600 { return "\(seconds / 60) 分钟前" }
        if seconds < 86400 { return "\(seconds / 3600) 小时前" }
        return "\(seconds / 86400) 天前"
    }
}
