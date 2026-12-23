//
//  MatchDetailView.swift
//  HupuX
//
//  完整比赛详情页：比赛记分牌 + 单节比分 + 比分走势折线图 + 本场数据帝 + 官方 BoxScore
//  （点击球员弹出投篮出手位置分布与单节数据弹窗）+ 球队统计对比 / 足球阵容 + 按主客队分组的比赛内球员评分 + 战报。
//

import SwiftUI
import UIKit
import Shared

/// 路由载体：支持从赛程 MatchItem 或首页 HomeMatch（兜底预览）进入比赛页。
struct MatchRoutePayload: Hashable {
    let matchId: String
    let match: MatchItem?
    let fallbackHomeMatch: HomeMatch?

    init(match: MatchItem) {
        self.matchId = match.matchId
        self.match = match
        self.fallbackHomeMatch = nil
    }

    init(fallbackHomeMatch: HomeMatch) {
        self.matchId = "home:\(fallbackHomeMatch.matchTime):\(fallbackHomeMatch.homeName):\(fallbackHomeMatch.awayName)"
        self.match = nil
        self.fallbackHomeMatch = fallbackHomeMatch
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.matchId == rhs.matchId
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(matchId)
    }
}

struct MatchDetailView: View {
    @Environment(AppRouter.self) private var router
    let payload: MatchRoutePayload

    @State private var detail: MatchDetailData?
    @State private var loading = true
    @State private var errorText: String?

    @State private var activeTab: MatchSection = .stats
    @State private var tabDragOffset: CGFloat = 0
    @State private var selectedBoxTeam = 0         // 0 = 左侧球队, 1 = 右侧球队
    @State private var showAllTeamStats = false
    @State private var showDnpPlayers = false
    @State private var leadersExpanded = true

    @State private var selectedRatingGroup = "ALL" // "ALL" | teamId | "STAFF"
    @State private var ratingSort: RatingSort = .hot
    @State private var viewerImage: ViewerImage?
    @State private var activeShotPlayer: PlayerShotTarget?

    /// What a layout change must not lose (see `LayoutHandoff`).
    private struct Handoff {
        var detail: MatchDetailData?
        var activeTab: MatchSection
        var selectedBoxTeam: Int
        var showAllTeamStats: Bool
        var showDnpPlayers: Bool
        var leadersExpanded: Bool
        var selectedRatingGroup: String
        var ratingSort: RatingSort
    }

    init(payload: MatchRoutePayload) {
        self.payload = payload
        if let h = LayoutHandoff.shared.restore(Handoff.self, for: "match.\(payload.matchId)"), h.detail != nil {
            _detail = State(initialValue: h.detail)
            _loading = State(initialValue: false)
            _activeTab = State(initialValue: h.activeTab)
            _selectedBoxTeam = State(initialValue: h.selectedBoxTeam)
            _showAllTeamStats = State(initialValue: h.showAllTeamStats)
            _showDnpPlayers = State(initialValue: h.showDnpPlayers)
            _leadersExpanded = State(initialValue: h.leadersExpanded)
            _selectedRatingGroup = State(initialValue: h.selectedRatingGroup)
            _ratingSort = State(initialValue: h.ratingSort)
        }
    }

    private var handoffTrigger: [AnyHashable] {
        [detail != nil, activeTab, selectedBoxTeam, showAllTeamStats, showDnpPlayers,
         leadersExpanded, selectedRatingGroup, ratingSort]
    }

    private func saveHandoff() {
        guard detail != nil else { return }
        LayoutHandoff.shared.save(Handoff(
            detail: detail, activeTab: activeTab, selectedBoxTeam: selectedBoxTeam,
            showAllTeamStats: showAllTeamStats, showDnpPlayers: showDnpPlayers,
            leadersExpanded: leadersExpanded, selectedRatingGroup: selectedRatingGroup, ratingSort: ratingSort
        ), for: "match.\(payload.matchId)")
    }

    private enum MatchSection: Hashable {
        case stats, ratings, report

        var title: String {
            switch self {
            case .stats: "统计"
            case .ratings: "虎扑评分"
            case .report: "战报"
            }
        }
    }

    private enum RatingSort: String, CaseIterable {
        case hot = "按热度"
        case high = "按高分"
        case low = "按低分"
    }

    private var availableTabs: [MatchSection] {
        guard let d = detail else { return [.stats, .ratings] }
        var tabs: [MatchSection] = []
        if d.hasStatsTab { tabs.append(.stats) }
        tabs.append(.ratings)
        if d.hasBattleReport { tabs.append(.report) }
        return tabs
    }

    private var navTitle: String {
        if let d = detail {
            if !d.awayName.isEmpty && !d.homeName.isEmpty {
                return d.homeFrontTeam ? "\(d.homeName) vs \(d.awayName)" : "\(d.awayName) @ \(d.homeName)"
            }
            if !d.competition.isEmpty { return d.competition }
        }
        if let m = payload.match, m.sides.count >= 2 {
            return "\(m.sides[0].name) vs \(m.sides[1].name)"
        }
        if let hm = payload.fallbackHomeMatch {
            return "\(hm.homeName) vs \(hm.awayName)"
        }
        return "比赛详情"
    }

    var body: some View {
        Group {
            if let fallback = payload.fallbackHomeMatch, payload.match == nil {
                fallbackView(fallback)
            } else if loading && detail == nil {
                VStack(spacing: 12) {
                    if let m = payload.match {
                        quickPreviewHeader(m)
                            .padding(.top, 12)
                            .readableDetail()
                    }
                    ProgressView("正在获取比赛数据与评分…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if let d = detail {
                let tabs = availableTabs
                ScrollView {
                    // 从长表格底部横滑时，切页和回到顶部需要在同一轮布局中完成。
                    VStack(alignment: .leading, spacing: 12) {
                        matchHeaderCard(d)
                        if tabs.count > 1 {
                            sectionTabBar
                        }
                        sectionContent(d)
                            .offset(x: tabDragOffset)
                    }
                    .padding(.vertical, 12)
                    .readableDetail()
                }
                .swipeableTabs(tabs, selection: $activeTab, offset: $tabDragOffset)
                .refreshable { await load(isRefresh: true) }
            } else {
                VStack(spacing: 12) {
                    Text(errorText ?? "加载失败")
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.red)
                    Button("重试") { Task { await load(isRefresh: false) } }
                        .foregroundStyle(Theme.red)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.appBg)
        .navigationTitle(navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .fullScreenCover(item: $viewerImage) { ImageViewer(url: $0.url) }
        .sheet(item: $activeShotPlayer) { target in
            PlayerShotSheet(target: target) { playerRoute in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    router.push(playerRoute)
                }
            }
        }
        .onChange(of: handoffTrigger) { saveHandoff() }
        .task(id: payload.matchId) {
            if payload.match != nil && detail == nil {
                await load(isRefresh: false)
            } else if payload.match == nil {
                loading = false
            }
        }
    }

    // MARK: - 加载

    private func load(isRefresh: Bool) async {
        guard let match = payload.match else { return }
        if !isRefresh { loading = true }
        errorText = nil
        do {
            let fetched = try await Deps.shared.matchScraper.fetchMatchDetail(match: match)
            detail = fetched
            if !isRefresh {
                activeTab = fetched.hasStatsTab ? .stats : .ratings
            } else if !availableTabs.contains(activeTab), let first = availableTabs.first {
                activeTab = first
            }
        } catch {
            if detail == nil {
                errorText = error.localizedDescription
            }
        }
        loading = false
    }

    // MARK: - 球队配色（保证主客队折线和数据帝高亮色区分清晰）

    private func teamColors(_ d: MatchDetailData) -> (left: Color, right: Color, leftHex: String, rightHex: String) {
        let leftIsHome = d.homeFrontTeam
        let rawL = leftIsHome ? (d.homeColor.isEmpty ? (d.scoreTrend?.homeColor ?? "") : d.homeColor)
                              : (d.awayColor.isEmpty ? (d.scoreTrend?.awayColor ?? "") : d.awayColor)
        let rawR = leftIsHome ? (d.awayColor.isEmpty ? (d.scoreTrend?.awayColor ?? "") : d.awayColor)
                              : (d.homeColor.isEmpty ? (d.scoreTrend?.homeColor ?? "") : d.homeColor)
        let leftHex = rawL.isEmpty ? "B89152" : rawL
        let rightHex = (rawR.isEmpty || rawR.caseInsensitiveCompare(leftHex) == .orderedSame) ? "EA0E20" : rawR
        let left = Color(hexString: leftHex) ?? Color(hex: 0xB89152)
        let right = Color(hexString: rightHex) ?? Theme.red
        return (left, right, leftHex, rightHex)
    }

    // MARK: - 顶部记分牌

    private func matchHeaderCard(_ d: MatchDetailData) -> some View {
        let leftIsHome = d.homeFrontTeam
        let leftName = leftIsHome ? d.homeName : d.awayName
        let leftLogo = leftIsHome ? d.homeLogo : d.awayLogo
        let leftScore = leftIsHome ? d.homeScore : d.awayScore
        let leftTag = leftIsHome ? "主" : "客"

        let rightName = leftIsHome ? d.awayName : d.homeName
        let rightLogo = leftIsHome ? d.awayLogo : d.homeLogo
        let rightScore = leftIsHome ? d.awayScore : d.homeScore
        let rightTag = leftIsHome ? "客" : "主"

        let leftNum = Int(leftScore)
        let rightNum = Int(rightScore)
        let finished = d.status == "COMPLETED" || d.status == "END"
        let leftWins = finished && (leftNum ?? -1) > (rightNum ?? -1)
        let rightWins = finished && (rightNum ?? -1) > (leftNum ?? -1)

        return VStack(spacing: 12) {
            HStack(spacing: 8) {
                let comp = d.stageDesc.isEmpty
                    ? d.competition
                    : (d.stageDesc.hasPrefix(d.competition) ? d.stageDesc : "\(d.competition) · \(d.stageDesc)")
                Text(comp)
                    .font(Theme.font(12, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Spacer()
                statusBadge(status: d.status, desc: d.statusDesc, time: d.matchTime)
            }

            HStack(alignment: .center, spacing: 10) {
                teamColumn(logoUrl: leftLogo, name: leftName, tag: leftTag, isWinner: leftWins)
                VStack(spacing: 4) {
                    if !leftScore.isEmpty || !rightScore.isEmpty {
                        HStack(spacing: 8) {
                            Text(leftScore.isEmpty ? "-" : leftScore)
                                .font(Theme.font(28, weight: leftWins ? .heavy : .semibold))
                                .monospacedDigit()
                                .foregroundStyle(leftWins ? Theme.textPrimary : Theme.textSecondary)
                            Text(":")
                                .font(Theme.font(20, weight: .medium))
                                .foregroundStyle(Theme.textTertiary)
                            Text(rightScore.isEmpty ? "-" : rightScore)
                                .font(Theme.font(28, weight: rightWins ? .heavy : .semibold))
                                .monospacedDigit()
                                .foregroundStyle(rightWins ? Theme.textPrimary : Theme.textSecondary)
                        }
                        // 比分永远一行；窄的时候让队名去省略。
                        .lineLimit(1)
                        .fixedSize()
                    } else {
                        Text("VS")
                            .font(Theme.font(20, weight: .heavy))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    if !d.raterText.isEmpty {
                        Text(d.raterText)
                            .font(Theme.font(11))
                            .foregroundStyle(Theme.hot)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Theme.hot.opacity(0.1))
                            .clipShape(Capsule())
                    }
                }
                .frame(minWidth: 104)
                .layoutPriority(1)
                teamColumn(logoUrl: rightLogo, name: rightName, tag: rightTag, isWinner: rightWins)
            }

            let metaItems = [d.matchTime, d.venue, d.attendance, d.costTime].filter { !$0.isEmpty }
            if !metaItems.isEmpty {
                Divider()
                Text(metaItems.joined(separator: " · "))
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    private func teamColumn(logoUrl: String, name: String, tag: String, isWinner: Bool) -> some View {
        VStack(spacing: 6) {
            hupuLogo(logoUrl, size: 46)
            HStack(spacing: 4) {
                Text(name.isEmpty ? "-" : name)
                    .font(Theme.font(14, weight: isWinner ? .bold : .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                if !tag.isEmpty {
                    Text(tag)
                        .font(Theme.font(9, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Theme.appBg)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func statusBadge(status: String, desc: String, time: String) -> some View {
        let isLive = status == "INPROGRESS" || status == "LIVING" || status == "IN_PROGRESS"
        let isDone = status == "COMPLETED" || status == "END"
        let label = desc.isEmpty ? (isDone ? "已结束" : isLive ? "进行中" : "未开始") : desc
        return HStack(spacing: 4) {
            if isLive {
                Circle().fill(Theme.red).frame(width: 6, height: 6)
            }
            Text(label)
                .font(Theme.font(11, weight: .semibold))
        }
        .foregroundStyle(isLive ? Theme.red : (isDone ? Theme.textSecondary : Theme.hot))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background((isLive || !isDone) ? Theme.red.opacity(0.1) : Theme.appBg)
        .clipShape(Capsule())
    }

    private func quickPreviewHeader(_ m: MatchItem) -> some View {
        VStack(spacing: 8) {
            Text(m.competition).font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
            HStack {
                if let s0 = m.sides.first {
                    teamColumn(logoUrl: s0.logo, name: s0.name, tag: "", isWinner: false)
                }
                Text(m.sides.count >= 2 && !m.sides[0].score.isEmpty ? "\(m.sides[0].score) : \(m.sides[1].score)" : "VS")
                    .font(Theme.font(22, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                if m.sides.count >= 2 {
                    teamColumn(logoUrl: m.sides[1].logo, name: m.sides[1].name, tag: "", isWinner: false)
                }
            }
        }
        .padding(16)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 16)
    }

    // MARK: - 单节比分（NBA / CBA）

    private func quarterScoreCard(_ d: MatchDetailData, quarter: MatchQuarterScore) -> some View {
        let leftIsHome = d.homeFrontTeam
        let row1Name = leftIsHome ? d.homeName : d.awayName
        let row1Logo = leftIsHome ? d.homeLogo : d.awayLogo
        let row1Vals = leftIsHome ? quarter.homeScores : quarter.awayScores

        let row2Name = leftIsHome ? d.awayName : d.homeName
        let row2Logo = leftIsHome ? d.awayLogo : d.homeLogo
        let row2Vals = leftIsHome ? quarter.awayScores : quarter.homeScores

        return VStack(alignment: .leading, spacing: 8) {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    Text("球队")
                        .font(Theme.font(11, weight: .medium))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(width: 72, alignment: .leading)
                    ForEach(Array(quarter.labels.enumerated()), id: \.offset) { idx, lbl in
                        Text(lbl)
                            .font(Theme.font(11, weight: idx == quarter.labels.count - 1 ? .bold : .medium))
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
                Divider()
                quarterRow(name: row1Name, logo: row1Logo, values: row1Vals)
                quarterRow(name: row2Name, logo: row2Logo, values: row2Vals)
            }
        }
        .padding(14)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.04), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    private func quarterRow(name: String, logo: String, values: [String]) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                hupuLogo(logo, size: 18)
                Text(name)
                    .font(Theme.font(12, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .frame(width: 72, alignment: .leading)

            ForEach(Array(values.enumerated()), id: \.offset) { idx, val in
                let isTotal = idx == values.count - 1
                Text(val)
                    .font(Theme.font(13, weight: isTotal ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isTotal ? Theme.textPrimary : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - 分段 Tab（统计 / 虎扑评分 / 战报）

    @ViewBuilder
    private func sectionContent(_ d: MatchDetailData) -> some View {
        switch activeTab {
        case .stats:
            statsSection(d)
        case .ratings:
            ratingsSection(d)
        case .report:
            if let report = d.battleReport {
                reportSection(report)
            }
        }
    }

    private var sectionTabBar: some View {
        HStack(spacing: 8) {
            ForEach(availableTabs, id: \.self) { tab in
                let selected = activeTab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { activeTab = tab }
                } label: {
                    Text(tab.title)
                        .font(Theme.font(14, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? .white : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(selected ? Theme.red : Theme.cardBg, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Tab 1: 统计（对齐虎扑移动端图1：单节比分 → 比分走势折线图 → 本场数据帝 → 球员统计 → 球队数据对比）

    @ViewBuilder
    private func statsSection(_ d: MatchDetailData) -> some View {
        if let q = d.quarterScore {
            quarterScoreCard(d, quarter: q)
        }
        if let trend = d.scoreTrend, !trend.events.isEmpty {
            let colors = teamColors(d)
            ScoreTrendCard(
                detail: d,
                trend: trend,
                leftColor: colors.left,
                rightColor: colors.right
            )
        }
        if d.hasBoxScore {
            matchLeadersCard(d)
            basketballBoxScoreCard(d)
        }
        if !d.teamStats.isEmpty {
            teamStatsCard(d)
        }
        if d.homeLineup != nil || d.awayLineup != nil {
            footballLineupCard(d)
        }
        if !d.hasBoxScore && d.teamStats.isEmpty && d.homeLineup == nil && d.awayLineup == nil {
            emptySectionCard("暂无技术统计数据")
        }
    }

    // MARK: 本场数据帝（对齐虎扑移动端图1）

    private struct StatLeaderRow: Identifiable {
        let id: String
        let metric: String
        let leftPlayer: BasketballPlayerBoxScore
        let leftVal: Int
        let rightPlayer: BasketballPlayerBoxScore
        let rightVal: Int
    }

    private func computeLeaders(_ d: MatchDetailData) -> [StatLeaderRow] {
        let leftPlayers = (d.homeFrontTeam ? d.homeBoxScore : d.awayBoxScore).filter { !$0.dnp }
        let rightPlayers = (d.homeFrontTeam ? d.awayBoxScore : d.homeBoxScore).filter { !$0.dnp }
        guard !leftPlayers.isEmpty, !rightPlayers.isEmpty else { return [] }

        func threeMade(_ p: BasketballPlayerBoxScore) -> Int {
            Int(p.threePt.split(separator: "-").first ?? "") ?? 0
        }

        let specs: [(String, (BasketballPlayerBoxScore) -> Int)] = [
            ("得分", { Int($0.pts) }),
            ("篮板", { Int($0.reb) }),
            ("助攻", { Int($0.ast) }),
            ("抢断", { Int($0.stl) }),
            ("盖帽", { Int($0.blk) }),
            ("三分命中", threeMade)
        ]

        return specs.compactMap { title, extractor in
            guard let lp = leftPlayers.max(by: { extractor($0) < extractor($1) }),
                  let rp = rightPlayers.max(by: { extractor($0) < extractor($1) }) else { return nil }
            let lv = extractor(lp)
            let rv = extractor(rp)
            guard lv > 0 || rv > 0 else { return nil }
            return StatLeaderRow(id: title, metric: title, leftPlayer: lp, leftVal: lv, rightPlayer: rp, rightVal: rv)
        }
    }

    private func matchLeague(_ d: MatchDetailData) -> String {
        let comp = d.competition.uppercased()
        if comp.contains("CBA") { return "CBA" }
        if comp.contains("WNBA") { return "WNBA" }
        if comp.contains("CUBA") { return "CUBA" }
        if comp.contains("NBA") { return "NBA" }
        if let raw = payload.match?.liveRoomLink.lowercased(), raw.contains("type=cba") { return "CBA" }
        return "NBA"
    }

    @ViewBuilder
    private func matchLeadersCard(_ d: MatchDetailData) -> some View {
        let rows = computeLeaders(d)
        if !rows.isEmpty {
            let colors = teamColors(d)
            let league = matchLeague(d)
            let leftTeamName = d.homeFrontTeam ? d.homeName : d.awayName
            let rightTeamName = d.homeFrontTeam ? d.awayName : d.homeName
            let visible = leadersExpanded ? rows : Array(rows.prefix(3))

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("本场数据帝")
                        .font(Theme.font(15, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) { activeTab = .ratings }
                    } label: {
                        Text("参与球员评分")
                            .font(Theme.font(12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(Theme.textTertiary.opacity(0.45), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 10) {
                    ForEach(visible) { row in
                        let leftLeads = row.leftVal >= row.rightVal && row.leftVal > 0
                        let rightLeads = row.rightVal >= row.leftVal && row.rightVal > 0

                        HStack(spacing: 6) {
                            // 左侧球员（点击打开投篮分布弹窗；只显示简称如「塔图姆」「文班亚马」）
                            Button {
                                activeShotPlayer = PlayerShotTarget(
                                    matchId: d.matchId,
                                    player: row.leftPlayer,
                                    teamName: leftTeamName,
                                    teamColorHex: colors.leftHex,
                                    league: league
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    hupuLogo(row.leftPlayer.avatar, size: 26, fill: true)
                                    Text(PlayerNameFormat.shortName(row.leftPlayer.name, alias: row.leftPlayer.alias))
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    Spacer(minLength: 2)
                                    leaderValueBox(row.leftVal, highlight: leftLeads, color: colors.left)
                                }
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)

                            Text(row.metric)
                                .font(Theme.font(12, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(width: 54)
                                .multilineTextAlignment(.center)

                            // 右侧球员（点击打开投篮分布弹窗；只显示简称）
                            Button {
                                activeShotPlayer = PlayerShotTarget(
                                    matchId: d.matchId,
                                    player: row.rightPlayer,
                                    teamName: rightTeamName,
                                    teamColorHex: colors.rightHex,
                                    league: league
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    leaderValueBox(row.rightVal, highlight: rightLeads, color: colors.right)
                                    Spacer(minLength: 2)
                                    Text(PlayerNameFormat.shortName(row.rightPlayer.name, alias: row.rightPlayer.alias))
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                    hupuLogo(row.rightPlayer.avatar, size: 26, fill: true)
                                }
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity)
                        }
                    }
                }

                if rows.count > 3 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) { leadersExpanded.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text(leadersExpanded ? "收起" : "展开")
                            Image(systemName: leadersExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10))
                        }
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 2)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(Theme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
            .padding(.horizontal, 16)
        }
    }

    private func leaderValueBox(_ val: Int, highlight: Bool, color: Color) -> some View {
        Text("\(val)")
            .font(Theme.font(13, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(highlight ? .white : Theme.textSecondary)
            .frame(width: 36, height: 26)
            .background(highlight ? color : Theme.appBg, in: RoundedRectangle(cornerRadius: 4))
    }

    // MARK: 篮球官方 BoxScore 表格（无排序按钮；点击球员打开投篮分布弹窗）

    private func basketballBoxScoreCard(_ d: MatchDetailData) -> some View {
        let leftIsHome = d.homeFrontTeam
        let colors = teamColors(d)

        let team0Name = leftIsHome ? d.homeName : d.awayName
        let team0Logo = leftIsHome ? d.homeLogo : d.awayLogo
        let team0Score = leftIsHome ? d.homeScore : d.awayScore
        let team0Players = leftIsHome ? d.homeBoxScore : d.awayBoxScore

        let team1Name = leftIsHome ? d.awayName : d.homeName
        let team1Logo = leftIsHome ? d.awayLogo : d.homeLogo
        let team1Score = leftIsHome ? d.awayScore : d.homeScore
        let team1Players = leftIsHome ? d.awayBoxScore : d.homeBoxScore

        let rawPlayers = selectedBoxTeam == 0 ? team0Players : team1Players
        let activeTeamName = selectedBoxTeam == 0 ? team0Name : team1Name
        let activeTeamHex = selectedBoxTeam == 0 ? colors.leftHex : colors.rightHex
        let activeTeamColor = selectedBoxTeam == 0 ? colors.left : colors.right

        let league = matchLeague(d)
        let activePlayers = rawPlayers.filter { !$0.dnp }
        let starters = activePlayers.filter { $0.starter }
        let bench = activePlayers.filter { !$0.starter }
        let dnpList = rawPlayers.filter { $0.dnp }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("球员统计")
                    .font(Theme.font(15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("点球员看投篮分布")
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 14)

            // 球队切换栏（带球队主题色指示条）
            HStack(spacing: 8) {
                teamUnderlineTab(index: 0, logo: team0Logo, name: team0Name, score: team0Score, accent: colors.left)
                teamUnderlineTab(index: 1, logo: team1Logo, name: team1Name, score: team1Score, accent: colors.right)
            }
            .padding(.horizontal, 14)

            // BoxScore 主表：固定左侧球员列 + 右侧横向滚动统计列
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    boxHeaderCell(activeTeamName, width: 112, alignment: .leading, accent: activeTeamColor)
                    if !starters.isEmpty {
                        boxGroupHeaderLeft("首发 (\(starters.count))")
                        ForEach(starters, id: \.playerId) { player in
                            boxLeftPlayerCell(player, teamName: activeTeamName, teamColorHex: activeTeamHex, matchId: d.matchId, league: league)
                        }
                    }
                    if !bench.isEmpty {
                        boxGroupHeaderLeft("替补 (\(bench.count))")
                        ForEach(bench, id: \.playerId) { player in
                            boxLeftPlayerCell(player, teamName: activeTeamName, teamColorHex: activeTeamHex, matchId: d.matchId, league: league)
                        }
                    }
                }
                .frame(width: 112)
                .background(Theme.cardBg)
                .overlay(alignment: .trailing) { Divider() }

                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        boxStatsHeaderRow
                        if !starters.isEmpty {
                            boxGroupHeaderRight
                            ForEach(starters, id: \.playerId) { player in
                                boxStatsRow(player, teamName: activeTeamName, teamColorHex: activeTeamHex, matchId: d.matchId, league: league)
                            }
                        }
                        if !bench.isEmpty {
                            boxGroupHeaderRight
                            ForEach(bench, id: \.playerId) { player in
                                boxStatsRow(player, teamName: activeTeamName, teamColorHex: activeTeamHex, matchId: d.matchId, league: league)
                            }
                        }
                    }
                }
            }

            if !dnpList.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) { showDnpPlayers.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Text("未出场球员 (\(dnpList.count))")
                                .font(Theme.font(12, weight: .medium))
                                .foregroundStyle(Theme.textSecondary)
                            Image(systemName: showDnpPlayers ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    if showDnpPlayers {
                        Text(dnpList.map { p in p.number.isEmpty ? p.alias : "#\(p.number) \(p.alias)" }.joined(separator: " · "))
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
            }
        }
        .padding(.vertical, 14)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    private func teamUnderlineTab(index: Int, logo: String, name: String, score: String, accent: Color) -> some View {
        let sel = selectedBoxTeam == index
        return Button {
            selectedBoxTeam = index
        } label: {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    hupuLogo(logo, size: 18)
                    Text(name)
                        .font(Theme.font(13, weight: sel ? .bold : .medium))
                        .lineLimit(1)
                    if !score.isEmpty {
                        Text(score)
                            .font(Theme.font(13, weight: .bold))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(sel ? Theme.textPrimary : Theme.textSecondary)
                Rectangle()
                    .fill(sel ? accent : .clear)
                    .frame(height: 2.5)
                    .clipShape(Capsule())
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .background(sel ? accent.opacity(0.06) : Theme.appBg.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func teamSwitchButton(index: Int, logo: String, name: String, score: String) -> some View {
        let sel = selectedBoxTeam == index
        return Button {
            selectedBoxTeam = index
        } label: {
            HStack(spacing: 6) {
                hupuLogo(logo, size: 18)
                Text(name)
                    .font(Theme.font(13, weight: sel ? .bold : .medium))
                    .lineLimit(1)
                if !score.isEmpty {
                    Text(score)
                        .font(Theme.font(13, weight: .bold))
                        .monospacedDigit()
                }
            }
            .foregroundStyle(sel ? Theme.red : Theme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(sel ? Theme.red.opacity(0.1) : Theme.appBg, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if sel {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.red.opacity(0.5), lineWidth: 1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private let boxRowHeight: CGFloat = 38

    private func boxHeaderCell(
        _ text: String,
        width: CGFloat,
        alignment: Alignment = .center,
        accent: Color? = nil
    ) -> some View {
        Text(text)
            .font(Theme.font(11, weight: .semibold))
            .foregroundStyle(accent != nil ? Theme.textPrimary : Theme.textTertiary)
            .padding(.horizontal, alignment == .leading ? 12 : 0)
            .frame(width: width, height: 30, alignment: alignment)
            .background(Theme.appBg.opacity(0.65))
            .overlay(alignment: .bottom) {
                if let accent {
                    Rectangle().fill(accent).frame(height: 2)
                }
            }
    }

    private func boxGroupHeaderLeft(_ title: String) -> some View {
        Text(title)
            .font(Theme.font(10, weight: .bold))
            .foregroundStyle(Theme.textTertiary)
            .padding(.horizontal, 12)
            .frame(width: 112, height: 22, alignment: .leading)
            .background(Theme.appBg.opacity(0.35))
    }

    private var boxGroupHeaderRight: some View {
        Color.clear
            .frame(width: 822, height: 22)
            .background(Theme.appBg.opacity(0.35))
    }

    private func boxLeftPlayerCell(
        _ p: BasketballPlayerBoxScore,
        teamName: String,
        teamColorHex: String,
        matchId: String,
        league: String
    ) -> some View {
        Button {
            activeShotPlayer = PlayerShotTarget(matchId: matchId, player: p, teamName: teamName, teamColorHex: teamColorHex, league: league)
        } label: {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.alias)
                        .font(Theme.font(13, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    HStack(spacing: 3) {
                        if !p.number.isEmpty {
                            Text("#\(p.number)")
                                .font(Theme.font(9))
                                .foregroundStyle(Theme.textTertiary)
                        }
                        if !p.position.isEmpty {
                            Text(p.position)
                                .font(Theme.font(9))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(width: 112, height: boxRowHeight, alignment: .leading)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Divider().opacity(0.5) }
        }
        .buttonStyle(.plain)
    }

    private var boxStatsHeaderRow: some View {
        HStack(spacing: 0) {
            boxHeaderCell("时间", width: 48)
            boxHeaderCell("得分", width: 42)
            boxHeaderCell("篮板", width: 42)
            boxHeaderCell("助攻", width: 42)
            boxHeaderCell("投篮", width: 54)
            boxHeaderCell("三分", width: 52)
            boxHeaderCell("罚球", width: 50)
            boxHeaderCell("+/-", width: 44)
            boxHeaderCell("抢断", width: 40)
            boxHeaderCell("盖帽", width: 40)
            boxHeaderCell("失误", width: 40)
            boxHeaderCell("犯规", width: 40)
            boxHeaderCell("前板", width: 40)
            boxHeaderCell("后板", width: 40)
            boxHeaderCell("投篮%", width: 54)
            boxHeaderCell("eFG%", width: 54)
            boxHeaderCell("TS%", width: 54)
            boxHeaderCell("评分", width: 46)
        }
    }

    private func boxStatsRow(
        _ p: BasketballPlayerBoxScore,
        teamName: String,
        teamColorHex: String,
        matchId: String,
        league: String
    ) -> some View {
        let pmColor: Color = p.plusMinus.hasPrefix("+")
            ? Theme.hot
            : p.plusMinus.hasPrefix("-") ? Theme.textSecondary : Theme.textTertiary

        return Button {
            activeShotPlayer = PlayerShotTarget(matchId: matchId, player: p, teamName: teamName, teamColorHex: teamColorHex, league: league)
        } label: {
            HStack(spacing: 0) {
                boxStatCell(p.mins, width: 48, color: Theme.textSecondary)
                boxStatCell("\(p.pts)", width: 42, weight: .bold, color: Theme.textPrimary)
                boxStatCell("\(p.reb)", width: 42)
                boxStatCell("\(p.ast)", width: 42)
                boxStatCell(p.fg, width: 54)
                boxStatCell(p.threePt, width: 52)
                boxStatCell(p.ft, width: 50)
                boxStatCell(p.plusMinus, width: 44, weight: .medium, color: pmColor)
                boxStatCell("\(p.stl)", width: 40)
                boxStatCell("\(p.blk)", width: 40)
                boxStatCell("\(p.to)", width: 40)
                boxStatCell("\(p.pf)", width: 40)
                boxStatCell("\(p.oreb)", width: 40)
                boxStatCell("\(p.dreb)", width: 40)
                boxStatCell(p.fgPct, width: 54, color: Theme.textSecondary)
                boxStatCell(p.efgPct, width: 54, color: Theme.textSecondary)
                boxStatCell(p.tsPct, width: 54, color: Theme.textSecondary)
                boxStatCell(
                    p.scoreAvg > 0 ? String(format: "%.1f", p.scoreAvg) : "-",
                    width: 46,
                    weight: .bold,
                    color: p.scoreAvg >= 9 ? Theme.hot : p.scoreAvg >= 6 ? Theme.textPrimary : Theme.textSecondary
                )
            }
            .frame(height: boxRowHeight)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Divider().opacity(0.5) }
        }
        .buttonStyle(.plain)
    }

    private func boxStatCell(
        _ text: String,
        width: CGFloat,
        weight: Font.Weight = .regular,
        color: Color = Theme.textPrimary
    ) -> some View {
        Text(text)
            .font(Theme.font(12, weight: weight))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .frame(width: width)
    }

    // MARK: 球队数据对比

    private func teamStatsCard(_ d: MatchDetailData) -> some View {
        let leftIsHome = d.homeFrontTeam
        let colors = teamColors(d)
        let leftName = leftIsHome ? d.homeName : d.awayName
        let leftLogo = leftIsHome ? d.homeLogo : d.awayLogo
        let rightName = leftIsHome ? d.awayName : d.homeName
        let rightLogo = leftIsHome ? d.awayLogo : d.homeLogo

        let visibleStats = showAllTeamStats ? d.teamStats : Array(d.teamStats.prefix(12))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("球队数据对比")
                    .font(Theme.font(15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
            }

            HStack {
                HStack(spacing: 6) {
                    hupuLogo(leftLogo, size: 18)
                    Text(leftName).font(Theme.font(12, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Text(rightName).font(Theme.font(12, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    hupuLogo(rightLogo, size: 18)
                }
            }

            Divider()

            VStack(spacing: 10) {
                ForEach(Array(visibleStats.enumerated()), id: \.offset) { _, stat in
                    let lText = leftIsHome ? stat.home : stat.away
                    let rText = leftIsHome ? stat.away : stat.home
                    let lVal = max(0, leftIsHome ? stat.homeVal : stat.awayVal)
                    let rVal = max(0, leftIsHome ? stat.awayVal : stat.homeVal)
                    let total = lVal + rVal
                    let lFrac = total > 0 ? CGFloat(lVal / total) : 0.5
                    let rFrac = total > 0 ? CGFloat(rVal / total) : 0.5
                    let lLeads = lVal > rVal
                    let rLeads = rVal > lVal
                    let neutral = Theme.textTertiary.opacity(0.3)

                    VStack(spacing: 4) {
                        HStack {
                            Text(lText)
                                .font(Theme.font(12, weight: lLeads ? .bold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(lLeads ? Theme.textPrimary : Theme.textSecondary)
                            Spacer()
                            Text(stat.name)
                                .font(Theme.font(11))
                                .foregroundStyle(Theme.textTertiary)
                            Spacer()
                            Text(rText)
                                .font(Theme.font(12, weight: rLeads ? .bold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(rLeads ? Theme.textPrimary : Theme.textSecondary)
                        }
                        GeometryReader { geo in
                            let w = max(1, geo.size.width - 4)
                            HStack(spacing: 4) {
                                Capsule()
                                    .fill(lLeads ? colors.left : neutral)
                                    .frame(width: max(4, w * lFrac))
                                Capsule()
                                    .fill(rLeads ? colors.right : neutral)
                                    .frame(width: max(4, w * rFrac))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }

            if d.teamStats.count > 12 {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showAllTeamStats.toggle() }
                } label: {
                    Text(showAllTeamStats ? "收起更多统计" : "展开全部 \(d.teamStats.count) 项统计")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    // MARK: 足球首发与替补阵容

    private func footballLineupCard(_ d: MatchDetailData) -> some View {
        let lineup = selectedBoxTeam == 0 ? (d.homeLineup ?? d.awayLineup) : (d.awayLineup ?? d.homeLineup)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("双方阵容")
                    .font(Theme.font(15, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                if let f = lineup?.formation, !f.isEmpty {
                    hupuLabelTag("阵型 \(f)")
                }
            }

            HStack(spacing: 8) {
                teamSwitchButton(index: 0, logo: d.homeLogo, name: d.homeName, score: d.homeScore)
                teamSwitchButton(index: 1, logo: d.awayLogo, name: d.awayName, score: d.awayScore)
            }

            if let lineup {
                if !lineup.starters.isEmpty {
                    Text("首发阵容 (\(lineup.starters.count))")
                        .font(Theme.font(12, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 4)
                    ForEach(Array(lineup.starters.enumerated()), id: \.offset) { _, p in
                        footballPlayerRow(p)
                    }
                }
                if !lineup.subs.isEmpty {
                    Text("替补名单 (\(lineup.subs.count))")
                        .font(Theme.font(12, weight: .bold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.top, 6)
                    ForEach(Array(lineup.subs.enumerated()), id: \.offset) { _, p in
                        footballPlayerRow(p)
                    }
                }
            }
        }
        .padding(14)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func footballPlayerRow(_ p: FootballLineupPlayer) -> some View {
        let row = HStack(spacing: 10) {
            Text(p.number.isEmpty ? "-" : p.number)
                .font(Theme.font(12, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 24)
            hupuLogo(p.avatar, size: 32, fill: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(p.name)
                        .font(Theme.font(14, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if !p.position.isEmpty {
                        Text(p.position)
                            .font(Theme.font(10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                if !p.events.isEmpty {
                    Text(p.events.joined(separator: "  "))
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            if !p.rating.isEmpty {
                Text(p.rating)
                    .font(Theme.font(13, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.hot)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.hot.opacity(0.1), in: Capsule())
            }
            if p.hasScorePage {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) { Divider().opacity(0.5) }

        if p.hasScorePage {
            NavigationLink(value: ScoreRoute.item(bizType: p.scoreBizType, bizNo: p.scoreBizNo).appRoute) {
                row
            }
            .buttonStyle(.plain)
        } else {
            row
        }
    }

    // MARK: - Tab 2: 比赛内球员评分（按球队分组 + 热评 + 直接进入五星打分）

    @ViewBuilder
    private func ratingsSection(_ d: MatchDetailData) -> some View {
        if let board = d.scoreBoard, !board.items.isEmpty {
            let teamGroups = board.groups.filter { !$0.teamId.isEmpty }
            let staffItems = board.items.filter { isStaffItem($0, groups: teamGroups) }

            VStack(alignment: .leading, spacing: 10) {
                if !teamGroups.isEmpty || !staffItems.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ratingFilterChip(id: "ALL", title: "全部 (\(board.items.count))", logo: "")
                            ForEach(teamGroups, id: \.groupId) { g in
                                let cnt = board.items.filter { $0.teamId == g.teamId && !isStaffItem($0, groups: teamGroups) }.count
                                if cnt > 0 {
                                    ratingFilterChip(id: g.teamId, title: "\(g.name) (\(cnt))", logo: g.logo)
                                }
                            }
                            if !staffItems.isEmpty {
                                ratingFilterChip(id: "STAFF", title: "教练/裁判 (\(staffItems.count))", logo: "")
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                HStack(spacing: 8) {
                    Text(board.raterText.isEmpty ? "点击任意条目可五星打分与评论" : board.raterText)
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    ForEach(RatingSort.allCases, id: \.self) { s in
                        let sel = ratingSort == s
                        Button { ratingSort = s } label: {
                            Text(s.rawValue)
                                .font(Theme.font(11, weight: sel ? .bold : .regular))
                                .foregroundStyle(sel ? Theme.red : Theme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(sel ? Theme.red.opacity(0.1) : Theme.cardBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)

                let displayed = filteredAndSortedRatings(board)
                if displayed.isEmpty {
                    emptySectionCard("该分组下暂无评分条目")
                } else {
                    ForEach(Array(displayed.enumerated()), id: \.offset) { _, item in
                        if item.bizNo.isEmpty {
                            MatchScoredItemCard(item: item)
                        } else {
                            NavigationLink(value: ScoreRoute.item(bizType: item.bizType, bizNo: item.bizNo).appRoute) {
                                MatchScoredItemCard(item: item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        } else {
            emptySectionCard(
                d.status == "NOTSTARTED" || d.status == "PENDING"
                    ? "比赛尚未开始，开赛后将同步球员评分与实时数据"
                    : "这场比赛还没有开启评分"
            )
        }
    }

    private func ratingFilterChip(id: String, title: String, logo: String) -> some View {
        let sel = selectedRatingGroup == id
        return Button {
            selectedRatingGroup = id
        } label: {
            HStack(spacing: 5) {
                if !logo.isEmpty { hupuLogo(logo, size: 16) }
                Text(title)
                    .font(Theme.font(12, weight: sel ? .bold : .medium))
            }
            .foregroundStyle(sel ? .white : Theme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(sel ? Theme.red : Theme.cardBg, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func isStaffItem(_ item: ScoredItem, groups: [ScoreTeamGroup]) -> Bool {
        let r = item.roleType.lowercased()
        if r == "coach" || r == "referee" { return true }
        let groupTeamIds = Set(groups.map(\.teamId).filter { !$0.isEmpty })
        return !groupTeamIds.isEmpty && (item.teamId.isEmpty || !groupTeamIds.contains(item.teamId))
    }

    private func filteredAndSortedRatings(_ board: MatchScoreBoard) -> [ScoredItem] {
        let teamGroups = board.groups.filter { !$0.teamId.isEmpty }
        let filtered: [ScoredItem]
        switch selectedRatingGroup {
        case "ALL":
            filtered = board.items
        case "STAFF":
            filtered = board.items.filter { isStaffItem($0, groups: teamGroups) }
        default:
            filtered = board.items.filter { $0.teamId == selectedRatingGroup && !isStaffItem($0, groups: teamGroups) }
        }
        switch ratingSort {
        case .hot: return filtered.sorted { $0.scoreCount > $1.scoreCount }
        case .high: return filtered.sorted { $0.score > $1.score }
        case .low: return filtered.sorted { $0.score < $1.score }
        }
    }

    // MARK: - Tab 3: 赛况战报（篮球/足球）

    private func reportSection(_ report: MatchBattleReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !report.summary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("比赛综述")
                        .font(Theme.font(14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(report.summary)
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(5)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            }

            if !report.events.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("比赛事件")
                        .font(Theme.font(14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    ForEach(Array(report.events.enumerated()), id: \.offset) { _, ev in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top, spacing: 8) {
                                if !ev.time.isEmpty {
                                    Text(ev.time)
                                        .font(Theme.font(11, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundStyle(ev.isKey ? .white : Theme.red)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(ev.isKey ? Theme.red : Theme.red.opacity(0.1), in: Capsule())
                                }
                                Text(ev.title)
                                    .font(Theme.font(14, weight: ev.isKey ? .semibold : .regular))
                                    .foregroundStyle(Theme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            ForEach(Array(ev.gifs.enumerated()), id: \.offset) { _, url in
                                AsyncImage(url: URL(string: url)) { phase in
                                    if case .success(let img) = phase {
                                        img.resizable().scaledToFit()
                                    } else {
                                        Theme.placeholder.frame(height: 140)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .onTapGesture { viewerImage = ViewerImage(url) }
                            }
                        }
                        .padding(.vertical, 4)
                        Divider().opacity(0.5)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            }

            if !report.lineupText.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("出场阵容")
                        .font(Theme.font(14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(report.lineupText)
                        .font(Theme.font(13))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(4)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - 兜底视图

    private func fallbackView(_ hm: HomeMatch) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 12) {
                    HStack {
                        Text(hm.leagueType).font(Theme.font(13, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                        Spacer()
                        Text(hm.status.isEmpty ? hm.desc : hm.status)
                            .font(Theme.font(12, weight: .medium))
                            .foregroundStyle(hm.hasScore ? Theme.textSecondary : Theme.red)
                    }
                    HStack {
                        teamColumn(logoUrl: hm.homeLogo, name: hm.homeName, tag: "主", isWinner: false)
                        Text(hm.hasScore ? "\(hm.homeScore) : \(hm.awayScore)" : "VS")
                            .font(Theme.font(26, weight: .heavy))
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(minWidth: 96)
                            .layoutPriority(1)
                        teamColumn(logoUrl: hm.awayLogo, name: hm.awayName, tag: "客", isWinner: false)
                    }
                    if !hm.matchTime.isEmpty {
                        Text(hm.matchTime).font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(18)
                .background(Theme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 16)

                emptySectionCard("虎扑该赛事暂未对 H5 赛程接口开放 matchId，当前仅展示实时比分信息")
            }
            .padding(.vertical, 16)
            .readableDetail()
        }
    }

    private func emptySectionCard(_ text: String) -> some View {
        Text(text)
            .font(Theme.font(13))
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Theme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal, 16)
    }
}

// MARK: - 比分走势折线图（对齐虎扑移动端图1，支持拖动查看任意回合事件）

private struct ScoreTrendCard: View {
    let detail: MatchDetailData
    let trend: MatchScoreTrend
    let leftColor: Color
    let rightColor: Color

    @State private var selectedIndex: Int?

    private var leftIsHome: Bool { detail.homeFrontTeam }
    private var leftName: String { leftIsHome ? detail.homeName : detail.awayName }
    private var rightName: String { leftIsHome ? detail.awayName : detail.homeName }

    private var activeEvent: ScoreTrendEvent? {
        guard !trend.events.isEmpty else { return nil }
        if let idx = selectedIndex, trend.events.indices.contains(idx) {
            return trend.events[idx]
        }
        return trend.events.last
    }

    private var yTicks: [Int] {
        let step = max(10, Int(trend.yInterval))
        let top = max(step, Int(trend.yMax))
        var vals: [Int] = []
        var cur = 0
        while cur <= top {
            vals.append(cur)
            cur += step
        }
        return vals
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 图例 + 提示
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(leftColor).frame(width: 9, height: 9)
                    Text(leftName).font(Theme.font(11, weight: .medium)).foregroundStyle(Theme.textPrimary)
                }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(rightColor).frame(width: 9, height: 9)
                    Text(rightName).font(Theme.font(11, weight: .medium)).foregroundStyle(Theme.textPrimary)
                }
                Spacer()
                Text("滑动走势查看回合")
                    .font(Theme.font(10))
                    .foregroundStyle(Theme.textTertiary)
            }

            // 折线图主画布
            GeometryReader { geo in
                let leftMargin: CGFloat = 30
                let topPad: CGFloat = 8
                let bottomPad: CGFloat = 22
                let chartW = max(1, geo.size.width - leftMargin - 4)
                let chartH = max(1, geo.size.height - topPad - bottomPad)
                let xMax = CGFloat(max(1, Int(trend.xMax)))
                let yMax = CGFloat(max(1, Int(trend.yMax)))

                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        let gridColor = Theme.textTertiary.opacity(0.22)

                        // Y 轴刻度与水平网格线
                        for tick in yTicks {
                            let y = topPad + chartH * (1.0 - CGFloat(tick) / yMax)
                            var line = Path()
                            line.move(to: CGPoint(x: leftMargin, y: y))
                            line.addLine(to: CGPoint(x: leftMargin + chartW, y: y))
                            ctx.stroke(line, with: .color(gridColor), lineWidth: 0.6)

                            let label = Text("\(tick)")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(Theme.textTertiary)
                            ctx.draw(label, at: CGPoint(x: leftMargin - 6, y: y), anchor: .trailing)
                        }

                        // 节间垂直分割线 + X 轴节次标签
                        for (idx, q) in trend.quarters.enumerated() {
                            if idx > 0 {
                                let xDiv = leftMargin + (CGFloat(q.start - 1) / xMax) * chartW
                                var vLine = Path()
                                vLine.move(to: CGPoint(x: xDiv, y: topPad))
                                vLine.addLine(to: CGPoint(x: xDiv, y: topPad + chartH))
                                ctx.stroke(vLine, with: .color(gridColor), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                            }
                            let mid = (CGFloat(q.start - 1) + CGFloat(q.end)) * 0.5
                            let xMid = leftMargin + (mid / xMax) * chartW
                            let qText = Text(q.label)
                                .font(Theme.font(10))
                                .foregroundStyle(Theme.textSecondary)
                            ctx.draw(qText, at: CGPoint(x: xMid, y: topPad + chartH + 12), anchor: .center)
                        }

                        // 双队得分折线
                        var leftPath = Path()
                        var rightPath = Path()
                        leftPath.move(to: CGPoint(x: leftMargin, y: topPad + chartH))
                        rightPath.move(to: CGPoint(x: leftMargin, y: topPad + chartH))

                        for ev in trend.events {
                            let x = leftMargin + min(1.0, CGFloat(ev.time) / xMax) * chartW
                            let lScore = CGFloat(leftIsHome ? ev.homeScore : ev.awayScore)
                            let rScore = CGFloat(leftIsHome ? ev.awayScore : ev.homeScore)
                            leftPath.addLine(to: CGPoint(x: x, y: topPad + chartH * (1.0 - lScore / yMax)))
                            rightPath.addLine(to: CGPoint(x: x, y: topPad + chartH * (1.0 - rScore / yMax)))
                        }

                        let strokeStyle = StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                        ctx.stroke(leftPath, with: .color(leftColor), style: strokeStyle)
                        ctx.stroke(rightPath, with: .color(rightColor), style: strokeStyle)

                        // 当前选中回合垂直指示线 + 双点高亮
                        if let ev = activeEvent, selectedIndex != nil {
                            let x = leftMargin + min(1.0, CGFloat(ev.time) / xMax) * chartW
                            var cursor = Path()
                            cursor.move(to: CGPoint(x: x, y: topPad))
                            cursor.addLine(to: CGPoint(x: x, y: topPad + chartH))
                            ctx.stroke(cursor, with: .color(Theme.textTertiary.opacity(0.6)), lineWidth: 1)

                            let lScore = CGFloat(leftIsHome ? ev.homeScore : ev.awayScore)
                            let rScore = CGFloat(leftIsHome ? ev.awayScore : ev.homeScore)
                            let ly = topPad + chartH * (1.0 - lScore / yMax)
                            let ry = topPad + chartH * (1.0 - rScore / yMax)
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: ly - 3.5, width: 7, height: 7)), with: .color(leftColor))
                            ctx.fill(Path(ellipseIn: CGRect(x: x - 3.5, y: ry - 3.5, width: 7, height: 7)), with: .color(rightColor))
                        }
                    }
                }
                .overlay {
                    HorizontalScrubOverlay { x in
                        let frac = max(0, min(1, (x - leftMargin) / chartW))
                        let targetTime = Int(frac * xMax)
                        if let nearest = trend.events.enumerated().min(by: {
                            abs(Int($0.element.time) - targetTime) < abs(Int($1.element.time) - targetTime)
                        })?.offset {
                            selectedIndex = nearest
                        }
                    }
                }
            }
            .frame(height: 162)

            // 底部回合详情（对齐图1：第1节01:23 | 公牛6-骑士0 + 投篮事件描述）
            if let ev = activeEvent {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(formatEventClock(ev))
                            .font(Theme.font(12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.red)
                        Spacer()
                        let lScore = leftIsHome ? ev.homeScore : ev.awayScore
                        let rScore = leftIsHome ? ev.awayScore : ev.homeScore
                        Text("\(leftName)\(lScore)-\(rightName)\(rScore)")
                            .font(Theme.font(12, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.red)
                    }
                    if !ev.event.isEmpty {
                        Text(ev.event)
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(2)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    private func formatEventClock(_ ev: ScoreTrendEvent) -> String {
        let q = trend.quarters.first { ev.time >= $0.start && ev.time <= $0.end }
            ?? trend.quarters.first { $0.label == ev.quarter }
        let start = Int(q?.start ?? 1)
        let elapsed = max(0, Int(ev.time) - (start - 1))
        let mins = elapsed / 60
        let secs = elapsed % 60
        return String(format: "%@%02d:%02d", ev.quarter, mins, secs)
    }
}

/// 折线图交互层：支持点击定位与横向拖拽滑动查看回合，同时将纵向手势完全交还给外层 ScrollView。
private struct HorizontalScrubOverlay: UIViewRepresentable {
    var onScrubX: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onScrubX: onScrubX) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onScrubX = onScrubX
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onScrubX: (CGFloat) -> Void

        init(onScrubX: @escaping (CGFloat) -> Void) {
            self.onScrubX = onScrubX
        }

        @objc func handleTap(_ gr: UITapGestureRecognizer) {
            guard let v = gr.view else { return }
            onScrubX(gr.location(in: v).x)
        }

        @objc func handlePan(_ gr: UIPanGestureRecognizer) {
            guard let v = gr.view else { return }
            if gr.state == .began || gr.state == .changed {
                onScrubX(gr.location(in: v).x)
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let v = pan.view else { return true }
            let vel = pan.velocity(in: v)
            return abs(vel.x) > abs(vel.y)
        }
    }
}

// MARK: - 比赛内球员评分卡片（带统计摘要 + 热评摘录 + 评分高亮）

private struct MatchScoredItemCard: View {
    let item: ScoredItem

    private var roleLabel: String {
        switch item.roleType.lowercased() {
        case "coach": return "主教练"
        case "referee": return "裁判"
        default: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                hupuAvatarWithTeam(item.avatar, team: item.teamLogo, size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(Theme.font(15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        if !roleLabel.isEmpty { hupuLabelTag(roleLabel) }
                        if !item.label.isEmpty { hupuLabelTag(item.label) }
                    }
                    if !item.stats.isEmpty {
                        Text(item.stats)
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                    }
                    Text(item.commentCount > 0
                         ? "\(item.scoreCount) 人评分 · \(item.commentCount) 条评论"
                         : "\(item.scoreCount) 人评分")
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(String(format: "%.1f", item.score))
                        .font(Theme.font(22, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(scoreColor(item.score))
                    if !item.bizNo.isEmpty {
                        Text("打分")
                            .font(Theme.font(10, weight: .semibold))
                            .foregroundStyle(Theme.red)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.red.opacity(0.08), in: Capsule())
                    }
                }
            }

            if !item.hotComment.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Text("热评")
                        .font(Theme.font(10, weight: .bold))
                        .foregroundStyle(Theme.hot)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Theme.hot.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    Text(item.hotComment.replacingOccurrences(of: "\n", with: " "))
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.appBg.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    private func scoreColor(_ s: Double) -> Color {
        s >= 9 ? Theme.hot : s >= 6 ? Theme.textPrimary : Theme.textSecondary
    }
}
