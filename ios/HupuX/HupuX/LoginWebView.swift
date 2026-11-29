//
//  LoginWebView.swift
//  HupuX
//
//  登录：WKWebView 打开虎扑 passport 登录页，跳转离开后从 cookie store 抓取含 u= 的 cookie。
//  对齐安卓 LoginWebViewScreen。
//

import SwiftUI
import WebKit

struct LoginWebView: UIViewRepresentable {
    @Binding var hasDraft: Bool

    /// 抓到有效 cookie 时回调（"name=value; name2=value2"）。
    var onCookie: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(WeakMessageHandler(context.coordinator), name: "loginDraft")
        config.userContentController.addUserScript(
            WKUserScript(source: Self.draftScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        if let url = URL(string: "https://passport.hupu.com/pc/login?project=www&from=pc") {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    // The form reports only whether it contains edits.
    private static let draftScript = """
    document.addEventListener('input', () => {
      const fields = document.querySelectorAll(
        'input:not([type]), input[type=text], input[type=tel], input[type=email], input[type=password], input[type=number]'
      );
      const hasDraft = Array.from(fields).some(field => field.value.length > 0 && field.getClientRects().length > 0);
      window.webkit.messageHandlers.loginDraft.postMessage(hasDraft);
    }, true);
    """

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: LoginWebView
        private var finished = false

        init(_ parent: LoginWebView) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "loginDraft", let hasDraft = message.body as? Bool else { return }
            parent.hasDraft = hasDraft
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !finished else { return }
            let url = webView.url?.absoluteString ?? ""
            // 还停在登录页 → 未完成
            if url.contains("passport.hupu.com") { return }

            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self else { return }
                let hupu = cookies.filter { $0.domain.contains("hupu.com") }
                let cookieStr = hupu.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                if cookieStr.contains("u=") {
                    self.finished = true
                    DispatchQueue.main.async { self.parent.onCookie(cookieStr) }
                }
            }
        }
    }
}
