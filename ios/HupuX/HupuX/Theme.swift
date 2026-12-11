//
//  Theme.swift
//  HupuX
//
//  配色对齐安卓版 theme/Theme.kt。
//  支持 AMOLED 省电黑主题：开启后背景/卡片/顶栏变纯黑，红色仅作小面积强调，防烧屏。
//

import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red:   Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue:  Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// 全局主题设置（AMOLED 省电黑开关），持久化在 UserDefaults。
@Observable
final class ThemeSettings {
    static let shared = ThemeSettings()

    private static let key = "amoled_theme"

    var amoled: Bool {
        didSet { UserDefaults.standard.set(amoled, forKey: Self.key) }
    }

    private init() {
        amoled = UserDefaults.standard.bool(forKey: Self.key)
    }

    func toggle() { amoled.toggle() }
}

/// 宽屏（内屏 / iPad 未展开分栏时）列表每行列数设置，持久化在 UserDefaults。
enum FeedColumnPreference: String, CaseIterable, Identifiable, Sendable {
    case two = "two"
    case one = "one"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .two: "双列"
        case .one: "单列"
        }
    }
}

@MainActor
@Observable
final class FeedLayoutSettings {
    static let shared = FeedLayoutSettings()

    static let key = "app.feedColumns.v1"

    var preference: FeedColumnPreference {
        didSet { UserDefaults.standard.set(preference.rawValue, forKey: Self.key) }
    }

    var isSingleColumn: Bool { preference == .one }

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.key)
        preference = raw.flatMap(FeedColumnPreference.init(rawValue:)) ?? .two
    }
}

/// 字体大小设置，持久化在 UserDefaults（80% ~ 140% 无级调节与快捷档位）。
/// 标题（帖子列表和帖子页的标题）、正文（主楼正文和其余文字）、评论（评论和楼中楼回复的正文）各有一个比例。
@MainActor
@Observable
final class FontSettings {
    static let shared = FontSettings()

    static let scaleKey = "app.fontScale.v1"
    static let titleScaleKey = "app.titleFontScale.v1"
    static let commentScaleKey = "app.commentFontScale.v1"
    static let defaultScale: Double = 1.0
    static let range: ClosedRange<Double> = 0.80...1.40
    static let step: Double = 0.05

    struct Preset: Identifiable, Hashable {
        let id: String
        let title: String
        let scale: Double
    }

    static let presets: [Preset] = [
        Preset(id: "small", title: "小", scale: 0.85),
        Preset(id: "standard", title: "标准", scale: 1.00),
        Preset(id: "large", title: "偏大", scale: 1.15),
        Preset(id: "xlarge", title: "大号", scale: 1.30),
        Preset(id: "xxlarge", title: "超大", scale: 1.40)
    ]

    /// 正文比例（主楼正文和界面其余文字）。
    var scale: Double {
        didSet {
            let clamped = Self.clamped(scale)
            if clamped != scale {
                scale = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.scaleKey)
        }
    }

    /// 标题比例（帖子列表和帖子页的标题）。
    var titleScale: Double {
        didSet {
            let clamped = Self.clamped(titleScale)
            if clamped != titleScale {
                titleScale = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.titleScaleKey)
        }
    }

    /// 评论比例（帖子评论、楼中楼回复的正文）。
    var commentScale: Double {
        didSet {
            let clamped = Self.clamped(commentScale)
            if clamped != commentScale {
                commentScale = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.commentScaleKey)
        }
    }

    private init() {
        let defaults = UserDefaults.standard
        let body = (defaults.object(forKey: Self.scaleKey) as? NSNumber).map { Self.clamped($0.doubleValue) }
            ?? Self.defaultScale
        self.scale = body
        // 以前只有一个比例：标题先沿用它，升级后看起来不变。
        self.titleScale = (defaults.object(forKey: Self.titleScaleKey) as? NSNumber).map { Self.clamped($0.doubleValue) }
            ?? body
        self.commentScale = (defaults.object(forKey: Self.commentScaleKey) as? NSNumber).map { Self.clamped($0.doubleValue) }
            ?? body
    }

    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return defaultScale }
        let rounded = (value / step).rounded() * step
        return min(max(rounded, range.lowerBound), range.upperBound)
    }

    var isDefault: Bool {
        [scale, titleScale, commentScale].allSatisfy { abs($0 - Self.defaultScale) < 0.001 }
    }

    static func percentText(_ scale: Double) -> String {
        "\(Int((scale * 100).rounded()))%"
    }

    static func labelText(_ scale: Double) -> String {
        switch scale {
        case ..<0.93: "偏小"
        case ..<1.05: "标准"
        case ..<1.20: "偏大"
        case ..<1.35: "大号"
        default: "超大"
        }
    }

    var dynamicTypeSize: DynamicTypeSize {
        switch scale {
        case ..<0.85: .xSmall
        case ..<0.93: .small
        case ..<1.05: .large
        case ..<1.15: .xLarge
        case ..<1.25: .xxLarge
        case ..<1.35: .xxxLarge
        default: .accessibility1
        }
    }

    func reset() {
        scale = Self.defaultScale
        titleScale = Self.defaultScale
        commentScale = Self.defaultScale
    }
}

enum Theme {
    private static var amoled: Bool { ThemeSettings.shared.amoled }

    /// 按全局字体缩放比例计算字号（四舍五入到 0.5pt 避免亚像素模糊）。
    @MainActor
    static func scaled(_ size: CGFloat) -> CGFloat {
        let raw = size * CGFloat(FontSettings.shared.scale)
        return (raw * 2).rounded() / 2
    }

    /// 按全局字体缩放比例返回系统字体（读取 @Observable 的 FontSettings.shared.scale，调节后立即刷新）。
    @MainActor
    static func font(
        _ size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default
    ) -> Font {
        .system(size: scaled(size), weight: weight, design: design)
    }

    /// 标题字号：按「标题」比例缩放（帖子列表和帖子页的标题用它）。
    @MainActor
    static func titleScaled(_ size: CGFloat) -> CGFloat {
        let raw = size * CGFloat(FontSettings.shared.titleScale)
        return (raw * 2).rounded() / 2
    }

    @MainActor
    static func titleFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: titleScaled(size), weight: weight)
    }

    /// 评论字号：按「评论」比例缩放（帖子评论和楼中楼回复的正文）。
    @MainActor
    static func commentScaled(_ size: CGFloat) -> CGFloat {
        let raw = size * CGFloat(FontSettings.shared.commentScale)
        return (raw * 2).rounded() / 2
    }

    @MainActor
    static func commentFont(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: commentScaled(size), weight: weight)
    }

    // 品牌强调色（两种主题都用红，小面积）
    static let red        = Color(hex: 0xEA0E20)
    static let redDark    = Color(hex: 0xBB000F)
    static let pillRed     = Color(hex: 0xFF3B4C)
    static let pillRedDark = Color(hex: 0xBB0012)

    // 随主题变化的表面/文字色
    static var appBg:         Color { amoled ? Color(hex: 0x000000) : Color(hex: 0xEEF1FB) }
    static var cardBg:        Color { amoled ? Color(hex: 0x000000) : Color(hex: 0xFFFFFF) }
    static var textPrimary:   Color { amoled ? Color(hex: 0xE4E8F2) : Color(hex: 0x1A1C2E) }
    static var textSecondary: Color { amoled ? Color(hex: 0x8A90A0) : Color(hex: 0x6B7080) }
    static var textTertiary:  Color { amoled ? Color(hex: 0x5A6070) : Color(hex: 0xABB0BF) }
    static var placeholder:   Color { amoled ? Color(hex: 0x121212) : Color(hex: 0xF4F5FA) }
    /// 热度 / 高分（深色下提亮，保证对比度）
    static var hot:           Color { amoled ? Color(hex: 0xFF6B5E) : Color(hex: 0xF04438) }

    /// 顶栏品牌渐变色（AMOLED 下为纯黑，防大块红色烧屏）
    static var headerColors: [Color] { amoled ? [.black, .black] : [red, redDark] }
    static var sidebarColor: Color { amoled ? .black : redDark }

    /// 分段 pill：选中态（白塑料，两主题一致，黑底醒目）
    static var pillSelectedColors: [Color] { [.white, Color(hex: 0xD8D8D8)] }
    /// 分段 pill：未选中态（AMOLED 用深灰、否则红）
    static var pillUnselectedColors: [Color] {
        amoled ? [Color(hex: 0x2A2D3A), Color(hex: 0x1D2028)] : [pillRed, pillRedDark]
    }
}
