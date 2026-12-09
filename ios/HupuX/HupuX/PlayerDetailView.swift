//
//  PlayerDetailView.swift
//  HupuX
//
//  原生虎扑移动端球员详情页（支持 NBA / CBA / 国家队）：
//  球队主题色头部（头像 / 姓名 / 球队入口 / 身体数据 / 梗标签）+
//  吸顶 6 大分区栏（数据 / 投篮 / 生涯 / 比赛 / 动态 / 资料）+ 单项联盟排名弹窗。
//

import SwiftUI
import Shared

enum PlayerDetailTab: String, CaseIterable, Identifiable {
    case data   = "data"
    case shot   = "shot"
    case season = "season"
    case games  = "games"
    case news   = "news"
    case info   = "info"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .data:   return "数据"
        case .shot:   return "投篮"
        case .season: return "生涯"
        case .games:  return "比赛"
        case .news:   return "动态"
        case .info:   return "资料"
        }
    }
}

private enum PlayerSubSheetTarget: Identifiable {
    case metricRank(league: String, stage: String, rankType: String, title: String, highlightPlayerId: String, isCareerHistory: Bool)
    case awardWinners(league: String, awardName: String, awardDesc: String, highlightPlayerId: String)
    case sameAttribute(league: String, itemTypeCode: String, itemStr: String, title: String, highlightPlayerId: String)
    case draftClass(league: String, year: String, highlightPlayerId: String)
    case salaryRank(league: String, highlightPlayerId: String)
    case meme(PlayerMemeItem)

    var id: String {
        switch self {
        case .metricRank(let l, let s, let r, _, _, let h): return "rank|\(l)|\(s)|\(r)|\(h)"
        case .awardWinners(let l, let a, _, _): return "award|\(l)|\(a)"
        case .sameAttribute(let l, let c, let v, _, _): return "same|\(l)|\(c)|\(v)"
        case .draftClass(let l, let y, _): return "draft|\(l)|\(y)"
        case .salaryRank(let l, _): return "salary|\(l)"
        case .meme(let m): return "meme|\(m.id)"
        }
    }
}

struct PlayerDetailView: View {
    let route: PlayerRoute

    @Environment(AppRouter.self) private var router
    @Environment(\.tabLayout) private var layout

    @State private var activeLeague: String
    @State private var activeTab: PlayerDetailTab = .data
    @State private var head: PlayerHeadBundle?
    @State private var fullInfo: PlayerProfileData?
    @State private var memes: [PlayerMemeItem] = []
    @State private var leagueSeasons: [PlayerLeagueSeasons] = []

    // Tab 1: 数据
    @State private var seasonStats: PlayerSeasonStatsBundle?
    @State private var selectedDataStage: String = "REGULAR"
    @State private var dataLoading = true
    @State private var dataError: String?

    // Tab 2: 投篮
    @State private var hotMap: PlayerShootHotMapBundle?
    @State private var shotSeason: String = ""
    @State private var shotStage: String = ""
    @State private var shotLoading = false
    @State private var shotError: String?

    // Tab 3: 生涯
    @State private var allSeasonStats: PlayerAllSeasonBundle?
    @State private var careerStats: PlayerCareerStatsBundle?
    @State private var awards: [PlayerAwardItem] = []
    @State private var careerLoaded = false
    @State private var careerLoading = false
    @State private var careerTableStage: String = "REGULAR"
    @State private var careerTableClassify: String = "AVG"
    @State private var careerCardStage: String = "REGULAR"

    // Tab 4: 比赛
    @State private var gameLog: PlayerGameLogBundle?
    @State private var gameLogSeason: String = ""
    @State private var gameLogStage: String = "REGULAR"
    @State private var gameLogLoading = false
    @State private var gameLogError: String?

    // Tab 5: 动态
    @State private var newsItems: [PlayerNewsItem] = []
    @State private var newsNextPage: Int = 1
    @State private var newsHasMore: Bool = true
    @State private var newsLoaded = false
    @State private var newsLoading = false

    // Tab 6: 资料
    @State private var injuries: [PlayerInjuryItem] = []
    @State private var infoLoaded = false
    @State private var infoLoading = false

    // 弹窗（统一挂载避免多 sheet 冲突）
    @State private var subSheet: PlayerSubSheetTarget?

    init(route: PlayerRoute) {
        self.route = route
        _activeLeague = State(initialValue: route.league.isEmpty ? "NBA" : route.league.uppercased())
    }

    private var profile: PlayerProfileData? { fullInfo ?? head?.player }

    private var displayName: String {
        if let n = profile?.name, !n.isEmpty { return n }
        return route.name.isEmpty ? "球员详情" : route.name
    }

    private var visibleTabs: [PlayerDetailTab] {
        guard let meta = head?.tabs, !meta.isEmpty else {
            return PlayerDetailTab.allCases
        }
        let mapped = meta.filter(\.show).compactMap { PlayerDetailTab(rawValue: $0.id) }
        return mapped.isEmpty ? PlayerDetailTab.allCases : mapped
    }

    private var availableSeasonsForActiveLeague: [String] {
        if let found = leagueSeasons.first(where: { $0.league.caseInsensitiveCompare(activeLeague) == .orderedSame }),
           !found.seasons.isEmpty {
            return found.seasons
        }
        return leagueSeasons.first?.seasons ?? []
    }

    private var headerAccentColor: Color {
        let hex: String = {
            if ThemeSettings.shared.amoled {
                return profile?.teamNightColor.nilIfEmpty ?? profile?.teamDayColor.nilIfEmpty ?? ""
            }
            return profile?.teamDayColor.nilIfEmpty ?? ""
        }()
        return Color(hexString: hex) ?? Color(hex: 0x162C3B)
    }

    private var headerTopColor: Color {
        headerAccentColor.mix(with: .black, by: ThemeSettings.shared.amoled ? 0.45 : 0.25)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                headerBanner

                Section {
                    tabContent
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                        .readableDetail()
                } header: {
                    tabBarHeader
                }
            }
        }
        .hupuRefreshable { await refreshCurrent() }
        .ignoresSafeArea(.container, edges: layout == .compact ? [] : .top)
        .background(Theme.appBg)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(headerTopColor, for: .navigationBar)
        .toolbarBackground(layout == .compact ? .visible : .hidden, for: .navigationBar)
        .toolbarColorScheme(layout == .compact ? .dark : nil, for: .navigationBar)
        .hupuStatusBar(lightContent: layout == .compact || ThemeSettings.shared.amoled)
        .detailTabBarVisibility()
        .sheet(item: $subSheet) { target in
            let pushPlayer: (PlayerRoute) -> Void = { nextPlayer in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    router.push(nextPlayer)
                }
            }
            switch target {
            case .metricRank(let league, let stage, let rankType, let title, let highlightId, let isHistory):
                PlayerSingleRankSheet(
                    league: league,
                    stage: stage,
                    rankType: rankType,
                    title: title,
                    highlightPlayerId: highlightId,
                    isCareerHistory: isHistory,
                    onSelectPlayer: pushPlayer
                )
            case .awardWinners(let league, let awardName, let awardDesc, let highlightId):
                PlayerAwardWinnersSheet(
                    league: league,
                    awardName: awardName,
                    awardDesc: awardDesc,
                    highlightPlayerId: highlightId,
                    onSelectPlayer: pushPlayer
                )
            case .sameAttribute(let league, let code, let val, let title, let highlightId):
                PlayerSameAttributeSheet(
                    league: league,
                    itemTypeCode: code,
                    itemStr: val,
                    title: title,
                    highlightPlayerId: highlightId,
                    onSelectPlayer: pushPlayer
                )
            case .draftClass(let league, let year, let highlightId):
                PlayerDraftClassSheet(
                    league: league,
                    year: year,
                    highlightPlayerId: highlightId,
                    onSelectPlayer: pushPlayer
                )
            case .salaryRank(let league, let highlightId):
                PlayerSalaryRankSheet(
                    league: league,
                    highlightPlayerId: highlightId,
                    onSelectPlayer: pushPlayer
                )
            case .meme(let meme):
                PlayerMemeDetailSheet(meme: meme)
            }
        }
        .task(id: "\(route.playerId)|\(activeLeague)") {
            await loadInitial(force: false)
        }
        .onChange(of: activeTab) { _, tab in
            Task { await loadTabIfNeeded(tab) }
        }
    }

    // MARK: - 顶部球队主色头部卡片（对齐虎扑官方移动端）

    private var headerBanner: some View {
        let p = profile
        let avatarUrl = p?.displayAvatar.nilIfEmpty ?? PlayerProfileData.portraitAvatarURL(route.avatar)
        let teamName = p?.teamName.nilIfEmpty ?? route.teamName
        let teamLogo = p?.teamLogoLink ?? ""
        let teamId = p?.teamId ?? ""

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                // 单一高清居中裁切头像（不叠双层 AsyncImage，彻底避免透明抠图重影）
                AsyncImage(url: URL(string: avatarUrl)) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Image(systemName: "person.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(.white.opacity(0.45))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(width: 78, height: 96)
                .background(Color.white.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(displayName)
                            .font(Theme.font(21, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        if leagueSeasons.count > 1 {
                            leagueSwitcherMenu
                        }
                    }

                    if let en = p?.engName, !en.isEmpty {
                        Text(en)
                            .font(Theme.font(13))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(1)
                    }

                    HStack(spacing: 8) {
                        if !teamName.isEmpty {
                            let topicId = TeamZoneService.topicId(forTeamId: teamId)
                            Button {
                                if let topicId {
                                    router.push(ZoneRoute(topicId: topicId, name: "\(teamName)专区"))
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if !teamLogo.isEmpty {
                                        TeamLogoImage(url: teamLogo, size: 18)
                                    }
                                    Text(teamName.hasSuffix("队") ? teamName : "\(teamName)队")
                                        .font(Theme.font(13, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.95))
                                        .lineLimit(1)
                                    if topicId != nil {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.65))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(topicId == nil)
                        }

                        if let h = head, h.tagId > 0 {
                            Button {
                                router.push(TopicRoute(tagId: h.tagId, name: h.tagName.isEmpty ? displayName : h.tagName))
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "number")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white.opacity(0.85))
                                    Text("球星话题")
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.95))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // 身体与位置信息条（位置/号码 | 年龄 | 身高cm | 体重kg）
            let posNum: String = {
                let parts = [p?.position ?? "", (p?.number.isEmpty == false) ? "\(p!.number)号" : ""].filter { !$0.isEmpty }
                return parts.joined(separator: " / ")
            }()
            let bioParts: [String] = [
                posNum,
                (p?.age.isEmpty == false) ? "\(p!.age)岁" : "",
                p?.formattedHeight ?? "",
                p?.formattedWeight ?? ""
            ].filter { !$0.isEmpty }

            if !bioParts.isEmpty {
                HStack(spacing: 12) {
                    ForEach(Array(bioParts.enumerated()), id: \.offset) { idx, part in
                        if idx == 1 {
                            Rectangle()
                                .fill(.white.opacity(0.32))
                                .frame(width: 1, height: 12)
                        }
                        Text(part)
                            .font(Theme.font(14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 0)
                }
            }

            // 梗标签条（如 外星人 4735 / 模型怪 1076 / 高僧 1597）
            if !memes.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(memes) { meme in
                            Button {
                                subSheet = .meme(meme)
                            } label: {
                                HStack(spacing: 6) {
                                    Text(meme.name)
                                        .font(Theme.font(13, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.95))
                                    if meme.lightCount > 0 {
                                        Rectangle()
                                            .fill(.white.opacity(0.25))
                                            .frame(width: 1, height: 11)
                                        if !meme.hotCommentImage.isEmpty {
                                            AsyncImage(url: URL(string: meme.hotCommentImage)) { phase in
                                                if let img = phase.image {
                                                    img.resizable().scaledToFill()
                                                } else {
                                                    Image(systemName: "flame.fill")
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(Color(hex: 0xFFB020))
                                                }
                                            }
                                            .frame(width: 16, height: 16)
                                            .clipShape(Circle())
                                        } else {
                                            Image(systemName: "flame.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(Color(hex: 0xFFB020))
                                        }
                                        Text(String(meme.lightCount))
                                            .font(Theme.font(12, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(.white.opacity(0.85))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 32)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, layout == .compact ? 8 : 14)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    headerTopColor,
                    Color(hex: 0x0B151E)
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            ignoresSafeAreaEdges: .top
        )
    }

    private var leagueSwitcherMenu: some View {
        Menu {
            ForEach(leagueSeasons) { item in
                Button {
                    if activeLeague.caseInsensitiveCompare(item.league) != .orderedSame {
                        activeLeague = item.league.uppercased()
                    }
                } label: {
                    HStack {
                        Text(leagueDisplayName(item.league))
                        if activeLeague.caseInsensitiveCompare(item.league) == .orderedSame {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(leagueDisplayName(activeLeague))
                    .font(Theme.font(12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.white.opacity(0.18), in: Capsule())
        }
    }

    private func leagueDisplayName(_ raw: String) -> String {
        switch raw.uppercased() {
        case "NATIONAL": return "国家队"
        default: return raw.uppercased()
        }
    }

    // MARK: - 吸顶 6-Tab 切换栏

    private var tabBarHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(visibleTabs) { tab in
                    tabButton(tab, stretch: true)
                }
            }
            .padding(.horizontal, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(visibleTabs) { tab in
                        tabButton(tab, stretch: false)
                    }
                }
                .padding(.horizontal, 10)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.cardBg, ignoresSafeAreaEdges: [])
        .overlay(alignment: .bottom) {
            Divider().opacity(0.45)
        }
    }

    private func tabButton(_ tab: PlayerDetailTab, stretch: Bool) -> some View {
        let sel = activeTab == tab
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                activeTab = tab
            }
        } label: {
            VStack(spacing: 7) {
                Text(tab.title)
                    .font(Theme.font(15, weight: sel ? .bold : .regular))
                    .foregroundStyle(sel ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, stretch ? 4 : 10)
                    .padding(.top, 12)
                Capsule()
                    .fill(sel ? Theme.red : .clear)
                    .frame(width: 24, height: 3)
                    .padding(.bottom, 3)
            }
            .frame(maxWidth: stretch ? .infinity : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    // MARK: - 6 大 Tab 内容分发

    @ViewBuilder
    private var tabContent: some View {
        switch activeTab {
        case .data:
            dataTabView
        case .shot:
            shotTabView
        case .season:
            careerTabView
        case .games:
            gamesTabView
        case .news:
            newsTabView
        case .info:
            infoTabView
        }
    }

    // MARK: - Tab 1: 数据（季前赛 / 常规赛 / 季后赛 + 基础数据 + 进阶数据 + 点击联盟排名）

    @ViewBuilder
    private var dataTabView: some View {
        if dataLoading && seasonStats == nil {
            loadingPlaceholder("加载赛季数据中…")
        } else if let stats = seasonStats, !stats.dimensions.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                if stats.availableStages.count > 1 {
                    stageSegmentedBar(stages: stats.availableStages, selected: $selectedDataStage)
                }

                ForEach(stats.dimensions) { dim in
                    if let items = dim.stageMetrics[selectedDataStage], !items.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(dim.cnName)
                                    .font(Theme.font(16, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Spacer()
                                if !stats.season.isEmpty {
                                    Text("\(stats.season) 赛季")
                                        .font(Theme.font(12))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                            }
                            .padding(.horizontal, 2)

                            metricGridCard(
                                items,
                                rankPrefix: "联盟第",
                                stage: selectedDataStage,
                                isCareerHistory: false
                            )

                            if let wiki = dataWikiLink(for: dim.key) {
                                TabRouteLink(value: PostRoute(tid: wiki.tid), highlightsSelection: false) {
                                    HStack(spacing: 6) {
                                        Image(systemName: "book.closed.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(Theme.textTertiary)
                                        Text("虎扑篮球百科：\(wiki.title)")
                                            .font(Theme.font(12))
                                            .foregroundStyle(Theme.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                        }
                    }
                }
            }
        } else {
            emptyStateCard(dataError ?? "本赛季暂无比赛数据") {
                Task { await loadInitial(force: true) }
            }
        }
    }

    /// 对齐虎扑官方每个数据维度的篮球百科说明帖（见官方前端 `dataWiki` 映射）。
    private func dataWikiLink(for dimensionKey: String) -> (title: String, tid: String)? {
        let isNBA = activeLeague.uppercased() == "NBA"
        switch dimensionKey {
        case "basic":          return isNBA ? ("NBA数据排行榜上榜规则", "29283002") : nil
        case "advanced":       return ("有效命中率等进阶数据说明", "29355973")
        case "criticalMoment": return isNBA ? ("什么是关键时刻", "29282809") : nil
        case "hustle":         return isNBA ? ("干扰投篮、截断等拼抢数据说明", "29282943") : nil
        default:               return nil
        }
    }

    private func stageSegmentedBar(stages: [String], selected: Binding<String>) -> some View {
        HStack(spacing: 3) {
            ForEach(stages, id: \.self) { code in
                let isSel = selected.wrappedValue == code
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        selected.wrappedValue = code
                    }
                } label: {
                    Text(PlayerNameFormat.stageLabel(code))
                        .font(Theme.font(14, weight: isSel ? .bold : .regular))
                        .foregroundStyle(isSel ? Theme.textPrimary : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if isSel {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Theme.cardBg)
                                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.placeholder, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func metricGridCard(
        _ metrics: [PlayerStatMetric],
        rankPrefix: String,
        stage: String,
        isCareerHistory: Bool
    ) -> some View {
        let cols = [GridItem(.adaptive(minimum: 78), spacing: 6)]
        return LazyVGrid(columns: cols, spacing: 16) {
            ForEach(metrics) { m in
                let canTap = m.rank != nil && m.rankType != nil
                Button {
                    if canTap, let rankType = m.rankType {
                        subSheet = .metricRank(
                            league: activeLeague,
                            stage: stage,
                            rankType: rankType,
                            title: m.cnName,
                            highlightPlayerId: route.playerId,
                            isCareerHistory: isCareerHistory
                        )
                    }
                } label: {
                    VStack(spacing: 4) {
                        Text(m.quota)
                            .font(Theme.font(17, weight: .bold).monospacedDigit())
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)

                        Text(m.cnName)
                            .font(Theme.font(11))
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)

                        if let rank = m.rank {
                            HStack(spacing: 1) {
                                Text("\(rankPrefix) ")
                                    .foregroundStyle(Theme.textSecondary)
                                Text("\(rank)")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(rank <= 10 ? Theme.red : Theme.textPrimary)
                                if canTap {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8, weight: .semibold))
                                        .foregroundStyle(Theme.textTertiary)
                                        .padding(.leading, 1)
                                }
                            }
                            .font(Theme.font(10).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Theme.appBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canTap)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 16)
        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Tab 2: 投篮（赛季/阶段切换 + 官方 14 分区半场投篮热图）

    @ViewBuilder
    private var shotTabView: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 顶部赛季选择 + 阶段切换
            HStack(spacing: 10) {
                if !availableSeasonsForActiveLeague.isEmpty {
                    seasonMenuPicker(
                        selected: shotSeason.isEmpty ? (hotMap?.season ?? availableSeasonsForActiveLeague.first ?? "") : shotSeason,
                        options: availableSeasonsForActiveLeague
                    ) { picked in
                        shotSeason = picked
                        shotStage = ""
                        Task { await loadShotHotMap(season: picked, stage: nil, force: false) }
                    }
                } else if let s = hotMap?.season, !s.isEmpty {
                    Text(s)
                        .font(Theme.font(13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                }

                Spacer()

                if let stages = hotMap?.availableStages, !stages.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(stages, id: \.self) { st in
                            let sel = (shotStage.isEmpty ? hotMap?.stage : shotStage) == st
                            Button {
                                shotStage = st
                                Task { await loadShotHotMap(season: shotSeason.nilIfEmpty ?? hotMap?.season, stage: st, force: false) }
                            } label: {
                                Text(PlayerNameFormat.stageLabel(st))
                                    .font(Theme.font(12, weight: sel ? .bold : .regular))
                                    .foregroundStyle(sel ? .white : Theme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(sel ? Theme.red : Theme.cardBg, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if shotLoading && hotMap == nil {
                loadingPlaceholder("加载投篮热图中…")
            } else if let map = hotMap, !map.zones.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("投篮热图")
                            .font(Theme.font(15, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if !map.lastUpdate.isEmpty {
                            Text("更新于 \(map.lastUpdate)")
                                .font(Theme.font(11))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }

                    PlayerHotMapCanvas(zones: map.zones)
                        .overlay {
                            if shotLoading {
                                ProgressView()
                                    .padding(12)
                                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                            }
                        }

                    // 官方三色图例 + 指标说明
                    HStack(spacing: 14) {
                        legendDot(color: Color(hex: 0xFF782D), label: "高于平均水平")
                        legendDot(color: Color(hex: 0xFFD600), label: "处于平均水平")
                        legendDot(color: Color(hex: 0x46B6F5), label: "低于平均水平")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)

                    Text("三个数据分别是：该区域的命中率、命中数和出手数")
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(14)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                emptyStateCard(shotError ?? "该赛季暂无投篮热图数据") {
                    Task { await loadShotHotMap(season: shotSeason.nilIfEmpty, stage: shotStage.nilIfEmpty, force: true) }
                }
            }
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3)
                .fill(color)
                .frame(width: 11, height: 11)
            Text(label)
                .font(Theme.font(11))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    // MARK: - Tab 3: 生涯（历年赛季表 + 生涯最高/总数 + 赛季与荣誉）

    @ViewBuilder
    private var careerTabView: some View {
        if careerLoading && !careerLoaded {
            loadingPlaceholder("加载生涯数据中…")
        } else {
            VStack(alignment: .leading, spacing: 16) {
                // 1. 历年赛季统计表
                if let all = allSeasonStats, !all.orderedStages.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(all.orderedStages, id: \.self) { st in
                                        let sel = careerTableStage == st
                                        Button { careerTableStage = st } label: {
                                            Text(PlayerNameFormat.stageLabel(st))
                                                .font(Theme.font(12, weight: sel ? .bold : .regular))
                                                .foregroundStyle(sel ? .white : Theme.textSecondary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 5)
                                                .background(sel ? Theme.red : Theme.cardBg, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(height: 30)

                            Picker("模式", selection: $careerTableClassify) {
                                Text("场均").tag("AVG")
                                Text("总计").tag("SUM")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 110)
                        }

                        if let table = all.stages[careerTableStage]?[careerTableClassify]
                            ?? all.stages[careerTableStage]?.values.first {
                            PlayerFrozenStatsTable(
                                table: table,
                                frozenColumnCount: 2,
                                highlightFirstRowAsSummary: true,
                                colorizeWinLossColumn: nil
                            )
                        }
                    }
                }

                // 2. 生涯最高 & 生涯总数
                if let career = careerStats, !career.dimensions.isEmpty {
                    if career.availableStages.count > 1 {
                        stageSegmentedBar(stages: career.availableStages, selected: $careerCardStage)
                    }
                    ForEach(career.dimensions) { dim in
                        if let items = dim.stageMetrics[careerCardStage], !items.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(dim.cnName)
                                    .font(Theme.font(15, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .padding(.horizontal, 2)
                                metricGridCard(
                                    items,
                                    rankPrefix: "历史第",
                                    stage: careerCardStage,
                                    isCareerHistory: true
                                )
                            }
                        }
                    }
                }

                // 3. 赛季与荣誉
                if !awards.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("赛季与荣誉")
                            .font(Theme.font(15, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .padding(.horizontal, 2)

                        VStack(spacing: 0) {
                            ForEach(Array(awards.enumerated()), id: \.element.id) { idx, award in
                                if idx > 0 { Divider().opacity(0.45).padding(.leading, 38) }
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "trophy.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(Color(hex: 0xD99B16))
                                        .frame(width: 20)
                                        .padding(.top, 2)

                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 8) {
                                            Text(award.awardDesc)
                                                .font(Theme.font(14, weight: .semibold))
                                                .foregroundStyle(Theme.textPrimary)
                                            Text("\(award.awardCount) 次")
                                                .font(Theme.font(13, weight: .bold).monospacedDigit())
                                                .foregroundStyle(Theme.red)
                                            Spacer()
                                            if !award.awardName.isEmpty {
                                                Button {
                                                    subSheet = .awardWinners(
                                                        league: activeLeague,
                                                        awardName: award.awardName,
                                                        awardDesc: award.awardDesc,
                                                        highlightPlayerId: route.playerId
                                                    )
                                                } label: {
                                                    HStack(spacing: 2) {
                                                        Text("历年名单")
                                                        Image(systemName: "chevron.right")
                                                            .font(.system(size: 10, weight: .semibold))
                                                    }
                                                    .font(Theme.font(12))
                                                    .foregroundStyle(Theme.textSecondary)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        if !award.seasons.isEmpty {
                                            Text(award.seasons.joined(separator: " · "))
                                                .font(Theme.font(11))
                                                .foregroundStyle(Theme.textTertiary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                            }
                        }
                        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                if allSeasonStats == nil && careerStats == nil && awards.isEmpty {
                    emptyStateCard("暂无生涯统计数据") {
                        Task { await loadCareer(force: true) }
                    }
                }
            }
        }
    }

    // MARK: - Tab 4: 比赛（本赛季逐场技术统计）

    @ViewBuilder
    private var gamesTabView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if !availableSeasonsForActiveLeague.isEmpty {
                    seasonMenuPicker(
                        selected: gameLogSeason.isEmpty ? (gameLog?.season ?? availableSeasonsForActiveLeague.first ?? "") : gameLogSeason,
                        options: availableSeasonsForActiveLeague
                    ) { picked in
                        gameLogSeason = picked
                        Task { await loadGameLog(season: picked, force: false) }
                    }
                } else if let s = gameLog?.season, !s.isEmpty {
                    Text(s)
                        .font(Theme.font(13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.textPrimary)
                }

                Spacer()

                if let stages = gameLog?.orderedStages, !stages.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(stages, id: \.self) { st in
                            let sel = gameLogStage == st
                            Button { gameLogStage = st } label: {
                                Text(PlayerNameFormat.stageLabel(st))
                                    .font(Theme.font(12, weight: sel ? .bold : .regular))
                                    .foregroundStyle(sel ? .white : Theme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(sel ? Theme.red : Theme.cardBg, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            if gameLogLoading && gameLog == nil {
                loadingPlaceholder("加载逐场数据中…")
            } else if let log = gameLog,
                      let table = log.tablesByStage[gameLogStage] ?? log.tablesByStage.values.first,
                      !table.rows.isEmpty {
                let winCol = table.headers.firstIndex(of: "胜负")
                PlayerFrozenStatsTable(
                    table: table,
                    frozenColumnCount: 3,
                    highlightFirstRowAsSummary: false,
                    colorizeWinLossColumn: winCol
                )
            } else {
                emptyStateCard(gameLogError ?? "该赛季暂无逐场数据") {
                    Task { await loadGameLog(season: gameLogSeason.nilIfEmpty, force: true) }
                }
            }
        }
    }

    // MARK: - Tab 5: 动态（球员相关资讯流，点击进帖）

    @ViewBuilder
    private var newsTabView: some View {
        if newsLoading && newsItems.isEmpty {
            loadingPlaceholder("加载球员动态中…")
        } else if newsItems.isEmpty {
            emptyStateCard("暂无相关动态") {
                Task { await loadNews(reset: true) }
            }
        } else {
            LazyVStack(spacing: 10) {
                ForEach(Array(newsItems.enumerated()), id: \.element.id) { idx, item in
                    TabRouteLink(value: PostRoute(tid: item.tid), highlightsSelection: false) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.title)
                                    .font(Theme.titleFont(15, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)

                                HStack(spacing: 10) {
                                    if !item.publishTime.isEmpty {
                                        Text(shortDateTime(item.publishTime))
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
                    .onAppear {
                        if idx >= newsItems.count - 3 && newsHasMore && !newsLoading {
                            Task { await loadNews(reset: false) }
                        }
                    }
                }

                if newsLoading {
                    ProgressView().padding(.vertical, 12)
                } else if !newsHasMore {
                    Text("没有更多动态了")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.vertical, 12)
                }
            }
        }
    }

    // MARK: - Tab 6: 资料（个人档案 / 合同明细 / 效力球队 / 伤病记录 / 简介）

    @ViewBuilder
    private var infoTabView: some View {
        if infoLoading && profile == nil {
            loadingPlaceholder("加载球员资料中…")
        } else if let p = profile {
            VStack(alignment: .leading, spacing: 14) {
                // 个人档案卡（完全对齐虎扑官方可点击项：同天生日 / 同国籍 / 同籍贯 / 校友 / 同届选秀 / 联盟薪资榜）
                VStack(alignment: .leading, spacing: 10) {
                    Text("基本资料")
                        .font(Theme.font(15, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)

                    let isNBA = activeLeague.uppercased() == "NBA"
                    let isCBA = activeLeague.uppercased() == "CBA"
                    let draftYear = isNBA ? p.draftYear : (isCBA ? p.cbaDraftYear : (p.draftYear.isEmpty ? p.cbaDraftYear : p.draftYear))
                    let hasDraftPick = (isNBA && (p.draftPick ?? 0) > 0) || (isCBA && (p.cbaDraftPick ?? 0) > 0)

                    let rows: [(label: String, value: String, linkText: String?, action: (() -> Void)?)] = [
                        ("中文全名", p.name, nil, nil),
                        ("英文名", p.engName, nil, nil),
                        ("球队", p.teamName, nil, nil),
                        ("位置", p.position, nil, nil),
                        ("球衣号码", p.number.isEmpty ? "" : "\(p.number)号", nil, nil),
                        ("年龄", p.age.isEmpty ? "" : "\(p.age)岁", nil, nil),
                        ("身高", p.formattedHeight, nil, nil),
                        ("体重", p.formattedWeight, nil, nil),
                        ("臂展", p.formattedWingspan, nil, nil),
                        ("站立摸高", p.formattedStandingReach, nil, nil),
                        ("生日", p.birthDate, p.birthdayMonthDay.map { "\($0.display)生日" }, p.birthdayMonthDay.map { bday in
                            {
                                subSheet = .sameAttribute(
                                    league: activeLeague,
                                    itemTypeCode: "BIRTH_DAY",
                                    itemStr: "1999-\(bday.api)",
                                    title: "\(bday.display)出生的球员",
                                    highlightPlayerId: route.playerId
                                )
                            }
                        }),
                        ("国籍", p.country, (p.sameCountryCount ?? 0) > 0 ? "\(p.sameCountryCount!)人" : nil, (p.sameCountryCount ?? 0) > 0 ? {
                            subSheet = .sameAttribute(
                                league: activeLeague,
                                itemTypeCode: "COUNTRY",
                                itemStr: p.country,
                                title: "\(p.country)国籍球员",
                                highlightPlayerId: route.playerId
                            )
                        } : nil),
                        ("籍贯", p.nativePlace, (p.sameNativePlaceCount ?? 0) > 0 ? "\(p.sameNativePlaceCount!)人" : nil, (p.sameNativePlaceCount ?? 0) > 0 ? {
                            subSheet = .sameAttribute(
                                league: activeLeague,
                                itemTypeCode: "NATIVE_PLACE",
                                itemStr: p.nativePlace,
                                title: "\(p.nativePlace)籍贯球员",
                                highlightPlayerId: route.playerId
                            )
                        } : nil),
                        (isNBA ? "母校" : "毕业院校", p.collegeSchool.isEmpty ? p.highSchool : p.collegeSchool, !p.collegeSchool.isEmpty ? (p.sameCollegeCount.map { $0 > 0 ? "校友(\($0)人)" : "校友" } ?? "校友") : nil, !p.collegeSchool.isEmpty ? {
                            subSheet = .sameAttribute(
                                league: activeLeague,
                                itemTypeCode: "COLLEGE",
                                itemStr: p.collegeSchool,
                                title: "\(p.collegeSchool)校友",
                                highlightPlayerId: route.playerId
                            )
                        } : nil),
                        ("选秀", p.draftDisplayText, (hasDraftPick && !draftYear.isEmpty) ? "查看所有" : nil, (hasDraftPick && !draftYear.isEmpty) ? {
                            subSheet = .draftClass(
                                league: activeLeague,
                                year: draftYear,
                                highlightPlayerId: route.playerId
                            )
                        } : nil),
                        ("进入联盟", p.nbaFirstYear.isEmpty ? p.cbaFirstYear : "\(p.nbaFirstYear)年", nil, nil),
                        ("本赛季薪资", p.formattedSalary, (p.salaryRank ?? 0) > 0 ? "联盟第\(p.salaryRank!)" : nil, (p.salaryRank ?? 0) > 0 ? {
                            subSheet = .salaryRank(
                                league: activeLeague,
                                highlightPlayerId: route.playerId
                            )
                        } : nil)
                    ].filter { !$0.value.isEmpty }

                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                            if idx > 0 { Divider().opacity(0.4) }
                            HStack(alignment: .center, spacing: 10) {
                                Text(row.label)
                                    .font(Theme.font(13))
                                    .foregroundStyle(Theme.textSecondary)
                                    .frame(width: 74, alignment: .leading)
                                Text(row.value)
                                    .font(Theme.font(13, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: row.linkText != nil ? .leading : .trailing)
                                    .multilineTextAlignment(row.linkText != nil ? .leading : .trailing)
                                if let linkText = row.linkText, let action = row.action {
                                    Button(action: action) {
                                        HStack(spacing: 2) {
                                            Text(linkText)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .semibold))
                                        }
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(Theme.red)
                                        .padding(.vertical, 3)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 9)
                        }
                    }
                }
                .padding(14)
                .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // 合同详情卡（含官方合同条款科普入口 tid=53296917）
                let contractLines = p.contractLines
                if !contractLines.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("合同详情")
                                .font(Theme.font(15, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if activeLeague.uppercased() == "NBA" {
                                TabRouteLink(value: PostRoute(tid: "53296917"), highlightsSelection: false) {
                                    HStack(spacing: 3) {
                                        Image(systemName: "info.circle")
                                            .font(.system(size: 12))
                                        Text("合同说明")
                                            .font(Theme.font(12))
                                    }
                                    .foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }

                        ForEach(Array(contractLines.enumerated()), id: \.offset) { idx, line in
                            if idx == 0 {
                                Text(line)
                                    .font(Theme.font(13, weight: .semibold))
                                    .foregroundStyle(Theme.textPrimary)
                                    .padding(.bottom, 2)
                            } else {
                                let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
                                if parts.count >= 2 {
                                    HStack {
                                        Text(parts[0])
                                            .font(Theme.font(13))
                                            .foregroundStyle(Theme.textSecondary)
                                        Spacer()
                                        Text(parts.dropFirst().joined(separator: " "))
                                            .font(Theme.font(13, weight: .semibold).monospacedDigit())
                                            .foregroundStyle(Theme.textPrimary)
                                    }
                                    .padding(.vertical, 3)
                                } else {
                                    Text(line)
                                        .font(Theme.font(13))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                // 效力球队
                if !p.teamInfoList.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("效力球队")
                            .font(Theme.font(15, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)

                        ForEach(p.teamInfoList) { team in
                            let topicId = TeamZoneService.topicId(forTeamId: team.teamId)
                            Button {
                                if let topicId {
                                    router.push(ZoneRoute(topicId: topicId, name: "\(team.teamName)专区"))
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    TeamLogoImage(url: team.logoLink, size: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(team.teamFullName.isEmpty ? team.teamName : team.teamFullName)
                                            .font(Theme.font(14, weight: .semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                        if !team.leagueType.isEmpty {
                                            Text(team.leagueType)
                                                .font(Theme.font(11))
                                                .foregroundStyle(Theme.textTertiary)
                                        }
                                    }
                                    Spacer()
                                    if topicId != nil {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                }
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(topicId == nil)
                        }
                    }
                    .padding(14)
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                // 伤病记录
                if !injuries.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("伤病记录")
                            .font(Theme.font(15, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)

                        ForEach(Array(injuries.enumerated()), id: \.element.id) { idx, inj in
                            if idx > 0 { Divider().opacity(0.4) }
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    if !inj.part.isEmpty {
                                        Text(inj.part)
                                            .font(Theme.font(13, weight: .semibold))
                                            .foregroundStyle(Theme.textPrimary)
                                    }
                                    if !inj.status.isEmpty {
                                        Text(inj.status)
                                            .font(Theme.font(10, weight: .bold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(Color.orange, in: Capsule())
                                    }
                                    Spacer()
                                    if !inj.date.isEmpty {
                                        Text(inj.date)
                                            .font(Theme.font(11))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                }
                                if !inj.detail.isEmpty {
                                    Text(inj.detail)
                                        .font(Theme.font(12))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(14)
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                // 球员简介
                if !p.bioInfo.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("球员简介")
                            .font(Theme.font(15, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(p.bioInfo)
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textSecondary)
                            .lineSpacing(4)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
        } else {
            emptyStateCard("暂无球员资料") {
                Task { await loadInfo(force: true) }
            }
        }
    }

    // MARK: - 公共小组件

    private func seasonMenuPicker(selected: String, options: [String], onSelect: @escaping (String) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.self) { season in
                Button {
                    onSelect(season)
                } label: {
                    HStack {
                        Text(season)
                        if season == selected { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selected.isEmpty ? "选择赛季" : selected)
                    .font(Theme.font(13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.cardBg, in: Capsule())
        }
    }

    private func loadingPlaceholder(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView()
            Text(text)
                .font(Theme.font(13))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private func emptyStateCard(_ text: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text(text)
                .font(Theme.font(13))
                .foregroundStyle(Theme.textTertiary)
            Button("重新加载", action: retry)
                .font(Theme.font(13, weight: .semibold))
                .foregroundStyle(Theme.red)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func shortDateTime(_ raw: String) -> String {
        if raw.count >= 16 { return String(raw.dropFirst(5).prefix(11)) }
        return raw
    }

    // MARK: - 数据加载调度

    private func loadInitial(force: Bool) async {
        if force {
            // 切换联赛或下拉强制刷新时清理其它 Tab 状态
            hotMap = nil
            allSeasonStats = nil
            careerStats = nil
            awards = []
            careerLoaded = false
            gameLog = nil
            infoLoaded = false
            fullInfo = nil
            injuries = []
        }
        dataLoading = true
        dataError = nil

        async let headTask = try? PlayerDetailService.shared.fetchHead(playerId: route.playerId, league: activeLeague, force: force)
        async let seasonsTask = PlayerDetailService.shared.fetchLeagueSeasons(playerId: route.playerId, league: activeLeague, force: force)
        async let statsTask: Result<PlayerSeasonStatsBundle, Error> = {
            do {
                return .success(try await PlayerDetailService.shared.fetchSeasonStats(playerId: route.playerId, league: activeLeague, force: force))
            } catch {
                return .failure(error)
            }
        }()

        let (fetchedHead, fetchedSeasons, statsResult) = await (headTask, seasonsTask, statsTask)
        if let fetchedHead {
            head = fetchedHead
            if !fetchedHead.player.encyclItemId.isEmpty {
                let encyclId = fetchedHead.player.encyclItemId
                Task {
                    memes = await PlayerDetailService.shared.fetchMemes(encyclItemId: encyclId, force: force)
                }
            }
        }
        leagueSeasons = fetchedSeasons

        switch statsResult {
        case .success(let bundle):
            seasonStats = bundle
            if !bundle.availableStages.contains(selectedDataStage) {
                selectedDataStage = bundle.anchorStage
            }
        case .failure(let err):
            if seasonStats == nil {
                dataError = err.localizedDescription
            }
        }
        dataLoading = false

        if activeTab != .data {
            await loadTabIfNeeded(activeTab, force: force)
        }
    }

    private func refreshCurrent() async {
        await loadInitial(force: true)
        await loadTabIfNeeded(activeTab, force: true)
    }

    private func loadTabIfNeeded(_ tab: PlayerDetailTab, force: Bool = false) async {
        switch tab {
        case .data:
            if force || seasonStats == nil { await loadInitial(force: force) }
        case .shot:
            if force || hotMap == nil {
                await loadShotHotMap(season: shotSeason.nilIfEmpty, stage: shotStage.nilIfEmpty, force: force)
            }
        case .season:
            if force || !careerLoaded { await loadCareer(force: force) }
        case .games:
            if force || gameLog == nil {
                await loadGameLog(season: gameLogSeason.nilIfEmpty, force: force)
            }
        case .news:
            if force || !newsLoaded { await loadNews(reset: true) }
        case .info:
            if force || !infoLoaded { await loadInfo(force: force) }
        }
    }

    private func loadShotHotMap(season: String?, stage: String?, force: Bool) async {
        shotLoading = true
        shotError = nil
        do {
            let bundle = try await PlayerDetailService.shared.fetchShootHotMap(
                playerId: route.playerId,
                league: activeLeague,
                season: season,
                stage: stage,
                force: force
            )
            hotMap = bundle
            if shotSeason.isEmpty && !bundle.season.isEmpty { shotSeason = bundle.season }
            if !bundle.stage.isEmpty { shotStage = bundle.stage }
        } catch {
            if hotMap == nil { shotError = error.localizedDescription }
        }
        shotLoading = false
    }

    private func loadCareer(force: Bool) async {
        careerLoading = true
        async let allTask = try? PlayerDetailService.shared.fetchAllSeasonStats(playerId: route.playerId, league: activeLeague, force: force)
        async let careerTask = try? PlayerDetailService.shared.fetchCareerStats(playerId: route.playerId, league: activeLeague, force: force)
        async let awardTask = PlayerDetailService.shared.fetchAwards(playerId: route.playerId, league: activeLeague, force: force)

        let (fetchedAll, fetchedCareer, fetchedAwards) = await (allTask, careerTask, awardTask)
        if let fetchedAll {
            allSeasonStats = fetchedAll
            if !fetchedAll.orderedStages.contains(careerTableStage), let first = fetchedAll.orderedStages.first {
                careerTableStage = first
            }
        }
        if let fetchedCareer {
            careerStats = fetchedCareer
            if !fetchedCareer.availableStages.contains(careerCardStage) {
                careerCardStage = fetchedCareer.anchorStage
            }
        }
        awards = fetchedAwards
        careerLoaded = true
        careerLoading = false
    }

    private func loadGameLog(season: String?, force: Bool) async {
        gameLogLoading = true
        gameLogError = nil
        do {
            let bundle = try await PlayerDetailService.shared.fetchGameLog(
                playerId: route.playerId,
                league: activeLeague,
                season: season,
                force: force
            )
            gameLog = bundle
            if gameLogSeason.isEmpty && !bundle.season.isEmpty { gameLogSeason = bundle.season }
            if !bundle.orderedStages.contains(gameLogStage) {
                gameLogStage = bundle.anchorStage
            }
        } catch {
            if gameLog == nil { gameLogError = error.localizedDescription }
        }
        gameLogLoading = false
    }

    private func loadNews(reset: Bool) async {
        guard !newsLoading else { return }
        newsLoading = true
        let page = reset ? 1 : newsNextPage
        let lastId = reset ? nil : newsItems.last?.nid
        do {
            let result = try await PlayerDetailService.shared.fetchNews(
                playerId: route.playerId,
                page: page,
                lastNewsId: lastId
            )
            if reset {
                newsItems = result.items
            } else {
                var seen = Set(newsItems.map(\.tid))
                let appended = result.items.filter { seen.insert($0.tid).inserted }
                newsItems.append(contentsOf: appended)
            }
            newsNextPage = max(page + 1, result.nextPage)
            newsHasMore = result.items.count >= 10
            newsLoaded = true
        } catch {
            newsHasMore = false
        }
        newsLoading = false
    }

    private func loadInfo(force: Bool) async {
        infoLoading = true
        async let infoTask = try? PlayerDetailService.shared.fetchPlayerInfo(playerId: route.playerId, league: activeLeague, force: force)
        async let injTask = PlayerDetailService.shared.fetchInjuries(playerId: route.playerId, league: activeLeague, force: force)
        let (fetchedInfo, fetchedInj) = await (infoTask, injTask)
        if let fetchedInfo { fullInfo = fetchedInfo }
        injuries = fetchedInj
        infoLoaded = true
        infoLoading = false
    }
}

// MARK: - 官方 14 分区半场投篮热图（精确还原虎扑 750×616 坐标系）

private struct PlayerHotMapCanvas: View {
    let zones: [PlayerHotMapZone]

    private func zone(at index: Int) -> PlayerHotMapZone? {
        zones.first(where: { $0.areaIndex == index }) ?? (zones.indices.contains(index) ? zones[index] : nil)
    }

    private func fillColor(for z: PlayerHotMapZone?) -> Color {
        guard let z else { return Color(hex: 0xE5E7EB) }
        switch z.level {
        case 1: return Color(hex: 0xFF782D)
        case 2: return Color(hex: 0xFFD600)
        case 3: return Color(hex: 0x46B6F5)
        default: return Color(hexString: z.colorHex) ?? Color(hex: 0xFFD600)
        }
    }

    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 750.0
            let sy = size.height / 616.0
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }

            // 底层填充：14 个区域按虎扑官方路径顺序绘制（后画外圈覆盖或按官方叠层顺序）
            // 9 / 10 / 11 / 12 / 13 外线三分 5 区
            let p9 = Path { p in
                p.move(to: pt(0, 0)); p.addLine(to: pt(65, 0)); p.addLine(to: pt(65, 113)); p.addLine(to: pt(0, 113)); p.closeSubpath()
            }
            let p10 = Path { p in
                p.move(to: pt(210, 616)); p.addLine(to: pt(0, 616)); p.addLine(to: pt(0, 113)); p.addLine(to: pt(65, 113))
                p.addQuadCurve(to: pt(275, 400), control: pt(80, 320))
                p.closeSubpath()
            }
            let p11 = Path { p in
                p.move(to: pt(474, 400)); p.addLine(to: pt(540, 616)); p.addLine(to: pt(210, 616)); p.addLine(to: pt(275, 400))
                p.addQuadCurve(to: pt(475, 400), control: pt(375, 430))
                p.closeSubpath()
            }
            let p12 = Path { p in
                p.move(to: pt(750, 113)); p.addLine(to: pt(750, 616)); p.addLine(to: pt(540, 616)); p.addLine(to: pt(474, 400))
                p.addQuadCurve(to: pt(685, 113), control: pt(665, 325))
                p.closeSubpath()
            }
            let p13 = Path { p in
                p.move(to: pt(750, 0)); p.addLine(to: pt(750, 113)); p.addLine(to: pt(685, 113)); p.addLine(to: pt(685, 0)); p.closeSubpath()
            }

            // 4 / 5 / 6 / 7 / 8 中距离 5 区
            let p4 = Path { p in
                p.move(to: pt(690, 0))
                p.addQuadCurve(to: pt(650, 251), control: pt(697, 200))
                p.addLine(to: pt(575, 208))
                p.addQuadCurve(to: pt(594, 0), control: pt(630, 110))
                p.closeSubpath()
            }
            let p5 = Path { p in
                p.move(to: pt(645, 250))
                p.addQuadCurve(to: pt(490, 400), control: pt(660, 290))
                p.addLine(to: pt(465, 300))
                p.addQuadCurve(to: pt(575, 205), control: pt(540, 265))
                p.closeSubpath()
            }
            let p6 = Path { p in
                p.move(to: pt(500, 390))
                p.addQuadCurve(to: pt(245, 390), control: pt(360, 430))
                p.addLine(to: pt(285, 300))
                p.addQuadCurve(to: pt(460, 300), control: pt(375, 335))
                p.closeSubpath()
            }
            let p7 = Path { p in
                p.move(to: pt(250, 390))
                p.addQuadCurve(to: pt(100, 255), control: pt(160, 360))
                p.addLine(to: pt(175, 205))
                p.addQuadCurve(to: pt(285, 300), control: pt(215, 272))
                p.closeSubpath()
            }
            let p8 = Path { p in
                p.move(to: pt(100, 255))
                p.addQuadCurve(to: pt(65, 0), control: pt(50, 145))
                p.addLine(to: pt(155, 0))
                p.addQuadCurve(to: pt(175, 205), control: pt(120, 110))
                p.closeSubpath()
            }

            // 1 / 2 / 3 近框三区
            let p1 = Path { p in
                p.move(to: pt(265, 295))
                p.addQuadCurve(to: pt(155, 0), control: pt(90, 175))
                p.addLine(to: pt(276, 0))
                p.addQuadCurve(to: pt(315, 195), control: pt(203, 117))
                p.closeSubpath()
            }
            let p2 = Path { p in
                p.move(to: pt(485, 295))
                p.addQuadCurve(to: pt(264, 295), control: pt(377, 340))
                p.addLine(to: pt(315, 195))
                p.addQuadCurve(to: pt(435, 195), control: pt(367, 220))
                p.closeSubpath()
            }
            let p3 = Path { p in
                p.move(to: pt(594, 0))
                p.addQuadCurve(to: pt(485, 295), control: pt(660, 180))
                p.addLine(to: pt(435, 195))
                p.addQuadCurve(to: pt(472, 0), control: pt(545, 115))
                p.closeSubpath()
            }

            // 0 合理冲撞区 / 篮下圆弧
            let p0 = Path(ellipseIn: CGRect(x: (375 - 129) * sx, y: (80 - 129) * sy, width: 258 * sx, height: 258 * sy))

            let orderedPaths: [(Int, Path)] = [
                (9, p9), (10, p10), (11, p11), (12, p12), (13, p13),
                (4, p4), (5, p5), (6, p6), (7, p7), (8, p8),
                (1, p1), (2, p2), (3, p3), (0, p0)
            ]

            for (idx, path) in orderedPaths {
                ctx.fill(path, with: .color(fillColor(for: zone(at: idx))))
                ctx.stroke(path, with: .color(.white.opacity(0.92)), lineWidth: 1.5)
            }

            // 叠加标准篮球场白线（三秒区、罚球圈、篮板与篮筐）
            let lineColor = Color.white.opacity(0.88)
            let paintRect = CGRect(x: 255 * sx, y: 0, width: 240 * sx, height: 285 * sy)
            ctx.stroke(Path(paintRect), with: .color(lineColor), lineWidth: 1.6)

            let ftCircle = Path(ellipseIn: CGRect(x: (375 - 90) * sx, y: (285 - 90) * sy, width: 180 * sx, height: 180 * sy))
            ctx.stroke(ftCircle, with: .color(lineColor.opacity(0.75)), lineWidth: 1.4)

            // 篮板 + 篮筐
            var backboard = Path()
            backboard.move(to: pt(330, 52))
            backboard.addLine(to: pt(420, 52))
            ctx.stroke(backboard, with: .color(.white), lineWidth: 2.2)

            let rim = Path(ellipseIn: CGRect(x: (375 - 14) * sx, y: (70 - 14) * sy, width: 28 * sx, height: 28 * sy))
            ctx.stroke(rim, with: .color(.white), lineWidth: 2.0)

            // 14 个区域文字标注（命中率 + 命中/出手），按官方坐标校准
            let labelSpecs: [(Int, CGFloat, CGFloat, CGFloat)] = [
                (0,  375, 152, 11.5),
                (1,  204,  92, 11.0),
                (2,  375, 248, 11.0),
                (3,  548,  92, 11.0),
                (4,  646,  92, 10.5),
                (5,  556, 296, 11.0),
                (6,  375, 352, 11.0),
                (7,  196, 296, 11.0),
                (8,  104,  92, 10.5),
                (9,   33,  56,  8.5),
                (10, 128, 495, 11.5),
                (11, 375, 550, 11.5),
                (12, 624, 495, 11.5),
                (13, 717,  56,  8.5)
            ]

            let ink = Color(hex: 0x1A1D24)
            for (idx, lx, ly, fontSize) in labelSpecs {
                guard let z = zone(at: idx) else { continue }
                let scale = max(0.78, min(1.12, size.width / 345.0))
                let pctText = Text(z.fgp)
                    .font(.system(size: fontSize * scale, weight: .bold).monospacedDigit())
                    .foregroundStyle(ink)
                let cntText = Text("\(z.fgm)/\(z.fgs)")
                    .font(.system(size: (fontSize - 1.5) * scale, weight: .medium).monospacedDigit())
                    .foregroundStyle(ink.opacity(0.82))
                ctx.draw(pctText, at: CGPoint(x: lx * sx, y: (ly - 9) * sy), anchor: .center)
                ctx.draw(cntText, at: CGPoint(x: lx * sx, y: (ly + 14) * sy), anchor: .center)
            }
        }
        .aspectRatio(750.0 / 616.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Theme.textTertiary.opacity(0.20), lineWidth: 1)
        )
    }
}

// MARK: - 左侧固定列 + 右侧横向滚动统计表（供「生涯」历年表与「比赛」逐场日志共用）

private struct PlayerFrozenStatsTable: View {
    let table: PlayerStatsTable
    let frozenColumnCount: Int
    let highlightFirstRowAsSummary: Bool
    let colorizeWinLossColumn: Int?

    private var leftCount: Int {
        min(frozenColumnCount, table.headers.count)
    }

    private func colWidth(_ idx: Int, title: String) -> CGFloat {
        if idx == 0 { return title == "日期" ? 76 : 64 }
        if title == "球队" || title == "对手" { return 54 }
        if title == "主客" || title == "胜负" || title == "首发" || title == "年龄" { return 36 }
        if title == "首发/出场" || title == "上场时间" { return 64 }
        if title.contains("投篮") || title.contains("三分") || title.contains("罚球") { return 56 }
        return 46
    }

    var body: some View {
        let headers = table.headers
        let rows = table.rows
        let leftIndices = Array(0..<leftCount)
        let rightIndices = Array(leftCount..<headers.count)

        HStack(alignment: .top, spacing: 0) {
            // 左侧固定列
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(leftIndices, id: \.self) { c in
                        Text(headers[c])
                            .font(Theme.font(11, weight: .semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: colWidth(c, title: headers[c]), height: 34, alignment: c == 0 ? .leading : .center)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 10)
                .background(Theme.placeholder.opacity(0.7))

                Divider()

                ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                    let isSummary = highlightFirstRowAsSummary && rIdx == 0
                    HStack(spacing: 0) {
                        ForEach(leftIndices, id: \.self) { c in
                            let val = row.indices.contains(c) ? row[c] : "-"
                            Text(c == 0 && headers[c] == "日期" && val.count >= 10 ? String(val.dropFirst(5)) : val)
                                .font(Theme.font(12, weight: isSummary || c == 0 ? .semibold : .regular).monospacedDigit())
                                .foregroundStyle(cellColor(val: val, colIdx: c, isSummary: isSummary))
                                .frame(width: colWidth(c, title: headers[c]), height: 36, alignment: c == 0 ? .leading : .center)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .padding(.leading, 10)
                    .background(isSummary ? Theme.red.opacity(0.06) : Color.clear)
                    if rIdx < rows.count - 1 { Divider().opacity(0.35) }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .background(Theme.cardBg)
            .overlay(alignment: .trailing) { Divider() }

            // 右侧横向滚动数据列
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(rightIndices, id: \.self) { c in
                            Text(headers[c])
                                .font(Theme.font(11, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(width: colWidth(c, title: headers[c]), height: 34, alignment: .center)
                                .lineLimit(1)
                        }
                    }
                    .padding(.trailing, 8)
                    .background(Theme.placeholder.opacity(0.7))

                    Divider()

                    ForEach(Array(rows.enumerated()), id: \.offset) { rIdx, row in
                        let isSummary = highlightFirstRowAsSummary && rIdx == 0
                        HStack(spacing: 0) {
                            ForEach(rightIndices, id: \.self) { c in
                                let val = row.indices.contains(c) ? row[c] : "-"
                                Text(val)
                                    .font(Theme.font(12, weight: isSummary ? .bold : .regular).monospacedDigit())
                                    .foregroundStyle(cellColor(val: val, colIdx: c, isSummary: isSummary))
                                    .frame(width: colWidth(c, title: headers[c]), height: 36, alignment: .center)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                            }
                        }
                        .padding(.trailing, 8)
                        .background(isSummary ? Theme.red.opacity(0.06) : Color.clear)
                        if rIdx < rows.count - 1 { Divider().opacity(0.35) }
                    }
                }
            }
        }
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func cellColor(val: String, colIdx: Int, isSummary: Bool) -> Color {
        if let wlCol = colorizeWinLossColumn, colIdx == wlCol {
            if val == "胜" { return Color(hex: 0x1E9E5A) }
            if val == "负" { return Theme.red }
        }
        return isSummary ? Theme.textPrimary : Theme.textPrimary.opacity(0.9)
    }
}

// MARK: - 单项联盟/历史排名弹窗（点击「联盟第 N >」与「历史第 N >」）

private struct PlayerSingleRankSheet: View {
    let league: String
    let stage: String
    let rankType: String
    let title: String
    let highlightPlayerId: String
    let isCareerHistory: Bool
    let onSelectPlayer: (PlayerRoute) -> Void

    @State private var bundle: PlayerSingleRankBundle?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(bundle?.chineseName ?? title)\(isCareerHistory ? "历史榜" : "榜")")
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("\(league) · \(PlayerNameFormat.stageLabel(stage))")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                if loading && bundle == nil {
                    ProgressView(isCareerHistory ? "加载历史排名中…" : "加载联盟排名中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let list = bundle?.entries, !list.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { idx, entry in
                                if idx > 0 { Divider().opacity(0.4).padding(.leading, 56) }
                                let isMe = !entry.playerId.isEmpty && entry.playerId == highlightPlayerId
                                Button {
                                    guard !entry.playerId.isEmpty, !isMe else { return }
                                    close()
                                    onSelectPlayer(PlayerRoute(
                                        playerId: entry.playerId,
                                        name: entry.playerName,
                                        league: league,
                                        avatar: entry.photo,
                                        teamName: entry.teamName
                                    ))
                                } label: {
                                    HStack(spacing: 10) {
                                        Text("\(entry.rank)")
                                            .font(Theme.font(14, weight: .bold).monospacedDigit())
                                            .foregroundStyle(entry.rank <= 3 ? Theme.red : Theme.textTertiary)
                                            .frame(width: 28)

                                        AsyncImage(url: URL(string: entry.photo)) { phase in
                                            if let img = phase.image { img.resizable().scaledToFill() }
                                            else { Theme.placeholder }
                                        }
                                        .frame(width: 34, height: 34)
                                        .clipShape(Circle())

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(entry.playerName)
                                                    .font(Theme.font(14, weight: isMe ? .bold : .semibold))
                                                    .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                                if !entry.teamName.isEmpty {
                                                    Text(entry.teamName)
                                                        .font(Theme.font(11))
                                                        .foregroundStyle(Theme.textTertiary)
                                                }
                                            }
                                            if !entry.detailLine.isEmpty {
                                                Text(entry.detailLine)
                                                    .font(Theme.font(11))
                                                    .foregroundStyle(Theme.textSecondary)
                                            }
                                        }

                                        Spacer()

                                        Text(entry.value)
                                            .font(Theme.font(16, weight: .heavy).monospacedDigit())
                                            .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(isMe ? Theme.red.opacity(0.07) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(entry.playerId.isEmpty || isMe)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Text(errorText ?? "暂无该项排名数据")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textTertiary)
                        Button("重试") { Task { await load() } }
                            .font(Theme.font(13, weight: .semibold))
                            .foregroundStyle(Theme.red)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.cardBg)
        }
        .presentationSizing(.form)
        .task(id: "\(league)|\(stage)|\(rankType)|\(isCareerHistory)") { await load() }
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            bundle = try await PlayerDetailService.shared.fetchSingleDimensionRank(
                league: league,
                stage: stage,
                rankType: rankType,
                isCareerHistory: isCareerHistory
            )
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 历年奖项获奖名单弹窗（点击荣誉「历年名单 >」）

private struct PlayerAwardWinnersSheet: View {
    let league: String
    let awardName: String
    let awardDesc: String
    let highlightPlayerId: String
    let onSelectPlayer: (PlayerRoute) -> Void

    @State private var bundle: PlayerAwardWinnersBundle?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(bundle?.awardDesc ?? awardDesc) · 历年名单")
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(league)
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                if loading && bundle == nil {
                    ProgressView("加载历年名单中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let list = bundle?.winners, !list.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { idx, w in
                                if idx > 0 { Divider().opacity(0.4).padding(.leading, 56) }
                                let isMe = !w.playerId.isEmpty && w.playerId == highlightPlayerId
                                Button {
                                    guard !w.playerId.isEmpty, !isMe else { return }
                                    close()
                                    onSelectPlayer(PlayerRoute(
                                        playerId: w.playerId,
                                        name: w.playerName,
                                        league: league,
                                        avatar: w.photo,
                                        teamName: w.teamName
                                    ))
                                } label: {
                                    HStack(spacing: 10) {
                                        AsyncImage(url: URL(string: w.photo)) { phase in
                                            if let img = phase.image { img.resizable().scaledToFill() }
                                            else { Theme.placeholder }
                                        }
                                        .frame(width: 36, height: 36)
                                        .clipShape(Circle())

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(w.playerName)
                                                .font(Theme.font(14, weight: isMe ? .bold : .semibold))
                                                .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                            if !w.teamName.isEmpty {
                                                Text(w.teamName)
                                                    .font(Theme.font(11))
                                                    .foregroundStyle(Theme.textTertiary)
                                            }
                                        }
                                        Spacer()
                                        Text(w.awardDate.isEmpty ? w.season : w.awardDate)
                                            .font(Theme.font(12, weight: .medium).monospacedDigit())
                                            .foregroundStyle(Theme.textSecondary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(isMe ? Theme.red.opacity(0.07) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(w.playerId.isEmpty || isMe)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Text(errorText ?? "暂无历年名单")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textTertiary)
                        Button("重试") { Task { await load() } }
                            .font(Theme.font(13, weight: .semibold))
                            .foregroundStyle(Theme.red)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.cardBg)
        }
        .presentationSizing(.form)
        .task(id: "\(league)|\(awardName)") { await load() }
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            bundle = try await PlayerDetailService.shared.fetchAwardWinners(awardName: awardName, league: league)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 同属性球员弹窗（同天生日 / 同国籍 / 同籍贯 / 校友，支持分页）

private struct PlayerSameAttributeSheet: View {
    let league: String
    let itemTypeCode: String
    let itemStr: String
    let title: String
    let highlightPlayerId: String
    let onSelectPlayer: (PlayerRoute) -> Void

    @State private var items: [PlayerSameAttributeEntry] = []
    @State private var totalCount: Int = 0
    @State private var page = 1
    @State private var loading = false
    @State private var hasMore = true
    @State private var errorText: String?

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        if totalCount > 0 {
                            Text("共 \(totalCount) 名\(league)球员")
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                if loading && items.isEmpty {
                    ProgressView("加载球员名单中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !items.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, entry in
                                if idx > 0 { Divider().opacity(0.4).padding(.leading, 56) }
                                let isMe = !entry.playerId.isEmpty && entry.playerId == highlightPlayerId
                                Button {
                                    guard !entry.playerId.isEmpty, !isMe else { return }
                                    close()
                                    onSelectPlayer(PlayerRoute(
                                        playerId: entry.playerId,
                                        name: entry.playerName,
                                        league: league,
                                        avatar: entry.photo
                                    ))
                                } label: {
                                    HStack(spacing: 10) {
                                        AsyncImage(url: URL(string: entry.photo)) { phase in
                                            if let img = phase.image { img.resizable().scaledToFill() }
                                            else { Theme.placeholder }
                                        }
                                        .frame(width: 36, height: 36)
                                        .clipShape(Circle())

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.playerName)
                                                .font(Theme.font(14, weight: isMe ? .bold : .semibold))
                                                .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                            if !entry.careerSummary.isEmpty {
                                                Text("生涯 \(entry.careerSummary)")
                                                    .font(Theme.font(11))
                                                    .foregroundStyle(Theme.textSecondary)
                                            }
                                        }
                                        Spacer()
                                        if !entry.extraLabel.isEmpty {
                                            Text(entry.extraLabel)
                                                .font(Theme.font(11))
                                                .foregroundStyle(Theme.textTertiary)
                                                .lineLimit(1)
                                        }
                                        if !entry.playerId.isEmpty && !isMe {
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(Theme.textTertiary.opacity(0.65))
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(isMe ? Theme.red.opacity(0.07) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(entry.playerId.isEmpty || isMe)
                                .onAppear {
                                    if idx >= items.count - 5 && hasMore && !loading {
                                        Task { await loadNext() }
                                    }
                                }
                            }
                            if loading {
                                ProgressView().padding(.vertical, 12)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Text(errorText ?? "暂无相关球员")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textTertiary)
                        Button("重试") { Task { await loadReset() } }
                            .font(Theme.font(13, weight: .semibold))
                            .foregroundStyle(Theme.red)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.cardBg)
        }
        .presentationSizing(.form)
        .task(id: "\(league)|\(itemTypeCode)|\(itemStr)") { await loadReset() }
    }

    private func loadReset() async {
        page = 1
        hasMore = true
        items = []
        await loadNext()
    }

    private func loadNext() async {
        guard !loading, hasMore else { return }
        loading = true
        errorText = nil
        do {
            let res = try await PlayerDetailService.shared.fetchSameAttributePlayers(
                itemTypeCode: itemTypeCode,
                itemStr: itemStr,
                league: league,
                page: page
            )
            if res.totalCount > 0 { totalCount = res.totalCount }
            if res.items.isEmpty {
                hasMore = false
            } else {
                var seen = Set(items.map(\.playerId))
                let appended = res.items.filter { $0.playerId.isEmpty || seen.insert($0.playerId).inserted }
                items.append(contentsOf: appended)
                page += 1
                if totalCount > 0 && items.count >= totalCount { hasMore = false }
            }
        } catch {
            if items.isEmpty { errorText = error.localizedDescription }
            hasMore = false
        }
        loading = false
    }
}

// MARK: - 同届选秀名单弹窗（第一轮 / 第二轮）

private struct PlayerDraftClassSheet: View {
    let league: String
    let year: String
    let highlightPlayerId: String
    let onSelectPlayer: (PlayerRoute) -> Void

    @State private var bundle: PlayerDraftClassBundle?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(year)年 \(league) 选秀结果")
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("点击球员查看详情")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                if loading && bundle == nil {
                    ProgressView("加载选秀名单中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let rounds = bundle?.rounds, !rounds.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(rounds, id: \.round) { group in
                                Text("第 \(group.round) 轮")
                                    .font(Theme.font(13, weight: .bold))
                                    .foregroundStyle(Theme.textSecondary)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.appBg)

                                ForEach(Array(group.picks.enumerated()), id: \.element.id) { idx, pick in
                                    if idx > 0 { Divider().opacity(0.4).padding(.leading, 56) }
                                    let isMe = !pick.playerId.isEmpty && pick.playerId == highlightPlayerId
                                    Button {
                                        guard !pick.playerId.isEmpty, !isMe else { return }
                                        close()
                                        onSelectPlayer(PlayerRoute(
                                            playerId: pick.playerId,
                                            name: pick.playerName,
                                            league: league,
                                            avatar: pick.photo,
                                            teamName: pick.draftTeamName
                                        ))
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text("#\(pick.pick)")
                                                .font(Theme.font(13, weight: .bold).monospacedDigit())
                                                .foregroundStyle(pick.pick <= 3 ? Theme.red : Theme.textTertiary)
                                                .frame(width: 30)

                                            AsyncImage(url: URL(string: pick.photo)) { phase in
                                                if let img = phase.image { img.resizable().scaledToFill() }
                                                else { Theme.placeholder }
                                            }
                                            .frame(width: 34, height: 34)
                                            .clipShape(Circle())

                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(pick.playerName)
                                                        .font(Theme.font(14, weight: isMe ? .bold : .semibold))
                                                        .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                                    if !pick.draftTeamName.isEmpty && pick.draftTeamName != "-" {
                                                        Text(pick.draftTeamName)
                                                            .font(Theme.font(11))
                                                            .foregroundStyle(Theme.textTertiary)
                                                    }
                                                }
                                                let sub = [pick.position, pick.heightText, pick.careerSummary].filter { !$0.isEmpty }.joined(separator: " · ")
                                                if !sub.isEmpty {
                                                    Text(sub)
                                                        .font(Theme.font(11))
                                                        .foregroundStyle(Theme.textSecondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                            if !pick.playerId.isEmpty && !isMe {
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 10, weight: .semibold))
                                                    .foregroundStyle(Theme.textTertiary.opacity(0.65))
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(isMe ? Theme.red.opacity(0.07) : Color.clear)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(pick.playerId.isEmpty || isMe)
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Text(errorText ?? "暂无该届选秀数据")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textTertiary)
                        Button("重试") { Task { await load() } }
                            .font(Theme.font(13, weight: .semibold))
                            .foregroundStyle(Theme.red)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.cardBg)
        }
        .presentationSizing(.form)
        .task(id: "\(league)|\(year)") { await load() }
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            bundle = try await PlayerDetailService.shared.fetchDraftClass(year: year, league: league)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 联盟球员薪资排行榜弹窗

private struct PlayerSalaryRankSheet: View {
    let league: String
    let highlightPlayerId: String
    let onSelectPlayer: (PlayerRoute) -> Void

    @State private var entries: [PlayerSalaryRankEntry] = []
    @State private var page = 1
    @State private var loading = false
    @State private var hasMore = true
    @State private var errorText: String?

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(league) 球员薪水榜")
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("本赛季年薪排行")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                if loading && entries.isEmpty {
                    ProgressView("加载薪水榜中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !entries.isEmpty {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                                if idx > 0 { Divider().opacity(0.4).padding(.leading, 56) }
                                let isMe = !entry.playerId.isEmpty && entry.playerId == highlightPlayerId
                                Button {
                                    guard !entry.playerId.isEmpty, !isMe else { return }
                                    close()
                                    onSelectPlayer(PlayerRoute(
                                        playerId: entry.playerId,
                                        name: entry.playerName,
                                        league: league,
                                        avatar: entry.photo,
                                        teamName: entry.teamName
                                    ))
                                } label: {
                                    HStack(spacing: 10) {
                                        Text("\(entry.rank)")
                                            .font(Theme.font(14, weight: .bold).monospacedDigit())
                                            .foregroundStyle(entry.rank <= 3 ? Theme.red : Theme.textTertiary)
                                            .frame(width: 28)

                                        AsyncImage(url: URL(string: entry.photo)) { phase in
                                            if let img = phase.image { img.resizable().scaledToFill() }
                                            else { Theme.placeholder }
                                        }
                                        .frame(width: 34, height: 34)
                                        .clipShape(Circle())

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.playerName)
                                                .font(Theme.font(14, weight: isMe ? .bold : .semibold))
                                                .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                            if !entry.teamName.isEmpty {
                                                Text(entry.teamName)
                                                    .font(Theme.font(11))
                                                    .foregroundStyle(Theme.textTertiary)
                                            }
                                        }
                                        Spacer()
                                        Text(entry.formattedSalary)
                                            .font(Theme.font(14, weight: .bold).monospacedDigit())
                                            .foregroundStyle(isMe ? Theme.red : Theme.textPrimary)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(isMe ? Theme.red.opacity(0.07) : Color.clear)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(entry.playerId.isEmpty || isMe)
                                .onAppear {
                                    if idx >= entries.count - 5 && hasMore && !loading {
                                        Task { await loadNext() }
                                    }
                                }
                            }
                            if loading {
                                ProgressView().padding(.vertical, 12)
                            }
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Text(errorText ?? "暂无薪水榜数据")
                            .font(Theme.font(13))
                            .foregroundStyle(Theme.textTertiary)
                        Button("重试") { Task { await loadReset() } }
                            .font(Theme.font(13, weight: .semibold))
                            .foregroundStyle(Theme.red)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.cardBg)
        }
        .presentationSizing(.form)
        .task(id: league) { await loadReset() }
    }

    private func loadReset() async {
        page = 1
        hasMore = true
        entries = []
        await loadNext()
    }

    private func loadNext() async {
        guard !loading, hasMore else { return }
        loading = true
        errorText = nil
        do {
            let list = try await PlayerDetailService.shared.fetchSalaryRank(league: league, page: page)
            if list.isEmpty {
                hasMore = false
            } else {
                var seen = Set(entries.map(\.playerId))
                let appended = list.filter { $0.playerId.isEmpty || seen.insert($0.playerId).inserted }
                entries.append(contentsOf: appended)
                page += 1
            }
        } catch {
            if entries.isEmpty { errorText = error.localizedDescription }
            hasMore = false
        }
        loading = false
    }
}

// MARK: - 球员梗百科详情弹窗

private struct PlayerMemeDetailSheet: View {
    let meme: PlayerMemeItem

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        HStack(spacing: 8) {
                            Text(meme.name)
                                .font(Theme.font(19, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                            if meme.lightCount > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: "flame.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(hex: 0xFFB020))
                                    Text("\(meme.lightCount)")
                                        .font(Theme.font(12, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(Theme.textSecondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.appBg, in: Capsule())
                            }
                        }
                        Spacer()
                        Button(action: close) {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                                .frame(width: 32, height: 32)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if !meme.image.isEmpty {
                        AsyncImage(url: URL(string: meme.image)) { phase in
                            if let img = phase.image {
                                img.resizable().scaledToFit()
                            } else {
                                Theme.placeholder.frame(height: 160)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !meme.desc.isEmpty {
                        Text(meme.desc)
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.textPrimary)
                            .lineSpacing(5)
                    }

                    if !meme.hotCommentText.isEmpty {
                        HStack(spacing: 6) {
                            Text("热评")
                                .font(Theme.font(11, weight: .bold))
                                .foregroundStyle(Theme.hot)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.hot.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                            Text(meme.hotCommentText)
                                .font(Theme.font(13))
                                .foregroundStyle(Theme.textSecondary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.appBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .padding(18)
            }
            .background(Theme.cardBg)
        }
        .presentationDetents([.medium, .large])
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
