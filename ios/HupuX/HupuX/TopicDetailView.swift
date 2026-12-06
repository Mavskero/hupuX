//
//  TopicDetailView.swift
//  HupuX
//
//  话题详情（热榜点进去）：getTopicThreads 帖子列表 + 分页 + 可配置下拉刷新。
//

import SwiftUI
import Shared

struct TopicDetailView: View {
    @Environment(\.tabLayout) private var layout
    @Environment(\.isSplitDetailOpen) private var isSplitDetailOpen
    let tagId: Int64
    let name: String

    @State private var posts: [Post] = []
    @State private var nextPage: Int32?
    @State private var loading = true
    @State private var loadingMore = false

    var body: some View {
        ScrollView {
            VStack {
                SplitCardGrid(
                    items: posts,
                    id: { idx, post in "\(idx)-\(post.tid)" },
                    route: { PostRoute(tid: $0.tid).appRoute }
                ) { idx, post in
                    TabRouteLink(value: PostRoute(tid: post.tid)) {
                        PostRow(post: post)
                    }
                    .onAppear { if idx == posts.count - 3 { Task { await loadMore() } } }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                if loadingMore { ProgressView().padding() }
                else if loading && posts.isEmpty { ProgressView().padding(.top, 40) }
            }
            .splitCardScrollContent()
        }
        .hupuRefreshable { await loadInitial() }
        .background(Theme.appBg)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 同专区页：标题固定居中，左栏宽度变化时平滑移动。
            ToolbarItem(placement: .principal) {
                Text(name).font(.headline).lineLimit(1)
            }
        }
        .detailTabBarVisibility()
        .task { if posts.isEmpty { await loadInitial() } }
    }

    private func loadInitial() async {
        if posts.isEmpty { loading = true }
        do {
            let page = try await Deps.shared.homeRepository.getTopicThreads(tagId: tagId, page: 1)
            posts = page.posts.unique(by: \.tid)
            nextPage = page.nextPage?.int32Value
        } catch {}
        loading = false
    }

    private func loadMore() async {
        guard !loadingMore, let p = nextPage else { return }
        loadingMore = true
        do {
            let page = try await Deps.shared.homeRepository.getTopicThreads(tagId: tagId, page: p)
            let existing = Set(posts.map(\.tid))
            posts += page.posts.filter { !existing.contains($0.tid) }
            nextPage = page.nextPage?.int32Value
        } catch {}
        loadingMore = false
    }
}
