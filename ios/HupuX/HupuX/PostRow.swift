//
//  PostRow.swift
//  HupuX
//
//  帖子卡片：支持单图/双图/三图/视频角标 + 移动端推荐流「亮评」预览 + 统计行。
//

import SwiftUI
import Shared

struct PostRow: View {
    let post: Post
    var searchTerm = ""
    var excerpt = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
            if !post.hotReplyContent.isEmpty {
                hotReplyQuote
            }
            stats
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.08), radius: 4, x: 0, y: 2)
    }

    // MARK: 内容区（按图片数量切换布局）

    @ViewBuilder private var content: some View {
        let images = post.images
        if images.count >= 3 {
            VStack(alignment: .leading, spacing: 8) {
                title(lines: 2)
                HStack(spacing: 4) {
                    ForEach(Array(images.prefix(3).enumerated()), id: \.offset) { _, url in
                        thumb(url)
                            .frame(maxWidth: .infinity)
                            .frame(height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        } else if images.count == 2 {
            VStack(alignment: .leading, spacing: 8) {
                title(lines: 2)
                HStack(spacing: 6) {
                    ForEach(Array(images.prefix(2).enumerated()), id: \.offset) { _, url in
                        thumb(url)
                            .frame(maxWidth: .infinity)
                            .frame(height: 92)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        } else if images.count == 1 {
            HStack(alignment: .top, spacing: 12) {
                title(lines: 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                thumb(images.first)
                    .frame(width: 88, height: 80)
                    .overlay {
                        if post.isVideo {
                            videoOverlay
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        } else {
            title(lines: 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var videoOverlay: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.black.opacity(0.18)
            Image(systemName: "play.circle.fill")
                .font(.system(size: 24))
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !post.videoDuration.isEmpty {
                Text(post.videoDuration)
                    .font(Theme.font(9, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 3))
                    .padding(4)
            }
        }
    }

    private var hotReplyQuote: some View {
        HStack(alignment: .top, spacing: 6) {
            Text("亮评")
                .font(Theme.font(10, weight: .bold))
                .foregroundStyle(Theme.hot)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Theme.hot.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            Group {
                if !post.hotReplyAuthor.isEmpty {
                    Text("\(post.hotReplyAuthor)：").fontWeight(.medium).foregroundStyle(Theme.textSecondary)
                    + Text(post.hotReplyContent).foregroundStyle(Theme.textSecondary)
                } else {
                    Text(post.hotReplyContent).foregroundStyle(Theme.textSecondary)
                }
            }
            .font(Theme.font(12))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if post.hotReplyLights > 0 {
                Text("👍 \(post.hotReplyLights)")
                    .font(Theme.font(10))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.appBg.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder private func title(lines: Int) -> some View {
        let headline = (searchTerm.isEmpty ? Text(post.title) : Text(searchHighlight(post.title, term: searchTerm)))
            .font(Theme.titleFont(15))
            .foregroundStyle(Theme.textPrimary)
            .lineSpacing(Theme.titleScaled(4))
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
        if excerpt.isEmpty {
            headline
        } else {
            VStack(alignment: .leading, spacing: 6) {
                headline
                Text(searchHighlight(excerpt, term: searchTerm, context: true))
                    .font(Theme.font(13)).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.leading).lineLimit(2)
            }
        }
    }

    // MARK: 统计行

    private var stats: some View {
        HStack(spacing: 0) {
            if !post.label.isEmpty {
                Text(post.label)
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.appBg)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(.trailing, 8)
            }
            if !post.time.isEmpty {
                Text(post.time)
                    .font(Theme.font(11))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.trailing, 8)
            }
            Text("💬 \(post.replies)")
                .font(Theme.font(12))
                .foregroundStyle(Theme.textTertiary)
                .padding(.trailing, 10)
            if post.lights > 0 {
                Text("🔥 \(post.lights)")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 0)
        }
    }

    private func thumb(_ url: String?) -> some View {
        let raw = url ?? ""
        let secure = raw.hasPrefix("http://") ? "https://" + raw.dropFirst(7) : raw
        return Theme.placeholder
            .overlay {
                AsyncImage(url: URL(string: secure)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
    }
}
