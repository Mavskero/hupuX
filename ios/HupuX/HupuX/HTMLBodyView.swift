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
    /// Called once the body is laid out with room kept for its images (after `height` is set), so the page
    /// can show the post in one go instead of growing as the images come in.
    var onReady: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let ucc = config.userContentController
        let messages = WeakMessageHandler(context.coordinator)
        ucc.add(messages, name: "imgClick")
        ucc.add(messages, name: "bodySize")
        ucc.add(messages, name: "bodyReady")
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
             font-family:-apple-system,"PingFang SC","Helvetica Neue",sans-serif;
             margin:0;padding:0;word-break:break-word}
        @media(prefers-color-scheme:dark){body{color:#EBEBF0}}
        p{margin:6px 0}a{color:#EA0E20}
        img{max-width:100%;height:auto;display:block;margin:8px 0;border-radius:4px;transition:opacity .2s ease-out}
        img.pending{opacity:0}
        .img-grid{display:flex;flex-wrap:wrap;gap:4px;margin:8px 0}
        .img-grid img{width:calc(33.33% - 3px);height:auto;border-radius:4px;
                      display:block;flex-shrink:0;object-fit:contain;max-width:none;margin:0}
        video{width:100%;height:auto;border-radius:4px;margin:8px 0;display:block}
        </style></head><body>\(html)</body></html>
        """
    }

    // 动图优先取 data-gif：虎扑给动图的 src 是 OSS 转出来的静态 jpg（同安卓）
    //
    // 虎扑的图片地址带原图尺寸（`..._w_1204_h_903_.jpg`）：先按它给每张图留好位置，图片加载完再淡入，
    // 正文不会随图片一张张到达而变高、把下面的内容往下推。没有尺寸的图片要等它加载完（最多 1.2 秒）
    // 才报告「排好了」。
    private static let bodyScript = """
    const bodyHeight = () => Math.ceil(document.body.getBoundingClientRect().height);
    const reportHeight = () => {
      window.webkit.messageHandlers.bodySize.postMessage(bodyHeight());
    };

    const unsized = [];
    document.querySelectorAll('img').forEach(function(img){
      const m = (img.getAttribute('src') || '').match(/_w_(\\d+)_h_(\\d+)/);
      if (m && !img.hasAttribute('width')) {
        img.setAttribute('width', m[1]);
        img.setAttribute('height', m[2]);
      }
      if (!img.complete) {
        if (!img.hasAttribute('width')) unsized.push(img);
        img.classList.add('pending');
        const shown = () => img.classList.remove('pending');
        img.addEventListener('load', shown, { once: true });
        img.addEventListener('error', shown, { once: true });
      }
    });

    new ResizeObserver(reportHeight).observe(document.body);
    window.addEventListener('resize', reportHeight);
    reportHeight();

    let readySent = false;
    const ready = () => {
      if (readySent) return;
      readySent = true;
      window.webkit.messageHandlers.bodyReady.postMessage(bodyHeight());
    };
    if (unsized.length === 0) {
      ready();
    } else {
      let left = unsized.length;
      const done = () => { if (--left === 0) ready(); };
      unsized.forEach(function(img){
        img.addEventListener('load', done, { once: true });
        img.addEventListener('error', done, { once: true });
      });
      setTimeout(ready, 1200);
    }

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
            case "bodyReady":
                if let value = message.body as? NSNumber {
                    let height = max(1, CGFloat(value.doubleValue))
                    if height.isFinite, abs(parent.height - height) > 1 { parent.height = height }
                }
                parent.onReady?()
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
