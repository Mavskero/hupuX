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
    @State private var request: Request?
    @State private var page: Results?
    @State private var errorText: String?
    @State private var visibleResult: String?
    @FocusState private var searchFocused: Bool

    private enum Scope: String, CaseIterable, Codable {
        case posts, zones, userID

        var title: String {
            switch self {
            case .posts: "帖子"
            case .zones: "专区"
            case .userID: "用户"
            }
        }

        var prompt: LocalizedStringKey {
            switch self {
            case .posts: "搜索帖子"
            case .zones: "搜索专区"
            case .userID: "输入用户 ID"
            }
        }

        var icon: String {
            switch self {
            case .posts: "doc.text"
            case .zones: "square.grid.2x2"
            case .userID: "person"
            }
        }
    }

    private struct Entry: Codable, Hashable {
        let scope: Scope
        let query: String
    }

    private struct Request: Equatable {
        let id = UUID()
        let entry: Entry
    }

    private enum Results {
        case posts([Post])
        case zones([Zone])
        case user(UserProfile)
    }

    private var recent: [Entry] {
        (try? JSONDecoder().decode([Entry].self, from: historyData)) ?? []
    }

    var body: some View {
        AdaptiveTab(tab: .search, prompt: "选择一条搜索结果", symbol: "magnifyingglass") { layout in
            let detailOpen = layout == .split && router.hasDetail(.search)
            VStack(spacing: 0) {
                header(layout: layout, detailOpen: detailOpen)
                .splitColumnWidth()
                content(columns: layout.cardColumns(detailOpen: detailOpen))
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
                    SidebarRow(title: entry.query, icon: "clock", expanded: expanded) {
                        scope = entry.scope
                        query = entry.query
                        submit()
                    }
                }
            }
        }
        .task(id: request) {
            if let request { await search(request) }
        }
    }

    private func header(layout: TabLayout, detailOpen: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索").font(Theme.font(20, weight: .heavy))
                Spacer()
                if layout == .compact {
                    Menu {
                        ForEach(Scope.allCases, id: \.self) { option in
                            Button { select(option) } label: {
                                Label(option.title, systemImage: scope == option ? "checkmark" : option.icon)
                            }
                        }
                    } label: {
                        Label(scope.title, systemImage: "chevron.down")
                            .font(.subheadline)
                    }
                    .accessibilityLabel("搜索范围")
                    .accessibilityValue(scope.title)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.textSecondary)
                TextField(scope.prompt, text: $query)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .foregroundStyle(Theme.textPrimary)
                    .onSubmit(submit)
                if !query.isEmpty {
                    Button {
                        query = ""
                        request = nil
                        page = nil
                        errorText = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.placeholder, in: Capsule())
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(
            LinearGradient(colors: Theme.headerColors, startPoint: .top, endPoint: .bottom),
            ignoresSafeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)
        )
    }

    @ViewBuilder private func content(columns: [GridItem]) -> some View {
        if let errorText {
            Text(errorText)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let page {
            resultList(page, columns: columns)
        } else if request != nil {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(scope.prompt)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func resultList(_ page: Results, columns: [GridItem]) -> some View {
        switch page {
        case .posts(let posts) where posts.isEmpty:
            emptyResults
        case .zones(let zones) where zones.isEmpty:
            emptyResults
        default:
            ScrollView {
                if case .posts(let posts) = page {
                    SplitCardGrid(
                        items: posts,
                        id: { _, post in post.tid },
                        route: { PostRoute(tid: $0.tid).appRoute },
                        scrollTo: visibleResult
                    ) { _, post in
                        TabRouteLink(value: PostRoute(tid: post.tid)) { PostRow(post: post) }
                    }
                    .padding(14)
                    .splitCardScrollContent()
                } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    switch page {
                    case .posts:
                        EmptyView()
                    case .zones(let zones):
                        ForEach(zones, id: \.topicId) { zone in
                            let route = ZoneRoute(topicId: zone.topicId, name: zone.topicName)
                            TabRouteLink(value: route) { resultRow(zone.topicName, icon: "square.grid.2x2") }
                                .id(String(zone.topicId))
                        }
                    case .user(let profile):
                        TabRouteLink(value: ProfileRoute.userSpace(uid: profile.uid)) {
                            resultRow(profile.nickname, icon: "person.crop.circle")
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(14)
                }
            }
            .scrollPosition(id: $visibleResult)
        }
    }

    private var emptyResults: some View {
        Text("没有找到相关结果")
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func resultRow(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.cardBg, in: .rect(cornerRadius: 12))
    }

    private func select(_ option: Scope) {
        guard scope != option else { return }
        scope = option
        request = nil
        page = nil
        errorText = nil
    }

    private func submit() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        if scope == .userID, text.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) == nil {
            request = nil
            page = nil
            errorText = "请输入虎扑用户 ID"
            return
        }
        searchFocused = false
        page = nil
        errorText = nil
        visibleResult = nil
        let entry = Entry(scope: scope, query: text)
        request = Request(entry: entry)
        if let data = try? JSONEncoder().encode(Array(([entry] + recent.filter { $0 != entry }).prefix(10))) {
            historyData = data
        }
    }

    private func search(_ request: Request) async {
        let text = request.entry.query
        do {
            let result: Results
            switch request.entry.scope {
            case .posts:
                let posts = try await Deps.shared.hupuScraper.fetchSearch(query: text)
                result = .posts(posts.unique(by: \.tid))
            case .zones:
                let categories = try await Deps.shared.zoneRepository.getZoneList()
                let zones = categories.flatMap(\.zones).filter { $0.topicName.localizedStandardContains(text) }
                result = .zones(zones.unique(by: \.topicId))
            case .userID:
                let profile = try await Deps.shared.desktopScraper.fetchUserProfile(uid: text)
                result = .user(profile)
            }
            if !Task.isCancelled, request == self.request { page = result }
        } catch {
            if !Task.isCancelled, request == self.request { errorText = "搜索失败，请稍后重试" }
        }
    }
}
