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
    @Published private(set) var unreadCount = 0
    private var unreadRequest = 0

    private init() {
        isLoggedIn = Deps.shared.cookieStorage.isLoggedIn
    }

    func setCookie(_ cookie: String) {
        unreadRequest += 1
        unreadCount = 0
        Deps.shared.cookieStorage.cookie = cookie
        isLoggedIn = Deps.shared.cookieStorage.isLoggedIn
    }

    func logout() {
        unreadRequest += 1
        unreadCount = 0
        Deps.shared.cookieStorage.cookie = ""
        isLoggedIn = false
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
