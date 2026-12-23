import AppKit

/// 浮框内容视图（纯代码布局）：
/// 顶部是居中的时钟（HH:mm / HH:mm:ss）或动态小眼睛；
/// 展开后在下方显示内容列表：后台应用（横向卡片或纵向列表）或剪贴板历史，由设置决定。
final class BarContentView: NSView {
    struct Metrics {
        static let collapsedHeight: CGFloat = 24
        static let headerHeight: CGFloat = 24
        static let bottomPadding: CGFloat = 10
        static let maxCornerRadius: CGFloat = 22
        static let eyesCollapsedWidth: CGFloat = 88
        static let clockPaddingMinutes: CGFloat = 26
        static let clockPaddingSeconds: CGFloat = 27

        /// 兼容旧调用点：内容区高度按当前排列方式计算
        static func expandedHeight(for layout: SwitcherLayout, count: Int) -> CGFloat {
            headerHeight + listHeight(for: layout, count: count) + bottomPadding
        }

        static func listHeight(for layout: SwitcherLayout, count: Int) -> CGFloat {
            switch layout {
            case .horizontal: return SwitcherMetrics.cardRowHeight
            case .vertical: return SwitcherMetrics.verticalListHeight(count: count)
            }
        }

        /// 剪贴板模式下的内容区高度
        static func clipboardExpandedHeight(for items: [ClipboardItem]) -> CGFloat {
            headerHeight + ClipboardMetrics.contentHeight(for: items) + ClipboardMetrics.padding * 2 + bottomPadding
        }
    }

    let clockLabel = NSTextField(labelWithString: "00:00")

    var onSelectApp: ((AppListProvider.RunningApp) -> Void)? {
        didSet { listView.onSelectApp = onSelectApp }
    }

    var onSelectClipboardItem: ((ClipboardItem) -> Void)? {
        didSet { clipboardView.onSelectItem = onSelectClipboardItem }
    }

    var onSelectClipboardCategory: ((ClipboardCategory) -> Void)? {
        didSet { clipboardView.onSelectCategory = onSelectClipboardCategory }
    }

    let listView = SwitcherListView()
    let clipboardView = ClipboardListView()

    private let eyesView = EyesView()
    private var isExpandedState = false
    private var displayMode: BarDisplayMode = .time
    private var animationsEnabled = true
    /// 当前展开内容：后台应用还是剪贴板
    private(set) var content: TopContent = .apps

    /// 图标行可用宽度（由控制器根据屏幕宽度计算；应用过多时会等比缩小格子）
    var iconRowWidth: CGFloat = 0 {
        didSet { listView.availableWidth = iconRowWidth }
    }

    /// 不显示应用名，每个格子使用统一宽度
    static func nominalCellWidth(for name: String) -> CGFloat {
        _ = name
        return SwitcherMetrics.cellWidth
    }

    private static let clockFont: NSFont = {
        let base = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let descriptor = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        return NSFont(descriptor: descriptor, size: 13) ?? base
    }()

    /// 收起状态下胶囊的宽度（根据显示内容自适应，始终为偶数，便于动画时保持居中不抖动）
    static func collapsedWidth(for mode: BarDisplayMode, showSeconds: Bool) -> CGFloat {
        switch mode {
        case .eyes:
            return Metrics.eyesCollapsedWidth
        case .time:
            let sample = showSeconds ? "00:00:00" : "00:00"
            let textWidth = ceil((sample as NSString).size(withAttributes: [.font: clockFont]).width)
            let padding = showSeconds ? Metrics.clockPaddingSeconds : Metrics.clockPaddingMinutes
            let raw = textWidth + padding * 2
            return ceil(raw / 2) * 2
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        layer?.cornerRadius = Metrics.collapsedHeight / 2
        layer?.cornerCurve = .continuous
        // 贴顶样式：只保留底部两个圆角，左上 / 右上为直角
        layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        layer?.masksToBounds = true

        clockLabel.font = Self.clockFont
        clockLabel.textColor = NSColor.white.withAlphaComponent(0.96)
        clockLabel.alignment = .center
        clockLabel.isBezeled = false
        clockLabel.drawsBackground = false
        clockLabel.isEditable = false
        clockLabel.isSelectable = false
        clockLabel.lineBreakMode = .byClipping
        clockLabel.usesSingleLineMode = true
        addSubview(clockLabel)

        eyesView.isHidden = true
        addSubview(eyesView)

        listView.isHidden = true
        addSubview(listView)

        clipboardView.isHidden = true
        addSubview(clipboardView)
    }

    // MARK: - 布局

    override func layout() {
        super.layout()
        layoutContent()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func layoutContent() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.cornerRadius = min(Metrics.maxCornerRadius, bounds.height / 2)
        layer?.maskedCorners = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        CATransaction.commit()

        // 时钟：横向铺满顶部区域并居中绘制，这样窗口宽度动画时文字位置始终等于面板中心，
        // 不会因为逐帧取整而左右闪动；纵向高度固定，展开/收起时也不会上下跳动
        let clockSize = clockLabel.intrinsicContentSize
        let clockH = ceil(clockSize.height)
        clockLabel.frame = NSRect(
            x: 0,
            y: round((Metrics.headerHeight - clockH) / 2),
            width: bounds.width,
            height: clockH
        )

        // 动态小眼睛：同样铺满顶部区域，内部自己按中心定位
        eyesView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: Metrics.headerHeight)

        // 应用列表（横向卡片行 / 纵向列表）
        let listFrame = NSRect(
            x: 0,
            y: Metrics.headerHeight,
            width: bounds.width,
            height: max(0, bounds.height - Metrics.headerHeight - Metrics.bottomPadding)
        )
        listView.frame = listFrame
        clipboardView.frame = listFrame
    }

    // MARK: - 显示模式

    /// 切换“时间 / 动态小眼睛”（立即生效；具体时间文案由控制器设置）
    func applyDisplay(mode: BarDisplayMode) {
        displayMode = mode
        let showEyes = (mode == .eyes)
        clockLabel.isHidden = showEyes
        eyesView.isHidden = !showEyes
        updateEyesAnimation()

        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// 设置面板背景不透明度（1.0 为纯黑，调低后透出桌面；范围 0.3–1.0）
    func applyBackgroundOpacity(_ opacity: Double) {
        let clamped = CGFloat(min(max(opacity, DisplaySettings.minBackgroundOpacity), 1.0))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.backgroundColor = NSColor.black.withAlphaComponent(clamped).cgColor
        CATransaction.commit()
    }

    /// 浮框隐藏时暂停小眼睛动画，显示时恢复
    func setAnimating(_ enabled: Bool) {
        animationsEnabled = enabled
        updateEyesAnimation()
    }

    private func updateEyesAnimation() {
        eyesView.setAnimating(animationsEnabled && displayMode == .eyes && !isHiddenOrHasHiddenAncestor)
    }

    // MARK: - 应用列表

    func updateApps(_ apps: [AppListProvider.RunningApp]) {
        listView.updateApps(apps)
    }

    /// 切换排列方式（会按新样式重建条目）
    func applyLayout(_ layout: SwitcherLayout, apps: [AppListProvider.RunningApp]) {
        listView.setLayout(layout)
        listView.updateApps(apps)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    // MARK: - 剪贴板

    func updateClipboardItems(_ items: [ClipboardItem], category: ClipboardCategory) {
        clipboardView.updateItems(items, category: category)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    // MARK: - 展开内容切换

    /// 切换展开内容（后台应用 / 剪贴板）：只显示对应列表
    func applyContent(_ newContent: TopContent) {
        content = newContent
        let showApps = (newContent == .apps)
        if showApps {
            clipboardView.setExpanded(false)
            if isExpandedState { listView.setExpanded(true) }
        } else {
            listView.setExpanded(false)
            if isExpandedState { clipboardView.setExpanded(true) }
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    // MARK: - 展开状态

    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpandedState else { return }
        isExpandedState = expanded
        let showApps = (content == .apps)
        listView.setExpanded(expanded && showApps)
        clipboardView.setExpanded(expanded && !showApps)
    }

    // MARK: - 悬停

    /// current 为当前高亮的下标；鼠标停在两个条目交界处时保留一定缓冲，避免高亮来回切换
    func iconIndex(at point: NSPoint, current: Int?) -> Int? {
        guard isExpandedState else { return nil }
        if content == .clipboard {
            guard !clipboardView.isHidden else { return nil }
            return clipboardView.itemIndex(at: point, current: current)
        }
        guard !listView.isHidden else { return nil }
        return listView.itemIndex(at: point, current: current)
    }

    func setHoveredIndex(_ index: Int?) {
        if content == .clipboard {
            clipboardView.setHoveredIndex(index)
        } else {
            listView.setHoveredIndex(index)
        }
    }

    override func mouseDown(with event: NSEvent) {
        // 点击空白处不做任何事（也不激活本应用）
    }
}
