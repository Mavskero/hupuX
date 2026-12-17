//
//  ZoneListView.swift
//  HupuX
//
//  发现（专区列表）：
//  - 初始全宽展示，不分屏；进入某专区后仍全宽，点开具体帖子时再展开右侧分栏阅读区；
//  - 侧边栏默认仅显示「全部专区」，用户可自行固定能看到帖子的具体专区（展示真实专区 Logo）。
//

import SwiftUI
import Shared

struct ZoneListView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var catalog = ZoneCatalogCache.shared
    @State private var pinnedStore = PinnedZonesStore.shared
    @State private var recommendStore = HomeRecommendZonesStore.shared
    @State private var selectedCategory: Int32?
    @State private var tabDragOffset: CGFloat = 0
    @State private var showPinManager = false

    // nil 是「全部」，接口返回的 0 是「热门」。
    private var categoryTabs: [Int32?] {
        [nil] + catalog.categories.map { $0.categoryId }
    }

    private var currentZoneId: Int32? {
        router.currentPrimaryZoneId(for: .discover)
    }

    var body: some View {
        AdaptiveTab(tab: .discover, prompt: "选择一个专区", symbol: "square.grid.2x2") { layout in
            let detailOpen = layout == .split && router.hasDetail(.discover)
            VStack(spacing: 0) {
                RedTitleBar("发现专区", safeAreaEdges: layout.headerSafeAreaEdges(detailOpen: detailOpen)) {
                    Button { showPinManager = true } label: {
                        Image(systemName: "pin.circle")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("管理侧栏固定专区")
                }
                .splitColumnWidth()
                if !catalog.categories.isEmpty {
                    categoryFilterBar
                }
                content(columns: layout.feedColumns(detailOpen: detailOpen))
            }
            .background(Theme.appBg)
        } sidebar: { expanded in
            SidebarRow(
                title: "全部专区",
                icon: "square.grid.2x2",
                expanded: expanded,
                selected: currentZoneId == nil,
                resetsStack: true
            ) {
                switchZone(to: -1) { router.popToRoot(.discover) }
            }

            if !pinnedStore.zones.isEmpty {
                Divider().overlay(.white.opacity(0.28)).padding(.vertical, 5)
                ForEach(Array(pinnedStore.zones.enumerated()), id: \.element.id) { index, zone in
                    SidebarRow(
                        title: zone.topicName,
                        expanded: expanded,
                        selected: currentZoneId == zone.topicId,
                        resetsStack: false,
                        iconOnly: true
                    ) {
                        switchZone(to: Double(index)) {
                            router.show(ZoneRoute(topicId: zone.topicId, name: zone.topicName), on: .discover)
                        }
                    } iconView: {
                        SidebarZoneLogo(url: zone.topicLogo, fallbackName: zone.topicName, size: 34)
                    }
                }
            }

            Divider().overlay(.white.opacity(0.28)).padding(.vertical, 5)
            SidebarRow(
                title: "固定专区",
                icon: "pin",
                expanded: expanded,
                resetsStack: false
            ) {
                showPinManager = true
            }
        }
        .sheet(isPresented: $showPinManager) {
            ZonePickerSheet(mode: .discoverPins)
        }
        .task {
            await catalog.loadIfNeeded()
        }
    }

    /// The row of the zone on show: -1 for 全部专区, the pinned index, or between the two for a zone
    /// that is not pinned.
    private var currentRow: Double {
        guard let id = currentZoneId else { return -1 }
        if let index = pinnedStore.zones.firstIndex(where: { $0.topicId == id }) { return Double(index) }
        return -0.5
    }

    /// Switches the list column to another sidebar row, pushing up for a row further down and
    /// pulling down for one further up, like the tab buttons.
    private func switchZone(to row: Double, _ change: () -> Void) {
        let from = currentRow
        guard from != row else {
            change()
            return
        }
        ZoneColumnTransition.perform(tab: .discover, from: from, to: row, reduceMotion: reduceMotion, change: change)
    }

    private var categoryFilterBar: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "全部", id: nil)
                        ForEach(catalog.categories, id: \.categoryId) { cat in
                            categoryChip(
                                title: cat.categoryId == 0 ? "热门" : cat.name,
                                id: cat.categoryId
                            )
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
                .contentMargins(.vertical, 0, for: .scrollContent)
                .onChange(of: selectedCategory) { _, next in
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
            }
            .frame(height: 48)
            .clipped()
        }
        .background(Theme.cardBg)
        .overlay(alignment: .bottom) { Divider().opacity(0.4) }
    }

    private func categoryChip(title: String, id: Int32?) -> some View {
        let sel = selectedCategory == id
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedCategory = id
            }
        } label: {
            Text(title)
                .font(Theme.font(13, weight: sel ? .bold : .regular))
                .foregroundStyle(sel ? .white : Theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(sel ? Theme.red : Theme.appBg, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
        .id(id)
    }

    @ViewBuilder
    private func content(columns: [GridItem]) -> some View {
        if catalog.loading && catalog.categories.isEmpty {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorText = catalog.errorText, catalog.categories.isEmpty {
            VStack(spacing: 12) {
                Text("加载失败").foregroundStyle(Theme.textPrimary)
                Text(errorText).font(.caption).foregroundStyle(Theme.textSecondary)
                Button("重试") { Task { await catalog.loadIfNeeded(force: true) } }.foregroundStyle(Theme.red)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let visible = catalog.categories.filter { selectedCategory == nil || $0.categoryId == selectedCategory }
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(visible, id: \.categoryId) { item in
                        sectionCard(title: item.categoryId == 0 ? "热门专区" : item.name) {
                            if item.categoryId == 0 {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 6)], spacing: 10) {
                                    ForEach(item.zones.prefix(7), id: \.topicId) { hotIcon($0) }
                                }
                                .padding(.horizontal, 8)
                            } else {
                                LazyVGrid(columns: columns, spacing: 0) {
                                    ForEach(item.zones, id: \.topicId) { zoneRow($0) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .offset(x: tabDragOffset)
            }
            .hupuRefreshable { await catalog.loadIfNeeded(force: true) }
            .id(selectedCategory)
            .background {
                ZoneTabSwipe(tabs: categoryTabs, selection: $selectedCategory, offset: $tabDragOffset)
            }
            .onChange(of: categoryTabs) { _, tabs in
                if !tabs.contains(selectedCategory) { selectedCategory = nil }
            }
        }
    }

    private func sectionCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(Theme.font(13, weight: .bold))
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
        TabRouteLink(value: ZoneRoute(topicId: zone.topicId, name: zone.topicName), highlightsSelection: false) {
            VStack(spacing: 5) {
                ZoneLogoView(url: zone.topicLogo, size: 48)
                Text(zone.topicName)
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.vertical, 4)
        }
        .contextMenu { zoneContextMenu(zone) }
    }

    private func zoneRow(_ zone: Zone) -> some View {
        let pinned = pinnedStore.isPinned(zone.topicId)
        return TabRouteLink(value: ZoneRoute(topicId: zone.topicId, name: zone.topicName), highlightsSelection: false) {
            HStack(spacing: 12) {
                ZoneLogoView(url: zone.topicLogo, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(zone.topicName)
                        .font(Theme.font(15, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if !zone.count.isEmpty {
                        Text("\(zone.count) 成员")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                Spacer(minLength: 4)
                if pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.red)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .contextMenu { zoneContextMenu(zone) }
    }

    @ViewBuilder
    private func zoneContextMenu(_ zone: Zone) -> some View {
        let saved = SavedZone(zone: zone)
        let pinned = pinnedStore.isPinned(zone.topicId)
        let inRec = recommendStore.isSelected(zone.topicId)
        Button {
            pinnedStore.toggle(saved)
        } label: {
            Label(pinned ? "从发现侧栏取消固定" : "固定到发现侧栏", systemImage: pinned ? "pin.slash" : "pin")
        }
        Button {
            recommendStore.toggle(saved)
        } label: {
            Label(inRec ? "从首页推荐移除" : "加入首页推荐专区", systemImage: inRec ? "minus.circle" : "plus.circle")
        }
    }
}
