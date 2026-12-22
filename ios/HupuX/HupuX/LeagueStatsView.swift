import SwiftUI

// MARK: - 赛事数据（榜单 + 球员单项，不含赛程）

struct LeagueStatsView: View {
    let league: SportsLeague

    private enum Mode: Hashable { case table, teams, players }
    @State private var mode = Mode.table

    var body: some View {
        VStack(spacing: 0) {
            if league.hasPlayerStats {
                Picker("数据维度", selection: $mode) {
                    Text(league.tableTitle).tag(Mode.table)
                    if league == .cba { Text("球队单项").tag(Mode.teams) }
                    Text("球员数据").tag(Mode.players)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.cardBg)

                Divider().opacity(0.35)
            }

            switch mode {
            case .table:
                if league == .nba { HupuTeamStatsView(league: league, standings: true) } else { LeagueStandingsView(league: league) }
            case .teams: HupuTeamStatsView(league: league, standings: false)
            case .players: LeaguePlayersView(league: league)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.appBg)
        .navigationTitle(league.label + " 数据")
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
    }
}

private struct StatChips: View {
    let names: [String]
    @Binding var selected: Int

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names.indices, id: \.self) { idx in
                    let active = selected == idx
                    Button { selected = idx } label: {
                        Text(names[idx])
                            .font(Theme.font(13, weight: active ? .bold : .regular))
                            .foregroundStyle(active ? .white : Theme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? Theme.red : Theme.cardBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
        .frame(height: 36)
    }
}

/// 虎扑的球队数据：NBA 东西部战绩，或 CBA 的球队单项。
private struct HupuTeamStatsView: View {
    @Environment(AppRouter.self) private var router
    let league: SportsLeague
    let standings: Bool
    @State private var data: LeagueStatsData?
    @State private var errorText: String?
    @State private var selected = 0

    var body: some View {
        Group {
            if let data {
                if standings ? data.standings.isEmpty : data.teamStatCategories.isEmpty {
                    LeagueEmptyState(message: "暂无球队数据") { await load(force: true) }
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            if standings { standingGroups(data) } else { singleStats(data) }
                        }
                        .padding(14)
                    }
                    .hupuRefreshable { await load(force: true) }
                }
            } else if let errorText {
                LeagueEmptyState(message: errorText) { await load(force: true) }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if data == nil { await load(force: false) } }
    }

    private func load(force: Bool) async {
        errorText = nil
        do {
            data = try await LeagueStatsService.shared.fetch(league: league.id, forceRefresh: force)
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
    }

    private func standingGroups(_ data: LeagueStatsData) -> some View {
        ForEach(data.standings) { group in
            VStack(alignment: .leading, spacing: 0) {
                Text(group.name)
                    .font(Theme.font(14, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                HStack(spacing: 4) {
                    Text("排名 / 球队").frame(maxWidth: .infinity, alignment: .leading)
                    Text("胜-负").frame(width: 46, alignment: .trailing)
                    Text("胜率").frame(width: 44, alignment: .trailing)
                    Text("胜差").frame(width: 32, alignment: .trailing)
                    Text("近况").frame(width: 42, alignment: .trailing)
                }
                .font(Theme.font(11, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)

                ForEach(Array(group.teams.enumerated()), id: \.element.id) { idx, team in
                    if idx > 0 { Divider().opacity(0.4).padding(.leading, 14) }
                    standingRow(team)
                }
            }
            .padding(.bottom, 6)
            .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    @ViewBuilder
    private func singleStats(_ data: LeagueStatsData) -> some View {
        StatChips(names: data.teamStatCategories.map(\.name), selected: $selected)
        let cat = data.teamStatCategories[min(selected, data.teamStatCategories.count - 1)]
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
    }

    private func standingRow(_ team: LeagueStandingTeam) -> some View {
        let topicId = TeamZoneService.topicId(forTeamId: team.teamId)
        return Button {
            if let topicId {
                router.push(ZoneRoute(topicId: topicId, name: "\(team.teamName)专区"))
            }
        } label: {
            HStack(spacing: 4) {
                Text("\(team.rank)")
                    .font(Theme.font(13, weight: .bold).monospacedDigit())
                    .foregroundStyle(team.rank <= 6 ? Theme.red : (team.rank <= 10 ? Theme.textPrimary : Theme.textTertiary))
                    .frame(width: 18, alignment: .leading)
                HomeTeamLogo(url: team.logo, size: 22)
                Text(team.teamName)
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(team.won)-\(team.lost)")
                    .font(Theme.font(13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 46, alignment: .trailing)
                Text(team.winRate)
                    .font(Theme.font(12).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, alignment: .trailing)
                Text(team.gb)
                    .font(Theme.font(12).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 32, alignment: .trailing)
                Text(team.streak)
                    .font(Theme.font(11))
                    .foregroundStyle(team.streak.contains("胜") ? Theme.red : Theme.textTertiary)
                    .frame(width: 42, alignment: .trailing)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(topicId == nil)
    }
}

/// 球员单项榜：每项显示前 10 名，选中时才取。
private struct LeaguePlayersView: View {
    @Environment(AppRouter.self) private var router
    let league: SportsLeague
    @State private var categories: [LeaguePlayerCategory] = []
    @State private var selected = 0
    @State private var top: [String: [LeaguePlayerLeader]] = [:]
    @State private var failed: Set<String> = []
    @State private var errorText: String?

    /// NBA、CBA 用虎扑，球员能点进球员页。
    private var usesHupu: Bool { league == .nba || league == .cba }

    private var source: String {
        if usesHupu { return "虎扑" }
        if league.dataID != nil { return "懂球帝" }
        switch league {
        case .lol, .lpl, .lck: return "LEGGENDS"
        case .pubg: return "PUBG 赛事中心"
        default: return "ESPN"
        }
    }

    var body: some View {
        Group {
            if categories.indices.contains(selected) {
                ScrollView {
                    VStack(spacing: 12) {
                        StatChips(names: categories.map(\.name), selected: $selected)
                        ranking(categories[selected])
                        Text("数据来源：" + source).font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                    }
                    .padding(14)
                }
                .hupuRefreshable { await load(force: true) }
            } else if let errorText {
                LeagueEmptyState(message: errorText) { await load(force: true) }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if categories.isEmpty { await load(force: false) } }
    }

    private func ranking(_ cat: LeaguePlayerCategory) -> some View {
        let players = top[cat.id] ?? cat.players
        let hasPhotos = players.contains { !$0.photo.isEmpty }
        return VStack(spacing: 0) {
            ForEach(Array(players.enumerated()), id: \.element.id) { idx, p in
                if idx > 0 { Divider().opacity(0.4).padding(.leading, 14) }
                Button {
                    guard !p.playerId.isEmpty else { return }
                    router.push(PlayerRoute(
                        playerId: p.playerId,
                        name: p.playerName,
                        league: league.id.uppercased(),
                        avatar: p.photo,
                        teamName: p.teamName
                    ))
                } label: {
                    HStack(spacing: 10) {
                        Text("\(p.rank)")
                            .font(Theme.font(14, weight: .bold).monospacedDigit())
                            .foregroundStyle(p.rank <= 3 ? Theme.red : Theme.textTertiary)
                            .frame(width: 24)

                        if hasPhotos { PlayerHeadshot(url: p.photo, size: 34) }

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
                .allowsHitTesting(!p.playerId.isEmpty) // 用 disabled 会把整行变灰
            }
            if top[cat.id] == nil {
                Group {
                    if failed.contains(cat.id) {
                        Button("加载失败，点此重试") { Task { await loadTop(cat) } }
                            .font(Theme.font(12)).foregroundStyle(Theme.red)
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            } else if players.isEmpty {
                Text("暂无数据").font(Theme.font(13)).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .task(id: cat) { await loadTop(cat) }
    }

    private func loadTop(_ cat: LeaguePlayerCategory, force: Bool = false) async {
        guard force || top[cat.id] == nil else { return }
        failed.remove(cat.id)
        do {
            if usesHupu {
                top[cat.id] = try await LeagueStatsService.shared.topPlayers(cat, forceRefresh: force)
            } else if cat.query.isEmpty {
                top[cat.id] = Array(cat.players.prefix(10))
            } else {
                top[cat.id] = try await LeagueFeeds.shared.ranking(cat.query, refresh: force)
            }
        } catch {
            if !Task.isCancelled { failed.insert(cat.id) }
        }
    }

    private func load(force: Bool) async {
        errorText = nil
        do {
            let fresh = usesHupu
                ? try await LeagueStatsService.shared.fetch(league: league.id, forceRefresh: force).playerCategories
                : try await LeagueFeeds.shared.players(for: league, refresh: force)
            guard !fresh.isEmpty else { throw LeagueError.unavailable }
            categories = fresh
            if !fresh.indices.contains(selected) { selected = 0 }
            if force {
                // 当前这项马上更新，其他单项下次选中再取。
                let current = fresh[selected]
                top = top.filter { $0.key == current.id }
                await loadTop(current, force: true)
            }
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
    }
}
