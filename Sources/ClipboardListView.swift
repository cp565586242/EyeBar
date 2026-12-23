import AppKit

/// 剪贴板面板的几何常量
enum ClipboardMetrics {
    static let listWidth: CGFloat = 480
    static let tabBarHeight: CGFloat = 40
    static let textRowHeight: CGFloat = 56
    static let imageRowHeight: CGFloat = 158
    static let rowSpacing: CGFloat = 2
    static let padding: CGFloat = 12
    static let maxThumbnailWidth: CGFloat = 280
    static let maxThumbnailHeight: CGFloat = 104

    static func rowHeight(for item: ClipboardItem) -> CGFloat {
        item.hasPreview ? imageRowHeight : textRowHeight
    }

    /// 列表总高度（不含上下内边距）；空列表也占一行高度用于显示占位文案
    static func listHeight(for items: [ClipboardItem]) -> CGFloat {
        guard !items.isEmpty else { return textRowHeight }
        let rows = items.reduce(0) { $0 + rowHeight(for: $1) }
        return rows + CGFloat(items.count - 1) * rowSpacing
    }

    /// 面板内容区总高度（分类栏 + 列表）
    static func contentHeight(for items: [ClipboardItem]) -> CGFloat {
        tabBarHeight + listHeight(for: items)
    }

    static func evenWidth(_ width: CGFloat) -> CGFloat {
        max(2, (width / 2).rounded(.down) * 2)
    }
}

// MARK: - 顶部分类栏

/// 剪贴板面板顶部的分类切换（全部 / 文本 / 图像 / 文件），选中项带深色圆角底
private final class ClipboardTabBarView: NSView {
    var onSelect: ((ClipboardCategory) -> Void)?

    private var buttons: [ClipboardCategory: TabButton] = [:]
    private(set) var selected: ClipboardCategory = .all

    /// 单个分类按钮：图标 + 文字，选中时加深色圆角底
    private final class TabButton: NSView {
        let category: ClipboardCategory
        var onClick: (() -> Void)?

        private let background = NSView()
        private let iconView = NSImageView()
        private let label = NSTextField(labelWithString: "")

        init(category: ClipboardCategory) {
            self.category = category
            super.init(frame: .zero)

            background.wantsLayer = true
            background.layer?.cornerRadius = 8
            background.layer?.cornerCurve = .continuous
            // 面板本身是近黑色，选中底用白色半透明才能看出层次
            background.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.16).cgColor
            background.isHidden = true
            addSubview(background)

            iconView.imageScaling = .scaleProportionallyDown
            iconView.imageAlignment = .alignCenter
            iconView.isEditable = false
            if let symbol = category.symbolName,
               let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                iconView.image = image
                iconView.contentTintColor = NSColor.white.withAlphaComponent(0.78)
                addSubview(iconView)
            }

            label.stringValue = category.displayName
            label.font = .systemFont(ofSize: 15, weight: .medium)
            label.lineBreakMode = .byClipping
            label.usesSingleLineMode = true
            addSubview(label)

            applySelected(false)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            onClick?()
        }

        func applySelected(_ isSelected: Bool) {
            background.isHidden = !isSelected
            let color = isSelected ? NSColor.white : NSColor.white.withAlphaComponent(0.62)
            label.textColor = color
            iconView.contentTintColor = color
        }

        override func layout() {
            super.layout()
            background.frame = bounds
            let hasIcon = iconView.image != nil
            let iconSize: CGFloat = hasIcon ? 17 : 0
            let spacing: CGFloat = hasIcon ? 8 : 0
            let labelSize = label.intrinsicContentSize
            let labelWidth = ceil(labelSize.width)
            let labelHeight = ceil(labelSize.height)
            let total = iconSize + spacing + labelWidth
            var x = round((bounds.width - total) / 2)
            let centerY = round(bounds.height / 2)

            if hasIcon {
                iconView.frame = NSRect(
                    x: x,
                    y: round(centerY - iconSize / 2),
                    width: iconSize,
                    height: iconSize
                )
                x += iconSize + spacing
            }
            label.frame = NSRect(
                x: x,
                y: round(centerY - labelHeight / 2),
                width: labelWidth,
                height: labelHeight
            )
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        for category in ClipboardCategory.allCases {
            let button = TabButton(category: category)
            button.onClick = { [weak self] in
                self?.select(category)
            }
            addSubview(button)
            buttons[category] = button
        }
        applySelection()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func select(_ category: ClipboardCategory) {
        guard category != selected else { return }
        selected = category
        applySelection()
        onSelect?(category)
    }

    /// 外部同步当前分类（不触发回调）
    func sync(_ category: ClipboardCategory) {
        guard category != selected else { return }
        selected = category
        applySelection()
    }

    private func applySelection() {
        for (category, button) in buttons {
            button.applySelected(category == selected)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let categories = ClipboardCategory.allCases
        guard !categories.isEmpty else { return }
        let itemWidth = bounds.width / CGFloat(categories.count)
        for (index, category) in categories.enumerated() {
            guard let button = buttons[category] else { continue }
            button.frame = NSRect(
                x: round(CGFloat(index) * itemWidth),
                y: 4,
                width: itemWidth,
                height: max(0, bounds.height - 8)
            )
            button.needsLayout = true
            button.layoutSubtreeIfNeeded()
        }
    }
}

// MARK: - 单行

/// 剪贴板历史的一行：
/// - 左侧居中是序号圆形徽章（文字较大）
/// - 文本 / 文件：标题 + 下方相对时间，右侧「N 字符」
/// - 图片：上方预览缩略图，下方一行左侧相对时间、右侧「宽 × 高」
final class ClipboardRowView: NSView {
    let item: ClipboardItem
    let order: Int
    var onClick: (() -> Void)?

    /// 序号徽章（圆形，左侧垂直居中）
    private static let badgeSize: CGFloat = 34
    /// 徽章左侧边距
    private static let badgeLeading: CGFloat = 14
    /// 徽章右边缘到内容文字的间距
    private static let contentGap: CGFloat = 12

    private let highlight = NSView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "")
    private let metaLabel = NSTextField(labelWithString: "")
    private let indexBadge = NSView()
    private let indexLabel = NSTextField(labelWithString: "")
    private let thumbnailView = NSImageView()

    private static let highlightBorder = NSColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 0.95)

    init(item: ClipboardItem, order: Int) {
        self.item = item
        self.order = order
        super.init(frame: .zero)

        wantsLayer = true

        highlight.wantsLayer = true
        highlight.layer?.cornerRadius = 8
        highlight.layer?.cornerCurve = .continuous
        highlight.layer?.borderWidth = 1.5
        highlight.layer?.borderColor = Self.highlightBorder.cgColor
        highlight.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        highlight.alphaValue = 0
        addSubview(highlight)

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = NSColor.white.withAlphaComponent(0.96)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.usesSingleLineMode = true
        titleLabel.stringValue = item.title
        titleLabel.isHidden = item.hasPreview
        addSubview(titleLabel)

        timeLabel.font = .systemFont(ofSize: 11.5)
        timeLabel.textColor = NSColor.white.withAlphaComponent(0.55)
        timeLabel.lineBreakMode = .byTruncatingTail
        timeLabel.usesSingleLineMode = true
        addSubview(timeLabel)

        metaLabel.font = .systemFont(ofSize: 12.5)
        metaLabel.textColor = NSColor.white.withAlphaComponent(0.62)
        metaLabel.alignment = .right
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.usesSingleLineMode = true
        metaLabel.stringValue = item.meta
        addSubview(metaLabel)

        // 序号：左侧垂直居中的圆形徽章（半透明底 + 细描边 + 大号等宽数字）
        indexBadge.wantsLayer = true
        indexBadge.layer?.cornerRadius = Self.badgeSize / 2
        indexBadge.layer?.cornerCurve = .continuous
        indexBadge.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        indexBadge.layer?.borderWidth = 1
        indexBadge.layer?.borderColor = NSColor.white.withAlphaComponent(0.26).cgColor
        addSubview(indexBadge)

        indexLabel.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        indexLabel.textColor = NSColor.white.withAlphaComponent(0.95)
        indexLabel.alignment = .center
        indexLabel.lineBreakMode = .byClipping
        indexLabel.usesSingleLineMode = true
        indexLabel.stringValue = "\(order)"
        indexBadge.addSubview(indexLabel)

        if let thumbnail = item.thumbnail {
            thumbnailView.image = thumbnail
            thumbnailView.imageScaling = .scaleProportionallyUpOrDown
            thumbnailView.imageAlignment = .alignCenter
            thumbnailView.wantsLayer = true
            thumbnailView.layer?.cornerRadius = 6
            thumbnailView.layer?.cornerCurve = .continuous
            thumbnailView.layer?.masksToBounds = true
            addSubview(thumbnailView)
        }

        refreshTime()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    func refreshTime() {
        timeLabel.stringValue = ClipboardRelativeTime.string(from: item.createdAt)
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        let h = bounds.height

        highlight.frame = NSRect(x: 4, y: 1, width: max(0, w - 8), height: max(0, h - 2))

        let sideInset: CGFloat = 16
        let badgeSize = Self.badgeSize
        let badgeFrame = NSRect(
            x: Self.badgeLeading,
            y: round((h - badgeSize) / 2),
            width: badgeSize,
            height: badgeSize
        )
        indexBadge.frame = badgeFrame
        let indexHeight = ceil(indexLabel.intrinsicContentSize.height)
        indexLabel.frame = NSRect(
            x: 0,
            y: round((badgeSize - indexHeight) / 2),
            width: badgeSize,
            height: indexHeight
        )

        let contentX = Self.badgeLeading + badgeSize + Self.contentGap
        let metaWidth: CGFloat = 96
        let metaX = w - sideInset - metaWidth

        if item.hasPreview {
            // 上方缩略图 + 下方一行信息
            let footerHeight: CGFloat = 34
            let thumbAreaHeight = max(0, h - footerHeight - 6)
            let size = item.thumbnail?.size ?? .zero
            let availableWidth = max(1, w - contentX - sideInset)
            let scale = min(
                ClipboardMetrics.maxThumbnailWidth / max(size.width, 1),
                min(ClipboardMetrics.maxThumbnailHeight, thumbAreaHeight) / max(size.height, 1),
                1
            )
            let thumbSize = NSSize(
                width: max(1, min(size.width * scale, availableWidth)),
                height: max(1, min(size.height * scale, thumbAreaHeight))
            )
            thumbnailView.frame = NSRect(
                x: round(contentX + (availableWidth - thumbSize.width) / 2),
                y: 6,
                width: thumbSize.width,
                height: thumbSize.height
            )

            let footerY = h - footerHeight + 8
            timeLabel.frame = NSRect(x: contentX, y: footerY, width: 220, height: 16)
            metaLabel.frame = NSRect(x: metaX, y: footerY, width: metaWidth, height: 17)
        } else {
            titleLabel.frame = NSRect(
                x: contentX,
                y: 9,
                width: max(0, metaX - contentX - 12),
                height: 20
            )
            timeLabel.frame = NSRect(x: contentX, y: 32, width: 220, height: 15)
            metaLabel.frame = NSRect(x: metaX, y: 12, width: metaWidth, height: 17)
        }
    }

    // MARK: - 状态

    private var appearToken = 0
    private var isAppearing = false

    func setHovered(_ hovered: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            highlight.animator().alphaValue = hovered ? 1 : 0
        }
    }

    /// 淡入并轻微上浮入场（与 AppIconView 一致的错峰节奏）
    func playAppear(delay: TimeInterval) {
        appearToken += 1
        let token = appearToken
        isAppearing = true
        highlight.alphaValue = 0
        alphaValue = 0
        let target = frame
        frame = target.offsetBy(dx: 0, dy: -6)

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.appearToken == token, self.window != nil else { return }
            self.isAppearing = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().alphaValue = 1
                self.animator().frame = target
            }
        }
    }

    func resetInstant() {
        appearToken += 1
        isAppearing = false
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        alphaValue = 1
        highlight.alphaValue = 0
        NSAnimationContext.endGrouping()
    }

    func setContentAlpha(_ alpha: CGFloat) {
        alphaValue = alpha
    }
}

// MARK: - 列表

/// 剪贴板历史列表（顶部浮框在「剪贴板」模式下显示）：顶部分类栏 + 条目列表
final class ClipboardListView: NSView {
    var onSelectItem: ((ClipboardItem) -> Void)?
    /// 切换分类（由 BarController 写入 ClipboardStore.filter 后再回灌）
    var onSelectCategory: ((ClipboardCategory) -> Void)?

    private let tabBar = ClipboardTabBarView()
    private var rowViews: [ClipboardRowView] = []
    private var hoveredIndex: Int?
    private var isExpandedState = false
    private var timeTimer: Timer?

    private let emptyLabel: NSTextField = {
        let label = NSTextField(labelWithString: "剪贴板暂无内容，复制点什么试试")
        label.font = .systemFont(ofSize: 13)
        label.textColor = NSColor.white.withAlphaComponent(0.5)
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.usesSingleLineMode = true
        return label
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        tabBar.onSelect = { [weak self] category in
            self?.onSelectCategory?(category)
        }
        addSubview(tabBar)
        addSubview(emptyLabel)
        emptyLabel.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { timeTimer?.invalidate() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - 尺寸

    func contentSize(for items: [ClipboardItem], maxWidth: CGFloat) -> NSSize {
        NSSize(
            width: min(ClipboardMetrics.listWidth, maxWidth),
            height: ClipboardMetrics.contentHeight(for: items)
        )
    }

    // MARK: - 内容

    func updateItems(_ items: [ClipboardItem], category: ClipboardCategory) {
        tabBar.sync(category)
        rowViews.forEach { $0.removeFromSuperview() }
        rowViews.removeAll()
        hoveredIndex = nil

        emptyLabel.stringValue = category.emptyText
        emptyLabel.isHidden = !items.isEmpty

        for (index, item) in items.enumerated() {
            let view = ClipboardRowView(item: item, order: index + 1)
            view.onClick = { [weak self] in
                self?.onSelectItem?(item)
            }
            addSubview(view)
            rowViews.append(view)
        }

        needsLayout = true
        layoutSubtreeIfNeeded()

        if isExpandedState {
            playItemsAppear()
        }
        updateTimeTimer()
    }

    /// 面板展开期间每 20 秒刷新一次相对时间文案
    private func updateTimeTimer() {
        timeTimer?.invalidate()
        timeTimer = nil
        guard isExpandedState, !rowViews.isEmpty else { return }
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            self?.rowViews.forEach { $0.refreshTime() }
        }
        RunLoop.main.add(timer, forMode: .common)
        timeTimer = timer
    }

    // MARK: - 展开状态

    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpandedState else { return }
        isExpandedState = expanded

        if expanded {
            isHidden = false
            playItemsAppear()
        } else {
            isHidden = true
            hoveredIndex = nil
            rowViews.forEach { $0.resetInstant() }
        }
        updateTimeTimer()
    }

    private func playItemsAppear() {
        needsLayout = true
        layoutSubtreeIfNeeded()
        for (index, view) in rowViews.enumerated() {
            view.playAppear(delay: 0.12 + Double(index) * 0.02)
        }
    }

    // MARK: - 布局

    override func layout() {
        super.layout()
        layoutRows()
    }

    private func layoutRows() {
        let tabHeight = ClipboardMetrics.tabBarHeight
        let listFrame = NSRect(
            x: 0,
            y: tabHeight,
            width: bounds.width,
            height: max(0, bounds.height - tabHeight)
        )
        tabBar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: tabHeight)
        emptyLabel.frame = NSRect(
            x: 0,
            y: tabHeight,
            width: bounds.width,
            height: ClipboardMetrics.textRowHeight
        )

        var y = listFrame.minY
        for view in rowViews {
            let height = ClipboardMetrics.rowHeight(for: view.item)
            let frame = NSRect(x: 0, y: y, width: bounds.width, height: height)
            if view.frame != frame {
                view.frame = frame
                view.needsLayout = true
                view.layoutSubtreeIfNeeded()
            }
            y += height + ClipboardMetrics.rowSpacing
        }
    }

    // MARK: - 悬停 / 选中

    /// point 为本视图父视图坐标系里的点；鼠标停在两行交界处时保留缓冲，避免高亮来回切换
    func itemIndex(at point: NSPoint, current: Int?) -> Int? {
        guard isExpandedState, !isHidden else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point

        guard let current, current >= 0, current < rowViews.count else {
            return rowViews.firstIndex { $0.frame.contains(local) }
        }
        let hysteresis: CGFloat = 3
        if rowViews[current].frame.insetBy(dx: -hysteresis, dy: 0).contains(local) {
            return current
        }
        return rowViews.firstIndex { $0.frame.contains(local) }
    }

    func setHoveredIndex(_ index: Int?) {
        guard index != hoveredIndex else { return }
        if let old = hoveredIndex, old >= 0, old < rowViews.count {
            rowViews[old].setHovered(false)
        }
        hoveredIndex = index
        if let new = index, new >= 0, new < rowViews.count {
            rowViews[new].setHovered(true)
        }
    }
}
