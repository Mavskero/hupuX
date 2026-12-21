import SwiftUI

/// 帖子、回复记录、消息和回复编辑器共用的引用预览。引用里的图片可能在 HTML 中，也可能单独返回。
struct ReplyQuoteView: View {
    let username: String?
    let content: String
    var images: [String] = []
    var lineLimit: Int? = nil

    var body: some View {
        let parsed = HTMLText.parseCached(content)
        let sources = images.isEmpty ? parsed.images : images
        if !parsed.text.isEmpty || !sources.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    if let username, !username.isEmpty {
                        Text("@\(username)")
                            .font(Theme.font(12, weight: .medium)).foregroundStyle(Theme.red)
                            .lineLimit(1)
                    }
                    Text(parsed.text.isEmpty ? "[图片]" : parsed.text)
                        .font(Theme.commentFont(14)).foregroundStyle(Theme.textSecondary)
                        .lineSpacing(Theme.commentScaled(3))
                        .lineLimit(lineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let source = sources.first {
                    let url = source.hasPrefix("http://") ? "https://" + source.dropFirst(7) : source
                    AsyncImage(url: URL(string: url)) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { Image(systemName: "photo").foregroundStyle(Theme.textTertiary) }
                    }
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Theme.appBg, in: .rect(cornerRadius: 8))
        }
    }
}
