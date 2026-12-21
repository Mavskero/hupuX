//
//  Routes.swift
//  HupuX
//
//  统一导航路由 + 通用组件（红色标题栏）。各 Tab 的 NavigationStack 共用 hupuDestinations()。
//

import SwiftUI
import Shared

struct PostRoute: Hashable {
    let tid: String
    var resumeReading = false
}
struct ZoneRoute: Hashable { let topicId: Int32; let name: String }
struct TopicRoute: Hashable { let tagId: Int64; let name: String }
struct HomeScheduleRoute: Hashable { let tag: MatchTag; let title: String }
struct LeagueStatsRoute: Hashable { let league: String; let title: String }
struct SettingsRoute: Hashable {}

struct PlayerRoute: Hashable {
    let playerId: String
    let name: String
    let league: String
    let avatar: String
    let teamName: String

    init(
        playerId: String,
        name: String,
        league: String = "NBA",
        avatar: String = "",
        teamName: String = ""
    ) {
        self.playerId = playerId
        self.name = name
        self.league = league.isEmpty ? "NBA" : league.uppercased()
        self.avatar = avatar
        self.teamName = teamName
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.playerId == rhs.playerId && lhs.league == rhs.league
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(playerId)
        hasher.combine(league)
    }
}

struct SubRepliesRoute: Hashable {
    let tid: String
    let parentPid: String
    let comment: Comment
    let useDesktop: Bool

    init(tid: String, comment: Comment, useDesktop: Bool) {
        self.tid = tid
        self.parentPid = comment.pid
        self.comment = comment
        self.useDesktop = useDesktop
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.tid == rhs.tid && lhs.parentPid == rhs.parentPid
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(tid)
        hasher.combine(parentPid)
    }
}

enum ProfileRoute: Hashable {
    case threads(uid: String)     // 发帖记录
    case replies(uid: String)     // 回复记录
    case recommends(uid: String)  // 推荐记录
    case favorites                // 我的收藏
    case history                  // 浏览历史
    case userSpace(uid: String)   // 他人主页（评论发言人 puid）
    case messages                 // 消息中心
}

/// 统一强类型路由：支持内屏主栏（专区/话题）与右侧阅读栏（帖子/比赛/设置等）分离与跨布局无损切换。
enum AppRoute: Hashable {
    case post(PostRoute)
    case zone(ZoneRoute)
    case topic(TopicRoute)
    case homeSchedule(HomeScheduleRoute)
    case leagueStats(LeagueStatsRoute)
    case settings(SettingsRoute)
    case subReplies(SubRepliesRoute)
    case profile(ProfileRoute)
    case score(ScoreRoute)
    case player(PlayerRoute)

    /// 列表型容器路由（如专区、话题、联赛赛程、数据榜）：在 Duo 内屏模式下先占满主栏不分屏，点开内部帖子/比赛时再展开右侧阅读区。
    var isPrimaryContainer: Bool {
        switch self {
        case .zone, .topic, .homeSchedule, .leagueStats, .profile(.history):
            return true
        case .post, .settings, .subReplies, .profile, .score, .player:
            return false
        }
    }

    /// 左侧列表用于高亮当前打开条目的顶层详情路由。
    var isListSelectableDetail: Bool {
        switch self {
        case .post, .score(.match), .profile, .settings, .player:
            return true
        case .zone, .topic, .homeSchedule, .leagueStats, .subReplies, .score(.board), .score(.item):
            return false
        }
    }
}

protocol AppRoutable: Hashable {
    var appRoute: AppRoute { get }
}

extension AppRoute: AppRoutable { var appRoute: AppRoute { self } }
extension PostRoute: AppRoutable { var appRoute: AppRoute { .post(self) } }
extension ZoneRoute: AppRoutable { var appRoute: AppRoute { .zone(self) } }
extension TopicRoute: AppRoutable { var appRoute: AppRoute { .topic(self) } }
extension HomeScheduleRoute: AppRoutable { var appRoute: AppRoute { .homeSchedule(self) } }
extension LeagueStatsRoute: AppRoutable { var appRoute: AppRoute { .leagueStats(self) } }
extension SettingsRoute: AppRoutable { var appRoute: AppRoute { .settings(self) } }
extension SubRepliesRoute: AppRoutable { var appRoute: AppRoute { .subReplies(self) } }
extension ProfileRoute: AppRoutable { var appRoute: AppRoute { .profile(self) } }
extension ScoreRoute: AppRoutable { var appRoute: AppRoute { .score(self) } }
extension PlayerRoute: AppRoutable { var appRoute: AppRoute { .player(self) } }

struct AppRouteView: View {
    let route: AppRoute

    var body: some View {
        switch route {
        case .post(let r):
            PostDetailView(tid: r.tid, resumeReading: r.resumeReading)
                .id(r.tid)
        case .zone(let r):
            ZoneDetailView(topicId: r.topicId, name: r.name)
                .id(r.topicId)
        case .topic(let r):
            TopicDetailView(tagId: r.tagId, name: r.name)
                .id(r.tagId)
        case .homeSchedule(let r):
            HomeLeagueScheduleView(tag: r.tag, title: r.title)
                .id(r.tag.businessId)
        case .leagueStats(let r):
            LeagueStatsView(league: r.league, title: r.title)
                .id(r.league)
        case .settings:
            SettingsView()
        case .subReplies(let r):
            SubRepliesView(route: r)
                .id("\(r.tid)|\(r.parentPid)")
        case .profile(let r):
            switch r {
            case .threads(let uid):    UserThreadListView(uid: uid)
            case .replies(let uid):    UserReplyListView(uid: uid)
            case .recommends(let uid): UserRecommendListView(uid: uid)
            case .favorites:           UserFavoriteListView()
            case .history:             PostHistoryView()
            case .userSpace(let uid):  UserSpaceView(uid: uid)
            case .messages:            MessageView()
            }
        case .score(let r):
            switch r {
            case .match(let payload): MatchDetailView(payload: payload).id(payload.matchId)
            case .board(let t, let n): ScoreBoardView(bizType: t, bizNo: n)
            case .item(let t, let n):  ScoreItemView(bizType: t, bizNo: n)
            }
        case .player(let r):
            PlayerDetailView(route: r)
                .id("\(r.playerId)|\(r.league)")
        }
    }
}

extension View {
    /// 注册全局导航目标。各页链接用 NavigationLink(value: AppRoute) 或 TabRouteLink 触发。
    func hupuDestinations() -> some View {
        self
            .navigationDestination(for: AppRoute.self) { AppRouteView(route: $0).listColumnInsets() }
            .navigationDestination(for: PostRoute.self) { AppRouteView(route: .post($0)).listColumnInsets() }
            .navigationDestination(for: ZoneRoute.self) { ZoneDetailView(topicId: $0.topicId, name: $0.name).id($0.topicId).listColumnInsets() }
            .navigationDestination(for: TopicRoute.self) { TopicDetailView(tagId: $0.tagId, name: $0.name).id($0.tagId).listColumnInsets() }
            .navigationDestination(for: HomeScheduleRoute.self) { HomeLeagueScheduleView(tag: $0.tag, title: $0.title).id($0.tag.businessId).listColumnInsets() }
            .navigationDestination(for: LeagueStatsRoute.self) { LeagueStatsView(league: $0.league, title: $0.title).id($0.league).listColumnInsets() }
            .navigationDestination(for: SettingsRoute.self) { _ in SettingsView().listColumnInsets() }
            .navigationDestination(for: SubRepliesRoute.self) { SubRepliesView(route: $0).listColumnInsets() }
            .navigationDestination(for: ProfileRoute.self) { AppRouteView(route: .profile($0)).listColumnInsets() }
            .navigationDestination(for: ScoreRoute.self) { AppRouteView(route: .score($0)).listColumnInsets() }
            .navigationDestination(for: PlayerRoute.self) { PlayerDetailView(route: $0).id("\($0.playerId)|\($0.league)").listColumnInsets() }
    }

    /// In the list column beside an open reading pane, a page does not keep clear of the screen's trailing
    /// edge (the floating tab bar): the column does not reach that edge, but the stack passes the inset on.
    func listColumnInsets() -> some View {
        modifier(ListColumnInsets())
    }
}

private struct ListColumnInsets: ViewModifier {
    @Environment(\.ignoresTrailingInsetInListColumn) private var ignoresTrailing

    func body(content: Content) -> some View {
        content.ignoresSafeArea(.container, edges: ignoresTrailing ? .trailing : [])
    }
}

/// 各 Tab 顶部的红色渐变标题栏（会延伸到状态栏/系统侧栏下）。
struct RedTitleBar<Trailing: View>: View {
    let title: String
    let safeAreaEdges: Edge.Set
    @ViewBuilder var trailing: () -> Trailing

    init(
        _ title: String,
        fillsHorizontalSafeArea: Bool = true,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.safeAreaEdges = fillsHorizontalSafeArea ? [.top, .horizontal] : .top
        self.trailing = trailing
    }

    init(
        _ title: String,
        safeAreaEdges: Edge.Set,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.safeAreaEdges = safeAreaEdges
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            Text(title)
                .font(Theme.font(20, weight: .heavy))
                .foregroundStyle(.white)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: Theme.headerColors, startPoint: .top, endPoint: .bottom),
            ignoresSafeAreaEdges: safeAreaEdges
        )
    }
}

extension Color {
    /// 解析 "#EA0E20" 或 "1D3FE0" 这类颜色串，失败返回 nil。
    init?(hexString: String) {
        var s = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(hex: v)
    }
}
