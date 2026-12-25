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
    /// 按“显示内容”生成的内容标识，用于去重（同一内容从不同应用复制时 payload 类型可能不同）
    let matchKey: String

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
    private var storedFilter: ClipboardCategory = .all
    /// 当前分类（切换后触发 onChange，界面按新分类重新渲染）
    var filter: ClipboardCategory {
        get { storedFilter }
        set {
            guard storedFilter != newValue else { return }
            storedFilter = newValue
            onChange?()
        }
    }
    /// 静默重置为「全部」：不触发 onChange，由调用方随后自行刷新界面
    func resetFilterSilently() {
        storedFilter = .all
    }
    /// 按当前分类过滤后的列表（面板实际显示的条目）
    var visibleItems: [ClipboardItem] {
        filter == .all ? items : items.filter { filter.matches($0) }
    }
    /// 历史变化回调（主线程）
    var onChange: (() -> Void)?
    /// 条目变化计数（仅捕获到新内容并写入历史时增加；切换分类不增加），供界面区分「列表内容变了」与「只换了分类」
    private(set) var itemsRevision = 0

    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int
    private var timer: Timer?
    /// I/O 队列：读取剪贴板原始载荷与写回（clearContents + writeObjects）都在这里串行执行，
    /// 保证后台捕获读取不会插进写回的“已清空还没写入”中间状态，也不会与主线程 write() 竞争；这里只做数据拷贝，不做解析
    private let ioQueue = DispatchQueue(label: "com.eyebar.clipboard.io", qos: .userInitiated)
    /// 解析队列：HTML / RTF 导入、图片解码与缩略图等耗时操作在后台串行执行，
    /// 避免大段富文本（NSAttributedString 的 HTML 导入可阻塞主线程数秒）卡住主线程导致快捷键没有响应
    private let parseQueue = DispatchQueue(label: "com.eyebar.clipboard.parse", qos: .userInitiated)
    private var captureInFlight = false
    private var capturePending = false
    /// 每次 write() 递增：写回前发起、写回后才完成的捕获携带旧 generation，完成时直接丢弃，
    /// 避免把自身写回当成新复制再次记入历史或覆盖 pending 的捕获
    private var writeGeneration = 0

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
        scheduleCapture()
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
        scheduleCapture()
    }

    /// 发起一次后台捕获：ioQueue 上读取剪贴板原始载荷，parseQueue 上解析，最后回主线程写入历史；
    /// 同一时间只跑一个，期间又有新变化时标记 pending，当前捕获结束后补跑一次最新的
    private func scheduleCapture() {
        if captureInFlight {
            capturePending = true
            return
        }
        captureInFlight = true
        let generation = writeGeneration
        ioQueue.async { [weak self] in
            guard let self else { return }
            let payload = self.readPayload()
            self.parseQueue.async { [weak self] in
                let item = autoreleasepool { () -> ClipboardItem? in
                    guard let self, let payload else { return nil }
                    return self.makeItem(from: payload)
                }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.captureInFlight = false
                    // 写回前发起的捕获已过期：丢弃结果（write() 已清掉 pending，不会补跑自身写回）
                    if let item, generation == self.writeGeneration {
                        self.insert(item)
                    }
                    if self.capturePending {
                        self.capturePending = false
                        self.scheduleCapture()
                    }
                }
            }
        }
    }

    /// ioQueue 上读取当前剪贴板第一条的全部载荷（只读原始数据，不做解析）
    private func readPayload() -> [(type: NSPasteboard.PasteboardType, data: Data)]? {
        guard let first = pasteboard.pasteboardItems?.first else { return nil }

        var payload: [(type: NSPasteboard.PasteboardType, data: Data)] = []
        for type in first.types {
            guard let data = first.data(forType: type), data.count <= Self.maxPayloadBytes else { continue }
            payload.append((type: type, data: data))
        }
        return payload.isEmpty ? nil : payload
    }

    /// 主线程：按显示内容去重：列表里已有同样内容就移除旧记录、把这次复制放到最前面，不重复显示
    private func insert(_ item: ClipboardItem) {
        if let index = items.firstIndex(where: { $0.matchKey == item.matchKey }) {
            items.remove(at: index)
        }
        items.insert(item, at: 0)

        if items.count > Self.maxItems {
            items.removeLast(items.count - Self.maxItems)
        }
        itemsRevision += 1
        onChange?()
    }

    private func makeItem(from payload: [(type: NSPasteboard.PasteboardType, data: Data)]) -> ClipboardItem? {
        let types = payload.map { $0.type }

        // 文件优先：Finder 复制文件时剪贴板同时带 public.file-url 和文件名的纯文本，
        // 若先按文本识别会被显示成文本，所以先判断是否为文件
        if let url = fileURL(from: payload) {
            return ClipboardItem(
                kind: .file,
                title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                meta: "文件",
                createdAt: Date(),
                thumbnail: nil,
                payload: payload,
                matchKey: "file:\(url.standardizedFileURL.path)"
            )
        }

        // 文本：去掉首尾空白（空格 / 换行 / 制表符），显示、字符数与写回剪贴板的内容都用裁剪后的文本
        var hasBlankText = false
        if let text = plainText(from: payload, types: types) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let single = trimmed.replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                let storedPayload = trimmed == text ? payload : Self.trimmedPayload(payload, trimmed: trimmed)
                return ClipboardItem(
                    kind: .text,
                    title: single,
                    meta: "\(trimmed.count) 字符",
                    createdAt: Date(),
                    thumbnail: nil,
                    payload: storedPayload,
                    matchKey: "text:\(single)"
                )
            }
            // 纯空白文本不单独记录；但有的应用会同时附带图片（空白文本 + 图片数据），继续往下按图片识别
            hasBlankText = true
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
                payload: payload,
                matchKey: Self.imageMatchKey(of: image, pixelSize: size)
            )
        }

        // 只有空白文本、没有可识别的图片时不记录
        if hasBlankText { return nil }

        // 其他无法预览的类型
        let name = types.first?.rawValue ?? "未知类型"
        return ClipboardItem(
            kind: .other,
            title: "无法预览的内容",
            meta: name,
            createdAt: Date(),
            thumbnail: nil,
            payload: payload,
            matchKey: "other:\(Self.payloadMatchKey(payload))"
        )
    }

    /// 从剪贴板载荷中解析文件 URL：优先 public.file-url；旧式 NSFilenamesPboardType 作为兜底
    private func fileURL(from payload: [(type: NSPasteboard.PasteboardType, data: Data)]) -> URL? {
        if let urlData = payload.first(where: { $0.type == .fileURL })?.data,
           let url = URL(dataRepresentation: urlData, relativeTo: nil),
           !url.path.isEmpty {
            return url
        }
        if let namesData = payload.first(where: { $0.type.rawValue == "NSFilenamesPboardType" })?.data,
           let names = try? PropertyListSerialization.propertyList(from: namesData, options: [], format: nil) as? [String],
           let first = names.first, !first.isEmpty {
            return URL(fileURLWithPath: first)
        }
        return nil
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
        // 写回会使此前发起、尚未完成的捕获过期；同时清掉 pending，避免之后重新捕获到这次写回自身
        writeGeneration += 1
        capturePending = false

        let pbItem = NSPasteboardItem()
        for entry in item.payload {
            pbItem.setData(entry.data, forType: entry.type)
        }
        ioQueue.sync {
            // 注意 writeObjects 只追加、不会清空已有内容，必须先 clearContents()；
            // 两步都在 ioQueue 内串行完成，后台捕获读取不会插在中间
            pasteboard.clearContents()
            pasteboard.writeObjects([pbItem])
            lastChangeCount = pasteboard.changeCount
        }
    }

    // MARK: - 辅助

    private static let plainTextTypeNames: Set<String> = [
        NSPasteboard.PasteboardType.string.rawValue, // public.utf8-plain-text
        "NSStringPboardType",
    ]
    private static let rtfTypeNames: Set<String> = [
        NSPasteboard.PasteboardType.rtf.rawValue,
        "NeXT Rich Text Format v1.0 pasteboard type",
    ]
    private static let htmlTypeNames: Set<String> = [
        NSPasteboard.PasteboardType.html.rawValue,
        "Apple HTML pasteboard type",
    ]
    /// 旧式纯文本副本（UTF-16 等），裁剪后直接丢弃，避免写回时被某些应用优先读到未裁剪的文本
    private static let legacyPlainTextTypeNames: Set<String> = [
        "public.utf16-external-plain-text",
        "CorePasteboardFlavorType 0x75743136",
    ]

    /// 文本去首尾空白后同步裁剪写回用的载荷：纯文本类型换成裁剪后的 UTF-8；
    /// RTF / HTML 按裁剪后的富文本重新编码（保留其余样式），解析失败则丢弃该类型
    private static func trimmedPayload(
        _ payload: [(type: NSPasteboard.PasteboardType, data: Data)],
        trimmed: String
    ) -> [(type: NSPasteboard.PasteboardType, data: Data)] {
        let utf8 = trimmed.data(using: .utf8)
        let trimmedRTF = trimmedRichData(payload, types: rtfTypeNames, documentType: .rtf)
        let trimmedHTML = trimmedRichData(payload, types: htmlTypeNames, documentType: .html)
        var result: [(type: NSPasteboard.PasteboardType, data: Data)] = []
        for entry in payload {
            let name = entry.type.rawValue
            if plainTextTypeNames.contains(name) {
                if let utf8 { result.append((entry.type, utf8)) }
            } else if rtfTypeNames.contains(name) {
                if let trimmedRTF { result.append((entry.type, trimmedRTF)) }
            } else if htmlTypeNames.contains(name) {
                if let trimmedHTML { result.append((entry.type, trimmedHTML)) }
            } else if legacyPlainTextTypeNames.contains(name) {
                continue
            } else {
                result.append(entry)
            }
        }
        return result
    }

    /// 解析富文本（RTF / HTML），裁掉首尾空白后按原格式重新编码
    private static func trimmedRichData(
        _ payload: [(type: NSPasteboard.PasteboardType, data: Data)],
        types: Set<String>,
        documentType: NSAttributedString.DocumentType
    ) -> Data? {
        for entry in payload where types.contains(entry.type.rawValue) {
            guard let attributed = try? NSAttributedString(
                data: entry.data,
                options: [.documentType: documentType],
                documentAttributes: nil
            ) else { continue }
            let ns = attributed.string as NSString
            var start = 0
            var end = ns.length
            while start < end, isWhitespace(ns.character(at: start)) { start += 1 }
            while end > start, isWhitespace(ns.character(at: end - 1)) { end -= 1 }
            guard end > start else { continue }
            let sub = attributed.attributedSubstring(from: NSRange(location: start, length: end - start))
            if let data = try? sub.data(
                from: NSRange(location: 0, length: sub.length),
                documentAttributes: [.documentType: documentType]
            ) {
                return data
            }
        }
        return nil
    }

    private static func isWhitespace(_ unit: unichar) -> Bool {
        guard let scalar = UnicodeScalar(unit) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    /// 图片去重键：按像素内容生成（同一张图以 PNG / TIFF 等不同格式复制也能识别为同一条）
    private static func imageMatchKey(of image: NSImage, pixelSize: (width: Int, height: Int)) -> String {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return "image:\(pixelSize.width)x\(pixelSize.height):\(image.tiffRepresentation?.hashValue ?? 0)"
        }
        let width = cg.width
        let height = cg.height
        // 缩到最大边 256 像素再取摘要：既够区分不同图片，又避免对原图大块数据做哈希
        let maxSide = 256
        let scale = min(1, CGFloat(maxSide) / CGFloat(max(width, height)))
        let w = max(1, Int((CGFloat(width) * scale).rounded()))
        let h = max(1, Int((CGFloat(height) * scale).rounded()))
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        if let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let digest = Data(pixels).hashValue
        return "image:\(width)x\(height):\(w)x\(h):\(digest)"
    }

    /// 其他类型去重键：类型列表 + 各类型数据摘要
    private static func payloadMatchKey(
        _ payload: [(type: NSPasteboard.PasteboardType, data: Data)]
    ) -> String {
        payload
            .map { "\($0.type.rawValue)#\($0.data.count)#\($0.data.hashValue)" }
            .joined(separator: "|")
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
