//
//  ZoneListView.swift
//  HupuX
//
//  发现（专区列表）：热门专区图标网格 + 各分类专区行。对齐安卓 ZoneListScreen。
//

import SwiftUI
import Shared

struct ZoneListView: View {
    @State private var categories: [ZoneCategory] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var selectedCategory: Int32?
    @State private var visibleCategory: Int32?

    var body: some View {
        AdaptiveTab(tab: .discover, prompt: "选择一个专区", symbol: "square.grid.2x2") { layout in
            VStack(spacing: 0) {
                RedTitleBar("发现专区", fillsHorizontalSafeArea: layout != .split)
                content(category: layout == .compact ? nil : selectedCategory)
            }
            .background(Theme.appBg)
            .hupuStatusBar(lightContent: layout == .portrait || ThemeSettings.shared.amoled)
        } sidebar: { expanded in
            SidebarRow(title: "全部专区", icon: "square.grid.2x2", expanded: expanded, selected: selectedCategory == nil) {
                selectCategory(nil)
            }
            ForEach(categories, id: \.categoryId) { category in
                SidebarRow(title: category.categoryId == 0 ? "热门专区" : category.name,
                           icon: category.categoryId == 0 ? "flame" : "folder",
                           expanded: expanded, selected: category.categoryId == selectedCategory,
                           count: category.zones.count) {
                    selectCategory(category.categoryId)
                }
            }
        }
        .task { if categories.isEmpty { await load() } }
    }

    private func selectCategory(_ category: Int32?) {
        selectedCategory = category
        visibleCategory = category ?? categories.first?.categoryId
    }

    @ViewBuilder private func content(category: Int32?) -> some View {
        if loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText {
            VStack(spacing: 12) {
                Text("加载失败").foregroundStyle(Theme.textPrimary)
                Text(errorText).font(.caption).foregroundStyle(Theme.textSecondary)
                Button("重试") { Task { await load() } }.foregroundStyle(Theme.red)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(categories.filter { category == nil || $0.categoryId == category }, id: \.categoryId) { item in
                        sectionCard(title: item.categoryId == 0 ? "热门专区" : item.name) {
                            if item.categoryId == 0 {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 50), spacing: 4)], spacing: 8) {
                                    ForEach(item.zones.prefix(6), id: \.topicId) { hotIcon($0) }
                                }
                                .padding(.horizontal, 8)
                            } else {
                                VStack(spacing: 0) {
                                    ForEach(item.zones, id: \.topicId) { zoneRow($0) }
                                }
                            }
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .scrollPosition(id: $visibleCategory)
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 8)
            content()
                .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func hotIcon(_ zone: Zone) -> some View {
        TabRouteLink(value: ZoneRoute(topicId: zone.topicId, name: zone.topicName)) {
            VStack(spacing: 4) {
                logo(zone.topicLogo, size: 48)
                Text(zone.topicName)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }

    private func zoneRow(_ zone: Zone) -> some View {
        TabRouteLink(value: ZoneRoute(topicId: zone.topicId, name: zone.topicName)) {
            HStack(spacing: 12) {
                logo(zone.topicLogo, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(zone.topicName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(zone.count) 成员")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func logo(_ url: String, size: CGFloat) -> some View {
        AsyncImage(url: URL(string: url)) { phase in
            if case .success(let img) = phase { img.resizable().scaledToFill() }
            else { Theme.appBg }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            categories = try await Deps.shared.zoneRepository.getZoneList()
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
