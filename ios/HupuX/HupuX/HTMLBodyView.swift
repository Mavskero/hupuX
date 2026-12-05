//
//  HTMLBodyView.swift
//  HupuX
//
//  正文 HTML 渲染：WKWebView + 安卓同款 CSS，随图片加载自适应高度；点图片回调 onImageTap。
//

import SwiftUI
import WebKit

struct HTMLBodyView: UIViewRepresentable {
    let html: String
    var fontScale: Double = 1.0
    @Binding var height: CGFloat
    var onImageTap: ((String) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let ucc = config.userContentController
        let messages = WeakMessageHandler(context.coordinator)
        ucc.add(messages, name: "imgClick")
        ucc.add(messages, name: "bodySize")
        ucc.addUserScript(WKUserScript(source: Self.bodyScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let wv = WKWebView(frame: .zero, configuration: config)
        EdgeBackMedia.register(wv)
        wv.scrollView.isScrollEnabled = false
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        wv.overrideUserInterfaceStyle = ThemeSettings.shared.amoled ? .dark : .light
        context.coordinator.parent = self
        if context.coordinator.loadedHTML != html {
            context.coordinator.loadedHTML = html
            context.coordinator.appliedFontScale = fontScale
            wv.loadHTMLString(Self.page(html, fontScale: fontScale), baseURL: URL(string: "https://m.hupu.com/"))
        } else if abs(context.coordinator.appliedFontScale - fontScale) > 0.001 {
            context.coordinator.appliedFontScale = fontScale
            let px = Int((15.0 * fontScale).rounded())
            wv.evaluateJavaScript("document.body.style.fontSize='\(px)px';", completionHandler: nil)
        }
    }

    // 复用安卓 PostBodyWebView 的 CSS，并接入全局字体缩放比例
    static func page(_ html: String, fontScale: Double = 1.0) -> String {
        let px = Int((15.0 * fontScale).rounded())
        return """
        <!DOCTYPE html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>
        body{display:flow-root;background:transparent;color:#1A1C2E;font-size:\(px)px;line-height:1.65;
             margin:0;padding:0;word-break:break-word}
        @media(prefers-color-scheme:dark){body{color:#EBEBF0}}
        p{margin:6px 0}a{color:#EA0E20}
        img{max-width:100%;height:auto;display:block;margin:8px 0;border-radius:4px}
        .img-grid{display:flex;flex-wrap:wrap;gap:4px;margin:8px 0}
        .img-grid img{width:calc(33.33% - 3px);height:auto;border-radius:4px;
                      display:block;flex-shrink:0;object-fit:contain;max-width:none;margin:0}
        video{width:100%;height:auto;border-radius:4px;margin:8px 0;display:block}
        </style></head><body>\(html)</body></html>
        """
    }

    // 动图优先取 data-gif：虎扑给动图的 src 是 OSS 转出来的静态 jpg（同安卓）
    private static let bodyScript = """
    const reportHeight = () => {
      const height = Math.ceil(document.body.getBoundingClientRect().height);
      window.webkit.messageHandlers.bodySize.postMessage(height);
    };
    new ResizeObserver(reportHeight).observe(document.body);
    window.addEventListener('resize', reportHeight);
    reportHeight();

    document.querySelectorAll('img').forEach(function(img){
      img.style.cursor='pointer';
      img.addEventListener('click', function(e){
        e.stopPropagation();
        var url=img.getAttribute('data-gif')||img.getAttribute('src')||img.getAttribute('data-src')||'';
        if(url) window.webkit.messageHandlers.imgClick.postMessage(url);
      });
    });
    """

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: HTMLBodyView
        var loadedHTML: String?
        var appliedFontScale: Double = 1.0

        init(_ parent: HTMLBodyView) { self.parent = parent }

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "imgClick":
                if let url = message.body as? String, !url.isEmpty { parent.onImageTap?(url) }
            case "bodySize":
                guard let value = message.body as? NSNumber else { return }
                let height = max(1, CGFloat(value.doubleValue))
                guard height.isFinite, abs(parent.height - height) > 1 else { return }
                parent.height = height
            default:
                break
            }
        }
    }
}

/// WKUserContentController 会强引用 handler，经弱引用转一道避免 WebView ↔ Coordinator 循环引用
final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}
