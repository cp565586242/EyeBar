import AppKit

/// 切换面板里的应用条目列表：支持横向（一排卡片）与纵向（缩略图 + 应用名）两种排列。
/// 顶部浮框与屏幕中间的 ⌘Tab 面板共用这个视图。
final class SwitcherListView: NSView {
    var onSelectApp: ((AppListProvider.RunningApp) -> Void)?

    private var itemViews: [AppIconView] = []
    private var hoveredIndex: Int?
    private var isExpandedState = false
    private var previewGeneration = 0

    /// 列表内容区可用宽度（横向排列时应用过多会等比缩小格子）
    var availableWidth: CGFloat = 0 {
        didSet {
            guard availableWidth != oldValue else { return }
            needsLayout = true
        }
    }

    private(set) var arrangement: SwitcherLayout = .horizontal

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setLayout(_ newLayout: SwitcherLayout) {
        arrangement = newLayout
        needsLayout = true
    }

    // MARK: - 尺寸

    /// 给定应用数量时列表需要的内容尺寸（不含面板内边距）
    func contentSize(for count: Int, maxWidth: CGFloat) -> NSSize {
        let n = max(1, count)
        switch arrangement {
        case .horizontal:
            let nominal = CGFloat(n) * SwitcherMetrics.cellWidth
            let minimum = CGFloat(n) * SwitcherMetrics.tightMinCellWidth
            let width = max(minimum, min(nominal, maxWidth))
            return NSSize(width: width, height: SwitcherMetrics.cardRowHeight)
        case .vertical:
            let width = min(SwitcherMetrics.verticalListWidth, maxWidth)
            return NSSize(width: width, height: SwitcherMetrics.verticalListHeight(count: n))
        }
    }

    // MARK: - 应用列表

    func updateApps(_ apps: [AppListProvider.RunningApp]) {
        previewGeneration += 1
        let generation = previewGeneration

        itemViews.forEach { $0.removeFromSuperview() }
        itemViews.removeAll()
        hoveredIndex = nil

        let style: AppIconView.Style = arrangement == .horizontal ? .card : .row
        for (index, app) in apps.enumerated() {
            let view = AppIconView(app: app, order: index + 1, style: style)
            view.onClick = { [weak self] app in
                self?.onSelectApp?(app)
            }
            addSubview(view)
            itemViews.append(view)
        }

        // 先显示缓存中的预览图，再异步抓取最新窗口缩略图
        for view in itemViews {
            if let cached = WindowPreviewProvider.shared.cachedPreview(for: view.app.windowID) {
                view.setPreview(cached, animated: false)
            }
        }
        let windowIDs = apps.compactMap { $0.windowID }
        if !windowIDs.isEmpty {
            WindowPreviewProvider.shared.refreshPreviews(for: windowIDs) { [weak self] windowID, image in
                guard let self, self.previewGeneration == generation else { return }
                for view in self.itemViews where view.app.windowID == windowID {
                    view.setPreview(image)
                }
            }
        }

        needsLayout = true
        layoutSubtreeIfNeeded()

        if isExpandedState {
            playItemsAppear()
        }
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
            itemViews.forEach { $0.resetInstant() }
        }
    }

    private func playItemsAppear() {
        needsLayout = true
        layoutSubtreeIfNeeded()
        // 等面板尺寸基本到位后再逐个出现，避免条目挤在一起 / 被裁切产生抖动
        for (index, view) in itemViews.enumerated() {
            view.playAppear(delay: 0.12 + Double(index) * 0.02)
        }
    }

    // MARK: - 布局

    override func layout() {
        super.layout()
        layoutItems()
    }

    private func layoutItems() {
        guard !itemViews.isEmpty else { return }

        switch arrangement {
        case .horizontal:
            let nominal = CGFloat(itemViews.count) * SwitcherMetrics.cellWidth
            let available = availableWidth > 0 ? availableWidth : nominal
            let factor = min(1, available / nominal)
            let widths = itemViews.map { _ in
                max(SwitcherMetrics.tightMinCellWidth, floor(SwitcherMetrics.cellWidth * factor))
            }
            let total = widths.reduce(0, +)
            var x = max(0, (bounds.width - total) / 2)
            for (index, view) in itemViews.enumerated() {
                let frame = NSRect(x: round(x), y: 0, width: widths[index], height: bounds.height)
                x += widths[index]
                apply(frame: frame, to: view)
            }
        case .vertical:
            let rowHeight = SwitcherMetrics.verticalRowHeight
            var y: CGFloat = 0
            for view in itemViews {
                let frame = NSRect(x: 0, y: y, width: bounds.width, height: rowHeight)
                y += rowHeight + SwitcherMetrics.verticalRowSpacing
                apply(frame: frame, to: view)
            }
        }
    }

    private func apply(frame: NSRect, to view: AppIconView) {
        guard view.frame != frame else { return }
        let sizeChanged = view.frame.size != frame.size
        view.frame = frame
        if sizeChanged {
            view.needsLayout = true
            view.layoutSubtreeIfNeeded()
        }
    }

    // MARK: - 悬停 / 选中

    /// point 为本视图父视图坐标系里的点；current 为当前高亮的下标。
    /// 鼠标停在两个条目交界处时保留一定缓冲，避免高亮来回切换。
    func itemIndex(at point: NSPoint, current: Int?) -> Int? {
        guard isExpandedState, !isHidden else { return nil }
        let local = superview.map { convert(point, from: $0) } ?? point

        guard let current, current >= 0, current < itemViews.count else {
            return itemViews.firstIndex { $0.frame.contains(local) }
        }
        let hysteresis: CGFloat = 3
        if itemViews[current].frame.insetBy(dx: -hysteresis, dy: 0).contains(local) {
            return current
        }
        return itemViews.firstIndex { $0.frame.contains(local) }
    }

    func setHoveredIndex(_ index: Int?) {
        guard index != hoveredIndex else { return }
        if let old = hoveredIndex, old >= 0, old < itemViews.count {
            itemViews[old].setHovered(false)
        }
        hoveredIndex = index
        if let new = index, new >= 0, new < itemViews.count {
            itemViews[new].setHovered(true)
        }
    }
}
