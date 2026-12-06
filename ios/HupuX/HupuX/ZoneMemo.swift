//
//  ZoneMemo.swift
//  HupuX
//
//  专区页的内存缓存：再次进入专区时球队战绩卡、下一场比赛、分区栏和第一页帖子直接显示，
//  不再每次都从「加载中」开始；首页出现主队入口时顺带预加载主队专区。
//

import Foundation
import Shared

@MainActor
final class ZoneMemo {
    static let shared = ZoneMemo()

    /// How long a remembered page counts as current; older ones still show at once and refresh quietly.
    static let freshFor: TimeInterval = 180

    struct FirstPage {
        var detail: ZoneDetail
        var posts: [Post]
        var cursor: String?
        var savedAt: Date
    }

    private var teamEntries: [Int32: (savedAt: Date, data: TeamEntryData)] = [:]
    private var firstPages: [Int32: FirstPage] = [:]
    private var prefetching: Set<Int32> = []

    // MARK: Team entry (record card, next match, tabs)

    func teamEntry(_ topicId: Int32) -> TeamEntryData? {
        teamEntries[topicId]?.data
    }

    func isTeamEntryFresh(_ topicId: Int32) -> Bool {
        guard let saved = teamEntries[topicId]?.savedAt else { return false }
        return Date().timeIntervalSince(saved) < Self.freshFor
    }

    func store(_ entry: TeamEntryData, for topicId: Int32) {
        teamEntries[topicId] = (Date(), entry)
    }

    // MARK: Zone info and the first page of 最新回复

    func detail(_ topicId: Int32) -> ZoneDetail? {
        firstPages[topicId]?.detail
    }

    func freshFirstPage(_ topicId: Int32) -> FirstPage? {
        guard let page = firstPages[topicId], Date().timeIntervalSince(page.savedAt) < Self.freshFor else { return nil }
        return page
    }

    func storeFirstPage(_ topicId: Int32, detail: ZoneDetail, posts: [Post], cursor: String?) {
        firstPages[topicId] = FirstPage(detail: detail, posts: posts, cursor: cursor, savedAt: Date())
    }

    // MARK: Prefetch

    /// Loads a zone ahead of time (the favourite team's zone, from the home shortcut row).
    func prefetch(topicId: Int32) async {
        guard !prefetching.contains(topicId) else { return }
        prefetching.insert(topicId)
        defer { prefetching.remove(topicId) }

        async let team: Void = prefetchTeam(topicId)
        async let page: Void = prefetchFirstPage(topicId)
        _ = await (team, page)
    }

    private func prefetchTeam(_ topicId: Int32) async {
        guard TeamZoneService.target(for: topicId) != nil, !isTeamEntryFresh(topicId) else { return }
        if let entry = try? await TeamZoneService.shared.fetch(topicId: topicId) {
            store(entry, for: topicId)
        }
    }

    private func prefetchFirstPage(_ topicId: Int32) async {
        guard freshFirstPage(topicId) == nil else { return }
        if let page = try? await Deps.shared.zoneRepository.getZonePosts(topicId: topicId, cursor: nil, sort: .reply) {
            storeFirstPage(topicId, detail: page.zoneDetail, posts: page.posts.unique(by: \.tid), cursor: page.nextCursor)
        }
    }
}
