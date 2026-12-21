import SwiftUI

/// 虎扑暂未提供比赛 ID 的赛程仅显示对阵、状态和比分。
struct LeagueFixturesView: View {
    let league: SportsLeague
    let choices: LeagueChoices
    @State private var page: LeagueFixtures?
    @State private var requested: LeagueRound?
    @State private var loading = true
    @State private var error: String?
    @State private var position: String?
    @State private var pendingDate: String?

    init(league: SportsLeague, choices: LeagueChoices) {
        self.league = league
        self.choices = choices
        _requested = State(initialValue: choices.rounds[league])
    }

    private var source: String { league.usesESPN ? "ESPN" : "懂球帝" }

    var body: some View {
        VStack(spacing: 0) {
            if let page, let index = page.rounds.firstIndex(of: page.current) {
                if page.rounds.count > 1 {
                    LeaguePageControl(
                        titles: page.rounds.map(\.name), index: index,
                        resetTitle: league.usesESPN ? "最近" : "当前轮",
                        reset: {
                            if requested == nil { Task { await load() } } else { requested = nil }
                        },
                        select: { requested = page.rounds[$0] },
                        chooseDay: league.usesDailyScoreboard ? { requested = AmericanLeagues.gameDay($0, league: league) } : nil
                    ).disabled(loading)
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error {
                    LeagueEmptyState(message: error) { await load() }
                } else if page.matches.isEmpty {
                    LeagueEmptyState(message: "当前日期或轮次暂无比赛") { await load() }
                } else {
                    list(page)
                }
            } else if let error {
                LeagueEmptyState(message: error) { await load() }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: requested) { await load() }
    }

    private func list(_ page: LeagueFixtures) -> some View {
        let groups = Dictionary(grouping: page.matches) { MatchDateFormat.day.string(from: $0.date) }
        let dates = groups.keys.sorted()
        return VStack(spacing: 0) {
            if dates.count > 1, page.rounds.count == 1 || dates.count > 7 {
                let index = dates.firstIndex(of: position ?? "") ?? 0
                LeaguePageControl(titles: dates, index: index, resetTitle: "最近", reset: {
                    choices.days[league.id] = nil
                    position = nearestDay(page)
                }, select: {
                    choices.days[league.id] = dates[$0]
                    position = dates[$0]
                })
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(dates, id: \.self) { day in
                        VStack(spacing: 0) {
                            HStack {
                                Text(day == MatchDayPick.todayString() ? "今天  \(day)" : day)
                                    .font(Theme.font(13, weight: .semibold)).foregroundStyle(Theme.textSecondary)
                                Spacer()
                                Text("\(source) · 本地时间").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            ForEach(groups[day] ?? []) { match in
                                FixtureRow(match: match)
                                Divider().opacity(0.35)
                            }
                        }
                        .id(day)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $position, anchor: .top)
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height > 0 } action: { _, ready in
                if ready, let pendingDate {
                    position = pendingDate
                    self.pendingDate = nil
                }
            }
            .id(page.current)
            .hupuRefreshable { await load(keepPosition: true) }
        }
    }

    private func nearestDay(_ value: LeagueFixtures) -> String? {
        let today = Calendar.current.startOfDay(for: .now)
        let match = value.matches.first(where: { $0.date >= today }) ?? value.matches.last
        return match.map { MatchDateFormat.day.string(from: $0.date) }
    }

    private func load(keepPosition: Bool = false) async {
        if !keepPosition { loading = true }
        error = nil
        let target = requested
        do {
            let fresh = try await LeagueFeeds.shared.schedule(league: league, round: target)
            guard !Task.isCancelled, requested == target else { return }
            page = fresh
            choices.rounds[league] = target
            if !keepPosition || position == nil {
                let dates = Set(fresh.matches.map { MatchDateFormat.day.string(from: $0.date) })
                position = nil
                if let saved = choices.days[league.id], dates.contains(saved) {
                    pendingDate = saved
                } else {
                    pendingDate = fresh.rounds.count == 1 || dates.count > 7 ? nearestDay(fresh) : dates.min()
                }
            }
        } catch {
            guard !Task.isCancelled, requested == target else { return }
            self.error = error.localizedDescription
        }
        loading = false
    }
}

private struct FixtureRow: View {
    let match: LeagueFixture

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 6) {
                Text(match.timeKnown ? Self.time.string(from: match.date) : "待定")
                    .font(Theme.font(14, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.textPrimary)
                Text(match.state).font(Theme.font(11))
                    .foregroundStyle(match.state == "进行中" ? Theme.red : Theme.textSecondary)
            }
            .frame(width: 50)
            Divider().frame(height: 36)
            VStack(spacing: 10) {
                team(match.home, logo: match.homeLogo, score: match.homeScore)
                team(match.away, logo: match.awayLogo, score: match.awayScore)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 14)
        .background(Theme.cardBg)
    }

    private func team(_ name: String, logo: String, score: String) -> some View {
        HStack(spacing: 8) {
            hupuLogo(logo, size: 21)
            Text(name.isEmpty ? "待定" : name).font(Theme.font(14, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.75)
            Spacer()
            Text(score.isEmpty ? "–" : score).font(Theme.font(16, weight: .bold).monospacedDigit())
        }.foregroundStyle(Theme.textPrimary)
    }
}
