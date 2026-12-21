//
//  ProfileView.swift
//  HupuX
//
//  我的：未登录显示登录入口；登录后显示个人资料（头图/头像/昵称/等级/属地/统计）。
//  对齐安卓 ProfileScreen。
//

import SwiftUI
import Shared

struct ProfileView: View {
    @Environment(AppRouter.self) private var router
    @ObservedObject private var session = Session.shared
    @State private var profile: UserProfile?
    @State private var loading = false
    @State private var errorText: String?
    @State private var showLogin = false
    @State private var loginHasDraft = false
    @State private var scrollPosition: String?

    var body: some View {
        AdaptiveTab(tab: .profile, prompt: "选择要查看的记录", symbol: "person.crop.circle") { layout in
            Group {
                if !session.isLoggedIn {
                    notLoggedIn
                } else if let profile {
                    profileContent(profile, layout: layout)
                } else if loading {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 12) {
                        Text(errorText ?? "加载失败").font(.caption).foregroundStyle(Theme.textSecondary)
                        Button("重试") { Task { await load() } }.foregroundStyle(Theme.red)
                        historyLink
                        Button("退出登录") { logout() }.foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Theme.appBg)
        } sidebar: { expanded in
            if let profile, session.isLoggedIn {
                sidebarProfile(profile, expanded: expanded)
                SidebarRow(title: "消息", icon: "bell", expanded: expanded,
                           count: session.unreadCount > 0 ? session.unreadCount : nil) {
                    router.show(ProfileRoute.messages)
                }
                SidebarRow(title: "发帖", icon: "doc.text", expanded: expanded, count: Int(profile.postCount)) {
                    router.show(ProfileRoute.threads(uid: profile.uid))
                }
                SidebarRow(title: "回帖", icon: "bubble.left", expanded: expanded, count: Int(profile.replyCount)) {
                    router.show(ProfileRoute.replies(uid: profile.uid))
                }
                SidebarRow(title: "推荐", icon: "hand.thumbsup", expanded: expanded) {
                    router.show(ProfileRoute.recommends(uid: profile.uid))
                }
                SidebarRow(title: "收藏", icon: "bookmark", expanded: expanded) {
                    router.show(ProfileRoute.favorites)
                }
            } else if !session.isLoggedIn {
                SidebarRow(title: "登录", icon: "person.crop.circle", expanded: expanded) {
                    showLogin = true
                }
            }
            SidebarRow(title: "浏览历史", icon: "clock.arrow.circlepath", expanded: expanded) {
                router.show(ProfileRoute.history)
            }
        }
        .sheet(isPresented: $showLogin, onDismiss: { loginHasDraft = false }) {
            UnifiedBackSheet(hasDraft: loginHasDraft) { close in
                NavigationStack {
                    LoginWebView(hasDraft: $loginHasDraft) { cookie in
                        session.setCookie(cookie)
                        showLogin = false
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("登录虎扑")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消", action: close) }
                    }
                }
            }
        }
        .task { if session.isLoggedIn && profile == nil { await load() } }
        .onChange(of: session.isLoggedIn) {
            if session.isLoggedIn { Task { await load() } } else { profile = nil }
        }
    }

    // MARK: 未登录

    private var notLoggedIn: some View {
        VStack(spacing: 14) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 64))
                .foregroundStyle(Theme.textTertiary)
            Text("登录后查看个人信息")
                .font(Theme.font(16, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
            Text("发帖、点赞、关注等功能需要登录")
                .font(Theme.font(13))
                .foregroundStyle(Theme.textTertiary)
            Button { showLogin = true } label: {
                Text("登录虎扑")
                    .font(Theme.font(15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 40).padding(.vertical, 12)
                    .background(Theme.red)
                    .clipShape(Capsule())
            }
            .padding(.top, 6)
            historyLink
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var historyLink: some View {
        TabRouteLink(value: ProfileRoute.history) {
            Label("浏览历史", systemImage: "clock.arrow.circlepath")
                .font(Theme.font(15, weight: .medium))
                .foregroundStyle(Theme.textPrimary)
                .frame(minHeight: 44)
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
        }
    }

    // MARK: 已登录

    private func sidebarProfile(_ profile: UserProfile, expanded: Bool) -> some View {
        HStack(spacing: 8) {
            AsyncImage(url: URL(string: profile.avatar)) { phase in
                if let image = phase.image { image.resizable().scaledToFill() }
                else { Image(systemName: "person.crop.circle.fill").resizable().scaledToFit() }
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())
            .accessibilityHidden(true)

            if expanded {
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.nickname).font(.subheadline.bold()).lineLimit(1)
                    Text(profile.levelDesc).font(.caption).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(profile.nickname)
    }

    private func profileContent(_ p: UserProfile, layout: TabLayout) -> some View {
        let detailOpen = layout == .split && router.hasDetail(.profile)
        return ScrollView {
            VStack(spacing: 12) {
                header(p, safeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)).id("profile")
                statsCard(p).id("stats")
                if layout == .compact { entriesCard(p).id("entries") }
                Button("退出登录") { logout() }
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, 8)
                    .id("logout")
            }
            .scrollTargetLayout()
            .padding(.bottom, 20)
        }
        .scrollPosition(id: $scrollPosition)
    }

    private func header(_ p: UserProfile, safeAreaEdges: Edge.Set) -> some View {
        VStack {
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                AsyncImage(url: URL(string: p.avatar)) { phase in
                    if case .success(let img) = phase { img.resizable().scaledToFill() }
                    else { Color.white.opacity(0.2) }
                }
                .frame(width: 64, height: 64)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.6), lineWidth: 2))

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(p.nickname)
                            .font(Theme.font(20, weight: .heavy))
                            .foregroundStyle(.white)
                        if !p.levelDesc.isEmpty {
                            Text(p.levelDesc)
                                .font(Theme.font(11))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.white.opacity(0.25))
                                .clipShape(Capsule())
                        }
                    }
                    HStack(spacing: 10) {
                        if !p.regTimeStr.isEmpty {
                            Text(p.regTimeStr).font(Theme.font(12)).foregroundStyle(.white.opacity(0.8))
                        }
                        if !p.location.isEmpty {
                            Text(p.location).font(Theme.font(12)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 20)
        }
        .frame(height: 140)
        .background(
            LinearGradient(colors: Theme.headerColors, startPoint: .top, endPoint: .bottom),
            ignoresSafeAreaEdges: safeAreaEdges
        )
    }

    private func statsCard(_ p: UserProfile) -> some View {
        HStack {
            stat("\(p.followCount)", "关注")
            stat("\(p.beFollowCount)", "粉丝")
            stat("\(p.postCount)", "发帖")
            stat("\(p.replyCount)", "回复")
            stat("\(p.beRecommendCount)", "被推荐")
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 14)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.textPrimary)
            Text(label).font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private func entriesCard(_ p: UserProfile) -> some View {
        VStack(spacing: 0) {
            entryRow(icon: "doc.text", label: "我的发帖", route: .threads(uid: p.uid))
            divider
            entryRow(icon: "bubble.left", label: "我的回复", route: .replies(uid: p.uid))
            divider
            entryRow(icon: "hand.thumbsup", label: "我的推荐", route: .recommends(uid: p.uid))
            divider
            entryRow(icon: "bookmark", label: "我的收藏", route: .favorites)
            divider
            entryRow(icon: "clock.arrow.circlepath", label: "浏览历史", route: .history)
            divider
            entryRow(icon: "bell", label: "消息中心", route: .messages)
        }
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 14)
    }

    private var divider: some View {
        Divider().padding(.leading, 48)
    }

    private func entryRow(icon: String, label: String, route: ProfileRoute) -> some View {
        TabRouteLink(value: route) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Theme.red).frame(width: 24)
                Text(label).font(Theme.font(15)).foregroundStyle(Theme.textPrimary)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 逻辑

    private func logout() {
        session.logout()
        profile = nil
        router.popToRoot(.profile)
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            profile = try await Deps.shared.profileRepository.fetchProfile()
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
