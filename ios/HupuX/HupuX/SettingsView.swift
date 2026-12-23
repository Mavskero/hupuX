//
//  SettingsView.swift
//  HupuX
//
//  设置：登录状态 + 侧滑返回 + 下拉刷新距离 + 内屏自动旋转 + 首页推荐专区 + 发现侧栏固定专区 + 评分侧栏分区 + Cookie + 回复签名 + 关于。
//

import SwiftUI
import Shared

struct SettingsView: View {
    @ObservedObject private var session = Session.shared
    @State private var fontSettings = FontSettings.shared
    @State private var feedLayoutSettings = FeedLayoutSettings.shared
    @State private var scoreTabSettings = ScoreTabSettings.shared
    @State private var recommendZones = HomeRecommendZonesStore.shared
    @State private var pinnedZones = PinnedZonesStore.shared

    @State private var showRecommendPicker = false
    @State private var showPinnedPicker = false

    // 预填当前已存 cookie（登录后回来能看到），对齐安卓
    @State private var cookieText = Deps.shared.cookieStorage.effectiveCookie
    @State private var signature = Deps.shared.cookieStorage.replySignature
    @State private var signatureSaved = false
    @State private var cookieSaved = false

    // 检查更新
    @State private var checkingUpdate = false
    @State private var updateMessage: String?
    @State private var hasUpdate = false
    @State private var releaseUrl = "https://github.com/bidabrain/hupuX/releases/latest"

    // 安卓式侧滑返回
    @AppStorage(EdgeBackPreferences.enabledKey) private var edgeBackEnabled = true
    @AppStorage(EdgeBackPreferences.widthKey(.outer, .left))
    private var outerLeftWidth = EdgeBackPreferences.defaultWidth(.outer, .left)
    @AppStorage(EdgeBackPreferences.widthKey(.outer, .right))
    private var outerRightWidth = EdgeBackPreferences.defaultWidth(.outer, .right)
    @AppStorage(EdgeBackPreferences.widthKey(.inner, .left))
    private var innerLeftWidth = EdgeBackPreferences.defaultWidth(.inner, .left)
    @AppStorage(EdgeBackPreferences.widthKey(.inner, .right))
    private var innerRightWidth = EdgeBackPreferences.defaultWidth(.inner, .right)
    @AppStorage(EdgeBackPreferences.hapticsKey) private var edgeBackHaptics = true
    @AppStorage(EdgeBackPreferences.successHapticsKey) private var edgeBackSuccessHaptics = true
    @AppStorage(EdgeBackPreferences.triggerKey) private var edgeBackTrigger = EdgeBackPreferences.defaultTrigger
    @AppStorage(EdgeBackPreferences.sidesKey) private var edgeBackSides = EdgeBackSides.both.rawValue

    // 下拉刷新触发距离
    @AppStorage(PullRefreshPreferences.triggerKey) private var pullRefreshTrigger = PullRefreshPreferences.defaultTrigger
    @AppStorage(PullRefreshPreferences.hapticsKey) private var pullRefreshHaptics = true
    // 内屏旋转限制
    @AppStorage(InnerRotationLimit.key) private var innerRotation = InnerRotationLimit.defaultValue.rawValue

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                statusCard
                fontSizeCard
                feedLayoutCard
                edgeBackCard
                pullRefreshCard
                innerRotationCard
                homeRecommendZonesCard
                discoverPinnedZonesCard
                scoreSidebarCard
                cookieCard
                signatureCard
                supportCard
                aboutCard
            }
            .padding(14)
        }
        .background(Theme.appBg)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .detailTabBarVisibility()
        .sheet(isPresented: $showRecommendPicker) {
            ZonePickerSheet(mode: .homeRecommend)
        }
        .sheet(isPresented: $showPinnedPicker) {
            ZonePickerSheet(mode: .discoverPins)
        }
    }

    private var statusCard: some View {
        card {
            HStack {
                Text("当前状态").font(Theme.font(14)).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(session.isLoggedIn ? "已登录" : "未登录")
                    .font(Theme.font(14, weight: .semibold))
                    .foregroundStyle(session.isLoggedIn ? Theme.red : Theme.textTertiary)
            }
        }
    }

    private var fontSizeCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("字体大小")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if !fontSettings.isDefault {
                        Button("恢复默认") {
                            fontSettings.reset()
                        }
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.red)
                    }
                }

                // 实时效果预览框：标题、正文、评论各用自己的字号
                VStack(alignment: .leading, spacing: 6) {
                    Text("三后卫实验：文班亚马需要一个帮手，而马刺给了他三个")
                        .font(Theme.titleFont(16, weight: .medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineSpacing(Theme.titleScaled(3))
                    Text("这里是主楼正文预览，拖动下方滑块可实时调整字号。")
                        .font(Theme.font(15))
                        .foregroundStyle(Theme.textPrimary)
                        .lineSpacing(Theme.scaled(5))
                    Text("这里是评论预览：库里回来后，队友的比赛专注度都不一样了")
                        .font(Theme.commentFont(15))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(Theme.commentScaled(5))
                    Text("82 回复 · 25 亮回复")
                        .font(Theme.font(12))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.appBg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                fontScaleRow("标题", value: $fontSettings.titleScale)
                fontScaleRow("正文", value: $fontSettings.scale)
                fontScaleRow("评论", value: $fontSettings.commentScale)

                // 快捷档位同时设标题、正文和评论
                HStack(spacing: 8) {
                    ForEach(FontSettings.presets) { preset in
                        let selected = abs(fontSettings.scale - preset.scale) < 0.01
                            && abs(fontSettings.titleScale - preset.scale) < 0.01
                            && abs(fontSettings.commentScale - preset.scale) < 0.01
                        Button {
                            fontSettings.scale = preset.scale
                            fontSettings.titleScale = preset.scale
                            fontSettings.commentScale = preset.scale
                        } label: {
                            Text(preset.title)
                                .font(Theme.font(12, weight: selected ? .bold : .medium))
                                .foregroundStyle(selected ? .white : Theme.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(selected ? Theme.red : Theme.appBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("调节范围 80% – 140%，默认 100%。标题：首页、专区、列表和帖子页的帖子标题；正文：主楼正文和其余文字；评论：评论和楼中楼回复的内容（默认和主楼正文一样大）。档位按钮同时设置三者。")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func fontScaleRow(_ name: String, value: Binding<Double>) -> some View {
        let isDefault = abs(value.wrappedValue - FontSettings.defaultScale) < 0.001
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(name)
                    .font(Theme.font(14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("\(FontSettings.labelText(value.wrappedValue)) · \(FontSettings.percentText(value.wrappedValue))")
                    .font(Theme.font(12, weight: .medium).monospacedDigit())
                    .foregroundStyle(isDefault ? Theme.textSecondary : Theme.red)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(isDefault ? Theme.appBg : Theme.red.opacity(0.1), in: Capsule())
            }
            HStack(spacing: 10) {
                Text("A")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Slider(value: value, in: FontSettings.range, step: FontSettings.step)
                    .tint(Theme.red)
                    .accessibilityLabel("\(name)字体大小比例")
                    .accessibilityValue(FontSettings.percentText(value.wrappedValue))
                Text("A")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
            }
        }
    }

    private var feedLayoutCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("列表列数")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(feedLayoutSettings.preference.title)
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(feedLayoutSettings.isSingleColumn ? Theme.red : Theme.textSecondary)
                }

                Picker("宽屏每行列数", selection: $feedLayoutSettings.preference) {
                    ForEach(FeedColumnPreference.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Text("屏幕足够宽时（内屏、iPad 未展开分栏阅读区时）首页、专区、发现、评分和搜索等列表每行显示的列数。默认双列，切为单列后每行仅显示 1 栏。")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private func edgeWidth(_ screen: EdgeBackScreen, _ side: EdgeBackSide) -> Binding<Double> {
        switch (screen, side) {
        case (.outer, .left): $outerLeftWidth
        case (.outer, .right): $outerRightWidth
        case (.inner, .left): $innerLeftWidth
        case (.inner, .right): $innerRightWidth
        }
    }

    private var edgeBackCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: $edgeBackEnabled) {
                    Text("侧滑返回")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                }
                .tint(Theme.red)

                if edgeBackEnabled {
                    Picker("边缘", selection: $edgeBackSides) {
                        ForEach(EdgeBackSides.allCases) { side in
                            Text(side.title).tag(side.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    ForEach(EdgeBackScreen.allCases) { screen in
                        ForEach(EdgeBackSide.allCases) { side in
                            if side == .left ? edgeBackSides != EdgeBackSides.right.rawValue
                                             : edgeBackSides != EdgeBackSides.left.rawValue {
                                EdgeWidthSlider(screen: screen, side: side, value: edgeWidth(screen, side),
                                                range: EdgeBackPreferences.widths)
                                    .font(Theme.font(14))
                                    .foregroundStyle(Theme.textPrimary)
                                    .tint(Theme.red)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("触发距离")
                            Spacer(minLength: 8)
                            Text("\(Int(edgeBackTrigger.rounded())) pt")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.textPrimary)
                        Slider(value: $edgeBackTrigger, in: EdgeBackPreferences.triggers, step: 1)
                            .tint(Theme.red)
                            .accessibilityLabel("侧滑返回触发距离")
                            .accessibilityValue("\(Int(edgeBackTrigger.rounded())) 点")
                    }

                    VStack(spacing: 12) {
                        Toggle("到位时震动", isOn: $edgeBackHaptics)
                        Toggle("返回成功时震动", isOn: $edgeBackSuccessHaptics)
                    }
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.red)

                    Button("恢复默认宽度和距离") {
                        EdgeBackPreferences.resetWidths()
                        outerLeftWidth = EdgeBackPreferences.defaultWidth(.outer, .left)
                        outerRightWidth = EdgeBackPreferences.defaultWidth(.outer, .right)
                        innerLeftWidth = EdgeBackPreferences.defaultWidth(.inner, .left)
                        innerRightWidth = EdgeBackPreferences.defaultWidth(.inner, .right)
                        edgeBackTrigger = EdgeBackPreferences.defaultTrigger
                    }
                    .font(Theme.font(13, weight: .medium))
                    .foregroundStyle(Theme.red)
                }

                Text("从开启的屏幕边缘向内滑动时，页面保持静止。松手时达到触发距离才返回，快速短滑或滑回触发距离以内再松手可取消。默认距离为 75 pt，窄窗格按比例缩短。\n\n每次侧滑只处理一层，依次收起键盘、关闭图片或弹出页、收起侧栏、返回上一页。在发现、评分、搜索、我的页面回到首页。在首页最上级回到顶部并刷新，之后 3 秒内紧接着再滑一次退出。内屏横屏点开帖子分栏后，左侧侧滑直接关闭右侧阅读区，右侧侧滑返回上一篇打开的帖子（没有上一篇时关闭阅读区）。\n\n侧滑区域宽度按左右、内外屏分开设置（内屏指 iPhone Duo 展开后的大屏，iPad 也用这一组）；内屏左侧默认宽 40%，留出保护壳边框。拖动滑杆时屏幕边缘会显示一层半透明区域，就是当前的感应宽度。")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var innerRotationCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Text("内屏自动旋转")
                    .font(Theme.font(16, weight: .bold))
                    .foregroundStyle(Theme.textPrimary)
                Picker("内屏自动旋转", selection: $innerRotation) {
                    ForEach(InnerRotationLimit.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .onChange(of: innerRotation) { _, _ in InnerScreenRotation.refreshAll() }
                Text(InnerRotationLimit.footer)
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var pullRefreshCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("下拉刷新")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    if Int(pullRefreshTrigger.rounded()) != Int(PullRefreshPreferences.defaultTrigger) || !pullRefreshHaptics {
                        Button("恢复默认") {
                            PullRefreshPreferences.reset()
                            pullRefreshTrigger = PullRefreshPreferences.defaultTrigger
                            pullRefreshHaptics = true
                        }
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.red)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("下拉触发距离")
                        Spacer(minLength: 8)
                        Text("\(Int(pullRefreshTrigger.rounded())) pt")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textPrimary)
                    Slider(value: $pullRefreshTrigger, in: PullRefreshPreferences.triggers, step: 5)
                        .tint(Theme.red)
                        .accessibilityLabel("下拉刷新触发距离")
                        .accessibilityValue("\(Int(pullRefreshTrigger.rounded())) 点")
                }

                Toggle("到位时震动", isOn: $pullRefreshHaptics)
                    .font(Theme.font(14))
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.red)

                Text("在专区、首页、赛程等列表顶部下拉超过该距离后松手触发刷新，数值越大越不容易误触，默认 70 pt。")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var homeRecommendZonesCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("首页推荐专区")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(recommendZones.isCustom ? "已选 \(recommendZones.zones.count) 个" : "全站默认")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(recommendZones.isCustom ? Theme.red : Theme.textSecondary)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(recommendZones.isCustom ? Theme.red.opacity(0.1) : Theme.appBg, in: Capsule())
                    Spacer()
                    if recommendZones.isCustom {
                        Button("恢复全站") {
                            recommendZones.resetToAll()
                        }
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.red)
                    }
                }

                Text("自定义首页「推荐」展示哪些专区的帖子；留空时使用全站官方推荐流。")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)

                if !recommendZones.zones.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(recommendZones.zones) { zone in
                                HStack(spacing: 5) {
                                    ZoneLogoView(url: zone.topicLogo, size: 18, cornerRadius: 4)
                                    Text(zone.topicName)
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Theme.appBg, in: Capsule())
                            }
                        }
                    }
                }

                Button {
                    showRecommendPicker = true
                } label: {
                    HStack {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                        Text(recommendZones.isCustom ? "调整推荐专区" : "选择首页推荐专区")
                    }
                    .font(Theme.font(14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Theme.red, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var discoverPinnedZonesCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("专区侧栏固定")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(pinnedZones.zones.isEmpty ? "仅全部专区" : "已固定 \(pinnedZones.zones.count) 个")
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(pinnedZones.zones.isEmpty ? Theme.textSecondary : Theme.red)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(pinnedZones.zones.isEmpty ? Theme.appBg : Theme.red.opacity(0.1), in: Capsule())
                    Spacer()
                    if !pinnedZones.zones.isEmpty {
                        Button("清空") {
                            pinnedZones.clearAll()
                        }
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.red)
                    }
                }

                Text("发现在内屏侧边栏默认仅显示「全部专区」，可自行固定能直接看到帖子的具体专区并调整顺序；已固定的专区在侧栏仅显示 Logo。")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)

                if !pinnedZones.zones.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(pinnedZones.zones) { zone in
                                HStack(spacing: 5) {
                                    ZoneLogoView(url: zone.topicLogo, size: 18, cornerRadius: 4)
                                    Text(zone.topicName)
                                        .font(Theme.font(12, weight: .medium))
                                        .foregroundStyle(Theme.textPrimary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Theme.appBg, in: Capsule())
                            }
                        }
                    }
                }

                Button {
                    showPinnedPicker = true
                } label: {
                    HStack {
                        Image(systemName: "pin")
                        Text("管理侧栏固定专区")
                    }
                    .font(Theme.font(14, weight: .semibold))
                    .foregroundStyle(Theme.red)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.red.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var scoreSidebarCard: some View {
        let tags = scoreTabSettings.allOrderedTags
        return card {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text("评分侧栏分区")
                        .font(Theme.font(16, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(scoreTabSettings.visibleTags.count)/\(tags.count)")
                        .font(Theme.font(12, weight: .medium).monospacedDigit())
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Theme.appBg)
                        .clipShape(Capsule())
                    Spacer()
                    if scoreTabSettings.isCustomized {
                        Button("恢复默认") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                scoreTabSettings.resetToDefault()
                            }
                        }
                        .font(Theme.font(12, weight: .medium))
                        .foregroundStyle(Theme.red)
                    }
                }
                Text("勾选要在评分侧栏与顶部分区栏显示的赛事，可调整顺序（至少保留 1 项）")
                    .font(Theme.font(12))
                    .foregroundStyle(Theme.textTertiary)

                VStack(spacing: 0) {
                    ForEach(Array(tags.enumerated()), id: \.element.businessId) { idx, tag in
                        let enabled = scoreTabSettings.isEnabled(tag)
                        let canDisable = scoreTabSettings.canDisable(tag)
                        if idx > 0 {
                            Divider().padding(.leading, 40)
                        }
                        HStack(spacing: 10) {
                            ScoreTagBadge(tag: tag, enabled: enabled)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tag.label)
                                    .font(Theme.font(14, weight: .medium))
                                    .foregroundStyle(enabled ? Theme.textPrimary : Theme.textTertiary)
                                Text(tag.sportCategory)
                                    .font(Theme.font(11))
                                    .foregroundStyle(Theme.textTertiary)
                            }
                            Spacer(minLength: 4)
                            HStack(spacing: 4) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        scoreTabSettings.moveUp(tag)
                                    }
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(scoreTabSettings.canMoveUp(tag) ? Theme.textSecondary : Theme.textTertiary.opacity(0.35))
                                        .frame(width: 26, height: 26)
                                        .background(Theme.appBg)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(!scoreTabSettings.canMoveUp(tag))
                                .accessibilityLabel("上移\(tag.label)")

                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        scoreTabSettings.moveDown(tag)
                                    }
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(scoreTabSettings.canMoveDown(tag) ? Theme.textSecondary : Theme.textTertiary.opacity(0.35))
                                        .frame(width: 26, height: 26)
                                        .background(Theme.appBg)
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .disabled(!scoreTabSettings.canMoveDown(tag))
                                .accessibilityLabel("下移\(tag.label)")
                            }
                            Toggle("", isOn: Binding(
                                get: { scoreTabSettings.isEnabled(tag) },
                                set: { newVal in
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        scoreTabSettings.setEnabled(tag, enabled: newVal)
                                    }
                                }
                            ))
                            .labelsHidden()
                            .tint(Theme.red)
                            .disabled(enabled && !canDisable)
                        }
                        .padding(.vertical, 7)
                    }
                }
            }
        }
    }

    private var cookieCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Text("手动 Cookie").font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("从桌面浏览器开发者工具复制 Cookie 粘贴到此处")
                    .font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                TextEditor(text: $cookieText)
                    .frame(height: 90)
                    .font(Theme.font(12))
                    .padding(6)
                    .background(Theme.appBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if cookieText.isEmpty {
                            Text("粘贴 Cookie 字符串…")
                                .font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                                .padding(.horizontal, 11).padding(.vertical, 14)
                                .allowsHitTesting(false)
                        }
                    }
                HStack(spacing: 10) {
                    Button {
                        let c = cookieText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !c.isEmpty else { return }
                        session.setCookie(c)
                        cookieSaved = true
                    } label: {
                        Text(cookieSaved ? "已保存 ✓" : "保存 Cookie")
                            .font(Theme.font(14, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .background(Theme.red).clipShape(Capsule())
                    }
                    Button {
                        session.logout()
                        cookieSaved = false
                        cookieText = ""
                    } label: {
                        Text("清除登录")
                            .font(Theme.font(14)).foregroundStyle(Theme.textSecondary)
                            .padding(.horizontal, 18).padding(.vertical, 9)
                            .overlay(Capsule().stroke(Theme.textTertiary, lineWidth: 1))
                    }
                    Spacer()
                }
                Text("手动 Cookie 优先级高于 WebView 登录。清除登录将移除已保存的 Cookie。")
                    .font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var signatureCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Text("回复签名").font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("保存后，每条回复末尾会自动追加签名内容")
                    .font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                TextField("输入签名内容，留空则不追加…", text: $signature, axis: .vertical)
                    .font(Theme.font(13))
                    .lineLimit(2...4)
                    .padding(8)
                    .background(Theme.appBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                Button {
                    Deps.shared.cookieStorage.replySignature = signature
                    signatureSaved = true
                } label: {
                    Text(signatureSaved ? "已保存 ✓" : "保存签名")
                        .font(Theme.font(14, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(Theme.red).clipShape(Capsule())
                }
            }
        }
    }

    private var supportCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Text("支持开发者").font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.textPrimary)
                Text("如果这个 App 对你有帮助，可以请开发者喝杯咖啡 ☕️")
                    .font(Theme.font(12)).foregroundStyle(Theme.textTertiary)
                Image("Payme")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 220)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Text("长按或截图保存收款码")
                    .font(Theme.font(11)).foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var aboutCard: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Text("关于").font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.textPrimary)
                HStack(spacing: 8) {
                    Text("版本").font(Theme.font(14)).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(appVersion).font(Theme.font(14)).foregroundStyle(Theme.textPrimary)
                    if checkingUpdate {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("检查更新") { Task { await checkUpdate() } }
                            .font(Theme.font(13, weight: .medium))
                            .foregroundStyle(Theme.red)
                    }
                }
                if let msg = updateMessage {
                    HStack {
                        Text(msg).font(Theme.font(12))
                            .foregroundStyle(hasUpdate ? Theme.red : Theme.textSecondary)
                        Spacer()
                        if hasUpdate, let url = URL(string: releaseUrl) {
                            Link("去下载", destination: url)
                                .font(Theme.font(13, weight: .medium))
                                .foregroundStyle(Theme.red)
                        }
                    }
                }
                HStack {
                    Text("开源地址").font(Theme.font(14)).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Link("github.com/bidabrain/hupuX", destination: URL(string: "https://github.com/bidabrain/hupuX")!)
                        .font(Theme.font(13, weight: .medium))
                        .foregroundStyle(Theme.red)
                }
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }

    /// 只取 CFBundleShortVersionString 参与比较（不含 build 号）
    private var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    /// 对比 GitHub 最新 release 的 tag 与当前版本
    private func checkUpdate() async {
        checkingUpdate = true
        updateMessage = nil
        do {
            let r = try await Deps.shared.updateChecker.check(currentVersion: shortVersion)
            hasUpdate = r.hasUpdate
            releaseUrl = r.releaseUrl
            if let err = r.error {
                updateMessage = "检查失败：\(err)"
            } else if r.hasUpdate {
                updateMessage = "有新版本 \(r.latest)"
            } else {
                updateMessage = "已更新至最新版本"
            }
        } catch {
            hasUpdate = false
            updateMessage = "检查失败：\(error.localizedDescription)"
        }
        checkingUpdate = false
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
