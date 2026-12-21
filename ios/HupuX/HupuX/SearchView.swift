//
//  SearchView.swift
//  HupuX
//

import SwiftUI
import Shared

struct SearchView: View {
    @Environment(AppRouter.self) private var router
    @AppStorage("recent_searches") private var historyData = Data()
    @State private var scope: Scope = .posts
    @State private var query = ""
    @State private var submitted: Submission?
    @State private var order: Order = .general
    @State private var hotSearches: [String] = []
    @FocusState private var searchFocused: Bool

    private enum Scope: String, CaseIterable, Codable {
        case posts, zones, users = "userID" // 兼容已保存的搜索历史

        var title: String {
            switch self {
            case .posts: "帖子"
            case .zones: "专区"
            case .users: "用户"
            }
        }

        var prompt: LocalizedStringKey {
            switch self {
            case .posts: "搜索帖子"
            case .zones: "搜索专区"
            case .users: "搜索昵称或用户 ID"
            }
        }

        var icon: String {
            switch self {
            case .posts: "doc.text"
            case .zones: "square.grid.2x2"
            case .users: "person"
            }
        }
    }

    private enum Order: String, CaseIterable {
        case general = "综合", latest = "最新", hot = "最热"

        var sort: SearchSort {
            switch self {
            case .general: .general
            case .latest: .latest
            case .hot: .hot
            }
        }
    }

    private struct Entry: Codable, Hashable {
        let scope: Scope
        let query: String
    }

    private struct Submission: Identifiable {
        let id = UUID()
        let entry: Entry
    }

    private var recent: [Entry] {
        (try? JSONDecoder().decode([Entry].self, from: historyData)) ?? []
    }

    private var keyword: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        AdaptiveTab(tab: .search, prompt: "选择一条搜索结果", symbol: "magnifyingglass") { layout in
            let detailOpen = layout == .split && router.hasDetail(.search)
            VStack(spacing: 0) {
                header(layout: layout, detailOpen: detailOpen)
                    .splitColumnWidth()
                if let submitted {
                    // 每组关键词、分类和排序独立分页。返回列表时沿用已加载的页和阅读位置。
                    Results(entry: submitted.entry, order: order)
                        .id(submitted.id)
                        .id(order)
                } else {
                    suggestions
                }
            }
            .background(Theme.appBg)
        } sidebar: { expanded in
            ForEach(Scope.allCases, id: \.self) { option in
                SidebarRow(title: option.title, icon: option.icon, expanded: expanded, selected: scope == option) {
                    select(option)
                }
            }
            if !recent.isEmpty {
                Divider().overlay(.white.opacity(0.3)).padding(.vertical, 5)
                if expanded {
                    Text("最近搜索").font(.caption).foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                }
                ForEach(recent, id: \.self) { entry in
                    SidebarRow(title: entry.query, icon: "clock", expanded: expanded) { run(entry) }
                }
            }
        }
        .task {
            guard hotSearches.isEmpty else { return }
            hotSearches = (try? await Deps.shared.hupuScraper.fetchHotSearches()) ?? []
        }
    }

    private func header(layout: TabLayout, detailOpen: Bool) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                    TextField(scope.prompt, text: $query)
                        .submitLabel(.search)
                        .focused($searchFocused)
                        .foregroundStyle(Theme.textPrimary)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(submit)
                        .onChange(of: query) {
                            if keyword.isEmpty { submitted = nil }
                        }
                    if !query.isEmpty {
                        Button {
                            query = ""
                            searchFocused = true
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                        }
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(Theme.placeholder, in: Capsule())

                Button("搜索", action: submit)
                    .font(Theme.font(16, weight: .semibold))
                    .disabled(keyword.isEmpty)
                    .fixedSize()
            }

            HStack(spacing: 16) {
                ForEach(Scope.allCases, id: \.self) { option in
                    let selected = option == scope
                    Button { select(option) } label: {
                        Text(option.title)
                            .font(Theme.font(16, weight: selected ? .bold : .medium))
                            .opacity(selected ? 1 : 0.8)
                            .frame(minWidth: 44, minHeight: 40)
                            .overlay(alignment: .bottom) {
                                if selected { Capsule().frame(width: 22, height: 3) }
                            }
                            .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer(minLength: 0)
                if scope == .posts, submitted != nil {
                    Menu {
                        Picker("帖子排序", selection: $order) {
                            ForEach(Order.allCases, id: \.self) { Text($0.rawValue) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(order.rawValue)
                            Image(systemName: "chevron.down").font(.caption)
                        }
                        .font(Theme.font(14, weight: .medium))
                        .frame(minHeight: 40)
                    }
                    .accessibilityLabel("帖子排序")
                    .accessibilityValue(order.rawValue)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            LinearGradient(colors: Theme.headerColors, startPoint: .top, endPoint: .bottom),
            ignoresSafeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)
        )
    }

    private var suggestions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !recent.isEmpty {
                    HStack {
                        Text("最近搜索").font(Theme.font(16, weight: .bold))
                        Spacer()
                        Button { historyData = Data() } label: {
                            Image(systemName: "trash").foregroundStyle(Theme.textSecondary)
                        }
                        .accessibilityLabel("清空搜索历史")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], alignment: .leading) {
                        ForEach(recent, id: \.self) { entry in
                            Button { run(entry) } label: {
                                Text(entry.query).font(Theme.font(14)).lineLimit(1)
                                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 36)
                                    .background(Theme.cardBg, in: Capsule())
                            }
                        }
                    }
                }
                if !hotSearches.isEmpty {
                    Label("虎扑热搜", systemImage: "flame.fill")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.red)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140))], spacing: 0) {
                        ForEach(Array(hotSearches.prefix(10).enumerated()), id: \.element) { index, word in
                            Button { run(Entry(scope: .posts, query: word)) } label: {
                                HStack(spacing: 8) {
                                    Text("\(index + 1)").font(Theme.font(15, weight: .bold)).monospacedDigit()
                                        .foregroundStyle(index < 3 ? Theme.red : Theme.textSecondary)
                                        .frame(width: 22)
                                    Text(word).font(Theme.font(15)).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                        }
                    }
                    .padding(8)
                    .background(Theme.cardBg, in: .rect(cornerRadius: 14))
                }
            }
            .foregroundStyle(Theme.textPrimary)
            .buttonStyle(.plain)
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func select(_ option: Scope) {
        guard scope != option else { return }
        scope = option
        if !keyword.isEmpty { submit() }
    }

    private func submit() {
        guard !keyword.isEmpty else { return }
        run(Entry(scope: scope, query: keyword))
    }

    private func run(_ entry: Entry) {
        searchFocused = false
        if entry.query != submitted?.entry.query { order = .general }
        scope = entry.scope
        query = entry.query
        submitted = Submission(entry: entry)
        let history = [entry] + recent.filter { $0.query != entry.query }
        if let data = try? JSONEncoder().encode(Array(history.prefix(10))) { historyData = data }
    }

    private struct Results: View {
        let entry: Entry
        let order: Order
        @State private var posts: [PostSearchHit] = []
        @State private var zones: [Zone] = []
        @State private var users: [UserProfile] = []
        @State private var visibleResult: String?
        @State private var page: Int32 = 1
        @State private var state: LoadState = .loading

        private enum LoadState { case loading, more, failed, done }
        private var empty: Bool { posts.isEmpty && zones.isEmpty && users.isEmpty }

        var body: some View {
            Group {
                if empty {
                    footer.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            cards
                            footer
                        }
                        .padding(14)
                        .splitCardScrollContent()
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .scrollPosition(id: $visibleResult)
                }
            }
            .task(id: state) {
                if state == .loading { await load() }
            }
        }

        @ViewBuilder private var cards: some View {
            switch entry.scope {
            case .posts:
                SplitCardGrid(
                    items: posts,
                    id: { _, hit in hit.post.tid },
                    route: { PostRoute(tid: $0.post.tid).appRoute },
                    scrollTo: visibleResult
                ) { _, hit in
                    TabRouteLink(value: PostRoute(tid: hit.post.tid)) {
                        PostRow(post: hit.post, searchTerm: entry.query, excerpt: hit.excerpt)
                    }
                }
            case .zones:
                SplitCardGrid(
                    items: zones,
                    id: { _, zone in String(zone.topicId) },
                    route: { ZoneRoute(topicId: $0.topicId, name: $0.topicName).appRoute },
                    scrollTo: visibleResult
                ) { _, zone in
                    TabRouteLink(value: ZoneRoute(topicId: zone.topicId, name: zone.topicName)) {
                        row(zone.topicName, image: zone.topicLogo, icon: "square.grid.2x2")
                    }
                }
            case .users:
                SplitCardGrid(
                    items: users,
                    id: { _, user in user.uid },
                    route: { ProfileRoute.userSpace(uid: $0.uid).appRoute },
                    scrollTo: visibleResult
                ) { _, user in
                    TabRouteLink(value: ProfileRoute.userSpace(uid: user.uid)) {
                        row(user.nickname, image: user.avatar, icon: "person.fill", uid: user.uid)
                    }
                }
            }
        }

        private func row(_ title: String, image: String, icon: String, uid: String? = nil) -> some View {
            HStack(spacing: 12) {
                AsyncImage(url: URL(string: image)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                    else { Theme.placeholder.overlay(Image(systemName: icon).foregroundStyle(Theme.textSecondary)) }
                }
                .frame(width: 44, height: 44)
                .clipShape(Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(searchHighlight(title, term: entry.query)).font(Theme.font(15, weight: .medium)).lineLimit(2)
                    if let uid {
                        Text("ID \(uid)").font(Theme.font(12)).foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.textTertiary)
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(14)
            .background(Theme.cardBg, in: .rect(cornerRadius: 12))
        }

        @ViewBuilder private var footer: some View {
            switch state {
            case .loading:
                ProgressView().padding()
            case .failed:
                Button { state = .loading } label: {
                    Label("搜索失败，点击重试", systemImage: "arrow.clockwise")
                }
                .foregroundStyle(Theme.red).padding()
            case .done:
                Text(empty ? "没有找到相关结果" : "已显示全部结果")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary).padding()
            case .more:
                Button("加载更多") { state = .loading }
                    .foregroundStyle(Theme.red).padding()
                    .onScrollVisibilityChange { visible in
                        if visible && state == .more { state = .loading }
                    }
            }
        }

        private func load() async {
            do {
                let scraper = Deps.shared.hupuScraper
                var more = false
                switch entry.scope {
                case .posts:
                    let result = try await scraper.searchPosts(query: entry.query, page: page, sort: order.sort)
                    try Task.checkCancellation()
                    let merged = (posts + result.hits).unique(by: \.post.tid)
                    more = result.hasMore && merged.count > posts.count
                    posts = merged
                case .zones:
                    var categories = ZoneCatalogCache.shared.categories
                    if categories.isEmpty { categories = try await Deps.shared.zoneRepository.getZoneList() }
                    try Task.checkCancellation()
                    guard !categories.isEmpty else { throw URLError(.cannotParseResponse) }
                    zones = categories.flatMap(\.zones)
                        .filter { $0.topicName.localizedStandardContains(entry.query) }
                        .unique(by: \.topicId)
                case .users:
                    let result = try await scraper.searchUsers(query: entry.query, page: page)
                    try Task.checkCancellation()
                    var matches = result.users
                    // 昵称搜索不一定包含与输入 ID 对应的用户，保留原来的个人空间精确查询。
                    if page == 1, entry.query.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil,
                       (matches.isEmpty || Int64(entry.query) != nil),
                       let exact = try? await Deps.shared.desktopScraper.fetchUserProfile(uid: entry.query),
                       !exact.nickname.isEmpty {
                        matches.insert(exact, at: 0)
                    }
                    try Task.checkCancellation()
                    let merged = (users + matches).unique(by: \.uid)
                    more = result.hasMore && merged.count > users.count
                    users = merged
                }
                page += 1
                state = more ? .more : .done
            } catch {
                if !Task.isCancelled { state = .failed }
            }
        }
    }
}

/// 将搜索词作为普通文本匹配，保留虎扑返回的原始大小写。
func searchHighlight(_ text: String, term: String, context: Bool = false) -> AttributedString {
    guard !term.isEmpty else { return AttributedString(text) }
    // 两行摘要优先展示命中词附近的内容。
    var result: AttributedString
    if context, let match = text.range(of: term, options: .caseInsensitive),
       text.distance(from: text.startIndex, to: match.lowerBound) > 20 {
        var begin = text.index(match.lowerBound, offsetBy: -8)
        // 截取摘要时避免从英文单词中间开始。
        while begin > text.startIndex, text[begin].isASCII, text[begin].isLetter {
            let previous = text.index(before: begin)
            guard text[previous].isASCII, text[previous].isLetter else { break }
            begin = previous
        }
        result = AttributedString((begin == text.startIndex ? "" : "…") + text[begin...])
    } else {
        result = AttributedString(text)
    }
    var start = result.startIndex
    while let match = result[start...].range(of: term, options: .caseInsensitive), !match.isEmpty {
        result[match].foregroundColor = Theme.red
        start = match.upperBound
    }
    return result
}
