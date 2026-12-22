import SwiftUI
import Shared

/// 专区里的赛程和数据入口，只对应本专区的赛事。
struct ZoneLeagueLinks: View {
    @Environment(AppRouter.self) private var router
    let league: SportsLeague

    var body: some View {
        HStack(spacing: 0) {
            Text(league.label).font(Theme.font(14, weight: .bold))
                .foregroundStyle(Theme.textPrimary).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 4)
            link("赛程", icon: "calendar") { router.push(HomeScheduleRoute(league: league)) }
            Divider().frame(height: 14)
            link("数据", icon: "chart.bar.fill") { router.push(LeagueStatsRoute(league: league)) }
        }
        .padding(.leading, 14).padding(.trailing, 4)
        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 12))
    }

    private func link(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).foregroundStyle(Theme.red)
                Text(label).foregroundStyle(Theme.textPrimary)
            }
            .font(Theme.font(13, weight: .semibold)).fixedSize()
            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 单个赛事的赛程页，不含榜单，也不能切到别的赛事（要看其他赛事走「评分」页）。
struct HomeLeagueScheduleView: View {
    let league: SportsLeague
    @State private var choices = LeagueChoices()

    var body: some View {
        LeagueScheduleContent(league: league, choices: choices)
            .navigationTitle(league.label + " 赛程")
            .navigationBarTitleDisplayMode(.inline)
            .detailTabBarVisibility()
            .background(Theme.appBg)
    }
}

/// 仅在当前赛事页面内保留切换前选择的比赛日和轮次。
final class LeagueChoices {
    var rounds: [SportsLeague: LeagueRound] = [:]
    var days: [String: String] = [:]
}

struct LeagueScheduleContent: View {
    let league: SportsLeague
    let choices: LeagueChoices

    var body: some View {
        Group {
            if let tag = MatchTag.entries.first(where: { $0.businessId == league.id }) {
                HupuScheduleView(tag: tag, choices: choices)
            } else {
                LeagueFixturesView(league: league, choices: choices).splitColumnWidth()
            }
        }
        .id(league)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct LeagueFilters: View {
    let labels: [String]
    let index: Int
    let select: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(labels.indices, id: \.self) { i in
                        let active = i == index
                        Button { select(i) } label: {
                            Text(labels[i]).font(Theme.font(13, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? Theme.red : Theme.textSecondary)
                                .padding(.horizontal, 13).frame(height: 30)
                                .background(active ? Theme.red.opacity(0.1) : Theme.appBg, in: Capsule())
                                .padding(.vertical, 6).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(i)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 14)
            }
            .onChange(of: index, initial: true) { _, i in proxy.scrollTo(i, anchor: .center) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipped()
        .background(Theme.cardBg)
    }
}

struct LeaguePageControl: View {
    let titles: [String]
    let index: Int
    let resetTitle: String
    let reset: () -> Void
    let select: (Int) -> Void
    var chooseDay: ((Date) -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            arrow(-1)
            Spacer(minLength: 0)
            if let chooseDay, let day = MatchDateFormat.day.date(from: titles[index]) {
                DatePicker("比赛日期", selection: Binding(get: { day }, set: chooseDay), displayedComponents: .date)
                    .labelsHidden().environment(\.locale, Locale(identifier: "zh_CN"))
            } else {
                Menu {
                    Picker("选择赛程", selection: Binding(get: { index }, set: select)) {
                        ForEach(titles.indices, id: \.self) { i in Text(titles[i]).tag(i) }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(titles[index]).font(Theme.font(14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(Theme.textPrimary).frame(minHeight: 44)
                }
            }
            Spacer(minLength: 0)
            arrow(1)
            Button(action: reset) {
                Text(resetTitle).font(Theme.font(12, weight: .semibold)).fixedSize()
                    .foregroundStyle(Theme.red).padding(.horizontal, 10).frame(height: 26)
                    .background(Theme.red.opacity(0.09), in: Capsule()).frame(minHeight: 44)
            }.padding(.trailing, 12)
        }
        .tint(Theme.red)
        .background(Theme.cardBg)
    }

    private func arrow(_ amount: Int) -> some View {
        let next = index + amount
        return Button {
            if titles.indices.contains(next) { select(next) }
        } label: {
            Image(systemName: amount < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 13, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(!titles.indices.contains(next))
        .accessibilityLabel(amount < 0 ? "上一页" : "下一页")
    }
}

struct LeagueEmptyState: View {
    let message: String
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(message).font(Theme.font(14)).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            Button("重试") { Task { await retry() } }.foregroundStyle(Theme.red)
        }
        .padding().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private enum LeagueTables {
    static func load(_ league: SportsLeague, refresh: Bool) async throws -> Standings {
        switch league {
        case .cuba, .kog:
            let tag: MatchTag = league == .cuba ? .cuba : .kog
            let data = try await HupuScheduleStore.get(tag, refresh: refresh)
            let games = data.days.flatMap(\.matches).compactMap { match -> LeagueResults.Game? in
                guard match.isFinished, match.sides.count == 2 else { return nil }
                let a = match.sides[0], b = match.sides[1]
                guard let x = Int(a.score), let y = Int(b.score), x != y, !a.name.isEmpty, !b.name.isEmpty else { return nil }
                return LeagueResults.Game(stage: match.competition, year: String(match.matchDate.prefix(4)),
                                          a: .init(name: a.name, logo: a.logo, score: x),
                                          b: .init(name: b.name, logo: b.logo, score: y))
            }
            return try league == .cuba ? LeagueResults.college(games) : LeagueResults.kpl(games)
        default:
            return try await LeagueFeeds.shared.standings(for: league, refresh: refresh)
        }
    }
}

struct LeagueStandingsView: View {
    @Environment(AppRouter.self) private var router
    let league: SportsLeague
    @State private var standings: Standings?
    @State private var selected = 0
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            if let standings, standings.groups.indices.contains(selected) {
                let group = standings.groups[selected]
                if standings.groups.count > 1 {
                    LeagueFilters(labels: standings.groups.map(\.title), index: selected) { selected = $0 }
                }
                HStack {
                    if standings.groups.count == 1 { Text(group.title).foregroundStyle(Theme.textSecondary) }
                    Spacer(minLength: 0)
                    Text(standings.source).foregroundStyle(Theme.textTertiary)
                }
                .font(Theme.font(11)).padding(.horizontal, 14).padding(.vertical, 8)
                if let error { Text(error).font(Theme.font(12)).foregroundStyle(Theme.red) }
                GeometryReader { proxy in
                    let width = proxy.size.width
                    VStack(spacing: 0) {
                        StandingLine(columns: group.columns, width: width, row: nil, tennis: league == .tennis)
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(group.rows.indices, id: \.self) { i in
                                    let row = group.rows[i]
                                    let line = StandingLine(columns: group.columns, width: width, row: row, tennis: league == .tennis)
                                    if let team = row.teamID, let topicID = TeamZoneService.topicId(forTeamId: team) {
                                        Button { router.push(ZoneRoute(topicId: topicID, name: row.name)) } label: { line }
                                            .buttonStyle(.plain)
                                    } else {
                                        line
                                    }
                                    Divider().padding(.leading, 36).opacity(0.35)
                                }
                            }
                            .background(Theme.cardBg)
                        }
                        .id(selected)
                        .hupuRefreshable { await load(refresh: true) }
                    }
                }
            } else if let error {
                LeagueEmptyState(message: error) { await load(refresh: true) }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { if standings == nil { await load() } }
    }

    private func load(refresh: Bool = false) async {
        error = nil
        do {
            let result = try await LeagueTables.load(league, refresh: refresh)
            try Task.checkCancellation()
            if !result.groups.indices.contains(selected) { selected = 0 }
            standings = result
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

private struct StandingLine: View {
    let columns: [String]
    let width: CGFloat
    let row: StandingRow?
    let tennis: Bool

    private var compact: Bool { width < 355 }
    private var showGamesBelow: Bool { compact && columns.count >= 5 && columns.first == "赛" }

    private func columnWidth(_ column: String) -> CGFloat {
        let unit = min(1.45, max(0.80, width / 360))
        let base: CGFloat
        switch column {
        case "赛": base = 26
        case "胜/平/负", "胜/负/平", "赛区": base = 62
        case "胜/负", "胜率", "近况", "大场", "小局", "进/失", "比分", "场次", "胜负": base = 48
        case "战力分", "净胜局": base = 50
        default: base = columns.count <= 2 ? 58 : 36
        }
        return base * unit
    }

    var body: some View {
        HStack(spacing: 0) {
            let top = (Int(row?.rank ?? "") ?? 99) <= 3
            Text(row?.rank ?? "#").font(Theme.font(12, weight: .bold).monospacedDigit())
                .foregroundStyle(row != nil && top ? Theme.red : Theme.textTertiary)
                .frame(width: compact ? 25 : 32)
            HStack(spacing: 5) {
                if let row, !row.logo.isEmpty, !compact || columns.count <= 3 {
                    hupuLogo(row.logo, size: 20)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(row?.name ?? (tennis ? "球员" : "球队"))
                        .font(Theme.font(row == nil ? 11 : 13, weight: row == nil ? .medium : .semibold))
                        .foregroundStyle(row == nil ? Theme.textSecondary : Theme.textPrimary)
                        .lineLimit(2).minimumScaleFactor(0.82)
                    if showGamesBelow, let games = row?.values.first {
                        Text("\(games) 场").font(Theme.font(10)).foregroundStyle(Theme.textTertiary)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            ForEach(columns.indices, id: \.self) { i in
                if !showGamesBelow || i != 0 {
                    let key = columns[i]
                    let highlight = row != nil && ["积分", "总分", "战力分", "胜率"].contains(key)
                    Text(row?.values[i] ?? key)
                        .font(Theme.font(row == nil ? 11 : 12, weight: highlight ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(highlight ? Theme.red : row == nil ? Theme.textSecondary : Theme.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: columnWidth(key))
                }
            }
        }
        .padding(.trailing, 6)
        .frame(minHeight: row == nil ? 32 : 46)
        .background(Theme.cardBg)
        .contentShape(Rectangle())
    }
}
