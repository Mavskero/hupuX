//
//  TeamZoneViews.swift
//  HupuX
//
//  球队专区头部战绩卡（排名 / 总胜负 / 主客胜负 / 近期赛程卡片）+
//  7 大分区栏（专区 / 资讯 / 赛程 / 球员 / 数据 / 薪资 / 资料）原生视图。
//

import SwiftUI
import Shared

enum TeamZoneTab: String, CaseIterable, Identifiable {
    case forum    = "专区"
    case news     = "资讯"
    case schedule = "赛程"
    case players  = "球员"
    case stats    = "数据"
    case salary   = "薪资"
    case info     = "资料"

    var id: String { rawValue }
}

// MARK: - 球队头部战绩卡 + 赛程入口

struct TeamZoneHeaderBanner: View {
    @Environment(\.isSplitDetailOpen) private var isSplitNarrow
    let entry: TeamEntryData
    let zoneDetail: ZoneDetail?

    private var teamColor: Color {
        let hex = ThemeSettings.shared.amoled ? entry.header.nightColor : entry.header.dayColor
        return Color(hexString: hex) ?? Color(hexString: zoneDetail?.bgColor ?? "") ?? Color(hex: 0x1D3FE0)
    }

    private var matchCardBg: Color {
        ThemeSettings.shared.amoled ? Color(hex: 0x141720) : .white
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                if entry.header.hasStandingRecord {
                    standingRow
                } else {
                    offseasonIdentityRow
                }

                if let match = entry.anchorMatch {
                    TabRouteLink(value: ScoreRoute.match(MatchRoutePayload(match: match.toMatchItem()))) {
                        anchorMatchCard(match)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(
                    colors: [teamColor, teamColor.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var standingRow: some View {
        let h = entry.header
        return HStack(spacing: 0) {
            VStack(spacing: 5) {
                rankLabel(h)
                Text("排名")
                    .font(Theme.font(12))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .frame(maxWidth: .infinity)

            NotchedDivider()
                .stroke(.white.opacity(0.42), lineWidth: 1)
                .frame(width: 8, height: 40)

            recordColumn(
                value: formatWL(h.wins, h.losses),
                label: "总胜/负"
            )
            recordColumn(
                value: formatWL(h.homeWins, h.homeLosses),
                label: "主胜/负"
            )
            recordColumn(
                value: formatWL(h.awayWins, h.awayLosses),
                label: "客胜/负"
            )
        }
    }

    @ViewBuilder
    private func rankLabel(_ h: TeamHeaderInfo) -> some View {
        if let rank = h.rank, rank > 0 {
            let prefix: String = switch h.area.uppercased() {
            case "W": "西部第 "
            case "E": "东部第 "
            default:  "第 "
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(prefix)
                    .font(.system(size: isSplitNarrow ? 12 : 14, weight: .semibold))
                Text("\(rank)")
                    .font(.system(size: isSplitNarrow ? 17 : 21, weight: .bold))
                    .monospacedDigit()
            }
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } else {
            Text("-")
                .font(.system(size: isSplitNarrow ? 16 : 20, weight: .bold))
                .foregroundStyle(.white)
        }
    }

    private func recordColumn(value: String, label: String) -> some View {
        VStack(spacing: 5) {
            Text(value)
                .font(.system(size: isSplitNarrow ? 16 : 20, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.system(size: isSplitNarrow ? 11 : 12))
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private var offseasonIdentityRow: some View {
        HStack(spacing: 12) {
            TeamLogoImage(url: entry.header.logoLink, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.header.fullName.isEmpty ? entry.header.name : entry.header.fullName)
                    .font(Theme.font(17, weight: .bold))
                    .foregroundStyle(.white)
                HStack(spacing: 10) {
                    if !entry.header.arena.isEmpty {
                        Text("主场：\(entry.header.arena)")
                            .font(Theme.font(12))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                    if let zd = zoneDetail, !zd.followedUserNum.isEmpty {
                        Text("成员 \(zd.followedUserNum)")
                            .font(Theme.font(12))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
            Spacer()
        }
    }

    private func anchorMatchCard(_ match: TeamScheduleMatch) -> some View {
        let logoSize: CGFloat = isSplitNarrow ? 28 : 34
        let teamFont: CGFloat = isSplitNarrow ? 12 : 15
        let timeFont: CGFloat = isSplitNarrow ? 13 : 15
        let scoreFont: CGFloat = isSplitNarrow ? 15 : 18
        let centerMin: CGFloat = isSplitNarrow ? 76 : 96

        return HStack(spacing: isSplitNarrow ? 4 : 8) {
            // 左侧主队（宽屏横排：队名 + 队徽；分栏窄窗格纵排，保证队名完整不截断）
            if isSplitNarrow {
                VStack(spacing: 3) {
                    TeamLogoImage(url: match.homeTeamLogo, size: logoSize)
                    Text(match.homeTeamName)
                        .font(.system(size: teamFont, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 6) {
                    Text(match.homeTeamName)
                        .font(.system(size: teamFont, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    TeamLogoImage(url: match.homeTeamLogo, size: logoSize)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            // 中央时间 / 比分与状态
            VStack(spacing: 3) {
                if match.isUpcoming {
                    Text(match.headerTimeText)
                        .font(.system(size: timeFont, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(match.matchStatusChinese.isEmpty ? "未开始" : match.matchStatusChinese)
                        .font(.system(size: isSplitNarrow ? 11 : 12))
                        .foregroundStyle(Theme.textTertiary)
                } else {
                    Text("\(match.homeScore) - \(match.awayScore)")
                        .font(.system(size: scoreFont, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(match.isLive ? Theme.red : Theme.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if match.isLive {
                            Circle().fill(Theme.red).frame(width: 6, height: 6)
                        }
                        Text(match.isLive
                             ? LiveMatchClockStore.shared.displayText(for: match.matchId, fallback: match.liveStatusText)
                             : (match.matchStatusChinese.isEmpty ? "已结束" : match.matchStatusChinese))
                            .font(.system(size: isSplitNarrow ? 11 : 12, weight: match.isLive ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(match.isLive ? Theme.red : Theme.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .task(id: "\(match.matchId)|\(match.matchStatus)") {
                        if match.isLive {
                            LiveMatchClockStore.shared.ensureClock(
                                matchId: match.matchId,
                                currentStatusDesc: match.liveStatusText,
                                isBasketball: true
                            )
                        }
                    }
                }
            }
            .frame(minWidth: centerMin)

            // 右侧客队
            if isSplitNarrow {
                VStack(spacing: 3) {
                    TeamLogoImage(url: match.awayTeamLogo, size: logoSize)
                    Text(match.awayTeamName)
                        .font(.system(size: teamFont, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 6) {
                    TeamLogoImage(url: match.awayTeamLogo, size: logoSize)
                    Text(match.awayTeamName)
                        .font(.system(size: teamFont, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, isSplitNarrow ? 8 : 12)
        .padding(.vertical, isSplitNarrow ? 9 : 12)
        .background(matchCardBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 1)
    }

    private func formatWL(_ w: Int?, _ l: Int?) -> String {
        guard let w, let l else { return "-" }
        return "\(w)/\(l)"
    }
}

/// 排名列与战绩列之间的带小折角细竖线（还原官方视觉细节）。
private struct NotchedDivider: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let x = rect.midX + 1
        let midY = rect.midY
        p.move(to: CGPoint(x: x, y: rect.minY))
        p.addLine(to: CGPoint(x: x, y: midY - 4))
        p.addLine(to: CGPoint(x: x - 4, y: midY))
        p.addLine(to: CGPoint(x: x, y: midY + 4))
        p.addLine(to: CGPoint(x: x, y: rect.maxY))
        return p
    }
}

// MARK: - 球队 7 分区标签栏

struct TeamZoneTabBar: View {
    let tabs: [TeamZoneTab]
    @Binding var selected: TeamZoneTab

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(tabs) { tab in
                    tabButton(tab, stretch: true)
                }
            }
            .padding(.horizontal, 6)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(tabs) { tab in
                            tabButton(tab, stretch: false)
                                .id(tab)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .onChange(of: selected) { _, next in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .bottom) {
            Divider().opacity(0.4)
        }
    }

    private func tabButton(_ tab: TeamZoneTab, stretch: Bool) -> some View {
        let isSel = selected == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                selected = tab
            }
        } label: {
            VStack(spacing: 6) {
                Text(tab.rawValue)
                    .font(Theme.font(15, weight: isSel ? .bold : .regular))
                    .foregroundStyle(isSel ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, stretch ? 4 : 10)
                    .padding(.top, 10)
                Capsule()
                    .fill(isSel ? Theme.textPrimary : .clear)
                    .frame(width: 24, height: 2.5)
            }
            .frame(maxWidth: stretch ? .infinity : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSel ? .isSelected : [])
    }
}

// MARK: - Tab 2: 资讯

struct TeamNewsTabContent: View {
    let items: [TeamNewsItem]
    let columns: [GridItem]

    var body: some View {
        if items.isEmpty {
            TeamEmptyCard(text: "暂无球队资讯")
        } else {
            SplitCardGrid(items: items, id: { _, item in item.id }, route: { PostRoute(tid: $0.tid).appRoute }) { _, item in
                    TabRouteLink(value: PostRoute(tid: item.tid)) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.title)
                                    .font(Theme.titleFont(15, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                                HStack(spacing: 10) {
                                    if !item.publishTime.isEmpty {
                                        Text(shortPublishTime(item.publishTime))
                                            .font(Theme.font(11))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                    Text("💬 \(item.replies)")
                                        .font(Theme.font(11))
                                        .foregroundStyle(Theme.textTertiary)
                                    if item.lights > 0 {
                                        Text("🔥 \(item.lights)")
                                            .font(Theme.font(11))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            if !item.img.isEmpty {
                                AsyncImage(url: URL(string: item.img)) { phase in
                                    if let img = phase.image {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Theme.placeholder
                                    }
                                }
                                .frame(width: 92, height: 68)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
            }
        }
    }

    private func shortPublishTime(_ raw: String) -> String {
        // "2026-12-04 23:19:18" -> "12-04 23:19"
        if raw.count >= 16 {
            return String(raw.dropFirst(5).prefix(11))
        }
        return raw
    }
}

// MARK: - Tab 3: 赛程

struct TeamScheduleTabContent: View {
    let entry: TeamEntryData
    let columns: [GridItem]

    @State private var scope: ScheduleScope = .recent

    private enum ScheduleScope: String, CaseIterable {
        case recent = "近期"
        case upcoming = "未开始"
        case finished = "已结束"
        case all = "全部"
    }

    private var filteredMatches: [TeamScheduleMatch] {
        switch scope {
        case .recent:
            // 以 anchorMatch 为中心取前后共 25 场，方便立刻看到最近赛果和接下来赛程
            let all = entry.matches
            guard !all.isEmpty else { return [] }
            let idx = all.firstIndex(where: { $0.matchId == entry.anchorMatchId })
                ?? all.firstIndex(where: { $0.isLive || $0.isUpcoming })
                ?? max(0, all.count - 1)
            let low = max(0, idx - 8)
            let high = min(all.count - 1, idx + 16)
            return Array(all[low...high])
        case .upcoming:
            return entry.matches.filter { $0.isLive || $0.isUpcoming }
        case .finished:
            return entry.matches.filter { $0.isFinished }.reversed()
        case .all:
            return entry.matches
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(ScheduleScope.allCases, id: \.self) { option in
                    let sel = scope == option
                    Button {
                        scope = option
                    } label: {
                        Text(option.rawValue)
                            .font(Theme.font(13, weight: sel ? .bold : .regular))
                            .foregroundStyle(sel ? .white : Theme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(sel ? Theme.red : Theme.cardBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("\(filteredMatches.count) 场")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }

            if filteredMatches.isEmpty {
                TeamEmptyCard(text: "该筛选下暂无赛程")
            } else {
                SplitCardGrid(
                    items: filteredMatches,
                    id: { _, match in match.id },
                    spacing: 8,
                    route: { ScoreRoute.match(MatchRoutePayload(match: $0.toMatchItem())).appRoute }
                ) { _, match in
                    TabRouteLink(value: ScoreRoute.match(MatchRoutePayload(match: match.toMatchItem()))) {
                        scheduleRow(match)
                    }
                }
            }
        }
    }

    private func scheduleRow(_ m: TeamScheduleMatch) -> some View {
        let isTeamHome = m.homeTeamId == entry.teamId
        let myScore = isTeamHome ? m.homeScore : m.awayScore
        let oppScore = isTeamHome ? m.awayScore : m.homeScore
        let won = m.isFinished && myScore > oppScore
        let isAnchor = m.matchId == entry.anchorMatchId

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text(m.shortDateText)
                    .font(Theme.font(12, weight: .semibold))
                    .foregroundStyle(isAnchor ? Theme.red : Theme.textSecondary)
                if !m.timeOnlyText.isEmpty {
                    Text(m.timeOnlyText)
                        .font(Theme.font(11))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
                if !m.competitionStageDesc.isEmpty {
                    Text(m.competitionStageDesc)
                        .font(Theme.font(10, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Theme.appBg, in: RoundedRectangle(cornerRadius: 4))
                }
                Spacer()
                Text(isTeamHome ? "主场" : "客场")
                    .font(Theme.font(10, weight: .semibold))
                    .foregroundStyle(isTeamHome ? Color(hex: 0x1D5CE0) : Theme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((isTeamHome ? Color(hex: 0x1D5CE0) : Theme.textTertiary).opacity(0.12), in: Capsule())

                if m.isFinished {
                    Text(won ? "胜" : "负")
                        .font(Theme.font(11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(won ? Color(hex: 0x1E9E5A) : Theme.red, in: Capsule())
                } else if m.isLive {
                    Text(LiveMatchClockStore.shared.displayText(for: m.matchId, fallback: m.liveStatusText))
                        .font(Theme.font(11, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.red, in: Capsule())
                        .task(id: "\(m.matchId)|\(m.matchStatus)") {
                            LiveMatchClockStore.shared.ensureClock(
                                matchId: m.matchId,
                                currentStatusDesc: m.liveStatusText,
                                isBasketball: true
                            )
                        }
                } else {
                    Text("未开始")
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(m.homeTeamName)
                        .font(Theme.font(14, weight: isTeamHome ? .bold : .regular))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    TeamLogoImage(url: m.homeTeamLogo, size: 26)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)

                if m.isUpcoming {
                    Text("VS")
                        .font(Theme.font(13, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(minWidth: 62)
                } else {
                    Text("\(m.homeScore) : \(m.awayScore)")
                        .font(Theme.font(16, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(m.isLive ? Theme.red : Theme.textPrimary)
                        .frame(minWidth: 68)
                }

                HStack(spacing: 6) {
                    TeamLogoImage(url: m.awayTeamLogo, size: 26)
                    Text(m.awayTeamName)
                        .font(Theme.font(14, weight: !isTeamHome ? .bold : .regular))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if isAnchor {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.red.opacity(0.45), lineWidth: 1)
            }
        }
    }
}

// MARK: - Tab 4: 球员

struct TeamPlayersTabContent: View {
    let players: [TeamRosterPlayer]
    let managers: [TeamManager]
    var league: String = "NBA"
    var teamName: String = ""

    @State private var sortKey: PlayerSort = .pts

    private enum PlayerSort: String, CaseIterable {
        case pts = "得分"
        case reb = "篮板"
        case ast = "助攻"
        case minutes = "时间"
        case number = "号码"
    }

    private var sortedPlayers: [TeamRosterPlayer] {
        players.sorted { a, b in
            switch sortKey {
            case .pts:     return a.ptsDouble > b.ptsDouble
            case .reb:     return a.rebDouble > b.rebDouble
            case .ast:     return a.astDouble > b.astDouble
            case .minutes: return a.minDouble > b.minDouble
            case .number:  return a.numberInt < b.numberInt
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !managers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("教练组")
                        .font(Theme.font(13, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 4)
                    ForEach(managers) { m in
                        HStack(spacing: 12) {
                            PlayerHeadshot(url: m.photo, size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.name)
                                    .font(Theme.font(15, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                if !m.engName.isEmpty {
                                    Text(m.engName)
                                        .font(Theme.font(12))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }
                            Spacer()
                            Text(m.categoryName)
                                .font(Theme.font(11, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.appBg, in: Capsule())
                        }
                        .padding(12)
                        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }

            HStack(spacing: 6) {
                Text("球员名单 (\(players.count))")
                    .font(Theme.font(13, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(PlayerSort.allCases, id: \.self) { k in
                            let sel = sortKey == k
                            Button { sortKey = k } label: {
                                Text(k.rawValue)
                                    .font(Theme.font(11, weight: sel ? .bold : .regular))
                                    .foregroundStyle(sel ? .white : Theme.textSecondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(sel ? Theme.red : Theme.cardBg, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.top, 2)

            if sortedPlayers.isEmpty {
                TeamEmptyCard(text: "暂无球员数据")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sortedPlayers.enumerated()), id: \.element.id) { idx, p in
                        if idx > 0 { Divider().padding(.leading, 62) }
                        if !p.id.isEmpty && !p.id.contains("-") {
                            TabRouteLink(
                                value: PlayerRoute(
                                    playerId: p.id,
                                    name: p.name,
                                    league: league,
                                    avatar: p.avatar,
                                    teamName: teamName
                                ),
                                highlightsSelection: false
                            ) {
                                playerRow(p, tappable: true)
                            }
                        } else {
                            playerRow(p, tappable: false)
                        }
                    }
                }
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func playerRow(_ p: TeamRosterPlayer, tappable: Bool) -> some View {
        let metaLine: String = {
            var parts: [String] = []
            if !p.gamesPlayedStart.isEmpty && p.gamesPlayedStart != "-" {
                parts.append("\(p.gamesPlayedStart)场")
            }
            if !p.minutes.isEmpty && p.minutes != "-" {
                parts.append("\(p.minutes)分钟")
            }
            if !p.fgp.isEmpty && p.fgp != "-" {
                parts.append("投\(p.fgp)")
            }
            if !p.tpp.isEmpty && p.tpp != "-" {
                parts.append("三\(p.tpp)")
            }
            return parts.joined(separator: " · ")
        }()

        return HStack(spacing: 10) {
            PlayerHeadshot(url: p.avatar, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if !p.number.isEmpty {
                        Text("#\(p.number)")
                            .font(Theme.font(12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.red)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Text(p.name)
                        .font(Theme.font(15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    if !p.position.isEmpty {
                        Text(p.position)
                            .font(Theme.font(11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if p.isInjured {
                        Text("伤病")
                            .font(Theme.font(10, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange, in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                if !metaLine.isEmpty {
                    Text(metaLine)
                        .font(Theme.font(11).monospacedDigit())
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                statPill(p.pts, "分", highlight: sortKey == .pts)
                statPill(p.reb, "板", highlight: sortKey == .reb)
                statPill(p.ast, "助", highlight: sortKey == .ast)
                if tappable {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary.opacity(0.65))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func statPill(_ value: String, _ label: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(Theme.font(14, weight: highlight ? .bold : .semibold))
                .monospacedDigit()
                .foregroundStyle(highlight ? Theme.red : Theme.textPrimary)
            Text(label)
                .font(Theme.font(10))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(minWidth: 30)
    }
}

// MARK: - Tab 5: 数据

struct TeamStatsTabContent: View {
    let entry: TeamEntryData
    @State private var stage: Stage = .regular
    @State private var historyMode: HistoryMode = .avg

    private enum Stage: String, CaseIterable {
        case regular = "常规赛"
        case playoff = "季后赛"
    }

    private enum HistoryMode: String, CaseIterable {
        case avg = "历史场均"
        case sum = "历史总计"
    }

    private var metrics: [TeamStatMetric] {
        stage == .regular ? entry.regularStats : entry.playoffStats
    }

    private var groupedMetrics: [(category: String, items: [TeamStatMetric])] {
        var order: [String] = []
        var map: [String: [TeamStatMetric]] = [:]
        for m in metrics {
            if map[m.category] == nil { order.append(m.category) }
            map[m.category, default: []].append(m)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var historyMatrix: [[String]] {
        switch (historyMode, stage) {
        case (.avg, .regular): return entry.historyAvgRegular
        case (.avg, .playoff): return entry.historyAvgPlayoff
        case (.sum, .regular): return entry.historySumRegular
        case (.sum, .playoff): return entry.historySumPlayoff
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("阶段", selection: $stage) {
                    ForEach(Stage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)

                Spacer()
                if !entry.currentSeason.isEmpty {
                    Text("\(entry.currentSeason) 赛季")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if groupedMetrics.isEmpty {
                TeamEmptyCard(text: stage == .playoff ? "本赛季暂无季后赛球队数据" : "暂无球队数据")
            } else {
                ForEach(groupedMetrics, id: \.category) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(group.category)
                            .font(Theme.font(14, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
                            spacing: 8
                        ) {
                            ForEach(group.items) { metric in
                                metricTile(metric)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }

            if historyMatrix.count > 1 {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("历年球队数据")
                            .font(Theme.font(14, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Picker("模式", selection: $historyMode) {
                            ForEach(HistoryMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 170)
                    }
                    historyTable(historyMatrix)
                }
                .padding(14)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func metricTile(_ m: TeamStatMetric) -> some View {
        let ratio = progressRatio(value: m.quota, maxStr: m.leagueMaxValue)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.cnName)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if m.rank > 0 {
                    Text("第\(m.rank)")
                        .font(Theme.font(10, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(m.rank <= 5 ? Theme.red : Theme.textSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            (m.rank <= 5 ? Theme.red : Theme.textTertiary).opacity(0.12),
                            in: Capsule()
                        )
                }
            }
            Text(m.quota)
                .font(Theme.font(18, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.appBg)
                    Capsule()
                        .fill(m.rank > 0 && m.rank <= 5 ? Theme.red : Color(hex: 0x2F6DF6))
                        .frame(width: max(4, geo.size.width * ratio))
                }
            }
            .frame(height: 4)
            if !m.leagueAvgValue.isEmpty {
                Text("联盟均值 \(m.leagueAvgValue)")
                    .font(Theme.font(10))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(10)
        .background(Theme.placeholder, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func progressRatio(value: String, maxStr: String) -> CGFloat {
        let v = parseNumber(value)
        let maxV = parseNumber(maxStr)
        guard v > 0, maxV > 0 else { return 0.5 }
        return min(1, max(0.08, CGFloat(v / maxV)))
    }

    private func parseNumber(_ s: String) -> Double {
        let cleaned = s.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
        return Double(cleaned) ?? 0
    }

    private func historyTable(_ rows: [[String]]) -> some View {
        let header = rows.first ?? []
        let bodyRows = Array(rows.dropFirst().prefix(12))
        return ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(header.enumerated()), id: \.offset) { idx, col in
                        Text(col)
                            .font(Theme.font(11, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: idx == 0 ? 58 : (idx == 2 ? 66 : 52), alignment: idx == 0 ? .leading : .trailing)
                    }
                }
                .padding(.vertical, 6)
                Divider()
                ForEach(Array(bodyRows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { cIdx, cell in
                            Text(cell)
                                .font(Theme.font(11, weight: cIdx == 0 ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(cIdx == 0 ? Theme.textPrimary : Theme.textSecondary)
                                .frame(width: cIdx == 0 ? 58 : (cIdx == 2 ? 66 : 52), alignment: cIdx == 0 ? .leading : .trailing)
                        }
                    }
                    .padding(.vertical, 6)
                    if rIdx < bodyRows.count - 1 { Divider().opacity(0.45) }
                }
            }
        }
    }
}

// MARK: - Tab 6: 薪资

struct TeamSalaryTabContent: View {
    let salary: TeamSalaryData
    var league: String = "NBA"
    var teamName: String = ""

    var body: some View {
        if !salary.hasContent {
            TeamEmptyCard(text: "暂无球队薪资数据")
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if !salary.plates.isEmpty {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 160), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(salary.plates) { plate in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(plate.title)
                                        .font(Theme.font(12, weight: .semibold))
                                        .foregroundStyle(Theme.textSecondary)
                                    Spacer()
                                    if let rank = plate.allianceRankingNum, rank > 0 {
                                        Text("联盟第\(rank)")
                                            .font(Theme.font(10, weight: .medium))
                                            .foregroundStyle(Theme.red)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Theme.red.opacity(0.1), in: Capsule())
                                    }
                                }
                                Text(plate.value)
                                    .font(Theme.font(19, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textPrimary)
                                ForEach(Array(plate.details.enumerated()), id: \.offset) { _, d in
                                    HStack {
                                        Text(d.name).foregroundStyle(Theme.textTertiary)
                                        Spacer()
                                        Text(d.value).foregroundStyle(Theme.textSecondary).monospacedDigit()
                                    }
                                    .font(Theme.font(11))
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }

                if !salary.items.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("球员薪资明细")
                                .font(Theme.font(14, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if !salary.lastModifyDate.isEmpty {
                                Text("更新于 \(salary.lastModifyDate)")
                                    .font(Theme.font(10))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(spacing: 8) {
                                    Text("球员")
                                        .font(Theme.font(11, weight: .semibold))
                                        .foregroundStyle(Theme.textSecondary)
                                        .frame(width: 112, alignment: .leading)
                                    ForEach(Array(salary.seasonHeads.enumerated()), id: \.offset) { _, head in
                                        Text(head.replacingOccurrences(of: "赛季", with: ""))
                                            .font(Theme.font(11, weight: .semibold))
                                            .foregroundStyle(Theme.textSecondary)
                                            .frame(width: 72, alignment: .trailing)
                                    }
                                }
                                .padding(.vertical, 6)
                                Divider()
                                ForEach(Array(salary.items.enumerated()), id: \.element.id) { idx, player in
                                    let playerCell = HStack(spacing: 6) {
                                        PlayerHeadshot(url: player.avatarUrl, size: 28)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(player.playerName)
                                                .font(Theme.font(12, weight: .medium))
                                                .foregroundStyle(Theme.textPrimary)
                                                .lineLimit(1)
                                            if !player.age.isEmpty {
                                                Text(player.age)
                                                    .font(Theme.font(10))
                                                    .foregroundStyle(Theme.textTertiary)
                                            }
                                        }
                                    }
                                    .frame(width: 112, alignment: .leading)
                                    .contentShape(Rectangle())

                                    HStack(spacing: 8) {
                                        if !player.id.isEmpty && !player.id.contains("-") {
                                            TabRouteLink(
                                                value: PlayerRoute(
                                                    playerId: player.id,
                                                    name: player.playerName,
                                                    league: league,
                                                    avatar: player.avatarUrl,
                                                    teamName: teamName
                                                ),
                                                highlightsSelection: false
                                            ) {
                                                playerCell
                                            }
                                        } else {
                                            playerCell
                                        }

                                        ForEach(Array(player.seasonSalaries.enumerated()), id: \.offset) { _, cell in
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text(cell.seasonSalary)
                                                    .font(Theme.font(12, weight: cell.seasonSalary == "-" ? .regular : .semibold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(cell.seasonSalary == "-" ? Theme.textTertiary : Theme.textPrimary)
                                                if !cell.salaryOption.isEmpty {
                                                    Text(cell.salaryOption)
                                                        .font(Theme.font(9, weight: .medium))
                                                        .foregroundStyle(Color.blue)
                                                } else if !cell.restrictedType.isEmpty {
                                                    Text(cell.restrictedType)
                                                        .font(Theme.font(9, weight: .medium))
                                                        .foregroundStyle(Color.orange)
                                                }
                                            }
                                            .frame(width: 72, alignment: .trailing)
                                        }
                                    }
                                    .padding(.vertical, 8)
                                    if idx < salary.items.count - 1 { Divider().opacity(0.45) }
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }
}

// MARK: - Tab 7: 资料

struct TeamInfoTabContent: View {
    let entry: TeamEntryData
    @State private var recordStage = 0 // 0=常规赛 1=季后赛

    private var records: [TeamRecordItem] {
        recordStage == 0 ? entry.recordsRegular : entry.recordsPlayoff
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 球队基本信息卡
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    TeamLogoImage(url: entry.header.logoLink, size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.header.fullName.isEmpty ? entry.header.name : entry.header.fullName)
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        if !entry.header.enName.isEmpty {
                            Text(entry.header.enName)
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Spacer()
                }
                Divider()
                if !entry.header.arena.isEmpty {
                    infoLine("主场球馆", entry.header.arena)
                }
                if let coach = entry.managers.first {
                    infoLine(coach.categoryName, coach.name)
                }
                if entry.header.hasStandingRecord {
                    infoLine("当前战绩", "\(entry.header.rankDisplayText) · \(entry.header.wins ?? 0)胜\(entry.header.losses ?? 0)负")
                }
            }
            .padding(14)
            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            // 球队荣誉
            if !entry.honors.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("球队荣誉")
                        .font(Theme.font(14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    ForEach(entry.honors) { honor in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: "trophy.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color(hex: 0xD49B1A))
                                Text("\(honor.title) × \(honor.seasons.count)")
                                    .font(Theme.font(14, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                            }
                            Text(honor.seasons.joined(separator: " · "))
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.placeholder, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(14)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            // 退役球衣
            if !entry.retiredPlayers.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("退役球衣")
                        .font(Theme.font(14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], spacing: 8) {
                        ForEach(entry.retiredPlayers) { p in
                            HStack(spacing: 10) {
                                Text(p.shirtNumber)
                                    .font(Theme.font(18, weight: .heavy))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(
                                        Color(hexString: entry.header.dayColor) ?? Theme.red,
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.playerName)
                                        .font(Theme.font(13, weight: .semibold))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                    if !p.position.isEmpty || !p.retiredTime.isEmpty {
                                        Text([p.position, p.retiredTime.isEmpty ? "" : "\(p.retiredTime)退役"].filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(Theme.font(10))
                                            .foregroundStyle(Theme.textTertiary)
                                            .lineLimit(1)
                                    }
                                    if !p.careerTime.isEmpty {
                                        Text(p.careerTime)
                                            .font(Theme.font(10))
                                            .foregroundStyle(Theme.textTertiary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(10)
                            .background(Theme.placeholder, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            // 队史纪录
            if !entry.recordsRegular.isEmpty || !entry.recordsPlayoff.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("队史纪录")
                            .font(Theme.font(14, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Picker("阶段", selection: $recordStage) {
                            Text("常规赛").tag(0)
                            Text("季后赛").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 160)
                    }
                    if records.isEmpty {
                        Text("暂无纪录")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(records.enumerated()), id: \.element.id) { idx, r in
                                if idx > 0 { Divider().padding(.leading, 50) }
                                HStack(spacing: 10) {
                                    PlayerHeadshot(url: r.photo, size: 36)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(r.chineseName)
                                            .font(Theme.font(13, weight: .semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                        Text(r.playerName)
                                            .font(Theme.font(12))
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    Spacer()
                                    Text(r.value)
                                        .font(Theme.font(16, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(Theme.red)
                                }
                                .padding(.vertical, 8)
                            }
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func infoLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(Theme.font(13))
                .foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value)
                .font(Theme.font(13, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - 通用子组件

struct TeamLogoImage: View {
    let url: String
    let size: CGFloat

    var body: some View {
        AsyncImage(url: URL(string: url)) { phase in
            if let img = phase.image {
                img.resizable().scaledToFit()
            } else {
                Circle().fill(Theme.placeholder)
            }
        }
        .frame(width: size, height: size)
    }
}

struct PlayerHeadshot: View {
    let url: String
    let size: CGFloat

    private var resolvedURL: URL? {
        URL(string: PlayerProfileData.circleAvatarURL(url))
    }

    var body: some View {
        AsyncImage(url: resolvedURL) { phase in
            if let img = phase.image {
                img.resizable().scaledToFill()
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.placeholder)
            }
        }
        .frame(width: size, height: size, alignment: .top)
        .clipShape(Circle())
    }
}

private struct TeamEmptyCard: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.font(13))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
