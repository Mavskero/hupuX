//
//  HomeChannelViews.swift
//  HupuX
//
//  虎扑官方移动端首页视觉组件：
//  - 顶部频道 Tab 栏（热榜 / 推荐 / NBA[默认] / 国际足球 / 英雄联盟 / ... + 右侧 ≡ 频道管理）
//  - 一行一场比分卡（左队名+队标 | 赛事名 + 胜负分色比分 + 青色 JRs 评分 | 右队标+队名 + 查看近期N场热门比赛）
//  - 精简快捷按钮行（赛程 / 主队 / 数据；已去掉小游戏、AI工坊与 NBA游戏按钮）
//  - 官方移动端算法资讯行（蓝底「顶」标、标签、回复数、亮回复数、右侧缩略图）
//  - 原生联赛赛程页、联赛数据榜（东西部战绩排行 + 球员数据榜）、主队选择器、频道管理页
//

import SwiftUI
import Shared

// MARK: - 顶部频道 Tab 栏

struct HomeChannelBar: View {
    let channels: [HomeChannel]
    @Binding var selected: HomeChannel
    let onOpenManager: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // 1pt 占位视图隔断顶部安全区，防止 iOS 27 自动将顶置横向 ScrollView 吸入状态栏安全区内。
            Color.clear.frame(height: 2)

            ZStack(alignment: .trailing) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 20) {
                            ForEach(channels) { channel in
                                let isSelected = channel == selected
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selected = channel
                                    }
                                } label: {
                                    VStack(spacing: 5) {
                                        Text(channel.title)
                                            .font(Theme.font(isSelected ? 17 : 16, weight: isSelected ? .bold : .regular))
                                            .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                        Capsule()
                                            .fill(isSelected ? Theme.red : .clear)
                                            .frame(width: 22, height: 3)
                                    }
                                    .padding(.top, 8)
                                    .padding(.bottom, 3)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(channel)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 54)
                    }
                    .contentMargins(.vertical, 0, for: .scrollContent)
                    .frame(height: 44)
                    .clipped()
                    .onChange(of: selected) { _, newValue in
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                    .onAppear {
                        proxy.scrollTo(selected, anchor: .center)
                    }
                }

                // 右侧 ≡ 频道管理入口 + 左侧柔和遮罩（还原原版渐隐效果）
                HStack(spacing: 0) {
                    LinearGradient(
                        colors: [Theme.cardBg.opacity(0), Theme.cardBg],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 22)
                    .allowsHitTesting(false)

                    Button(action: onOpenManager) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 42, height: 44)
                            .background(Theme.cardBg)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("频道管理与更多")
                }
            }
            .frame(height: 44)
        }
        .background(Theme.cardBg)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.35)
        }
    }
}

// MARK: - 一行一场比分卡（不含任何小游戏 / 互动推广）

struct HomeMatchCardSection: View {
    let channel: HomeChannel
    let bundle: HomeChannelMatchBundle
    let onOpenSchedule: (MatchTag, String) -> Void

    var body: some View {
        if !bundle.featured.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(bundle.featured.enumerated()), id: \.element.matchId) { idx, match in
                    if idx > 0 {
                        Divider()
                            .opacity(0.45)
                            .padding(.horizontal, 16)
                    }
                    TabRouteLink(
                        value: ScoreRoute.match(MatchRoutePayload(match: match)),
                        highlightsSelection: false
                    ) {
                        HomeMatchRow(match: match)
                    }
                }

                if let scheduleTag = bundle.scheduleTag {
                    Divider()
                        .opacity(0.45)
                        .padding(.horizontal, 16)
                    Button {
                        onOpenSchedule(scheduleTag, "\(channel.title) 赛程")
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.red)
                            Text("查看近期\(max(bundle.totalRecentCount, bundle.featured.count))场热门比赛")
                                .font(Theme.font(13, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Theme.cardBg)
        }
    }
}

struct HomeMatchRow: View {
    let match: MatchItem

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayTimeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d HH:mm"
        return f
    }()

    var body: some View {
        let left = match.sides.first
        let right = match.sides.count > 1 ? match.sides[1] : nil
        let leftScoreInt = left.flatMap { Int($0.score) }
        let rightScoreInt = right.flatMap { Int($0.score) }
        let hasScore = leftScoreInt != nil && rightScoreInt != nil

        HStack(spacing: 8) {
            // 左侧球队：队名 + 队标（靠中对齐）
            HStack(spacing: 8) {
                Text(left?.name ?? "")
                    .font(Theme.font(14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HomeTeamLogo(url: left?.logo ?? "", size: 38)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            // 中间：赛事名 + 胜负分色大比分 + 青色 JRs 评分 / 状态
            VStack(spacing: 3) {
                Text(match.competition.isEmpty ? "热门赛事" : match.competition)
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)

                if hasScore, let s0 = leftScoreInt, let s1 = rightScoreInt {
                    scoreLine(s0: s0, s1: s1)
                } else {
                    Text(upcomingTimeText)
                        .font(Theme.font(16, weight: .bold).monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }

                subtitleView
            }
            .frame(minWidth: 132, maxWidth: 168)

            // 右侧球队：队标 + 队名（靠中对齐）
            HStack(spacing: 8) {
                HomeTeamLogo(url: right?.logo ?? "", size: 38)
                Text(right?.name ?? "")
                    .font(Theme.font(14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func scoreLine(s0: Int, s1: Int) -> some View {
        if match.isLive {
            Text("\(s0) - \(s1)")
                .font(Theme.font(21, weight: .heavy).monospacedDigit())
                .foregroundStyle(Theme.red)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        } else {
            let leftColor: Color = {
                guard match.isFinished, s0 != s1 else { return Theme.textPrimary }
                return s0 > s1 ? Theme.textPrimary : Theme.textTertiary
            }()
            let rightColor: Color = {
                guard match.isFinished, s0 != s1 else { return Theme.textPrimary }
                return s1 > s0 ? Theme.textPrimary : Theme.textTertiary
            }()
            (Text("\(s0)").foregroundStyle(leftColor)
             + Text(" - ").foregroundStyle(Theme.textPrimary)
             + Text("\(s1)").foregroundStyle(rightColor))
                .font(Theme.font(21, weight: .heavy).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
    }

    @ViewBuilder
    private var subtitleView: some View {
        let jrsText = formattedScoreCount(match.scoreCountText)
        if match.isLive {
            HStack(spacing: 4) {
                Circle().fill(Theme.red).frame(width: 5, height: 5)
                Text(LiveMatchClockStore.shared.displayText(for: match.matchId, fallback: match.statusDesc))
                    .minimumScaleFactor(0.78)
            }
            .font(Theme.font(11, weight: .semibold).monospacedDigit())
            .foregroundStyle(Theme.red)
            .lineLimit(1)
            .task(id: "\(match.matchId)|\(match.status)|\(match.statusDesc)") {
                LiveMatchClockStore.shared.ensureClock(
                    matchId: match.matchId,
                    currentStatusDesc: match.statusDesc,
                    isBasketball: match.isBasketball
                )
            }
        } else if !jrsText.isEmpty {
            Text(jrsText)
                .font(Theme.font(11, weight: .medium))
                .foregroundStyle(Color(hex: 0x35A7E8))
                .lineLimit(1)
        } else if match.isFinished {
            Text(match.statusDesc.isEmpty ? "已结束" : match.statusDesc)
                .font(Theme.font(11))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        } else {
            Text(match.statusDesc.isEmpty ? "未开始" : match.statusDesc)
                .font(Theme.font(11))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
    }

    private var upcomingTimeText: String {
        guard match.startTimeMillis > 0 else {
            return match.statusDesc.isEmpty ? "未开始" : match.statusDesc
        }
        let date = Date(timeIntervalSince1970: Double(match.startTimeMillis) / 1000.0)
        if Calendar.current.isDateInToday(date) {
            return "今天 " + Self.timeFmt.string(from: date)
        }
        if Calendar.current.isDateInTomorrow(date) {
            return "明天 " + Self.timeFmt.string(from: date)
        }
        return Self.dayTimeFmt.string(from: date)
    }

    /// 把虎扑返回的「23.8万人评分」格式化为原版首页同款「23.8万JRs评分」。
    private func formattedScoreCount(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("JRs") { return trimmed }
        if trimmed.hasSuffix("人评分") {
            return trimmed.replacingOccurrences(of: "人评分", with: "JRs评分")
        }
        if trimmed.hasSuffix("评分") {
            return trimmed.replacingOccurrences(of: "评分", with: "JRs评分")
        }
        return trimmed
    }
}

struct HomeTeamLogo: View {
    let url: String
    var size: CGFloat = 38

    private var normalizedURL: URL? {
        let s = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("https://") { return URL(string: s) }
        if s.hasPrefix("http://") { return URL(string: "https://" + s.dropFirst(7)) }
        if s.hasPrefix("//") { return URL(string: "https:" + s) }
        return nil
    }

    var body: some View {
        Group {
            if let normalizedURL {
                AsyncImage(url: normalizedURL) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFit()
                    } else {
                        Circle().fill(Theme.placeholder)
                    }
                }
            } else {
                Circle().fill(Theme.placeholder)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 快捷入口行（仅保留赛程 / 主队 / 数据等实用功能，去掉 AI工坊 与 NBA游戏）

struct HomeShortcutRow: View {
    let channel: HomeChannel
    @State private var favoriteStore = FavoriteTeamStore.shared
    let onOpenSchedule: (MatchTag, String) -> Void
    let onOpenStats: (String, String) -> Void
    let onOpenZone: (Int32, String) -> Void
    let onPickFavoriteTeam: (String) -> Void

    var body: some View {
        switch channel {
        case .nba:
            HStack(spacing: 0) {
                shortcutButton(
                    title: "赛程",
                    icon: "trophy.fill",
                    tint: Color(hex: 0xF06A2E)
                ) {
                    onOpenSchedule(.nba, "NBA 赛程")
                }

                favoriteTeamButton(league: "nba")

                shortcutButton(
                    title: "数据",
                    icon: "chart.bar.fill",
                    tint: Color(hex: 0x16B4C8)
                ) {
                    onOpenStats("nba", "NBA 数据")
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
            .background(Theme.cardBg)

        case .cba:
            HStack(spacing: 0) {
                shortcutButton(
                    title: "赛程",
                    icon: "trophy.fill",
                    tint: Color(hex: 0xF06A2E)
                ) {
                    onOpenSchedule(.cba, "CBA 赛程")
                }

                favoriteTeamButton(league: "cba")

                shortcutButton(
                    title: "数据",
                    icon: "chart.bar.fill",
                    tint: Color(hex: 0x16B4C8)
                ) {
                    onOpenStats("cba", "CBA 数据")
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
            .background(Theme.cardBg)

        case .fifa:
            HStack(spacing: 0) {
                shortcutButton(
                    title: "英超赛程",
                    icon: "soccerball",
                    tint: Color(hex: 0x3D195B)
                ) {
                    onOpenSchedule(.epl, "英超赛程")
                }

                shortcutButton(
                    title: "欧冠赛程",
                    icon: "star.circle.fill",
                    tint: Color(hex: 0x1B59C8)
                ) {
                    onOpenSchedule(.ucl, "欧冠赛程")
                }

                shortcutButton(
                    title: "足球话题",
                    icon: "bubble.left.and.bubble.right.fill",
                    tint: Color(hex: 0x16B4C8)
                ) {
                    onOpenZone(184, "足球话题区")
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
            .background(Theme.cardBg)

        case .lol:
            HStack(spacing: 0) {
                shortcutButton(
                    title: "LPL 赛程",
                    icon: "trophy.fill",
                    tint: Color(hex: 0xE63946)
                ) {
                    onOpenSchedule(.lpl, "LPL 赛程")
                }

                shortcutButton(
                    title: "LCK 赛程",
                    icon: "flag.checkered",
                    tint: Color(hex: 0x2A9DF4)
                ) {
                    onOpenSchedule(.lck, "LCK 赛程")
                }

                shortcutButton(
                    title: "LOL 专区",
                    icon: "gamecontroller.fill",
                    tint: Color(hex: 0x16B4C8)
                ) {
                    onOpenZone(85, "英雄联盟")
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
            .background(Theme.cardBg)

        default:
            EmptyView()
        }
    }

    private func shortcutButton(
        title: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.11))
                        .frame(width: 46, height: 46)
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func favoriteTeamButton(league: String) -> some View {
        let fav = favoriteStore.team(for: league)
        return Button {
            if let fav {
                onOpenZone(fav.topicId, fav.zoneName)
            } else {
                onPickFavoriteTeam(league)
            }
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Theme.appBg)
                        .frame(width: 46, height: 46)
                    if let fav {
                        HomeTeamLogo(url: fav.logo, size: 42)
                            .clipShape(Circle())
                    } else {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Theme.red)
                    }
                }
                Text(fav == nil ? "选主队" : "主队")
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                onPickFavoriteTeam(league)
            } label: {
                Label(fav == nil ? "设置主队" : "更换主队（当前：\(fav!.shortName)）", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        // 主队专区（战绩卡、下一场比赛、第一页帖子）提前加载好，点进去直接显示。
        .task(id: fav?.topicId) {
            if let topicId = fav?.topicId { await ZoneMemo.shared.prefetch(topicId: topicId) }
        }
    }
}

// MARK: - 官方移动端算法资讯行

struct HomeNewsRow: View {
    let item: HomeNewsItem
    var cardStyle: Bool = false

    var body: some View {
        let thumbW: CGFloat = cardStyle ? 94 : 112
        let thumbH: CGFloat = cardStyle ? 68 : 76

        HStack(alignment: .top, spacing: cardStyle ? 10 : 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text(item.title)
                    .font(Theme.titleFont(cardStyle ? 15 : 16, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(Theme.titleScaled(3))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    if item.isPinned {
                        Text("顶")
                            .font(Theme.font(10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(Color(hex: 0x1D7AF3), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    ForEach(item.badges.prefix(2), id: \.self) { badge in
                        let tint = Color(hexString: badge.colorHex) ?? Color(hex: 0x35A7E8)
                        Text(badge.name)
                            .font(Theme.font(10, weight: .medium))
                            .foregroundStyle(tint)
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(tint.opacity(0.55), lineWidth: 0.8)
                            )
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    if item.replies > 0 || item.lights > 0 {
                        if item.replies > 0 {
                            Text("\(item.replies) 回复")
                                .font(Theme.font(11.5))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        if item.lights > 0 {
                            Text("\(item.lights) 亮回复")
                                .font(Theme.font(11.5))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    } else if let rel = relativeTime {
                        Text(rel)
                            .font(Theme.font(11.5))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, minHeight: item.img.isEmpty ? 0 : thumbH, alignment: .leading)

            if !item.img.isEmpty {
                Theme.placeholder
                    .overlay {
                        AsyncImage(url: URL(string: item.img)) { phase in
                            if let img = phase.image {
                                img.resizable().scaledToFill()
                            }
                        }
                    }
                    .overlay {
                        if item.isVideo {
                            ZStack {
                                Color.black.opacity(0.22)
                                Image(systemName: "play.circle.fill")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.white.opacity(0.92))
                            }
                        }
                    }
                    .frame(width: thumbW, height: thumbH)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(.horizontal, cardStyle ? 12 : 16)
        .padding(.vertical, cardStyle ? 12 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: cardStyle ? 14 : 0, style: .continuous))
        .contentShape(Rectangle())
    }

    private var relativeTime: String? {
        guard item.addTime > 0 else {
            return item.publishTime.count >= 16 ? String(item.publishTime.dropFirst(5).prefix(11)) : nil
        }
        let diff = Int(Date().timeIntervalSince1970) - Int(item.addTime)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60)分钟前" }
        if diff < 86400 { return "\(diff / 3600)小时前" }
        if diff < 86400 * 30 { return "\(diff / 86400)天前" }
        return nil
    }
}

// MARK: - 联赛完整赛程页（从「赛程」或「查看近期N场热门比赛」进入）

struct HomeLeagueScheduleView: View {
    let tag: MatchTag
    let title: String

    @State private var schedule: MatchSchedule?
    @State private var loading = true
    @State private var errorText: String?
    @State private var scrollPos: String?

    var body: some View {
        Group {
            if let schedule {
                if schedule.days.isEmpty {
                    Text("暂无赛程")
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(schedule.days, id: \.date) { day in
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(day.label.isEmpty ? day.date : day.label)
                                        .font(Theme.font(13, weight: .bold))
                                        .foregroundStyle(day.isToday ? Theme.red : Theme.textSecondary)
                                        .padding(.horizontal, 16)
                                        .padding(.top, 10)
                                        .padding(.bottom, 6)

                                    VStack(spacing: 0) {
                                        ForEach(Array(day.matches.enumerated()), id: \.element.matchId) { idx, match in
                                            if idx > 0 {
                                                Divider().opacity(0.45).padding(.horizontal, 16)
                                            }
                                            TabRouteLink(
                                                value: ScoreRoute.match(MatchRoutePayload(match: match)),
                                                highlightsSelection: false
                                            ) {
                                                HomeMatchRow(match: match)
                                            }
                                        }
                                    }
                                    .background(Theme.cardBg)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .padding(.horizontal, 12)
                                }
                                .id(day.date)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.vertical, 10)
                    }
                    .scrollPosition(id: $scrollPos, anchor: .top)
                    .hupuRefreshable { await load() }
                }
            } else if loading {
                ProgressView("加载赛程…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    Text(errorText ?? "加载失败")
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.red)
                    Button("重试") { Task { await load() } }
                        .foregroundStyle(Theme.red)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.appBg)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .task { await load() }
    }

    private func load() async {
        if schedule == nil { loading = true }
        errorText = nil
        do {
            let s = try await Deps.shared.matchScraper.fetchSchedule(tag: tag)
            schedule = s
            if scrollPos == nil {
                if let idx = MatchDayPick.todayIndex(s.days) {
                    scrollPos = s.days[idx].date
                } else if !s.anchorMatchId.isEmpty,
                   let d = s.days.first(where: { $0.matches.contains { $0.matchId == s.anchorMatchId } }) {
                    scrollPos = d.date
                } else {
                    scrollPos = s.days.first(where: \.isToday)?.date ?? s.days.last?.date
                }
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 联赛数据榜（球队战绩排行 + 球员数据榜）

struct LeagueStatsView: View {
    @Environment(AppRouter.self) private var router
    let league: String
    let title: String

    @State private var data: LeagueStatsData?
    @State private var loading = true
    @State private var errorText: String?
    @State private var mode = 0 // 0 球队榜, 1 球员榜
    @State private var selectedPlayerCatIdx = 0
    @State private var selectedTeamStatIdx = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("数据维度", selection: $mode) {
                Text("球队排行").tag(0)
                Text("球员数据").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.cardBg)

            Divider().opacity(0.35)

            if let data {
                ScrollView {
                    VStack(spacing: 12) {
                        if mode == 0 {
                            teamRankSection(data)
                        } else {
                            playerRankSection(data)
                        }
                    }
                    .padding(14)
                }
                .hupuRefreshable { await load(force: true) }
            } else if loading {
                ProgressView("加载数据榜…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    Text(errorText ?? "加载失败")
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.textSecondary)
                    Button("重试") { Task { await load(force: true) } }
                        .foregroundStyle(Theme.red)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.appBg)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .task { await load(force: false) }
    }

    @ViewBuilder
    private func teamRankSection(_ data: LeagueStatsData) -> some View {
        if !data.standings.isEmpty {
            ForEach(data.standings) { group in
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.name)
                        .font(Theme.font(14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .padding(.bottom, 8)

                    HStack {
                        Text("排名 / 球队").frame(maxWidth: .infinity, alignment: .leading)
                        Text("胜-负").frame(width: 54, alignment: .trailing)
                        Text("胜率").frame(width: 52, alignment: .trailing)
                        Text("胜差").frame(width: 44, alignment: .trailing)
                        Text("近况").frame(width: 48, alignment: .trailing)
                    }
                    .font(Theme.font(11, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)

                    ForEach(Array(group.teams.enumerated()), id: \.element.id) { idx, team in
                        if idx > 0 { Divider().opacity(0.4).padding(.leading, 14) }
                        standingRow(team)
                    }
                }
                .padding(.bottom, 6)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        } else if !data.teamStatCategories.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(data.teamStatCategories.enumerated()), id: \.element.id) { idx, cat in
                        Button {
                            selectedTeamStatIdx = idx
                        } label: {
                            Text(cat.name)
                                .font(Theme.font(13, weight: selectedTeamStatIdx == idx ? .bold : .regular))
                                .foregroundStyle(selectedTeamStatIdx == idx ? .white : Theme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedTeamStatIdx == idx ? Theme.red : Theme.cardBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 36)

            let cat = data.teamStatCategories[min(selectedTeamStatIdx, data.teamStatCategories.count - 1)]
            VStack(spacing: 0) {
                ForEach(Array(cat.teams.enumerated()), id: \.element.id) { idx, t in
                    if idx > 0 { Divider().opacity(0.4).padding(.leading, 14) }
                    Button {
                        if let topicId = TeamZoneService.topicId(forTeamId: t.teamId) {
                            router.push(ZoneRoute(topicId: topicId, name: t.teamName))
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(t.rank)")
                                .font(Theme.font(14, weight: .bold).monospacedDigit())
                                .foregroundStyle(t.rank <= 3 ? Theme.red : Theme.textTertiary)
                                .frame(width: 24)
                            HomeTeamLogo(url: t.logo, size: 26)
                            Text(t.teamName)
                                .font(Theme.font(14, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Text(t.value)
                                .font(Theme.font(15, weight: .bold).monospacedDigit())
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        } else {
            Text("暂无球队排行数据")
                .font(Theme.font(14))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 40)
        }
    }

    private func standingRow(_ team: LeagueStandingTeam) -> some View {
        let topicId = TeamZoneService.topicId(forTeamId: team.teamId)
        return Button {
            if let topicId {
                router.push(ZoneRoute(topicId: topicId, name: "\(team.teamName)专区"))
            }
        } label: {
            HStack(spacing: 6) {
                Text("\(team.rank)")
                    .font(Theme.font(13, weight: .bold).monospacedDigit())
                    .foregroundStyle(team.rank <= 6 ? Theme.red : (team.rank <= 10 ? Theme.textPrimary : Theme.textTertiary))
                    .frame(width: 22, alignment: .leading)
                HomeTeamLogo(url: team.logo, size: 24)
                Text(team.teamName)
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(team.won)-\(team.lost)")
                    .font(Theme.font(13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 54, alignment: .trailing)
                Text(team.winRate)
                    .font(Theme.font(12).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 52, alignment: .trailing)
                Text(team.gb)
                    .font(Theme.font(12).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, alignment: .trailing)
                Text(team.streak)
                    .font(Theme.font(11))
                    .foregroundStyle(team.streak.contains("胜") ? Theme.red : Theme.textTertiary)
                    .frame(width: 48, alignment: .trailing)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(topicId == nil)
    }

    @ViewBuilder
    private func playerRankSection(_ data: LeagueStatsData) -> some View {
        if data.playerCategories.isEmpty {
            Text("暂无球员数据")
                .font(Theme.font(14))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 40)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(data.playerCategories.enumerated()), id: \.element.id) { idx, cat in
                        Button {
                            selectedPlayerCatIdx = idx
                        } label: {
                            Text(cat.name)
                                .font(Theme.font(13, weight: selectedPlayerCatIdx == idx ? .bold : .regular))
                                .foregroundStyle(selectedPlayerCatIdx == idx ? .white : Theme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedPlayerCatIdx == idx ? Theme.red : Theme.cardBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 36)

            let cat = data.playerCategories[min(selectedPlayerCatIdx, data.playerCategories.count - 1)]
            VStack(spacing: 0) {
                ForEach(Array(cat.players.enumerated()), id: \.element.id) { idx, p in
                    if idx > 0 { Divider().opacity(0.4).padding(.leading, 14) }
                    Button {
                        guard !p.playerId.isEmpty else { return }
                        router.push(PlayerRoute(
                            playerId: p.playerId,
                            name: p.playerName,
                            league: data.league.uppercased(),
                            avatar: p.photo,
                            teamName: p.teamName
                        ))
                    } label: {
                        HStack(spacing: 10) {
                            Text("\(p.rank)")
                                .font(Theme.font(14, weight: .bold).monospacedDigit())
                                .foregroundStyle(p.rank <= 3 ? Theme.red : Theme.textTertiary)
                                .frame(width: 24)

                            AsyncImage(url: URL(string: p.photo)) { phase in
                                if let img = phase.image { img.resizable().scaledToFill() }
                                else { Theme.placeholder }
                            }
                            .frame(width: 34, height: 34)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(p.playerName)
                                        .font(Theme.font(14, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                    if !p.teamName.isEmpty {
                                        Text(p.teamName)
                                            .font(Theme.font(11))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                }
                                if !p.detailLine.isEmpty {
                                    Text(p.detailLine)
                                        .font(Theme.font(11))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }

                            Spacer()

                            Text(p.value)
                                .font(Theme.font(16, weight: .heavy).monospacedDigit())
                                .foregroundStyle(Theme.textPrimary)

                            if !p.playerId.isEmpty {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Theme.textTertiary.opacity(0.65))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(p.playerId.isEmpty)
                }
            }
            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func load(force: Bool) async {
        if data == nil { loading = true }
        errorText = nil
        do {
            data = try await LeagueStatsService.shared.fetch(league: league, forceRefresh: force)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 主队选择弹窗

struct FavoriteTeamPickerSheet: View {
    let league: String
    let onSelected: ((FavoriteTeamOption) -> Void)?

    @State private var store = FavoriteTeamStore.shared
    @State private var query = ""

    private var teams: [FavoriteTeamOption] {
        let all = FavoriteTeamStore.teams(for: league)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return all }
        return all.filter { $0.shortName.localizedStandardContains(q) || $0.zoneName.localizedStandardContains(q) }
    }

    var body: some View {
        UnifiedBackSheet(hasDraft: false) { close in
            NavigationStack {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.textTertiary)
                        TextField("搜索球队…", text: $query)
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.textPrimary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Theme.cardBg, in: Capsule())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)

                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 94), spacing: 10)],
                            spacing: 10
                        ) {
                            ForEach(teams) { team in
                                let isCurrent = store.team(for: league)?.topicId == team.topicId
                                Button {
                                    store.select(team)
                                    onSelected?(team)
                                    close()
                                } label: {
                                    VStack(spacing: 6) {
                                        HomeTeamLogo(url: team.logo, size: 46)
                                        Text(team.shortName)
                                            .font(Theme.font(13, weight: isCurrent ? .bold : .medium))
                                            .foregroundStyle(isCurrent ? Theme.red : Theme.textPrimary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(isCurrent ? Theme.red : .clear, lineWidth: 1.5)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 20)
                    }
                }
                .background(Theme.appBg)
                .navigationTitle(league == "cba" ? "选择 CBA 主队" : "选择 NBA 主队")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消", action: close)
                    }
                }
            }
        }
    }
}

// MARK: - 顶部 ≡ 频道管理与快捷操作弹窗

struct HomeChannelManagerSheet: View {
    @Binding var selectedChannel: HomeChannel
    let onOpenRecommendZones: () -> Void
    let onOpenSettings: () -> Void

    @State private var prefs = HomeChannelPreferences.shared

    var body: some View {
        UnifiedBackSheet(hasDraft: false) { close in
            NavigationStack {
                ScrollView {
                    VStack(spacing: 12) {
                        // 快捷操作（因为首页去掉了旧红栏按钮，放到 ≡ 里随时可达）
                        HStack(spacing: 10) {
                            quickAction(
                                title: ThemeSettings.shared.amoled ? "浅色模式" : "省电黑主题",
                                icon: ThemeSettings.shared.amoled ? "sun.max.fill" : "moon.fill"
                            ) {
                                ThemeSettings.shared.toggle()
                            }

                            quickAction(title: "推荐专区", icon: "line.3.horizontal.decrease.circle") {
                                close()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    onOpenRecommendZones()
                                }
                            }

                            quickAction(title: "应用设置", icon: "gearshape.fill") {
                                close()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    onOpenSettings()
                                }
                            }
                        }

                        // 频道顺序与显隐管理
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("首页频道管理")
                                    .font(Theme.font(15, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                if prefs.isCustomized {
                                    Button("恢复原版默认") {
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            prefs.resetToDefault()
                                        }
                                    }
                                    .font(Theme.font(12, weight: .medium))
                                    .foregroundStyle(Theme.red)
                                }
                            }

                            Text("点击频道可立即跳转；可自由调整顺序或开关频道（热榜、推荐、NBA 为核心频道）。")
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textTertiary)

                            VStack(spacing: 0) {
                                ForEach(Array(prefs.allOrdered.enumerated()), id: \.element.id) { idx, ch in
                                    let enabled = prefs.isEnabled(ch)
                                    if idx > 0 { Divider().opacity(0.4).padding(.leading, 40) }
                                    HStack(spacing: 10) {
                                        Button {
                                            if !enabled {
                                                prefs.setEnabled(ch, enabled: true)
                                            }
                                            selectedChannel = ch
                                            close()
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: ch.sidebarIcon)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundStyle(enabled ? Theme.red : Theme.textTertiary)
                                                    .frame(width: 24)
                                                Text(ch.title)
                                                    .font(Theme.font(14, weight: selectedChannel == ch ? .bold : .medium))
                                                    .foregroundStyle(enabled ? Theme.textPrimary : Theme.textTertiary)
                                                if selectedChannel == ch {
                                                    Text("当前")
                                                        .font(Theme.font(10, weight: .semibold))
                                                        .foregroundStyle(Theme.red)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Theme.red.opacity(0.1), in: Capsule())
                                                }
                                                Spacer()
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            withAnimation(.easeInOut(duration: 0.15)) { prefs.moveUp(ch) }
                                        } label: {
                                            Image(systemName: "chevron.up")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(prefs.canMoveUp(ch) ? Theme.textSecondary : Theme.textTertiary.opacity(0.35))
                                                .frame(width: 26, height: 26)
                                                .background(Theme.appBg, in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!prefs.canMoveUp(ch))

                                        Button {
                                            withAnimation(.easeInOut(duration: 0.15)) { prefs.moveDown(ch) }
                                        } label: {
                                            Image(systemName: "chevron.down")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundStyle(prefs.canMoveDown(ch) ? Theme.textSecondary : Theme.textTertiary.opacity(0.35))
                                                .frame(width: 26, height: 26)
                                                .background(Theme.appBg, in: Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(!prefs.canMoveDown(ch))

                                        Toggle("", isOn: Binding(
                                            get: { prefs.isEnabled(ch) },
                                            set: { newVal in
                                                withAnimation(.easeInOut(duration: 0.15)) {
                                                    prefs.setEnabled(ch, enabled: newVal)
                                                    if !newVal && selectedChannel == ch {
                                                        selectedChannel = .nba
                                                    }
                                                }
                                            }
                                        ))
                                        .labelsHidden()
                                        .tint(Theme.red)
                                        .disabled(ch.isCore)
                                    }
                                    .padding(.vertical, 8)
                                }
                            }
                        }
                        .padding(14)
                        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(14)
                }
                .background(Theme.appBg)
                .navigationTitle("频道与更多")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成", action: close)
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.red)
                    }
                }
            }
        }
    }

    private func quickAction(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.red)
                Text(title)
                    .font(Theme.font(12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
