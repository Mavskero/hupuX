import SwiftUI

struct PostHistoryView: View {
    @ObservedObject private var session = Session.shared
    @Environment(AppRouter.self) private var router
    @Environment(\.isSplitDetailOpen) private var splitOpen
    @Environment(\.calendar) private var calendar
    @State private var confirmClear = false

    private var history: PostHistory { session.history }

    var body: some View {
        Group {
            if history.entries.isEmpty {
                ContentUnavailableView {
                    Label("暂无浏览历史", systemImage: "clock.arrow.circlepath")
                } description: {
                    Text("看过的帖子会保存在本机，最多保留最近 \(PostHistory.limit) 条。")
                }
            } else {
                let days = Dictionary(grouping: history.entries) { calendar.startOfDay(for: $0.viewedAt) }
                List {
                    ForEach(days.keys.sorted(by: >), id: \.self) { date in
                        Section {
                            ForEach(days[date] ?? []) { entry in
                                let route = PostRoute(tid: entry.id, resumeReading: true)
                                let selected = splitOpen && router.selectedDetailRoute(for: .profile) == route.appRoute
                                TabRouteLink(value: route, highlightsSelection: false) {
                                    row(entry)
                                }
                                .accessibilityAddTraits(selected ? .isSelected : [])
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Theme.cardBg.overlay(Theme.red.opacity(selected ? 0.09 : 0)))
                                .swipeActions {
                                    Button("删除", systemImage: "trash", role: .destructive) {
                                        history.remove(entry)
                                    }
                                }
                                .contextMenu {
                                    Button("删除这条记录", systemImage: "trash", role: .destructive) {
                                        history.remove(entry)
                                    }
                                }
                            }
                        } header: {
                            Text(dayTitle(date))
                                .font(Theme.font(14, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.appBg)
        .navigationTitle("浏览历史")
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .toolbar {
            if !history.entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("清空") { confirmClear = true }
                        .foregroundStyle(Theme.red)
                }
            }
        }
        .alert("清空浏览历史？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { history.clear() }
        } message: {
            Text(session.isLoggedIn ? "将删除当前账号在本机的全部浏览记录，无法恢复。" : "将删除本机的全部游客浏览记录，无法恢复。")
        }
        .onChange(of: ObjectIdentifier(history)) { confirmClear = false }
    }

    private func dayTitle(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "今天" }
        if calendar.isDateInYesterday(date) { return "昨天" }
        return date.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN")))
    }

    private func row(_ entry: PostHistory.Entry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.title)
                .font(Theme.titleFont(16, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                if !entry.topic.isEmpty {
                    Text(entry.topic).foregroundStyle(Theme.red)
                }
                if !entry.author.isEmpty {
                    Text(entry.author).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Text(entry.viewedAt, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize()
            }
            .font(Theme.font(12))
            .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}
