//
//  ScoreView.swift
//  HupuX
//
//  评分：赛程与赛事榜单→ 整场评分榜 → 单个条目（五星打分 / 评论 / 回复 / 点亮）。
//  对齐安卓 ScoreScreen / ScoreDetailScreen / ScoreItemScreen，数据走 matchScraper。
//

import SwiftUI
import Shared

enum ScoreRoute: Hashable {
    case match(MatchRoutePayload)                // 完整比赛详情页（记分牌 / BoxScore / 球队统计 / 分组球员评分 / 战报）
    case board(bizType: String, bizNo: String)   // 整场评分榜（赛程给的是条目级业务键）
    case item(bizType: String, bizNo: String)    // 单个球员 / 教练 / 裁判
}

// MARK: - 赛程

struct ScoreView: View {
    @Environment(AppRouter.self) private var router
    @State private var tabSettings = ScoreTabSettings.shared
    @State private var tag: SportsLeague = ScoreTabSettings.shared.visibleTags.first ?? .nba
    @State private var choices = LeagueChoices()

    private var visibleTags: [SportsLeague] { tabSettings.visibleTags }

    var body: some View {
        AdaptiveTab(tab: .score, prompt: "选择一场比赛", symbol: "star") { layout in
            let detailOpen = layout == .split && router.hasDetail(.score)
            VStack(spacing: 0) {
                RedTitleBar("评分", safeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)) {
                    // 这里只放赛程和评分，当前赛事的榜单、球员单项在「数据」页。
                    Button { router.show(LeagueStatsRoute(league: tag)) } label: {
                        Label("数据", systemImage: "chart.bar.fill")
                            .font(Theme.font(13, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tag.label + "数据")
                    if layout == .compact {
                        Button { router.show(SettingsRoute()) } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("自定义分区")
                    }
                }
                .splitColumnWidth()
                if layout == .compact { tagBar }
                LeagueScheduleContent(league: tag, choices: choices)
            }
            .background(Theme.appBg)
        } sidebar: { expanded in
            ForEach(visibleTags, id: \.self) { section in
                SidebarRow(title: section.label, expanded: expanded, selected: section == tag) {
                    tag = section
                } iconView: {
                    ScoreTagIcon(tag: section)
                }
            }
            Rectangle()
                .fill(.white.opacity(0.22))
                .frame(height: 0.5)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            SidebarRow(title: "自定义", icon: "slider.horizontal.3", expanded: expanded) {
                router.show(SettingsRoute())
            }
        }
        .onChange(of: visibleTags) { _, updated in
            if !updated.contains(tag), let first = updated.first {
                tag = first
            }
        }
        .task {
            if !visibleTags.contains(tag), let first = visibleTags.first {
                tag = first
            }
        }
    }

    // 外屏横向滚动分区条（与侧栏共享同一套自定义显示与顺序）
    private var tagBar: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 1)
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 0) {
                            ForEach(visibleTags, id: \.self) { t in
                                let sel = t == tag
                                VStack(spacing: 5) {
                                    HStack(spacing: 4) {
                                        ScoreTagIcon(tag: t, size: 13)
                                        Text(t.label)
                                            .font(Theme.font(15, weight: sel ? .bold : .regular))
                                    }
                                    .foregroundStyle(sel ? Theme.red : Theme.textSecondary)
                                    Capsule().fill(sel ? Theme.red : .clear).frame(width: 20, height: 3)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .contentShape(Rectangle())
                                .onTapGesture { tag = t }
                                .id(t)
                            }
                        }
                        .padding(.horizontal, 8)
                    }
                    .onChange(of: tag, initial: true) { _, value in proxy.scrollTo(value, anchor: .center) }
                }
                Divider().frame(height: 18)
                Menu {
                    ForEach(["篮球", "足球", "电竞", "网球", "橄榄球", "棒球"], id: \.self) { category in
                        let choices = visibleTags.filter { $0.sportCategory == category }
                        if !choices.isEmpty {
                            Menu(category) {
                                ForEach(choices) { league in
                                    Button(league.label) { tag = league }
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down").font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.textPrimary).frame(width: 40, height: 44)
                }
                .accessibilityLabel("选择赛事")
            }
            .frame(height: 44)
            .clipped()
        }
        .background(Theme.cardBg)
        .overlay(alignment: .bottom) { Divider() }
    }

}

@MainActor
enum HupuScheduleStore {
    private static var cache: [MatchTag: (Date, MatchSchedule)] = [:]

    static func get(_ tag: MatchTag, refresh: Bool) async throws -> MatchSchedule {
        if !refresh, let (stamp, data) = cache[tag], Date().timeIntervalSince(stamp) < 90 {
            return data
        }
        let schedule = try await Deps.shared.matchScraper.fetchSchedule(tag: tag)
        try Task.checkCancellation()
        if !schedule.days.isEmpty { cache[tag] = (.now, schedule) }
        return schedule
    }
}

struct HupuScheduleView: View {
    let tag: MatchTag
    let choices: LeagueChoices
    @State private var schedule: MatchSchedule?
    @State private var schedulePosition: String?
    @State private var pendingDay: String?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        content.task { if schedule == nil { await load() } }
    }

    @ViewBuilder private var content: some View {
        if let schedule {
            if schedule.days.isEmpty {
                LeagueEmptyState(message: "暂无赛程") { await load(refresh: true) }
            } else {
                VStack(spacing: 0) {
                    dateControl(schedule).splitColumnWidth()
                    scheduleList(schedule)
                }
            }
        } else if loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                Text(errorText ?? "加载失败").font(Theme.font(14)).foregroundStyle(Theme.red)
                Button("重试") { Task { await load(refresh: true) } }.foregroundStyle(Theme.red)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func dateControl(_ schedule: MatchSchedule) -> some View {
        let days = schedule.days
        let index = days.firstIndex { day in
            day.date == schedulePosition || day.matches.contains { "match-" + $0.matchId == schedulePosition }
        } ?? 0
        let hasToday = MatchDayPick.todayIndex(days) != nil
        return LeaguePageControl(
            titles: days.map { $0.label.isEmpty ? $0.date : $0.label }, index: index,
            resetTitle: hasToday ? "今天" : "最近", reset: {
                choices.days[tag.businessId] = nil
                schedulePosition = anchorDay(schedule)
            },
            select: {
                let day = days[$0].date
                choices.days[tag.businessId] = day
                schedulePosition = day
            }
        )
    }

    private func scheduleList(_ schedule: MatchSchedule) -> some View {
        ScrollView {
            // 日期标题各占一整行，比赛卡片在它下面排两列（打开比赛时排成一列，见 SplitCardGrid）。
            SplitCardGrid(
                items: schedule.days.flatMap { day in [ScheduleEntry.day(day)] + day.matches.map(ScheduleEntry.match) },
                id: { _, entry in entry.id },
                spacing: 8,
                inset: 0,
                route: { entry in
                    if case .match(let match) = entry { ScoreRoute.match(MatchRoutePayload(match: match)).appRoute } else { nil }
                },
                spansRow: { entry in
                    if case .day = entry { true } else { false }
                },
                scrollTo: schedulePosition
            ) { _, entry in
                switch entry {
                case .day(let day):
                    Text(day.label.isEmpty ? day.date : day.label)
                        .font(Theme.font(13, weight: .bold))
                        .foregroundStyle(day.isToday ? Theme.red : Theme.textSecondary)
                        .padding(.horizontal, 20).padding(.top, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .match(let match):
                    TabRouteLink(value: ScoreRoute.match(MatchRoutePayload(match: match))) {
                        MatchCard(match: match)
                    }
                }
            }
            .padding(.vertical, 12)
            .splitCardScrollContent()
        }
        .scrollPosition(id: $schedulePosition, anchor: .top)
        // 先等懒加载列表取得实际可视尺寸。首帧用预估卡片高度定位，长赛程会偏移数场。
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentSize.height > 0 && geometry.containerSize.height > 0
        } action: { _, ready in
            guard ready, let day = pendingDay else { return }
            pendingDay = nil
            schedulePosition = day
        }
        .hupuRefreshable { await load(refresh: true) }
        .id(tag)
    }

    private enum ScheduleEntry {
        case day(MatchDay)
        case match(MatchItem)

        /// A day is its date (what `schedulePosition` holds); a match is its id.
        var id: String {
            switch self {
            case .day(let day): day.date
            case .match(let match): "match-" + match.matchId
            }
        }
    }

    /// 虎扑给的锚点那场比赛所在的日期；没给时退回第一个「今天」
    private func anchorDay(_ s: MatchSchedule) -> String? {
        // 当天有比赛就停在当天（0 点一过就换）
        if let idx = MatchDayPick.todayIndex(s.days) { return s.days[idx].date }
        if !s.anchorMatchId.isEmpty && s.anchorMatchId != "0",
           let d = s.days.first(where: { $0.matches.contains { $0.matchId == s.anchorMatchId } }) {
            return d.date
        }
        return s.days.first(where: { $0.date >= MatchDayPick.todayString() })?.date ?? s.days.last?.date
    }

    private func load(refresh: Bool = false) async {
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            let fresh = try await HupuScheduleStore.get(tag, refresh: refresh)
            try Task.checkCancellation()
            schedule = fresh
            if schedulePosition == nil {
                let saved = choices.days[tag.businessId]
                pendingDay = fresh.days.first(where: { $0.date == saved })?.date ?? anchorDay(fresh)
            }
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
    }
}

private struct MatchCard: View {
    let match: MatchItem

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var maxScore: Int? { match.sides.compactMap { Int($0.score) }.max() }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(match.competition).font(Theme.font(12)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                Spacer()
                if match.isLive {
                    HStack(spacing: 4) {
                        Circle().fill(Theme.red).frame(width: 6, height: 6)
                        Text(LiveMatchClockStore.shared.displayText(for: match.matchId, fallback: match.statusDesc))
                    }
                    .font(Theme.font(12, weight: .bold).monospacedDigit())
                    .foregroundStyle(Theme.red)
                    .task(id: "\(match.matchId)|\(match.status)|\(match.statusDesc)") {
                        LiveMatchClockStore.shared.ensureClock(
                            matchId: match.matchId,
                            currentStatusDesc: match.statusDesc,
                            isBasketball: match.isBasketball
                        )
                    }
                } else {
                    let time = match.startTimeMillis > 0
                        ? Self.timeFmt.string(from: Date(timeIntervalSince1970: Double(match.startTimeMillis) / 1000)) : "时间待定"
                    Text(match.isFinished ? "\(time)  \(match.statusDesc)" : time)
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(match.isFinished ? Theme.textTertiary : Theme.red)
                }
            }
            .padding(.bottom, 10)

            ForEach(Array(match.sides.filter { !$0.name.isEmpty }.enumerated()), id: \.offset) { _, side in
                let isWinner = match.isFinished && match.sides.count == 2 && Int(side.score) != nil && Int(side.score) == maxScore
                HStack(spacing: 10) {
                    logo(side.logo, size: 24)
                    Text(side.name)
                        .font(Theme.font(15, weight: isWinner ? .bold : .regular))
                        .foregroundStyle(Theme.textPrimary).lineLimit(1)
                    Spacer()
                    if !side.seriesScore.isEmpty {
                        Text(side.seriesScore).font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                    }
                    Text(side.score.isEmpty ? "-" : side.score)
                        .font(Theme.font(17, weight: isWinner ? .bold : .regular))
                        .foregroundStyle(isWinner ? Theme.textPrimary : Theme.textSecondary)
                }
                .padding(.vertical, 4)
            }

            // 当场最高分摘要 / 入口提示
            if match.hasScore && !match.topScoreName.isEmpty {
                Divider().padding(.vertical, 10)
                HStack(spacing: 8) {
                    logo(match.topScoreLogo, size: 28, fill: true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(match.topScoreName).font(Theme.font(13, weight: .medium)).foregroundStyle(Theme.textPrimary)
                            Text(match.topScoreNum).font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.hot)
                        }
                        if !match.topScoreComment.isEmpty {
                            Text(match.topScoreComment).font(Theme.font(12)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(match.scoreCountText).font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                }
            } else if match.isBasketball || match.isFootball {
                Divider().padding(.vertical, 8)
                HStack(spacing: 6) {
                    Text(match.isFinished ? "查看技术统计与球员评分" : match.isLive ? "查看实时数据与评分" : "查看比赛前瞻与阵容")
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(16)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }
}

// MARK: - 整场评分榜

struct ScoreBoardView: View {
    let bizType: String
    let bizNo: String

    @State private var board: MatchScoreBoard?
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let board, !board.items.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if !board.raterText.isEmpty {
                            Text(board.raterText).font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                                .padding(.horizontal, 20)
                        }
                        ForEach(Array(board.items.enumerated()), id: \.offset) { _, item in
                            if item.bizNo.isEmpty {
                                ScoredItemRow(item: item)
                            } else {
                                NavigationLink(value: ScoreRoute.item(bizType: item.bizType, bizNo: item.bizNo).appRoute) {
                                    ScoredItemRow(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text("点击条目可打分与评论").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 20).padding(.vertical, 8)
                    }
                    .padding(.vertical, 12)
                    .readableDetail()
                }
            } else if board != nil {
                placeholder("这场比赛还没有评分")
            } else {
                VStack(spacing: 12) {
                    Text(errorText ?? "加载失败").font(Theme.font(14)).foregroundStyle(Theme.red)
                    Button("重试") { Task { await load() } }.foregroundStyle(Theme.red)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.appBg)
        .navigationTitle(board.map { $0.title.isEmpty ? "评分" : $0.title } ?? "评分")
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .task { if board == nil { await load() } }
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            board = try await Deps.shared.matchScraper.fetchScoreBoard(itemBizType: bizType, itemBizNo: bizNo)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

private struct ScoredItemRow: View {
    let item: ScoredItem

    var body: some View {
        HStack(spacing: 12) {
            avatarWithTeam(item.avatar, team: item.teamLogo, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.name).font(Theme.font(15, weight: .medium)).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    if !item.label.isEmpty { labelTag(item.label) }
                }
                if !item.stats.isEmpty {
                    Text(item.stats).font(Theme.font(12)).foregroundStyle(Theme.textSecondary)
                }
                Text(item.commentCount > 0 ? "\(item.scoreCount) 人评分 · \(item.commentCount) 条评论" : "\(item.scoreCount) 人评分")
                    .font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 10)
            Text(String(format: "%.1f", item.score))
                .font(Theme.font(22, weight: .bold))
                .foregroundStyle(scoreColor(item.score))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    /// 9.0 及以上高亮，6 分以下用次要色，避免满屏红字
    private func scoreColor(_ s: Double) -> Color {
        s >= 9 ? Theme.hot : s >= 6 ? Theme.textPrimary : Theme.textSecondary
    }
}

// MARK: - 单个条目：打分 / 评论

struct ScoreItemView: View {
    let bizType: String
    let bizNo: String

    @State private var detail: ScoreItemDetail?
    @State private var loading = true
    @State private var errorText: String?

    @State private var comments: [ScoreComment] = []
    @State private var cursor: Int64 = 0
    @State private var hasMore = false
    @State private var totalComments: Int64 = 0
    @State private var loadingMore = false
    /// 评论排序：热度（默认，先放点亮最多的一组，再接按时间的）或最新
    @AppStorage("score.commentSort.hot") private var sortByHot = true
    @State private var commentsGeneration = 0

    @State private var submitting = false
    @State private var showRating = false
    @State private var replyTo: ScoreComment?          // nil = 发新评论
    @State private var draft = ""                      // 失败不清空、成功才清空
    @State private var toast: String?
    @FocusState private var inputFocused: Bool

    private var scraper: HupuMatchScraper { Deps.shared.matchScraper }

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let detail {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        header(detail)
                        HStack(spacing: 6) {
                            Text(totalComments > 0 ? "评论 \(totalComments)" : "评论")
                                .font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.textPrimary)
                            Spacer()
                            sortChip("热度", hot: true)
                            sortChip("最新", hot: false)
                        }
                        .padding(.horizontal, 20).padding(.top, 8)
                        if comments.isEmpty && !loadingMore {
                            Text("还没有评论，来说两句").font(Theme.font(13)).foregroundStyle(Theme.textTertiary)
                                .padding(.horizontal, 20).padding(.vertical, 20)
                        }
                        ForEach(Array(comments.enumerated()), id: \.element.commentId) { idx, c in
                            ScoreCommentRow(comment: c,
                                            onReply: { replyTo = c; inputFocused = true },
                                            onLight: { Task { await toggleLight(c) } })
                                .onAppear { if idx >= comments.count - 3 { Task { await loadComments(reset: false) } } }
                        }
                        if loadingMore { ProgressView().frame(maxWidth: .infinity).padding() }
                    }
                    .padding(.vertical, 12)
                    .readableDetail()
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) { inputBar.readableDetail() }
            } else {
                VStack(spacing: 12) {
                    Text(errorText ?? "加载失败").font(Theme.font(14)).foregroundStyle(Theme.red)
                    Button("重试") { Task { await load() } }.foregroundStyle(Theme.red)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.appBg)
        .navigationTitle(detail?.name ?? "评分")
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .overlay(alignment: .center) {
            if let toast {
                Text(toast)
                    .font(Theme.font(14)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.black.opacity(0.75)).clipShape(Capsule())
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $showRating) {
            RatingSheet(myScore: Int(detail?.myScore ?? 0), submitting: submitting,
                        onPick: { stars in showRating = false; Task { await submitScore(stars) } },
                        onCancelScore: { showRating = false; Task { await cancelScore() } })
                .presentationDetents([.height(280)])
        }
        .task { if detail == nil { await load() } }
    }

    // MARK: 头部

    private func header(_ d: ScoreItemDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                avatarWithTeam(d.avatar, team: d.teamLogo, size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(d.name).font(Theme.font(18, weight: .bold)).foregroundStyle(Theme.textPrimary)
                        if !d.label.isEmpty { labelTag(d.label) }
                    }
                    if !d.stats.isEmpty {
                        Text(d.stats).font(Theme.font(13)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 10)
                VStack(spacing: 0) {
                    Text(String(format: "%.1f", d.scoreAvg)).font(Theme.font(26, weight: .bold)).foregroundStyle(Theme.hot)
                    Text("\(d.scoreCount) 人").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                }
            }
            Divider().padding(.vertical, 12)
            HStack {
                Text(d.myScore > 0 ? "我打了 \(d.myScore) 分" : "还没打分")
                    .font(Theme.font(14))
                    .foregroundStyle(d.myScore > 0 ? Theme.textPrimary : Theme.textSecondary)
                Spacer()
                if d.canScore {
                    Button { if requireLogin() { showRating = true } } label: {
                        Text(d.myScore > 0 ? "修改评分" : "打分")
                            .font(Theme.font(13, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).padding(.vertical, 7)
                            .background(Theme.red).clipShape(Capsule())
                    }
                    .disabled(submitting)
                } else {
                    Text("该对象暂不可评分").font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .padding(16)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .padding(.horizontal, 16)
    }

    // MARK: 输入栏

    private var inputBar: some View {
        VStack(spacing: 0) {
            Divider()
            if let replyTo {
                HStack {
                    Text("回复 \(replyTo.userName)").font(Theme.font(12)).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button("取消") { self.replyTo = nil }.font(Theme.font(12)).foregroundStyle(Theme.red)
                }
                .padding(.horizontal, 16).padding(.top, 6)
            }
            HStack(spacing: 8) {
                TextField("说点什么…", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .font(Theme.font(14))
                    .focused($inputFocused)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.appBg)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .disabled(submitting)
                let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                Button("发送") { Task { await publish() } }
                    .font(Theme.font(15, weight: .bold))
                    .foregroundStyle(empty ? Theme.textTertiary : Theme.red)
                    .disabled(empty || submitting)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Theme.cardBg)
    }

    // MARK: 数据

    private func load() async {
        loading = true
        errorText = nil
        do {
            detail = try await scraper.fetchItemDetail(bizType: bizType, bizNo: bizNo)
            loading = false
            await loadComments(reset: true)
        } catch {
            errorText = error.localizedDescription
            loading = false
        }
    }

    private func sortChip(_ title: String, hot: Bool) -> some View {
        let selected = sortByHot == hot
        return Button {
            guard !selected else { return }
            sortByHot = hot
            Task { await loadComments(reset: true) }
        } label: {
            Text(title)
                .font(Theme.font(12, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? .white : Theme.textSecondary)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(selected ? Theme.red : Theme.cardBg, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func loadComments(reset: Bool) async {
        guard reset || (!loadingMore && hasMore) else { return }
        if reset { commentsGeneration += 1 }
        let generation = commentsGeneration
        loadingMore = true
        // 热度：先放点亮最多的一组，后面接按时间的（去掉重复的）
        var hottest: [ScoreComment] = []
        if reset && sortByHot {
            hottest = (try? await scraper.fetchHottestComments(bizType: bizType, bizNo: bizNo)) ?? []
        }
        let page = try? await scraper.fetchComments(bizType: bizType, bizNo: bizNo,
                                                    cursor: reset ? 0 : cursor, earliest: false)
        // 换了排序（重新加载）后，旧的那次请求的结果不要了
        guard generation == commentsGeneration else { return }
        if let page {
            if reset {
                let top = Set(hottest.map(\.commentId))
                comments = hottest + page.comments.filter { !top.contains($0.commentId) }
            } else {
                let existing = Set(comments.map(\.commentId))
                comments += page.comments.filter { !existing.contains($0.commentId) }
            }
            cursor = page.cursor
            hasMore = page.hasMore
            totalComments = page.totalCount
        }
        loadingMore = false
    }

    /// 五星制，接口要 10 分制，所以乘 2
    private func submitScore(_ stars: Int) async {
        submitting = true
        let err = try? await scraper.saveScore(bizType: bizType, bizNo: bizNo, score: Int32(stars * 2))
        await finishWrite(err ?? nil, ok: "已打 \(stars * 2) 分")
    }

    private func cancelScore() async {
        guard requireLogin() else { return }
        submitting = true
        let err = try? await scraper.deleteScore(bizType: bizType, bizNo: bizNo)
        await finishWrite(err ?? nil, ok: "已取消评分")
    }

    /// 发布失败时保留输入内容，避免白打一遍
    private func publish() async {
        let content = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, requireLogin() else { return }
        submitting = true
        let err = try? await scraper.publishComment(
            bizType: bizType, bizNo: bizNo, content: content,
            parentCommentId: replyTo?.commentId ?? "", subjectId: replyTo?.subjectId ?? "")
        if err ?? nil == nil {
            draft = ""
            replyTo = nil
            inputFocused = false
        }
        await finishWrite(err ?? nil, ok: "已发布")
    }

    /// 乐观更新，失败再回滚
    private func toggleLight(_ c: ScoreComment) async {
        guard requireLogin() else { return }
        let on = !c.hasLight
        replaceComment(c.commentId) { $0.doCopy(hasLight: on, lightCount: max(0, $0.lightCount + (on ? 1 : -1))) }
        let err = try? await scraper.lightComment(subjectId: c.subjectId, commentId: c.commentId, on: on)
        if let err = err ?? nil {
            replaceComment(c.commentId) { $0.doCopy(hasLight: c.hasLight, lightCount: c.lightCount) }
            showToast(err)
        }
    }

    private func replaceComment(_ id: String, _ transform: (ScoreComment) -> ScoreComment) {
        if let i = comments.firstIndex(where: { $0.commentId == id }) { comments[i] = transform(comments[i]) }
    }

    /// 写操作收尾：刷新详情与评论，让服务端结果成为唯一真相
    private func finishWrite(_ err: String?, ok: String) async {
        submitting = false
        showToast(err ?? ok)
        guard err == nil else { return }
        if let d = try? await scraper.fetchItemDetail(bizType: bizType, bizNo: bizNo) { detail = d }
        await loadComments(reset: true)
    }

    private func requireLogin() -> Bool {
        if Deps.shared.cookieStorage.isLoggedIn { return true }
        showToast("请先在「我的」页登录")
        return false
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation { if toast == text { toast = nil } }
        }
    }
}

private extension ScoreComment {
    /// Kotlin data class 的 copy 在 Swift 里要全参数，这里只改点亮相关两项
    func doCopy(hasLight: Bool, lightCount: Int64) -> ScoreComment {
        ScoreComment(commentId: commentId, userName: userName, userHead: userHead, userId: userId,
                     content: content, images: images, score: score, lightCount: lightCount, date: date,
                     ipLocation: ipLocation, subCommentCount: subCommentCount, parentCommentId: parentCommentId,
                     subjectId: subjectId, hasLight: hasLight)
    }
}

private struct ScoreCommentRow: View {
    let comment: ScoreComment
    let onReply: () -> Void
    let onLight: () -> Void
    @State private var viewerImage: ViewerImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                logo(comment.userHead, size: 28, fill: true)
                Text(comment.userName).font(Theme.font(13, weight: .medium)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                Spacer()
                if comment.score > 0 { labelTag("打了 \(comment.score) 分") }
            }
            Text(comment.content).font(Theme.font(15)).foregroundStyle(Theme.textPrimary)
                .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(comment.images.enumerated()), id: \.offset) { _, url in
                AsyncImage(url: URL(string: url)) { phase in
                    if case .success(let img) = phase { img.resizable().scaledToFit() } else { Theme.placeholder.frame(height: 120) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .onTapGesture { viewerImage = ViewerImage(url) }
            }
            HStack {
                Text(metaLine).font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                Spacer()
                // 点亮沿用帖子页的「👍 数字」样式，点亮后变红
                Button(action: onLight) {
                    Text(comment.lightCount > 0 ? "👍 \(comment.lightCount)" : "👍")
                        .font(Theme.font(12))
                        .foregroundStyle(comment.hasLight ? Theme.red : Theme.textTertiary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onReply)
        .padding(.horizontal, 16)
        .fullScreenCover(item: $viewerImage) { ImageViewer(url: $0.url) }
    }

    private var metaLine: String {
        var s = comment.date
        if !comment.ipLocation.isEmpty { s += " · \(comment.ipLocation)" }
        if comment.subCommentCount > 0 { s += " · \(comment.subCommentCount) 回复" }
        return s
    }
}

/// 打分面板：五星制，每星 2 分
private struct RatingSheet: View {
    /// 当前分数，10 分制；0 表示未打分
    let myScore: Int
    let submitting: Bool
    let onPick: (Int) -> Void
    let onCancelScore: () -> Void

    @State private var picked = 0

    var body: some View {
        UnifiedBackSheet(hasDraft: picked != myScore / 2, isBusy: submitting) { close in
            VStack(spacing: 14) {
                Text("给 TA 打分").font(Theme.font(17, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text(myScore > 0 ? "当前 \(myScore) 分，可修改或取消" : "五星制，每星 2 分")
                    .font(Theme.font(13)).foregroundStyle(Theme.textSecondary)
                HStack(spacing: 10) {
                    ForEach(1...5, id: \.self) { i in
                        Image(systemName: i <= picked ? "star.fill" : "star")
                            .font(.system(size: 32))
                            .foregroundStyle(i <= picked ? Theme.hot : Theme.textTertiary)
                            .onTapGesture { picked = i }
                    }
                }
                Text(picked > 0 ? "\(picked * 2) 分" : " ")
                    .font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.hot)
                HStack(spacing: 24) {
                    if myScore > 0 {
                        Button("取消评分", action: onCancelScore).foregroundStyle(Theme.textSecondary)
                    }
                    Button("关闭", action: close).foregroundStyle(Theme.textSecondary)
                    Button("确定") { onPick(picked) }
                        .fontWeight(.bold).foregroundStyle(picked > 0 ? Theme.red : Theme.textTertiary)
                        .disabled(picked == 0)
                }
                .font(Theme.font(15))
                .disabled(submitting)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.cardBg)
        }
        .onAppear { picked = myScore / 2 }
    }
}

// MARK: - 首页「今日比分」横条
// 数据来自虎扑首页内联的 cardDataList，联赛覆盖比赛程接口全；点击时反查赛程 matchId 打开完整比赛详情页。

struct TodayScoreStrip: View {
    let matches: [HomeMatch]
    var resolvingKey: String? = nil
    var onSelect: ((HomeMatch) -> Void)? = nil

    static func matchKey(_ m: HomeMatch) -> String {
        "\(m.matchTime)|\(m.homeName)|\(m.awayName)"
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(matches.enumerated()), id: \.offset) { _, m in
                    let key = Self.matchKey(m)
                    let busy = resolvingKey == key
                    Button {
                        onSelect?(m)
                    } label: {
                        chip(m, loading: busy)
                    }
                    .buttonStyle(.plain)
                    .disabled(resolvingKey != nil)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 2)
        }
        .clipped()
    }

    private func chip(_ m: HomeMatch, loading: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(m.leagueType).font(Theme.font(10)).foregroundStyle(Theme.textTertiary).lineLimit(1)
                Spacer(minLength: 0)
                if loading {
                    ProgressView().scaleEffect(0.6).frame(width: 12, height: 12)
                } else {
                    Text(m.hasScore ? m.status : timeText(m.desc))
                        .font(Theme.font(10))
                        .foregroundStyle(m.hasScore ? Theme.textTertiary : Theme.red)
                }
            }
            .padding(.bottom, 2)
            teamLine(m.homeLogo, m.homeName, m.homeScore)
            teamLine(m.awayLogo, m.awayName, m.awayScore)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(width: 150)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
    }

    /// "11月1号 19:35" → "19:35"
    private func timeText(_ desc: String) -> String {
        guard let r = desc.range(of: "号 ") else { return desc }
        return String(desc[r.upperBound...])
    }

    private func teamLine(_ logoUrl: String, _ name: String, _ score: String) -> some View {
        HStack(spacing: 6) {
            logo(logoUrl, size: 16)
            Text(name).font(Theme.font(12)).foregroundStyle(Theme.textPrimary).lineLimit(1)
            Spacer(minLength: 4)
            Text(score.isEmpty ? "-" : score).font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.textPrimary)
        }
    }
}

// MARK: - 复用

private func placeholder(_ text: String) -> some View {
    Text(text).font(Theme.font(14)).foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}

/// 队徽默认 fit，头像 fill；自动将虎扑返回的 http:// 升级为 https:// 以通过 iOS ATS，
/// 并去除虎扑球员头像附带的窄竖 OSS 裁切参数（crop,w_65），避免圆形头像被额外放大削顶。
func hupuLogo(_ url: String, size: CGFloat, fill: Bool = false) -> some View {
    let resolved: String = {
        if fill && url.contains("hoopchina.com.cn") && (url.contains("crop,w_") || url.contains("/all-backend/")) {
            return PlayerProfileData.circleAvatarURL(url)
        }
        return url.hasPrefix("http://") ? "https://" + url.dropFirst(7) : url
    }()
    return AsyncImage(url: URL(string: resolved)) { phase in
        if case .success(let img) = phase {
            if fill { img.resizable().scaledToFill() } else { img.resizable().scaledToFit() }
        } else {
            Theme.placeholder
        }
    }
    .frame(width: size, height: size, alignment: fill ? .top : .center)
    .clipShape(Circle())
}

func hupuAvatarWithTeam(_ avatar: String, team: String, size: CGFloat) -> some View {
    hupuLogo(avatar, size: size, fill: true)
        .overlay(alignment: .bottomTrailing) {
            if !team.isEmpty {
                hupuLogo(team, size: size * 0.36)
                    .background(Circle().fill(Theme.cardBg))
            }
        }
}

func hupuLabelTag(_ text: String) -> some View {
    Text(text).font(Theme.font(10)).foregroundStyle(Theme.red)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(Theme.red.opacity(0.08))
        .clipShape(Capsule())
}

private func logo(_ url: String, size: CGFloat, fill: Bool = false) -> some View {
    hupuLogo(url, size: size, fill: fill)
}

private func avatarWithTeam(_ avatar: String, team: String, size: CGFloat) -> some View {
    hupuAvatarWithTeam(avatar, team: team, size: size)
}

private func labelTag(_ text: String) -> some View {
    hupuLabelTag(text)
}
