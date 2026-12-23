//
//  PostDetailView.swift
//  HupuX
//
//  帖子详情：未登录走移动版 fetchPost（只读）；登录后叠加桌面版 fetchPostReplies，
//  拿到 fid/topicId 后解锁点赞/回复/收藏/推荐（对齐安卓 PostRepository.getPost）。
//

import SwiftUI
import Shared

private extension Comment {
    func likeCount(liked: Bool) -> Int { Int(lights) + (liked ? 1 : 0) }

    /// 亮评候选跨越多个分页，服务端返回的顺序并非点赞数顺序。同一楼只在热评内部去重。
    static func highlights(timeline: [Comment], candidates: [Comment], liked: Set<String>) -> [Comment] {
        let ranked = (timeline + candidates).unique(by: \.pid).compactMap { comment -> (Comment, Int)? in
            let count = comment.likeCount(liked: liked.contains(comment.pid))
            return count > 10 ? (comment, count) : nil
        }
        return ranked.sorted { $0.1 > $1.1 }.prefix(10).map(\.0)
    }
}

private extension View {
    /// iOS 27 上划会收起导航栏，进入下一层再返回时又会展开。不要让这段高度变化移动评论。
    @ViewBuilder func stableReplyInsets() -> some View {
        if #available(iOS 27.0, *) {
            toolbarMinimizationSafeAreaAdjustment(.disabled, for: .navigationBar)
        } else {
            self
        }
    }
}

struct PostDetailView: View {
    @Environment(AppRouter.self) private var router
    let tid: String
    let resumeReading: Bool

    @State private var detail: PostDetail?            // 移动版：标题/正文/作者
    @State private var desktop: DesktopRepliesPage?   // 桌面版：时间线、亮评和互动所需的 fid
    @State private var comments: [Comment] = []
    @State private var likedPids: Set<String> = []
    @State private var isCollected = false
    @State private var isRecommended = false

    @State private var loading = true
    @State private var errorText: String?
    @State private var bodyHeight: CGFloat = 1
    /// The post is shown once its body is laid out (see `HTMLBodyView.onReady`), all at once.
    @State private var bodyReady = false
    @State private var scrollPosition = ScrollPosition(idType: PostScrollTarget.self)
    @State private var headerHeight: CGFloat = 0
    @State private var visit: PostHistory.Entry?
    @State private var pendingPosition: PostHistory.Position?

    /// 弹层显示的引用和发送时使用的 pid 始终来自同一次点击。
    private struct ReplyDraft: Identifiable {
        let id = UUID()
        let target: Comment? // nil = 回复主帖
    }
    @State private var replyDraft: ReplyDraft?
    @State private var sortMode = 0                   // 0 正序, 1 倒序, 2 最热
    @State private var commentPage = 1
    @State private var hasMoreComments = false
    @State private var loadingMoreComments = false
    @State private var moreCommentsFailed = false
    @State private var viewerImage: ViewerImage?      // 全屏看图

    nonisolated private enum PostScrollTarget: Hashable, Sendable {
        case body, highlight(String), comments, comment(String)
    }

    /// What a layout change must not lose (see `LayoutHandoff`).
    private struct Handoff {
        var detail: PostDetail?
        var desktop: DesktopRepliesPage?
        var comments: [Comment]
        var likedPids: Set<String>
        var isCollected: Bool
        var isRecommended: Bool
        var bodyHeight: CGFloat
        var scrollPosition: ScrollPosition
        var visit: PostHistory.Entry?
        var sortMode: Int
        var commentPage: Int
        var hasMoreComments: Bool
    }

    init(tid: String, resumeReading: Bool = false) {
        self.tid = tid
        self.resumeReading = resumeReading
        if let h = LayoutHandoff.shared.restore(Handoff.self, for: "post.\(tid)"), h.detail != nil {
            _detail = State(initialValue: h.detail)
            _desktop = State(initialValue: h.desktop)
            _comments = State(initialValue: h.comments)
            _likedPids = State(initialValue: h.likedPids)
            _isCollected = State(initialValue: h.isCollected)
            _isRecommended = State(initialValue: h.isRecommended)
            _bodyHeight = State(initialValue: h.bodyHeight)
            _bodyReady = State(initialValue: true)
            _scrollPosition = State(initialValue: h.scrollPosition)
            _visit = State(initialValue: h.visit)
            _sortMode = State(initialValue: h.sortMode)
            _commentPage = State(initialValue: h.commentPage)
            _hasMoreComments = State(initialValue: h.hasMoreComments)
            _loading = State(initialValue: false)
        }
    }

    private var handoffTrigger: [AnyHashable] {
        [detail != nil, desktop != nil, comments.count, likedPids, isCollected, isRecommended,
         bodyHeight, scrollPosition.viewID(type: PostScrollTarget.self), sortMode, commentPage, hasMoreComments]
    }

    private func saveHandoff() {
        guard detail != nil else { return }
        LayoutHandoff.shared.save(Handoff(
            detail: detail, desktop: desktop, comments: comments, likedPids: likedPids,
            isCollected: isCollected, isRecommended: isRecommended, bodyHeight: bodyHeight,
            scrollPosition: scrollPosition, visit: visit, sortMode: sortMode, commentPage: commentPage,
            hasMoreComments: hasMoreComments
        ), for: "post.\(tid)")
    }

    private var loggedIn: Bool { Deps.shared.cookieStorage.isLoggedIn }
    private var fid: String { desktop?.fid ?? "" }
    private var canInteract: Bool { loggedIn && !fid.isEmpty }

    private var highlights: [Comment] {
        let lights = desktop?.lightReplies ?? []
        return Comment.highlights(timeline: comments, candidates: lights.isEmpty ? detail?.comments ?? [] : lights,
                                  liked: likedPids)
    }

    private var displayedComments: [Comment] {
        switch sortMode {
        case 1: return comments.reversed()
        case 2: return comments.sorted { $0.lights > $1.lights }
        default: return comments
        }
    }

    var body: some View {
        Group {
            if let detail {
                ScrollView {
                    // 评论不用懒加载：懒加载只能估算没显示过的评论有多高，滚动中边算边改，页面就一跳一跳；
                    // 快速滑到底时按估算的高度留了一大截空白。评论是一页页加载的，全部实排也不慢。
                    VStack(spacing: 8) {
                        headerCard(detail)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                            .id(PostScrollTarget.body)
                        let top = highlights
                        if !top.isEmpty { highlightsSection(top) }
                        VStack(spacing: 8) {
                            commentsHeader(detail).id(PostScrollTarget.comments)
                            ForEach(displayedComments, id: \.pid) { c in
                                commentRow(c)
                                    .padding(.horizontal, 14)
                                    .id(PostScrollTarget.comment(c.pid))
                            }
                            if loadingMoreComments {
                                ProgressView().padding()
                            } else if moreCommentsFailed && sortMode == 0 {
                                Button("后续评论加载失败，点击重试") { Task { await loadMoreComments() } }
                                    .font(Theme.font(14)).foregroundStyle(Theme.red).padding()
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .padding(.vertical, 10)
                    .readableDetail()
                }
                // 离底部不到 1200pt 就加载下一页（评论数变了还在底部附近就接着加载）。
                .onScrollGeometryChange(for: Int.self) { g in
                    !loading && pendingPosition == nil && g.contentSize.height - g.visibleRect.maxY < 1200 ? comments.count : -1
                } action: { _, count in
                    if count >= 0 && sortMode == 0 && !moreCommentsFailed { Task { await loadMoreComments() } }
                }
                .scrollPosition($scrollPosition)
                .onScrollPhaseChange { previous, phase, context in
                    if phase == .idle && (previous == .interacting || previous == .decelerating) {
                        saveReadingPosition(context.geometry)
                    }
                }
                .task(id: bodyReady && !loading && headerHeight > 0) {
                    if bodyReady && !loading && headerHeight > 0 { await restoreReadingPosition() }
                }
                .background(Theme.appBg)
                // 正文（网页）排好版、图片留好位置之前先不显示，免得标题和评论先出来、再被正文顶下去。
                .opacity(bodyReady && pendingPosition == nil ? 1 : 0)
                .overlay {
                    if !bodyReady || pendingPosition != nil {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .animation(.easeOut(duration: 0.18), value: bodyReady)
                .task {
                    // Whatever happens in the web view, the post shows.
                    try? await Task.sleep(for: .seconds(5))
                    bodyReady = true
                }
            } else if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.appBg)
            } else {
                errorView
            }
        }
        .navigationTitle(navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .stableReplyInsets()
        .detailTabBarVisibility()
        .toolbar {
            if canInteract {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await toggleCollect() } } label: {
                        Label(isCollected ? "取消收藏" : "收藏", systemImage: isCollected ? "bookmark.fill" : "bookmark")
                            .foregroundStyle(isCollected ? Theme.red : Theme.textSecondary)
                    }
                }
                .staysInTopBar()
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await toggleRecommend() } } label: {
                        Label(isRecommended ? "取消推荐" : "推荐", systemImage: isRecommended ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .foregroundStyle(isRecommended ? Theme.red : Theme.textSecondary)
                    }
                }
                .staysInTopBar()
            }
        }
        .safeAreaInset(edge: .bottom) {
            if canInteract { replyBar.readableDetail() }
        }
        .sheet(item: $replyDraft) { draft in
            ReplySheet(
                target: draft.target,
                signature: Deps.shared.cookieStorage.replySignature
            ) { content in
                await submitReply(content, to: draft.target)
            }
        }
        .fullScreenCover(item: $viewerImage) { ImageViewer(url: $0.url) }
        // 侧滑返回时 .task 也会执行，保留原来的评论分页、排序和阅读位置。
        .task { if detail == nil { await load() } }
        .onChange(of: handoffTrigger) { saveHandoff() }
    }

    private func openSubReplies(_ comment: Comment) {
        router.push(SubRepliesRoute(tid: tid, comment: comment, useDesktop: canInteract))
    }

    private var navTitle: String {
        guard let name = detail?.topicName, !name.isEmpty else { return "帖子" }
        return name
    }

    private var replyBar: some View {
        Button {
            replyDraft = ReplyDraft(target: nil)
        } label: {
            HStack {
                Image(systemName: "square.and.pencil")
                Text("写回复…")
                Spacer()
            }
            .font(Theme.font(14))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Theme.appBg)
            .clipShape(Capsule())
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Theme.cardBg)
    }

    // MARK: 正文卡片

    private func headerCard(_ post: PostDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !post.topicName.isEmpty {
                Text(post.topicName)
                    .font(Theme.font(11)).foregroundStyle(Theme.red)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Theme.red.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(.bottom, 10)
            }
            Text(post.title)
                .font(Theme.titleFont(18, weight: .bold)).foregroundStyle(Theme.textPrimary)
                .lineSpacing(Theme.titleScaled(5)).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)

            HStack(spacing: 10) {
                avatar(post.authorAvatar, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(post.author).font(Theme.font(14, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 0) {
                        Text(post.time).font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                        if !post.location.isEmpty {
                            Text("  ·  \(post.location)").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(post.views)").font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                    Text("浏览").font(Theme.font(10)).foregroundStyle(Theme.textTertiary)
                }
            }
            .padding(.bottom, 14)

            Divider()

            HTMLBodyView(
                html: post.content,
                fontScale: FontSettings.shared.scale,
                height: $bodyHeight,
                onImageTap: { viewerImage = ViewerImage($0) },
                onReady: { bodyReady = true }
            )
                .frame(height: bodyHeight)
                .padding(.top, 12)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 14)
    }

    private func commentRow(_ c: Comment) -> some View {
        CommentRow(
            comment: c,
            isLiked: likedPids.contains(c.pid),
            onLike: canInteract ? { Task { await toggleLike(c) } } : nil,
            onReply: canInteract && c.desktopPage > 0 ? { replyDraft = ReplyDraft(target: c) } : nil,
            onSubReplies: c.pid.isEmpty ? nil : { openSubReplies(c) }
        )
        .equatable()
    }

    private func highlightsSection(_ top: [Comment]) -> some View {
        let frame = RoundedRectangle(cornerRadius: 21, style: .continuous)
        return VStack(spacing: 8) {
            Label("热度 TOP \(top.count)", systemImage: "flame.fill")
                .font(Theme.font(15, weight: .bold))
                .foregroundStyle(Theme.red)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6).padding(.top, 5)
                .accessibilityAddTraits(.isHeader)
            ForEach(top, id: \.pid) { c in
                commentRow(c).id(PostScrollTarget.highlight(c.pid))
            }
        }
        .scrollTargetLayout()
        .padding(7)
        .background(Theme.red.opacity(0.05), in: frame)
        .overlay { frame.strokeBorder(Theme.red.opacity(0.65), lineWidth: 1.5).allowsHitTesting(false) }
        .padding(.horizontal, 7)
    }

    private func commentsHeader(_ post: PostDetail) -> some View {
        HStack(spacing: 6) {
            Text("全部评论").font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Text("\(post.replies)").font(Theme.font(14)).foregroundStyle(Theme.textTertiary)
            Spacer()
            sortChip("正序", 0)
            sortChip("倒序", 1)
            sortChip("最热", 2)
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    private func sortChip(_ label: String, _ mode: Int) -> some View {
        let sel = sortMode == mode
        return Text(label)
            .font(Theme.font(12, weight: sel ? .bold : .regular))
            .foregroundStyle(sel ? .white : Theme.textSecondary)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(sel ? Theme.red : Theme.appBg)
            .clipShape(Capsule())
            .onTapGesture { sortMode = mode }
    }

    private var errorView: some View {
        VStack(spacing: 12) {
            Text("加载失败").font(.headline).foregroundStyle(Theme.textPrimary)
            Text(errorText ?? "").font(.caption).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
            Button("重试") { Task { await load() } }.foregroundStyle(Theme.red)
        }
        .padding().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.appBg)
    }

    private func avatar(_ url: String, size: CGFloat) -> some View {
        AsyncImage(url: URL(string: url), transaction: Transaction(animation: .easeOut(duration: 0.15))) { phase in
            if case .success(let img) = phase { img.resizable().scaledToFill() } else { Theme.placeholder }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }

    // MARK: 数据

    // 正文随字体、屏宽重排，按比例恢复。评论用 pid，避免新评论插入后定位到其他楼层。
    private func saveReadingPosition(_ geometry: ScrollGeometry) {
        guard let visit, bodyReady, pendingPosition == nil, headerHeight > 0 else { return }
        let y = geometry.contentOffset.y + geometry.contentInsets.top
        let position: PostHistory.Position?
        if y < 1 {
            position = nil
        } else if y >= headerHeight, case .highlight(let pid) = scrollPosition.viewID(type: PostScrollTarget.self) {
            position = .highlight(pid: pid)
        } else if y >= headerHeight, case .comment(let pid) = scrollPosition.viewID(type: PostScrollTarget.self) {
            position = .comment(pid: pid, page: commentPage, sort: sortMode)
        } else {
            position = .article(fraction: min(y / headerHeight, 1))
        }
        Session.shared.history.updatePosition(position, for: visit)
    }

    private func restoreReadingPosition() async {
        guard let pendingPosition else { return }
        defer { self.pendingPosition = nil }
        switch pendingPosition {
        case .article(let fraction):
            scrollPosition.scrollTo(y: fraction * headerHeight)
        case .highlight(let pid):
            if highlights.contains(where: { $0.pid == pid }) {
                scrollPosition.scrollTo(id: PostScrollTarget.highlight(pid), anchor: .top)
            } else {
                scrollPosition.scrollTo(y: headerHeight)
            }
        case .comment(let pid, let page, let sort):
            // 避免重开长帖时一次拉取大量分页。找不到原楼时从评论区开始。
            while !comments.contains(where: { $0.pid == pid }), hasMoreComments,
                  commentPage < min(page, 5), !Task.isCancelled {
                let previous = commentPage
                await loadMoreComments()
                if previous == commentPage { break }
            }
            guard !Task.isCancelled else { return }
            sortMode = sort
            let found = comments.contains { $0.pid == pid }
            scrollPosition.scrollTo(id: found ? PostScrollTarget.comment(pid) : .comments, anchor: .top)
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        let history = Session.shared.history
        do {
            let mobile = try await Deps.shared.hupuScraper.fetchPost(tid: tid)
            guard !Task.isCancelled else { return }
            if history === Session.shared.history {
                visit = history.record(tid: tid, title: mobile.title, topic: mobile.topicName,
                                       author: mobile.author, resume: resumeReading)
                pendingPosition = visit?.position
            }
            detail = mobile
            // 只用正序楼层构建时间线。亮评即使来自后续分页，也要等翻到该页才在时间线出现。
            comments = mobile.initialReplies.unique(by: \.pid)
            hasMoreComments = mobile.hasMoreComments || Int(mobile.replies) > comments.count
            commentPage = 1
            if loggedIn || (hasMoreComments && comments.count < 20) {
                await reloadComments()
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }

    private static func fetchPage(tid: String, page: Int) async throws -> DesktopRepliesPage {
        let suffix = page == 1 ? "" : "-\(page)"
        guard let id = Int64(tid), id > 0, page > 0,
              let url = URL(string: "https://bbs.hupu.com/\(id)\(suffix).html") else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("https://bbs.hupu.com/", forHTTPHeaderField: "Referer")
        let cookie = Deps.shared.cookieStorage.effectiveCookie
        if !cookie.isEmpty { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try await Deps.shared.desktopScraper.parseDesktopReplies(
            html: String(decoding: data, as: UTF8.self), fetchedPage: Int32(page)
        )
    }

    private func loadMoreComments() async {
        guard !loadingMoreComments, hasMoreComments else { return }
        loadingMoreComments = true
        moreCommentsFailed = false
        let next = commentPage + 1
        var existing = Set(comments.map(\.pid))
        defer { loadingMoreComments = false }
        // 移动版有时忽略 page 并重复返回第一页。桌面版公开分页同时适用于游客和登录用户。
        let page: [Comment]
        let hasMore: Bool
        if let d = try? await Self.fetchPage(tid: tid, page: next),
           Int(d.currentPage) == next {
            page = d.comments
            hasMore = d.currentPage < d.totalPages
        } else if let pair = try? await Deps.shared.hupuScraper.fetchReplyList(tid: tid, page: Int32(next)) {
            page = pair.first as? [Comment] ?? []
            hasMore = pair.second?.boolValue ?? false
        } else {
            moreCommentsFailed = !Task.isCancelled
            return
        }
        guard !Task.isCancelled, commentPage + 1 == next else { return }
        let more = page.filter { existing.insert($0.pid).inserted }
        guard !more.isEmpty || (page.isEmpty && !hasMore) else {
            moreCommentsFailed = true
            return
        }
        comments += more
        hasMoreComments = hasMore
        commentPage = next
    }

    private func reloadComments() async {
        guard let d = try? await Self.fetchPage(tid: tid, page: 1),
              !Task.isCancelled, d.currentPage == 1, !d.comments.isEmpty || comments.isEmpty else { return }
        desktop = d
        comments = d.comments
        isRecommended = d.isRecommended
        commentPage = 1
        hasMoreComments = d.currentPage < d.totalPages
        moreCommentsFailed = false
    }

    private func toggleLike(_ c: Comment) async {
        guard canInteract, let tidL = Int64(tid) else { return }
        let pidL = Int64(c.pid) ?? 0
        let puidL = Int64(c.authorPuid) ?? 0
        let fidL = Int64(fid) ?? 0
        do {
            if likedPids.contains(c.pid) {
                try await Deps.shared.desktopScraper.cancelLightReply(pid: pidL, tid: tidL, puid: puidL, fid: fidL)
                likedPids.remove(c.pid)
            } else {
                try await Deps.shared.desktopScraper.lightReply(pid: pidL, tid: tidL, puid: puidL, fid: fidL)
                likedPids.insert(c.pid)
            }
        } catch {}
    }

    private func submitReply(_ content: String, to target: Comment?) async -> Bool {
        guard canInteract else { return false }
        if let target, (Int64(target.pid) ?? 0) <= 0 { return false }
        let quoteId = target?.pid ?? "0"
        do {
            try await Deps.shared.desktopScraper.createReply(
                tid: tid, fid: fid, topicId: desktop?.topicId ?? "",
                quoteId: quoteId, content: content
            )
            await reloadComments()
            return true
        } catch {
            return false
        }
    }

    private func toggleCollect() async {
        guard let tidL = Int64(tid) else { return }
        do {
            if isCollected {
                try await Deps.shared.desktopScraper.uncollectThread(tid: tidL)
                isCollected = false
            } else {
                try await Deps.shared.desktopScraper.collectThread(tid: tidL)
                isCollected = true
            }
        } catch {}
    }

    private func toggleRecommend() async {
        guard let tidL = Int64(tid), let fidL = Int64(fid) else { return }
        do {
            let status: Int32 = isRecommended ? 0 : 1
            try await Deps.shared.desktopScraper.recommendThread(tid: tidL, fid: fidL, recommendStatus: status)
            isRecommended.toggle()
        } catch {}
    }
}

// MARK: - 回复输入面板

struct ReplySheet: View {
    let target: Comment?
    let signature: String
    let onSend: (String) async -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var imageUrls: [String] = []
    @State private var sending = false
    @State private var uploadingImages = false
    @State private var sendFailed = false

    var body: some View {
        UnifiedBackSheet(hasDraft: !text.isEmpty || !imageUrls.isEmpty, isBusy: sending || uploadingImages) { close in
            NavigationStack {
                VStack(spacing: 0) {
                    if let target {
                        ReplyQuoteView(username: target.username, content: target.content, lineLimit: 3)
                            .padding(.horizontal, 16).padding(.top, 10)
                    }
                    TextEditor(text: $text)
                        .font(Theme.font(15))
                        .frame(minHeight: 120, maxHeight: 200)
                        .padding(10)
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("说点什么…").foregroundStyle(Theme.textTertiary)
                                    .font(Theme.font(15)).padding(.horizontal, 15).padding(.vertical, 18)
                                    .allowsHitTesting(false)
                            }
                        }
                    ImageAttachBar(urls: $imageUrls, uploading: $uploadingImages, module: "reply-oss", path: "/reply")
                        .padding(.horizontal, 12)
                    if sendFailed {
                        Text("发送失败，草稿已保留")
                            .font(.footnote)
                            .foregroundStyle(Theme.red)
                            .padding(.top, 8)
                    }
                    Spacer()
                }
                .background(Theme.appBg)
                .navigationTitle("回复")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消", action: close).disabled(sending || uploadingImages) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("发送") {
                            let imgHtml = imageUrls.map { "<img src=\"\($0)\" />" }.joined()
                            var content = text + imgHtml
                            if !signature.isEmpty { content += "\n" + signature }
                            sending = true
                            Task {
                                let sent = await onSend(content)
                                sending = false
                                if sent { dismiss() } else { sendFailed = true }
                            }
                        }
                        .disabled((text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && imageUrls.isEmpty) || sending || uploadingImages)
                    }
                }
            }
        }
    }
}

// MARK: - 评论卡片

/// 评论行：父视图每次刷新（滚动位置变了、点了赞）都会重建所有行，闭包又没法比较；
/// 这里只比较真正影响显示的东西，没变的行就不重算。
struct CommentRow: View, Equatable {
    let comment: Comment
    var isLiked: Bool = false
    var onLike: (() -> Void)? = nil
    var onReply: (() -> Void)? = nil
    var onSubReplies: (() -> Void)? = nil

    static func == (a: Self, b: Self) -> Bool {
        a.comment === b.comment && a.isLiked == b.isLiked
            && (a.onLike == nil) == (b.onLike == nil)
            && (a.onReply == nil) == (b.onReply == nil)
            && (a.onSubReplies == nil) == (b.onSubReplies == nil)
    }

    var body: some View {
        CommentCardView(comment: comment, isLiked: isLiked, onLike: onLike, onReply: onReply, onSubReplies: onSubReplies)
    }
}

struct CommentCardView: View {
    let comment: Comment
    var isLiked: Bool = false
    var onLike: (() -> Void)? = nil
    var onReply: (() -> Void)? = nil
    var onSubReplies: (() -> Void)? = nil
    @State private var viewerImage: ViewerImage?

    /// 评论图片的显示大小（最大 160×200）：虎扑图片地址带原图尺寸（`_w_640_h_480`），没有就留 160×160。
    static func commentImageSize(_ url: String) -> CGSize {
        let maxSize = CGSize(width: 160, height: 200)
        guard let match = url.firstMatch(of: /_w_(\d+)_h_(\d+)/),
              let w = Double(match.1), let h = Double(match.2), w > 0, h > 0
        else { return CGSize(width: 160, height: 160) }
        let scale = min(maxSize.width / w, maxSize.height / h)
        return CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    }

    /// 点头像/昵称进发言人主页（对齐安卓：有 puid 且是桌面版评论才能点）
    private var userRoute: ProfileRoute? {
        comment.authorPuid.isEmpty || comment.desktopPage <= 0 ? nil : .userSpace(uid: comment.authorPuid)
    }

    private let inset: CGFloat = 12
    private let avatarSize: CGFloat = 34
    private var bodyInset: CGFloat { inset + avatarSize + 10 }

    var body: some View {
        let parsed = HTMLText.parseCached(comment.content)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                userLink {
                    Text(comment.username).font(Theme.font(13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                }
                if comment.isAuthor {
                    Text("楼主").font(Theme.font(10)).foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(Theme.red).clipShape(RoundedRectangle(cornerRadius: 3))
                }
                Spacer(minLength: 4)
                likeButton
            }
            .padding(.leading, bodyInset).padding(.trailing, inset)

            if !parsed.text.isEmpty || comment.quoteContent?.isEmpty == false {
                replyText(parsed.text)
                    .padding(.leading, bodyInset).padding(.trailing, inset)
            }
            ForEach(Array(parsed.images.enumerated()), id: \.offset) { _, url in
                imageRow(url)
            }

            HStack(spacing: 0) {
                Text(comment.time).font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                if !comment.location.isEmpty {
                    Text("  ·  \(comment.location)").font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if let onReply {
                    Button(action: onReply) {
                        Text("回复").font(Theme.font(11, weight: .bold)).foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Theme.appBg).clipShape(Capsule())
                    }
                    .padding(.trailing, 6)
                }
                if comment.replyCount > 0 {
                    if let onSubReplies {
                        Button(action: onSubReplies) {
                            Text("\(comment.replyCount) 回复 ›")
                                .font(Theme.font(11, weight: .medium)).foregroundStyle(Theme.red)
                        }
                    } else {
                        Text("\(comment.replyCount) 回复").font(Theme.font(11)).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .padding(.leading, bodyInset).padding(.trailing, inset)
        }
        .overlay(alignment: .topLeading) {
            userLink {
                AsyncImage(url: URL(string: comment.avatar)) { phase in
                    if case .success(let img) = phase { img.resizable().scaledToFill() } else { Theme.placeholder }
                }
                .frame(width: avatarSize, height: avatarSize).clipShape(Circle())
            }
            .padding(.leading, inset)
        }
        .padding(.vertical, inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.05), radius: 2, x: 0, y: 1)
        .fullScreenCover(item: $viewerImage) { ImageViewer(url: $0.url) }
    }

    /// 整行横跨卡片，头像下方留白也能进入楼中楼。图片独占自己的点击区域。
    private func imageRow(_ url: String) -> some View {
        let box = Self.commentImageSize(url)
        return HStack(spacing: 0) {
            imageMargin.frame(width: bodyInset).accessibilityHidden(true)
            AsyncImage(url: URL(string: url)) { phase in
                if case .success(let img) = phase { img.resizable().scaledToFit() }
                else { Color.clear }
            }
            .frame(width: box.width, height: box.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onTapGesture { viewerImage = ViewerImage(url) }
            imageMargin
        }
        .frame(height: box.height)
    }

    @ViewBuilder private var imageMargin: some View {
        if let onSubReplies {
            Button(action: onSubReplies) {
                Color.clear.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看这条评论的回复")
        } else {
            Color.clear
        }
    }

    /// 引用和正文整行可点，图片旁的空白使用相同的楼中楼入口。
    @ViewBuilder private func replyText(_ text: String) -> some View {
        let content = VStack(alignment: .leading, spacing: 5) {
            if let quote = comment.quoteContent, !quote.isEmpty {
                ReplyQuoteView(username: comment.quoteUsername, content: quote)
            }

            if !text.isEmpty {
                // 评论正文默认和主楼正文一样大（15），行距也接近主楼；字号跟「评论」比例走。
                Text(text).font(Theme.commentFont(15)).foregroundStyle(Theme.textPrimary)
                    .lineSpacing(Theme.commentScaled(5))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        if let onSubReplies {
            Button(action: onSubReplies) {
                content.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("查看这条评论的回复")
        } else {
            content
        }
    }

    @ViewBuilder private func userLink<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        if let userRoute {
            NavigationLink(value: userRoute.appRoute) { content() }.buttonStyle(.plain)
        } else {
            content()
        }
    }

    @ViewBuilder private var likeButton: some View {
        let count = comment.likeCount(liked: isLiked)
        if let onLike {
            Button(action: onLike) {
                Text("👍 \(count)").font(Theme.font(12)).foregroundStyle(isLiked ? Theme.red : Theme.textTertiary)
            }
        } else {
            Text("👍 \(count)").font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
        }
    }
}

// MARK: - 楼中楼（子回复）

struct SubRepliesView: View {
    let route: SubRepliesRoute

    @Environment(AppRouter.self) private var router
    @State private var replies: [Comment] = []
    @State private var loading = true
    @State private var failed = false

    private var parent: Comment { route.comment }

    var body: some View {
        ScrollView {
            // 不用懒加载，理由同帖子页（高度靠估算 → 滚动跳、底部留白）。
            VStack(spacing: 10) {
                CommentCardView(comment: parent)
                    .padding(.horizontal, 14).padding(.top, 10)
                HStack {
                    Text("全部回复 \(parent.replyCount)")
                        .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 20)

                if loading {
                    ProgressView().padding()
                } else if replies.isEmpty && failed {
                    Button {
                        Task { await load() }
                    } label: {
                        Text("回复加载失败，点此重试").font(Theme.font(13)).foregroundStyle(Theme.red).padding()
                    }
                } else if replies.isEmpty {
                    Text("暂无回复").font(Theme.font(13)).foregroundStyle(Theme.textTertiary).padding()
                } else {
                    ForEach(replies, id: \.pid) { c in
                        CommentCardView(
                            comment: c,
                            onSubReplies: c.pid.isEmpty ? nil : { openSubReplies(c) }
                        )
                        .padding(.horizontal, 14)
                    }
                }
            }
            .padding(.bottom, 20)
            .readableDetail()
        }
        .background(Theme.appBg)
        .navigationTitle("回复详情")
        .navigationBarTitleDisplayMode(.inline)
        .stableReplyInsets()
        .detailTabBarVisibility()
        .task { if loading { await load() } }
    }

    private func openSubReplies(_ comment: Comment) {
        router.push(SubRepliesRoute(tid: route.tid, comment: comment, useDesktop: route.useDesktop))
    }

    private func load() async {
        loading = true
        failed = false
        // 移动版和桌面版两个接口都能拿到楼中楼（桌面版不登录也行）：先用本来的那个，拿不到再换另一个。
        let sources: [() async throws -> [Comment]] = [
            { try await Deps.shared.hupuScraper.fetchSubReplies(tid: route.tid, parentPid: route.parentPid) },
            { try await Deps.shared.desktopScraper.fetchDesktopSubReplies(tid: route.tid, parentPid: route.parentPid) }
        ]
        var anyError = false
        for fetch in route.useDesktop ? sources.reversed() : sources {
            do {
                let list = try await fetch()
                if !list.isEmpty {
                    replies = list.unique(by: \.pid)
                    loading = false
                    return
                }
            } catch {
                anyError = true
            }
        }
        failed = anyError || parent.replyCount > 0
        loading = false
    }
}

// MARK: - HTML → 纯文本

enum HTMLText {
    private static let imgTag = #"(?i)<img(?:[^>"']|"[^"]*"|'[^']*')*>"#

    /// 拆出纯文本 + 图片 URL（评论正文用，图片单独用 AsyncImage 渲染）。
    private final class Parsed { let text: String; let images: [String]
        init(_ p: (text: String, images: [String])) { text = p.text; images = p.images } }
    private nonisolated(unsafe) static let cache: NSCache<NSString, Parsed> = {
        let c = NSCache<NSString, Parsed>(); c.countLimit = 2000; return c
    }()

    /// 同 `parse`，结果按内容缓存（评论行每次重建都要用）。
    static func parseCached(_ html: String) -> (text: String, images: [String]) {
        if let hit = cache.object(forKey: html as NSString) { return (hit.text, hit.images) }
        let p = parse(html)
        cache.setObject(Parsed(p), forKey: html as NSString)
        return p
    }

    static func parse(_ html: String) -> (text: String, images: [String]) {
        var images: [String] = []
        if let re = try? NSRegularExpression(pattern: "(?i)<img[^>]*src=[\"']([^\"']+)[\"']") {
            let ns = html as NSString
            for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
                var url = ns.substring(with: m.range(at: 1))
                if url.hasPrefix("//") { url = "https:" + url }
                if !url.isEmpty { images.append(url) }
            }
        }
        // 图片地址里可能带 `>`（七牛的 `thumbnail/225x>`），引号里的部分整个跳过，标签才不会提前截断、漏出半截地址。
        var s = html.replacingOccurrences(of: imgTag, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</p>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</div>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = decodeNumericEntities(s)
        return (s.trimmingCharacters(in: .whitespacesAndNewlines), images)
    }

    static func plain(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</p>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</div>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: imgTag, with: "[图]", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        s = decodeNumericEntities(s)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeNumericEntities(_ s: String) -> String {
        guard s.contains("&#"), let re = try? NSRegularExpression(pattern: "&#(x?)([0-9A-Fa-f]+);") else { return s }
        let ns = s as NSString
        let mutable = NSMutableString(string: s)
        let matches = re.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed()
        for m in matches {
            let isHex = ns.substring(with: m.range(at: 1)) == "x"
            let num = ns.substring(with: m.range(at: 2))
            if let code = UInt32(num, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(code) {
                mutable.replaceCharacters(in: m.range, with: String(scalar))
            }
        }
        return mutable as String
    }
}
