// Run independently of the app with swiftc -parse-as-library ios/HupuX/HupuX/PostHistory.swift ios/Tests/PostHistoryTests.swift -o /tmp/post-history-tests && /tmp/post-history-tests
import Foundation

@main
struct PostHistoryTests {
    @MainActor static func main() {
        let suite = "hupux.history.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func open(_ uid: String? = nil) -> PostHistory {
            PostHistory(accountID: uid, defaults: defaults)
        }
        let guest = open()
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let first = guest.record(tid: "42", title: "原帖", topic: "足球", author: "JR", resume: false, now: time)!
        let comment = PostHistory.Position.comment(pid: "123", page: 2, sort: 1)
        guest.updatePosition(comment, for: first)
        guest.record(tid: "12", title: "另一帖", topic: "", author: "", resume: false)
        precondition(open().entries.map(\.id) == ["12", "42"])
        precondition(open().entries.last?.position == comment)

        let latest = guest.record(tid: "42", title: "新标题", topic: "英超", author: "JR", resume: true,
                                  now: time.addingTimeInterval(120))!
        precondition(guest.entries.map(\.id) == ["42", "12"])
        precondition(latest.title == "新标题" && latest.position == comment)
        guest.updatePosition(nil, for: first)
        precondition(guest.entries.first?.position == comment)
        guest.updatePosition(.article(fraction: 0.5), for: latest)
        precondition(open().entries.first?.position == .article(fraction: 0.5))
        guest.remove(latest)
        guest.updatePosition(comment, for: latest)
        precondition(open().entries.map(\.id) == ["12"])

        let user = open("100")
        precondition(user.entries.isEmpty)
        user.record(tid: "42", title: "账号的记录", topic: "", author: "", resume: false)
        precondition(open("200").entries.isEmpty)
        guest.clear()
        precondition(open().entries.isEmpty && open("100").entries.count == 1)
        precondition(guest.record(tid: "0", title: "无效", topic: "", author: "", resume: false) == nil)
        precondition(guest.record(tid: "42", title: " \n", topic: "", author: "", resume: false) == nil)

        let many = PostHistory(accountID: nil, defaults: nil)
        for i in 1...(PostHistory.limit + 2) {
            many.record(tid: String(i), title: "帖子", topic: "", author: "", resume: false)
        }
        precondition(many.entries.count == PostHistory.limit && many.entries.last?.id == "3")
        print("PostHistory passed: persistence, recency, deduplication, resume, stale visits, deletion, account isolation, validation, capacity")
    }
}
