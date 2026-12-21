//
//  Session.swift
//  HupuX
//
//  全局登录态。cookie 变化后各页(我的/设置)通过它自动刷新。
//

import SwiftUI
import Combine
import Shared

final class Session: ObservableObject {
    static let shared = Session()

    @Published var isLoggedIn: Bool
    @Published private(set) var history: PostHistory
    @Published private(set) var unreadCount = 0
    private var unreadRequest = 0

    private init() {
        isLoggedIn = Deps.shared.cookieStorage.isLoggedIn
        history = Self.currentHistory()
    }

    private static func currentHistory() -> PostHistory {
        let storage = Deps.shared.cookieStorage
        let uid = storage.extractUid()
        // 登录凭据不完整时不把账号数据混入游客记录。
        return PostHistory(accountID: uid, defaults: storage.isLoggedIn && uid == nil ? nil : .standard)
    }

    func setCookie(_ cookie: String) {
        unreadRequest += 1
        unreadCount = 0
        Deps.shared.cookieStorage.cookie = cookie
        history = Self.currentHistory()
        isLoggedIn = Deps.shared.cookieStorage.isLoggedIn
    }

    func logout() {
        setCookie("")
    }

    func refreshUnreadCount() async {
        guard isLoggedIn else { return }
        unreadRequest += 1
        let request = unreadRequest
        guard let count = try? await Deps.shared.profileRepository.fetchUnreadMessageCount(),
              request == unreadRequest, !Task.isCancelled else { return }
        unreadCount = max(0, count.intValue)
    }
}
