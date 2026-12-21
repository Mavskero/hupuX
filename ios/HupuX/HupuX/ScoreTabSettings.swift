//
//  ScoreTabSettings.swift
//  HupuX
//
//  评分页侧栏分区配置（显隐与排序持久化到 UserDefaults）+ 赛事分区专属矢量图标。
//

import SwiftUI

// MARK: - 评分侧栏自定义配置

@Observable
final class ScoreTabSettings {
    static let shared = ScoreTabSettings()

    private static let visibleKey = "score_sidebar_visible_tags_v1"
    private static let orderKey = "score_sidebar_tag_order_v1"

    private let defaults = UserDefaults.standard

    /// 所有赛事分区的有序列表（包含已隐藏项，供设置页编辑）。
    private(set) var orderedIds: [String]
    /// 当前启用显示的赛事 businessId 集合（始终保证至少有 1 项）。
    private(set) var visibleIds: Set<String>

    private init() {
        let defaultsList = Self.defaultIds
        let validSet = Set(defaultsList)

        let savedOrder = (defaults.stringArray(forKey: Self.orderKey) ?? []).filter { validSet.contains($0) }
        var mergedOrder = savedOrder
        for id in defaultsList where !mergedOrder.contains(id) {
            mergedOrder.append(id)
        }
        self.orderedIds = mergedOrder

        if let savedVisible = defaults.stringArray(forKey: Self.visibleKey) {
            let filtered = Set(savedVisible.filter { validSet.contains($0) })
            // 升级后只补入本次新增的赛事，保留用户已隐藏的分区。
            self.visibleIds = filtered.isEmpty ? validSet : filtered.union(validSet.subtracting(savedOrder))
        } else {
            self.visibleIds = Set(defaultsList)
        }
    }

    private static var defaultIds: [String] {
        SportsLeague.allCases.map(\.businessId)
    }

    private static var tagById: [String: SportsLeague] {
        Dictionary(uniqueKeysWithValues: SportsLeague.allCases.map { ($0.businessId, $0) })
    }

    /// 设置页展示用的完整有序分区列表。
    var allOrderedTags: [SportsLeague] {
        let map = Self.tagById
        return orderedIds.compactMap { map[$0] }
    }

    /// 评分页侧栏与外屏顶栏实际展示的分区列表（至少返回 1 项）。
    var visibleTags: [SportsLeague] {
        let map = Self.tagById
        let list = orderedIds.filter { visibleIds.contains($0) }.compactMap { map[$0] }
        return list.isEmpty ? Array(SportsLeague.allCases.prefix(1)) : list
    }

    /// 是否有别于默认配置（顺序或显隐任一变化）。
    var isCustomized: Bool {
        orderedIds != Self.defaultIds || visibleIds.count != Self.defaultIds.count
    }

    func isEnabled(_ tag: SportsLeague) -> Bool {
        visibleIds.contains(tag.businessId)
    }

    func canDisable(_ tag: SportsLeague) -> Bool {
        !isEnabled(tag) || visibleIds.count > 1
    }

    func setEnabled(_ tag: SportsLeague, enabled: Bool) {
        if enabled {
            visibleIds.insert(tag.businessId)
        } else {
            guard visibleIds.count > 1 else { return }
            visibleIds.remove(tag.businessId)
        }
        persist()
    }

    func toggle(_ tag: SportsLeague) {
        setEnabled(tag, enabled: !isEnabled(tag))
    }

    func canMoveUp(_ tag: SportsLeague) -> Bool {
        guard let idx = orderedIds.firstIndex(of: tag.businessId) else { return false }
        return idx > 0
    }

    func canMoveDown(_ tag: SportsLeague) -> Bool {
        guard let idx = orderedIds.firstIndex(of: tag.businessId) else { return false }
        return idx < orderedIds.count - 1
    }

    func moveUp(_ tag: SportsLeague) {
        guard let idx = orderedIds.firstIndex(of: tag.businessId), idx > 0 else { return }
        orderedIds.swapAt(idx, idx - 1)
        persist()
    }

    func moveDown(_ tag: SportsLeague) {
        guard let idx = orderedIds.firstIndex(of: tag.businessId), idx < orderedIds.count - 1 else { return }
        orderedIds.swapAt(idx, idx + 1)
        persist()
    }

    func resetToDefault() {
        orderedIds = Self.defaultIds
        visibleIds = Set(Self.defaultIds)
        defaults.removeObject(forKey: Self.visibleKey)
        defaults.removeObject(forKey: Self.orderKey)
    }

    private func persist() {
        defaults.set(orderedIds, forKey: Self.orderKey)
        defaults.set(Array(visibleIds), forKey: Self.visibleKey)
    }
}

// MARK: - 赛事分区专属视觉元数据

extension SportsLeague {
    /// 赛事专属强调色（用于设置页徽标底色）。
    var accentColor: Color {
        switch self {
        case .nba:      return Color(hex: 0xE65100)
        case .cba:      return Color(hex: 0xC62828)
        case .epl:      return Color(hex: 0x6A1B9A)
        case .ucl:      return Color(hex: 0x1565C0)
        case .worldCup: return Color(hex: 0xC99700)
        case .asiaCup:  return Color(hex: 0x00838F)
        case .lol:      return Color(hex: 0xB88A2E)
        case .lpl:      return Color(hex: 0xD32F2F)
        case .lck:      return Color(hex: 0x3949AB)
        case .kog:      return Color(hex: 0xEF6C00)
        case .pubg:     return Color(hex: 0x455A64)
        case .tennis:   return Color(hex: 0x558B2F)
        case .wnba:     return Color(hex: 0xF4511E)
        case .cuba:     return Color(hex: 0x0277BD)
        default:        return Theme.red
        }
    }
}

// MARK: - 赛事分区专属图标视图

/// 赛事分区各自独立的矢量图标：
/// - 侧栏内继承白色前景，清晰区分所有联赛；
/// - 设置页可配合 `ScoreTagBadge` 渲染彩色圆角徽标。
struct ScoreTagIcon: View {
    let tag: SportsLeague
    var size: CGFloat = 18

    var body: some View {
        Group {
            switch tag {
            case .nba:
                Image(systemName: "basketball.fill")
                    .font(.system(size: size, weight: .semibold))
            case .cba:
                BasketballHoopIcon(size: size)
            case .epl:
                Image(systemName: "crown.fill")
                    .font(.system(size: size - 1, weight: .semibold))
            case .ucl:
                UclStarballIcon(size: size)
            case .worldCup:
                Image(systemName: "trophy.fill")
                    .font(.system(size: size - 1, weight: .semibold))
            case .asiaCup:
                Image(systemName: "globe.asia.australia.fill")
                    .font(.system(size: size, weight: .semibold))
            case .lol:
                LolCrestIcon(size: size)
            case .lpl:
                Image(systemName: "flame.fill")
                    .font(.system(size: size, weight: .semibold))
            case .lck:
                LckWingsIcon(size: size)
            case .kog:
                CrossedSwordsIcon(size: size)
            case .pubg:
                Image(systemName: "scope")
                    .font(.system(size: size, weight: .semibold))
            case .tennis:
                Image(systemName: "tennis.racket")
                    .font(.system(size: size - 1, weight: .semibold))
            case .wnba:
                Image(systemName: "figure.basketball")
                    .font(.system(size: size, weight: .semibold))
            case .cuba:
                Image(systemName: "graduationcap.fill")
                    .font(.system(size: size - 1, weight: .semibold))
            case .cs2, .nfl, .mlb:
                Image(systemName: tag == .nfl ? "football.fill" : tag == .mlb ? "baseball.fill" : "scope")
                    .font(.system(size: size - 1, weight: .semibold))
            default:
                Image(systemName: tag == .val ? "target" : tag.sportCategory == "篮球" ? "basketball" : "soccerball")
                    .font(.system(size: size - 1, weight: .semibold))
            }
        }
        .frame(width: size + 4, height: size + 2)
    }
}

/// 设置页列表使用的彩色圆角徽标。
struct ScoreTagBadge: View {
    let tag: SportsLeague
    var enabled: Bool = true

    var body: some View {
        ScoreTagIcon(tag: tag, size: 15)
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(enabled ? tag.accentColor : Theme.textTertiary.opacity(0.45))
            )
    }
}

// MARK: - 5 个赛事定制矢量徽标（CBA 篮筐 / 欧冠星耀球 / LOL 盾徽 / LCK 双翼 / 王者双剑）

/// CBA：篮板 + 篮筐 + 球网
private struct BasketballHoopIcon: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            // 篮板外框 + 投篮方框 + 篮筐横杠 + 梯形篮网
            BasketballHoopOutline()
                .stroke(style: StrokeStyle(lineWidth: max(1.3, size * 0.085), lineCap: .round, lineJoin: .round))
            BasketballHoopRim()
                .stroke(style: StrokeStyle(lineWidth: max(1.7, size * 0.105), lineCap: .round))
        }
        .frame(width: size, height: size)
    }
}

private struct BasketballHoopOutline: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        // 篮板圆角矩形
        p.addRoundedRect(
            in: CGRect(x: w * 0.08, y: h * 0.08, width: w * 0.84, height: h * 0.50),
            cornerSize: CGSize(width: w * 0.09, height: h * 0.09)
        )
        // 内框（瞄准方框）
        p.addRect(CGRect(x: w * 0.34, y: h * 0.28, width: w * 0.32, height: h * 0.24))
        // 梯形篮网外侧与斜交叉线
        let topL = CGPoint(x: w * 0.30, y: h * 0.62)
        let topR = CGPoint(x: w * 0.70, y: h * 0.62)
        let botL = CGPoint(x: w * 0.39, y: h * 0.93)
        let botR = CGPoint(x: w * 0.61, y: h * 0.93)
        p.move(to: topL); p.addLine(to: botL); p.addLine(to: botR); p.addLine(to: topR)
        // 网纹交叉
        p.move(to: CGPoint(x: w * 0.43, y: h * 0.62)); p.addLine(to: CGPoint(x: w * 0.57, y: h * 0.92))
        p.move(to: CGPoint(x: w * 0.57, y: h * 0.62)); p.addLine(to: CGPoint(x: w * 0.43, y: h * 0.92))
        return p
    }
}

private struct BasketballHoopRim: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.width * 0.24, y: r.height * 0.62))
        p.addLine(to: CGPoint(x: r.width * 0.76, y: r.height * 0.62))
        return p
    }
}

/// 欧冠：星耀足球（外圆 + 中心五角星 + 5 条辐射接缝）
private struct UclStarballIcon: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(lineWidth: max(1.4, size * 0.09))
                .padding(size * 0.06)
            UclStarballSpokes()
                .stroke(style: StrokeStyle(lineWidth: max(1.0, size * 0.065), lineCap: .round))
            FivePointStar()
                .fill()
                .frame(width: size * 0.54, height: size * 0.54)
        }
        .frame(width: size, height: size)
    }
}

private struct FivePointStar: Shape {
    func path(in r: CGRect) -> Path {
        let center = CGPoint(x: r.midX, y: r.midY)
        let outerR = min(r.width, r.height) * 0.5
        let innerR = outerR * 0.43
        var p = Path()
        for i in 0..<10 {
            let angle = (Double(i) * 36.0 - 90.0) * .pi / 180.0
            let radius = i.isMultiple(of: 2) ? outerR : innerR
            let pt = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

private struct UclStarballSpokes: Shape {
    func path(in r: CGRect) -> Path {
        let center = CGPoint(x: r.midX, y: r.midY)
        let startR = min(r.width, r.height) * 0.24
        let endR = min(r.width, r.height) * 0.44
        var p = Path()
        for i in 0..<5 {
            let angle = (Double(i) * 72.0 - 90.0) * .pi / 180.0
            p.move(to: CGPoint(x: center.x + cos(angle) * startR, y: center.y + sin(angle) * startR))
            p.addLine(to: CGPoint(x: center.x + cos(angle) * endR, y: center.y + sin(angle) * endR))
        }
        return p
    }
}

/// 英雄联盟：海克斯盾徽 + 经典几何 L 字柱
private struct LolCrestIcon: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            LolShieldShape()
                .stroke(style: StrokeStyle(lineWidth: max(1.4, size * 0.09), lineJoin: .round))
            LolLetterLShape()
                .fill()
        }
        .frame(width: size, height: size)
    }
}

private struct LolShieldShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.50, y: h * 0.06))
        p.addLine(to: CGPoint(x: w * 0.88, y: h * 0.18))
        p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.60))
        p.addQuadCurve(to: CGPoint(x: w * 0.50, y: h * 0.94), control: CGPoint(x: w * 0.78, y: h * 0.82))
        p.addQuadCurve(to: CGPoint(x: w * 0.16, y: h * 0.60), control: CGPoint(x: w * 0.22, y: h * 0.82))
        p.addLine(to: CGPoint(x: w * 0.12, y: h * 0.18))
        p.closeSubpath()
        return p
    }
}

private struct LolLetterLShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.34, y: h * 0.26))
        p.addLine(to: CGPoint(x: w * 0.49, y: h * 0.26))
        p.addLine(to: CGPoint(x: w * 0.49, y: h * 0.61))
        p.addLine(to: CGPoint(x: w * 0.69, y: h * 0.61))
        p.addLine(to: CGPoint(x: w * 0.65, y: h * 0.73))
        p.addLine(to: CGPoint(x: w * 0.34, y: h * 0.73))
        p.closeSubpath()
        return p
    }
}

/// LCK：标志性几何对称鹰翼徽标
private struct LckWingsIcon: View {
    let size: CGFloat

    var body: some View {
        LckWingsShape()
            .fill()
            .frame(width: size, height: size)
    }
}

private struct LckWingsShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        // 左翼上羽
        p.move(to: CGPoint(x: w * 0.04, y: h * 0.24))
        p.addLine(to: CGPoint(x: w * 0.45, y: h * 0.42))
        p.addLine(to: CGPoint(x: w * 0.45, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.14, y: h * 0.44))
        p.closeSubpath()
        // 左翼下羽
        p.move(to: CGPoint(x: w * 0.18, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.45, y: h * 0.65))
        p.addLine(to: CGPoint(x: w * 0.45, y: h * 0.80))
        p.addLine(to: CGPoint(x: w * 0.28, y: h * 0.72))
        p.closeSubpath()
        // 右翼上羽（镜像）
        p.move(to: CGPoint(x: w * 0.96, y: h * 0.24))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.42))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.86, y: h * 0.44))
        p.closeSubpath()
        // 右翼下羽（镜像）
        p.move(to: CGPoint(x: w * 0.82, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.65))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.80))
        p.addLine(to: CGPoint(x: w * 0.72, y: h * 0.72))
        p.closeSubpath()
        return p
    }
}

/// 王者荣耀：交叉圣剑徽标
private struct CrossedSwordsIcon: View {
    let size: CGFloat

    var body: some View {
        CrossedSwordsShape()
            .stroke(style: StrokeStyle(lineWidth: max(1.6, size * 0.105), lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
    }
}

private struct CrossedSwordsShape: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        // 左上 → 右下剑身
        p.move(to: CGPoint(x: w * 0.16, y: h * 0.14))
        p.addLine(to: CGPoint(x: w * 0.84, y: h * 0.84))
        // 右下护手
        p.move(to: CGPoint(x: w * 0.62, y: h * 0.80))
        p.addLine(to: CGPoint(x: w * 0.82, y: h * 0.60))

        // 右上 → 左下剑身
        p.move(to: CGPoint(x: w * 0.84, y: h * 0.14))
        p.addLine(to: CGPoint(x: w * 0.16, y: h * 0.84))
        // 左下护手
        p.move(to: CGPoint(x: w * 0.38, y: h * 0.80))
        p.addLine(to: CGPoint(x: w * 0.18, y: h * 0.60))

        // 顶部小冠点强调「王者」气质
        p.move(to: CGPoint(x: w * 0.50, y: h * 0.12))
        p.addLine(to: CGPoint(x: w * 0.50, y: h * 0.22))
        return p
    }
}
