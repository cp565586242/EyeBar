import AppKit

/// 切换面板的通用几何常量（顶部浮框与屏幕中间的 ⌘Tab 面板共用）
enum SwitcherMetrics {
    // 横向卡片
    static let cellWidth: CGFloat = 140
    static let tightMinCellWidth: CGFloat = 100
    static let cardRowHeight: CGFloat = 92
    static let horizontalPadding: CGFloat = 20

    // 纵向行（左侧预览缩略图 + 右侧应用名）
    static let verticalRowHeight: CGFloat = 58
    static let verticalRowSpacing: CGFloat = 2
    static let verticalListWidth: CGFloat = 320
    static let verticalPadding: CGFloat = 12

    /// 当前排列方式下内容区左右内边距
    static func padding(for layout: SwitcherLayout) -> CGFloat {
        switch layout {
        case .horizontal: return horizontalPadding
        case .vertical: return verticalPadding
        }
    }

    /// 纵向列表的总高度（不含上下内边距）
    static func verticalListHeight(count: Int) -> CGFloat {
        let n = max(1, count)
        return CGFloat(n) * verticalRowHeight + CGFloat(max(0, n - 1)) * verticalRowSpacing
    }

    /// 横向卡片行的总宽度（不含左右内边距）
    static func horizontalRowWidth(count: Int) -> CGFloat {
        CGFloat(max(1, count)) * cellWidth
    }

    /// 宽度取偶数，避免面板中心 ±0.5pt 抖动
    static func evenWidth(_ width: CGFloat) -> CGFloat {
        max(2, (width / 2).rounded(.down) * 2)
    }
}
