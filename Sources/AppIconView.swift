import AppKit

/// 切换面板里的单个应用条目，支持两种样式：
/// - `.card`：横向卡片，预览图铺满整个卡片，应用图标居中叠放，左上角为顺序编号；
/// - `.row`：纵向行，左侧是预览缩略图（左上角编号 + 居中图标），右侧是应用名称。
final class AppIconView: NSView {
    enum Style {
        case card
        case row
    }

    // 横向卡片
    private static let cornerRadius: CGFloat = 8
    private static let iconSize: CGFloat = 40
    private static let badgeSize: CGFloat = 16
    private static let baseInsetX: CGFloat = 7
    private static let baseInsetY: CGFloat = 5
    private static let hoverInsetX: CGFloat = 4
    private static let hoverInsetY: CGFloat = 2

    // 纵向行
    private static let rowThumbWidth: CGFloat = 96
    private static let rowThumbHeight: CGFloat = 52
    private static let rowThumbIconSize: CGFloat = 26
    private static let rowThumbBadgeSize: CGFloat = 14
    private static let rowThumbRadius: CGFloat = 6
    private static let rowLeading: CGFloat = 8
    private static let rowNameSpacing: CGFloat = 12
    private static let rowTrailing: CGFloat = 10

    let app: AppListProvider.RunningApp
    let style: Style
    var onClick: ((AppListProvider.RunningApp) -> Void)?

    private let cardBackgroundView = NSView()
    private let previewImageView = NSImageView()
    private let selectionOverlay = NSView()
    private let iconView = NSImageView()
    private let badgeView = NSView()
    private let badgeLabel = NSTextField(labelWithString: "")
    private let nameLabel = NSTextField(labelWithString: "")

    private var isHovered = false
    private var appearToken = 0
    private var isAppearing = false

    init(app: AppListProvider.RunningApp, order: Int, style: Style = .card) {
        self.app = app
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true

        let radius = style == .card ? Self.cornerRadius : Self.rowThumbRadius

        // 底色（预览图按比例居中显示，比例不一致时四周留出深色边）
        cardBackgroundView.wantsLayer = true
        cardBackgroundView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.46).cgColor
        cardBackgroundView.layer?.cornerRadius = radius
        cardBackgroundView.layer?.cornerCurve = .continuous
        cardBackgroundView.layer?.borderWidth = 1
        cardBackgroundView.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        addSubview(cardBackgroundView)

        // 窗口预览图（没有可见窗口 / 未授权 / 抓取失败时保持透明，只显示居中的应用图标）
        previewImageView.imageScaling = .scaleProportionallyUpOrDown
        previewImageView.imageAlignment = .alignCenter
        previewImageView.isEditable = false
        previewImageView.wantsLayer = true
        previewImageView.layer?.cornerRadius = radius
        previewImageView.layer?.cornerCurve = .continuous
        previewImageView.layer?.masksToBounds = true
        previewImageView.layer?.contentsGravity = .resizeAspect
        previewImageView.layer?.minificationFilter = .trilinear
        previewImageView.layer?.magnificationFilter = .linear
        previewImageView.alphaValue = 0
        addSubview(previewImageView)

        // 悬停/选中高亮描边
        selectionOverlay.wantsLayer = true
        selectionOverlay.layer?.backgroundColor = (style == .card
            ? NSColor.clear
            : NSColor.white.withAlphaComponent(0.16)).cgColor
        selectionOverlay.layer?.cornerRadius = style == .card ? radius : 8
        selectionOverlay.layer?.cornerCurve = .continuous
        selectionOverlay.layer?.borderWidth = style == .card ? 2 : 0
        selectionOverlay.layer?.borderColor = NSColor.white.withAlphaComponent(0.92).cgColor
        selectionOverlay.alphaValue = 0
        // 纵向行的整行高亮要垫在缩略图下面
        if style == .row { addSubview(selectionOverlay, positioned: .below, relativeTo: cardBackgroundView) }
        else { addSubview(selectionOverlay) }

        // 应用图标：居中叠放在预览图之上，带阴影保证在亮色预览上也清晰可见
        iconView.image = app.icon
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.imageAlignment = .alignCenter
        iconView.isEditable = false
        iconView.wantsLayer = true
        iconView.layer?.contentsGravity = .resizeAspect
        iconView.layer?.minificationFilter = .trilinear
        iconView.layer?.magnificationFilter = .linear
        iconView.layer?.shadowColor = NSColor.black.cgColor
        iconView.layer?.shadowOpacity = 0.7
        iconView.layer?.shadowRadius = 6
        iconView.layer?.shadowOffset = CGSize(width: 0, height: -1)
        iconView.alphaValue = 0
        addSubview(iconView)

        // 左上角顺序编号（从 1 开始）
        badgeView.wantsLayer = true
        badgeView.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.94).cgColor
        badgeView.layer?.cornerRadius = 5
        badgeView.layer?.cornerCurve = .continuous
        addSubview(badgeView)

        badgeLabel.stringValue = "\(order)"
        badgeLabel.font = .monospacedDigitSystemFont(ofSize: style == .card ? 10 : 9, weight: .bold)
        badgeLabel.textColor = .black
        badgeLabel.alignment = .center
        badgeLabel.lineBreakMode = .byClipping
        badgeLabel.usesSingleLineMode = true
        badgeLabel.isBezeled = false
        badgeLabel.drawsBackground = false
        badgeLabel.isEditable = false
        badgeLabel.isSelectable = false
        addSubview(badgeLabel)

        // 纵向行右侧的应用名称
        if style == .row {
            nameLabel.stringValue = app.name
            nameLabel.font = .systemFont(ofSize: 15, weight: .medium)
            nameLabel.textColor = NSColor.white.withAlphaComponent(0.94)
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.usesSingleLineMode = true
            nameLabel.isBezeled = false
            nameLabel.drawsBackground = false
            nameLabel.isEditable = false
            nameLabel.isSelectable = false
            nameLabel.alphaValue = 0
            addSubview(nameLabel)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            window.invalidateCursorRects(for: self)
        }
    }

    // MARK: - Layout

    /// 卡片 / 缩略图的主区域
    private func cardFrame(hovered: Bool) -> NSRect {
        switch style {
        case .card:
            let dx = hovered ? Self.hoverInsetX : Self.baseInsetX
            let dy = hovered ? Self.hoverInsetY : Self.baseInsetY
            return NSRect(
                x: dx,
                y: dy,
                width: max(0, bounds.width - dx * 2),
                height: max(0, bounds.height - dy * 2)
            )
        case .row:
            // 纵向行不做悬停放大，避免文字和缩略图位置跳动；只做整行高亮
            let height = min(Self.rowThumbHeight, max(0, bounds.height - 6))
            let width = min(Self.rowThumbWidth, max(0, bounds.width - Self.rowLeading - Self.rowNameSpacing - 40))
            return NSRect(
                x: Self.rowLeading,
                y: round((bounds.height - height) / 2),
                width: width,
                height: height
            )
        }
    }

    /// 弹出动画起点：比静止卡片小一圈并居中
    private var appearingCardFrame: NSRect {
        let base = cardFrame(hovered: false)
        return base.insetBy(dx: min(10, base.width / 2), dy: min(6, base.height / 2))
    }

    /// 应用图标始终位于主区域正中央
    private func iconFrame(for card: NSRect) -> NSRect {
        let wanted = style == .card ? Self.iconSize : Self.rowThumbIconSize
        let size = min(wanted, card.width, card.height)
        return NSRect(
            x: round(card.midX - size / 2),
            y: round(card.midY - size / 2),
            width: size,
            height: size
        )
    }

    /// 编号固定在主区域左上角（悬停放大时不会跳动）
    private var badgeFrame: NSRect {
        let base = cardFrame(hovered: false)
        let size = style == .card ? Self.badgeSize : Self.rowThumbBadgeSize
        return NSRect(
            x: round(base.minX - 4),
            y: round(base.minY - 4),
            width: size,
            height: size
        )
    }

    /// 纵向行整行高亮区域
    private var rowHighlightFrame: NSRect {
        NSRect(x: 0, y: 1, width: bounds.width, height: max(0, bounds.height - 2))
    }

    private var nameLabelFrame: NSRect {
        let card = cardFrame(hovered: false)
        let x = card.maxX + Self.rowNameSpacing
        let height = ceil(nameLabel.intrinsicContentSize.height)
        return NSRect(
            x: x,
            y: round((bounds.height - height) / 2),
            width: max(0, bounds.width - x - Self.rowTrailing),
            height: height
        )
    }

    override func layout() {
        super.layout()
        applyFrames(card: cardFrame(hovered: isHovered))
        let badge = badgeFrame
        badgeView.frame = badge
        badgeLabel.frame = badge
        if style == .row {
            selectionOverlay.frame = rowHighlightFrame
            nameLabel.frame = nameLabelFrame
        }
    }

    private func applyFrames(card: NSRect) {
        cardBackgroundView.frame = card
        previewImageView.frame = card
        if style == .card { selectionOverlay.frame = card }
        iconView.frame = iconFrame(for: card)
    }

    // MARK: - 预览图

    /// 设置窗口预览图：预览图淡入显示在居中的应用图标下方
    func setPreview(_ image: NSImage?, animated: Bool = true) {
        guard let image else { return }
        if previewImageView.image === image && previewImageView.alphaValue > 0 { return }
        previewImageView.image = image
        // 弹出动画尚未开始时只保存图片，等动画统一控制透明度
        if isAppearing { return }
        guard animated, window != nil else {
            previewImageView.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            previewImageView.animator().alphaValue = 1
        }
    }

    // MARK: - Hover

    func setHovered(_ hovered: Bool) {
        guard hovered != isHovered else { return }
        isHovered = hovered

        switch style {
        case .card:
            let card = cardFrame(hovered: hovered)
            let icon = iconFrame(for: card)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: hovered ? .easeOut : .easeInEaseOut)
                cardBackgroundView.animator().frame = card
                previewImageView.animator().frame = card
                selectionOverlay.animator().frame = card
                selectionOverlay.animator().alphaValue = hovered ? 1 : 0
                iconView.animator().frame = icon
            }
        case .row:
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                selectionOverlay.animator().alphaValue = hovered ? 1 : 0
                nameLabel.animator().textColor = hovered
                    ? NSColor.white
                    : NSColor.white.withAlphaComponent(0.94)
            }
        }
    }

    // MARK: - 出现 / 重置

    /// 条目出现：横向卡片从小到大弹出（带轻微回弹），纵向行直接淡入
    func playAppear(delay: Double) {
        appearToken += 1
        let token = appearToken
        isAppearing = true

        isHovered = false
        selectionOverlay.alphaValue = 0
        setContentAlpha(0)
        if style == .card {
            applyFrames(card: appearingCardFrame)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.appearToken == token, self.window != nil else { return }
            self.isAppearing = false
            let card = self.cardFrame(hovered: false)
            let icon = self.iconFrame(for: card)
            NSAnimationContext.runAnimationGroup { ctx in
                if self.style == .card {
                    ctx.duration = 0.32
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.22, 0.45, 1.0)
                    self.cardBackgroundView.animator().frame = card
                    self.previewImageView.animator().frame = card
                    self.selectionOverlay.animator().frame = card
                    self.iconView.animator().frame = icon
                } else {
                    ctx.duration = 0.18
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                }
                self.cardBackgroundView.animator().alphaValue = 1
                self.iconView.animator().alphaValue = 1
                self.badgeView.animator().alphaValue = 1
                self.badgeLabel.animator().alphaValue = 1
                self.nameLabel.animator().alphaValue = 1
                if self.previewImageView.image != nil {
                    self.previewImageView.animator().alphaValue = 1
                }
            }
        }
    }

    /// 立即回到静止状态（用于收起面板）
    func resetInstant() {
        appearToken += 1
        isAppearing = false
        isHovered = false
        selectionOverlay.alphaValue = 0
        applyFrames(card: cardFrame(hovered: false))
        setContentAlpha(1)
        previewImageView.alphaValue = previewImageView.image != nil ? 1 : 0
        if style == .row {
            nameLabel.textColor = NSColor.white.withAlphaComponent(0.94)
        }
    }

    private func setContentAlpha(_ alpha: CGFloat) {
        cardBackgroundView.alphaValue = alpha
        iconView.alphaValue = alpha
        badgeView.alphaValue = alpha
        badgeLabel.alphaValue = alpha
        nameLabel.alphaValue = alpha
        previewImageView.alphaValue = alpha
    }

    // MARK: - 点击

    override func mouseDown(with event: NSEvent) {
        onClick?(app)
    }
}
