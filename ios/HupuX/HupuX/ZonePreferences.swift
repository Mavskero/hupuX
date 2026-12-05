//
//  ZonePreferences.swift
//  HupuX
//
//  管理两项用户自定义专区配置：
//  1. 发现页侧边栏固定专区（PinnedZonesStore）：默认空（侧栏仅显示「全部专区」），
//     仅允许固定层级到能看到帖子的具体专区（leaf Zone），展示真实专区 Logo；
//  2. 首页推荐页涉及的专区（HomeRecommendZonesStore）：默认空（全站官方推荐），
//     用户选择若干专区后，首页推荐流只展示所选专区的帖子。
//

import Observation
import SwiftUI
import Shared

struct SavedZone: Codable, Hashable, Identifiable, Sendable {
    let topicId: Int32
    var topicName: String
    var topicLogo: String

    var id: Int32 { topicId }

    init(topicId: Int32, topicName: String, topicLogo: String) {
        self.topicId = topicId
        self.topicName = topicName
        self.topicLogo = Self.normalizeLogo(topicLogo)
    }

    init(zone: Zone) {
        self.init(topicId: zone.topicId, topicName: zone.topicName, topicLogo: zone.topicLogo)
    }

    init(followed: FollowedZoneEntity) {
        self.init(topicId: followed.topicId, topicName: followed.topicName, topicLogo: followed.topicLogo)
    }

    static func normalizeLogo(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") { return "https://" + trimmed.dropFirst(7) }
        if trimmed.hasPrefix("//") { return "https:" + trimmed }
        return trimmed
    }
}

// MARK: - 专区目录内存缓存

@MainActor
@Observable
final class ZoneCatalogCache {
    static let shared = ZoneCatalogCache()

    private(set) var categories: [ZoneCategory] = []
    private(set) var loading = false
    private(set) var errorText: String?

    private init() {}

    func loadIfNeeded(force: Bool = false) async {
        if !force, !categories.isEmpty { return }
        guard !loading else { return }
        loading = true
        errorText = nil
        do {
            let list = try await Deps.shared.zoneRepository.getZoneList()
            categories = list
            // 同步刷新已固定 / 已选推荐专区的最新 Logo 与名称
            let byId = Dictionary(
                list.flatMap(\.zones).map { ($0.topicId, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            PinnedZonesStore.shared.refreshMetadata(from: byId)
            HomeRecommendZonesStore.shared.refreshMetadata(from: byId)
        } catch {
            if categories.isEmpty {
                errorText = error.localizedDescription
            }
        }
        loading = false
    }
}

// MARK: - 发现侧栏固定专区（默认仅显示「全部专区」）

@MainActor
@Observable
final class PinnedZonesStore {
    static let shared = PinnedZonesStore()

    private static let key = "discover.pinnedZones.v1"
    private let defaults = UserDefaults.standard

    private(set) var zones: [SavedZone] = []

    private init() {
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SavedZone].self, from: data) {
            self.zones = decoded.filter { $0.topicId > 0 }.unique(by: \.topicId)
        }
    }

    func isPinned(_ topicId: Int32) -> Bool {
        zones.contains { $0.topicId == topicId }
    }

    func pin(_ zone: SavedZone) {
        guard zone.topicId > 0 else { return }
        if let idx = zones.firstIndex(where: { $0.topicId == zone.topicId }) {
            if !zone.topicLogo.isEmpty { zones[idx].topicLogo = zone.topicLogo }
            if !zone.topicName.isEmpty { zones[idx].topicName = zone.topicName }
        } else {
            zones.append(zone)
        }
        persist()
    }

    func unpin(_ topicId: Int32) {
        zones.removeAll { $0.topicId == topicId }
        persist()
    }

    func toggle(_ zone: SavedZone) {
        if isPinned(zone.topicId) {
            unpin(zone.topicId)
        } else {
            pin(zone)
        }
    }

    func canMoveUp(_ topicId: Int32) -> Bool {
        guard let idx = zones.firstIndex(where: { $0.topicId == topicId }) else { return false }
        return idx > 0
    }

    func canMoveDown(_ topicId: Int32) -> Bool {
        guard let idx = zones.firstIndex(where: { $0.topicId == topicId }) else { return false }
        return idx < zones.count - 1
    }

    func moveUp(_ topicId: Int32) {
        guard let idx = zones.firstIndex(where: { $0.topicId == topicId }), idx > 0 else { return }
        zones.swapAt(idx, idx - 1)
        persist()
    }

    func moveDown(_ topicId: Int32) {
        guard let idx = zones.firstIndex(where: { $0.topicId == topicId }), idx < zones.count - 1 else { return }
        zones.swapAt(idx, idx + 1)
        persist()
    }

    func updateMetadata(topicId: Int32, name: String, logo: String) {
        guard let idx = zones.firstIndex(where: { $0.topicId == topicId }) else { return }
        var changed = false
        let normLogo = SavedZone.normalizeLogo(logo)
        if !normLogo.isEmpty, zones[idx].topicLogo != normLogo {
            zones[idx].topicLogo = normLogo
            changed = true
        }
        if !name.isEmpty, zones[idx].topicName != name {
            zones[idx].topicName = name
            changed = true
        }
        if changed { persist() }
    }

    func refreshMetadata(from map: [Int32: Zone]) {
        var changed = false
        for i in zones.indices {
            if let z = map[zones[i].topicId] {
                let norm = SavedZone.normalizeLogo(z.topicLogo)
                if !norm.isEmpty && zones[i].topicLogo != norm {
                    zones[i].topicLogo = norm
                    changed = true
                }
                if !z.topicName.isEmpty && zones[i].topicName != z.topicName {
                    zones[i].topicName = z.topicName
                    changed = true
                }
            }
        }
        if changed { persist() }
    }

    func clearAll() {
        zones = []
        defaults.removeObject(forKey: Self.key)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(zones) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

// MARK: - 首页推荐页自定义专区（默认空 = 全站推荐）

@MainActor
@Observable
final class HomeRecommendZonesStore {
    static let shared = HomeRecommendZonesStore()

    private static let key = "home.recommendZones.v1"
    private let defaults = UserDefaults.standard

    private(set) var zones: [SavedZone] = []

    var isCustom: Bool { !zones.isEmpty }
    var signature: [Int32] { zones.map(\.topicId) }

    private init() {
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([SavedZone].self, from: data) {
            self.zones = decoded.filter { $0.topicId > 0 }.unique(by: \.topicId)
        }
    }

    func isSelected(_ topicId: Int32) -> Bool {
        zones.contains { $0.topicId == topicId }
    }

    func toggle(_ zone: SavedZone) {
        guard zone.topicId > 0 else { return }
        if let idx = zones.firstIndex(where: { $0.topicId == zone.topicId }) {
            zones.remove(at: idx)
        } else {
            zones.append(zone)
        }
        persist()
    }

    func selectAll(_ list: [SavedZone]) {
        var existing = Set(zones.map(\.topicId))
        for item in list where item.topicId > 0 && !existing.contains(item.topicId) {
            zones.append(item)
            existing.insert(item.topicId)
        }
        persist()
    }

    func deselectAll(_ list: [SavedZone]) {
        let removeIds = Set(list.map(\.topicId))
        zones.removeAll { removeIds.contains($0.topicId) }
        persist()
    }

    func setZones(_ list: [SavedZone]) {
        zones = list.filter { $0.topicId > 0 }.unique(by: \.topicId)
        persist()
    }

    func resetToAll() {
        zones = []
        defaults.removeObject(forKey: Self.key)
    }

    func refreshMetadata(from map: [Int32: Zone]) {
        var changed = false
        for i in zones.indices {
            if let z = map[zones[i].topicId] {
                let norm = SavedZone.normalizeLogo(z.topicLogo)
                if !norm.isEmpty && zones[i].topicLogo != norm {
                    zones[i].topicLogo = norm
                    changed = true
                }
            }
        }
        if changed { persist() }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(zones) {
            defaults.set(data, forKey: Self.key)
        }
    }
}

// MARK: - 真实专区 Logo 视图（列表 & 侧边栏通用）

struct ZoneLogoView: View {
    let url: String
    var size: CGFloat = 36
    var cornerRadius: CGFloat? = nil

    private var normalizedURL: URL? {
        let s = SavedZone.normalizeLogo(url)
        return s.isEmpty ? nil : URL(string: s)
    }

    var body: some View {
        Group {
            if let normalizedURL {
                AsyncImage(url: normalizedURL) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius ?? size / 2, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            Theme.placeholder
            Image(systemName: "rectangle.grid.1x2")
                .font(.system(size: size * 0.45, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

/// 侧边栏专用专区 Logo：带浅白衬底与细描边，保证深色/红蓝球队 Logo 在红色或纯黑侧栏上都清晰锐利。
struct SidebarZoneLogo: View {
    let url: String
    let fallbackName: String
    var size: CGFloat = 24

    private var normalizedURL: URL? {
        let s = SavedZone.normalizeLogo(url)
        return s.isEmpty ? nil : URL(string: s)
    }

    var body: some View {
        let radius = max(6, (size * 0.26).rounded())
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(.white.opacity(0.92))
            if let normalizedURL {
                AsyncImage(url: normalizedURL) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFill()
                    } else {
                        fallbackLetter
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                fallbackLetter
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(.white.opacity(0.35), lineWidth: 0.75)
        )
    }

    private var fallbackLetter: some View {
        Text(String(fallbackName.prefix(1)))
            .font(.system(size: size * 0.5, weight: .bold))
            .foregroundStyle(Theme.red)
    }
}

// MARK: - 通用专区选择器弹窗（首页推荐专区 / 发现侧栏固定专区共用）

struct ZonePickerSheet: View {
    enum Mode {
        case homeRecommend
        case discoverPins

        var title: String {
            switch self {
            case .homeRecommend: "首页推荐专区"
            case .discoverPins:  "管理侧栏固定专区"
            }
        }

        var subtitle: String {
            switch self {
            case .homeRecommend:
                "勾选你想在首页「推荐」看到的专区；不选则显示全站默认推荐。"
            case .discoverPins:
                "选择要固定在发现页侧边栏的专区（仅支持能直接看到帖子的具体专区）。"
            }
        }
    }

    let mode: Mode

    @State private var catalog = ZoneCatalogCache.shared
    @State private var pinnedStore = PinnedZonesStore.shared
    @State private var recommendStore = HomeRecommendZonesStore.shared
    @State private var searchText = ""
    @State private var followedZones: [FollowedZoneEntity] = []

    private var activeList: [SavedZone] {
        switch mode {
        case .homeRecommend: recommendStore.zones
        case .discoverPins:  pinnedStore.zones
        }
    }

    private func isChosen(_ topicId: Int32) -> Bool {
        switch mode {
        case .homeRecommend: recommendStore.isSelected(topicId)
        case .discoverPins:  pinnedStore.isPinned(topicId)
        }
    }

    private func toggle(_ zone: Zone) {
        let saved = SavedZone(zone: zone)
        switch mode {
        case .homeRecommend: recommendStore.toggle(saved)
        case .discoverPins:  pinnedStore.toggle(saved)
        }
    }

    private var filteredCategories: [ZoneCategory] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return catalog.categories }
        return catalog.categories.compactMap { cat in
            let hits = cat.zones.filter { $0.topicName.localizedStandardContains(q) }
            guard !hits.isEmpty else { return nil }
            return ZoneCategory(categoryId: cat.categoryId, name: cat.name, zones: hits)
        }
    }

    var body: some View {
        UnifiedBackSheet(hasDraft: false) { close in
            NavigationStack {
                VStack(spacing: 0) {
                    searchBar
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(mode.subtitle)
                                .font(Theme.font(12))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 4)

                            quickActionsBar
                            selectedSection

                            if catalog.loading && catalog.categories.isEmpty {
                                ProgressView("正在加载全部专区…")
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 40)
                            } else if let err = catalog.errorText, catalog.categories.isEmpty {
                                VStack(spacing: 10) {
                                    Text("加载专区列表失败").foregroundStyle(Theme.textPrimary)
                                    Text(err).font(.caption).foregroundStyle(Theme.textSecondary)
                                    Button("重试") { Task { await catalog.loadIfNeeded(force: true) } }
                                        .foregroundStyle(Theme.red)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                            } else if filteredCategories.isEmpty {
                                Text("没有匹配的专区")
                                    .font(Theme.font(13))
                                    .foregroundStyle(Theme.textTertiary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 32)
                            } else {
                                ForEach(filteredCategories, id: \.categoryId) { cat in
                                    categoryCard(cat)
                                }
                            }
                        }
                        .padding(14)
                    }
                }
                .background(Theme.appBg)
                .navigationTitle(mode.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成", action: close)
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.red)
                    }
                }
            }
            .task {
                await catalog.loadIfNeeded()
                if mode == .homeRecommend {
                    followedZones = (try? await Deps.shared.followedZonesRepository.getAllOnce()) ?? []
                }
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.textTertiary)
            TextField("搜索具体专区（如 独行侠、步行街、湿乎乎…）", text: $searchText)
                .font(Theme.font(14))
                .foregroundStyle(Theme.textPrimary)
            if !searchText.isEmpty {
                Button { searchText = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.cardBg, in: Capsule())
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Theme.appBg)
    }

    @ViewBuilder
    private var quickActionsBar: some View {
        HStack(spacing: 8) {
            if mode == .homeRecommend {
                if !followedZones.isEmpty {
                    Button {
                        recommendStore.selectAll(followedZones.map { SavedZone(followed: $0) })
                    } label: {
                        Label("导入已关注 (\(followedZones.count))", systemImage: "star")
                            .font(Theme.font(12, weight: .medium))
                            .foregroundStyle(Theme.red)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.red.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if recommendStore.isCustom {
                    Button {
                        recommendStore.resetToAll()
                    } label: {
                        Text("恢复全站推荐")
                            .font(Theme.font(12, weight: .medium))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.cardBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            } else if !pinnedStore.zones.isEmpty {
                Button {
                    pinnedStore.clearAll()
                } label: {
                    Text("清空固定（仅留全部专区）")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.cardBg, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var selectedSection: some View {
        if !activeList.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(mode == .homeRecommend ? "已选推荐专区 (\(activeList.count))" : "已固定在侧栏 (\(activeList.count))")
                    .font(Theme.font(13, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)

                if mode == .discoverPins {
                    VStack(spacing: 0) {
                        ForEach(Array(pinnedStore.zones.enumerated()), id: \.element.topicId) { idx, item in
                            if idx > 0 { Divider().padding(.leading, 48) }
                            HStack(spacing: 10) {
                                ZoneLogoView(url: item.topicLogo, size: 30, cornerRadius: 8)
                                Text(item.topicName)
                                    .font(Theme.font(14, weight: .medium))
                                    .foregroundStyle(Theme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { pinnedStore.moveUp(item.topicId) }
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(pinnedStore.canMoveUp(item.topicId) ? Theme.textSecondary : Theme.textTertiary.opacity(0.35))
                                        .frame(width: 26, height: 26)
                                        .background(Theme.appBg, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(!pinnedStore.canMoveUp(item.topicId))

                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { pinnedStore.moveDown(item.topicId) }
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(pinnedStore.canMoveDown(item.topicId) ? Theme.textSecondary : Theme.textTertiary.opacity(0.35))
                                        .frame(width: 26, height: 26)
                                        .background(Theme.appBg, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(!pinnedStore.canMoveDown(item.topicId))

                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { pinnedStore.unpin(item.topicId) }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(Theme.textTertiary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                    }
                    .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(activeList) { item in
                                HStack(spacing: 5) {
                                    ZoneLogoView(url: item.topicLogo, size: 18, cornerRadius: 5)
                                    Text(item.topicName)
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                    Button {
                                        recommendStore.toggle(item)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(Theme.textTertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.cardBg, in: Capsule())
                            }
                        }
                    }
                }
            }
        }
    }

    private func categoryCard(_ cat: ZoneCategory) -> some View {
        let title = cat.categoryId == 0 ? "热门专区" : cat.name
        let allSelected = !cat.zones.isEmpty && cat.zones.allSatisfy { isChosen($0.topicId) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(Theme.font(13, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if mode == .homeRecommend && !cat.zones.isEmpty {
                    Button(allSelected ? "取消全选" : "全选本类") {
                        let list = cat.zones.map { SavedZone(zone: $0) }
                        if allSelected {
                            recommendStore.deselectAll(list)
                        } else {
                            recommendStore.selectAll(list)
                        }
                    }
                    .font(Theme.font(12, weight: .medium))
                    .foregroundStyle(Theme.red)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ForEach(Array(cat.zones.enumerated()), id: \.element.topicId) { idx, zone in
                let selected = isChosen(zone.topicId)
                if idx > 0 { Divider().padding(.leading, 56) }
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        toggle(zone)
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZoneLogoView(url: zone.topicLogo, size: 34, cornerRadius: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(zone.topicName)
                                .font(Theme.font(14, weight: .medium))
                                .foregroundStyle(Theme.textPrimary)
                            if !zone.count.isEmpty {
                                Text("\(zone.count) 成员")
                                    .font(Theme.font(11))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        Spacer()
                        Image(systemName: mode == .discoverPins
                              ? (selected ? "pin.fill" : "pin")
                              : (selected ? "checkmark.circle.fill" : "circle"))
                            .font(.system(size: mode == .discoverPins ? 15 : 20, weight: .medium))
                            .foregroundStyle(selected ? Theme.red : Theme.textTertiary.opacity(0.6))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.cardBg, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
