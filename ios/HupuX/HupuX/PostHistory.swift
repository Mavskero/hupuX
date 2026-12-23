import Foundation
import Observation

/// 只保存本机看过的帖子摘要。每个账号和游客分别使用自己的记录。
@MainActor @Observable
final class PostHistory {
    struct Entry: Codable, Identifiable, Equatable {
        let id: String
        let title: String
        let topic: String
        let author: String
        let viewedAt: Date
        var position: Position?
    }

    enum Position: Codable, Equatable {
        case article(fraction: Double)
        case highlight(pid: String)
        case comment(pid: String, page: Int, sort: Int)
    }

    static let limit = 300
    private(set) var entries: [Entry]
    private let key: String
    private let defaults: UserDefaults?

    init(accountID: String?, defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        key = "postHistory.v1." + (accountID.map { "user." + $0 } ?? "guest")
        if let data = defaults?.data(forKey: key),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        } else {
            entries = []
        }
    }

    @discardableResult
    func record(tid: String, title: String, topic: String, author: String,
                resume: Bool, now: Date = .now) -> Entry? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (Int64(tid) ?? 0) > 0, !title.isEmpty else { return nil }
        let previous = entries.firstIndex { $0.id == tid }.map { entries.remove(at: $0) }
        let entry = Entry(id: tid, title: title, topic: topic, author: author, viewedAt: now,
                          position: resume ? previous?.position : nil)
        entries.insert(entry, at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
        persist()
        return entry
    }

    func updatePosition(_ position: Position?, for visit: Entry) {
        // 旧页面仍可能在另一个标签页里。不能覆盖新一次浏览，也不能把清空的记录写回来。
        guard let index = entries.firstIndex(where: { $0.id == visit.id && $0.viewedAt == visit.viewedAt }),
              entries[index].position != position else { return }
        entries[index].position = position
        persist()
    }

    func remove(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        persist()
    }

    func clear() {
        entries.removeAll()
        defaults?.removeObject(forKey: key)
    }

    private func persist() {
        guard let defaults, let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: key)
    }
}
