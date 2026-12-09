//
//  PlayerShotSheet.swift
//  HupuX
//
//  点击 BoxScore / 本场数据帝中的球员名字弹出的单场数据与投篮出手位置分布面板，
//  对齐虎扑官方移动端 showPlayer 页面（分节/全场切换 + 7 项基础数据 + 690x646 半场投篮分布图 + 两行投篮方式细分）。
//

import SwiftUI
import Shared

/// 触发球员投篮分布弹窗的入参（自带列表里的基础信息以便首帧秒开）。
struct PlayerShotTarget: Identifiable {
    let id: String
    let matchId: String
    let playerId: String
    let name: String
    let avatar: String
    let teamName: String
    let position: String
    let number: String
    let teamColorHex: String
    let league: String
    let scoreBizType: String
    let scoreBizNo: String

    init(
        matchId: String,
        player: BasketballPlayerBoxScore,
        teamName: String,
        teamColorHex: String,
        league: String = "NBA"
    ) {
        self.id = "\(matchId):\(player.playerId)"
        self.matchId = matchId
        self.playerId = player.playerId
        self.name = player.name
        self.avatar = player.avatar
        self.teamName = teamName
        self.position = player.position
        self.number = player.number
        self.teamColorHex = teamColorHex
        self.league = league.isEmpty ? "NBA" : league.uppercased()
        self.scoreBizType = player.scoreBizType
        self.scoreBizNo = player.scoreBizNo
    }

    var hasPlayerDetail: Bool { !playerId.isEmpty }
}

struct PlayerShotSheet: View {
    let target: PlayerShotTarget
    var onOpenPlayerDetail: ((PlayerRoute) -> Void)? = nil

    @State private var data: PlayerMatchShotData?
    @State private var loading = true
    @State private var errorText: String?
    @State private var selectedQuarter = "全场"

    private var quarterTabs: [String] {
        let base = data?.quarterList ?? ["1", "2", "3", "4"]
        return base + ["全场"]
    }

    private var currentStat: PlayerQuarterStat? {
        guard let stats = data?.quarterStats, !stats.isEmpty else { return nil }
        if selectedQuarter == "全场" {
            return stats.first(where: { $0.quarter == "0" }) ?? stats.last
        }
        return stats.first(where: { $0.quarter == selectedQuarter })
    }

    private var filteredPoints: [PlayerShotPoint] {
        guard let all = data?.points else { return [] }
        if selectedQuarter == "全场" { return all }
        return all.filter { $0.quarter == selectedQuarter }
    }

    private var dotColor: Color {
        let hex = ThemeSettings.shared.amoled
            ? (data?.teamNightColor.nilIfEmpty ?? data?.teamDayColor.nilIfEmpty ?? target.teamColorHex)
            : (data?.teamDayColor.nilIfEmpty ?? target.teamColorHex)
        return Color(hexString: hex) ?? Color(hex: 0xB89152)
    }

    var body: some View {
        UnifiedBackSheet(hasDraft: false, isBusy: false) { close in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(close: close)

                    if loading && data == nil {
                        ProgressView("加载投篮分布中…")
                            .frame(maxWidth: .infinity, minHeight: 320)
                    } else if let data {
                        quarterBar
                        if let stat = currentStat {
                            primaryStatsRow(stat)
                        }
                        HStack {
                            Spacer(minLength: 0)
                            ShotCourtView(
                                points: filteredPoints,
                                dotColor: dotColor,
                                scoreSummary: scoreLine(data),
                                matchTime: data.matchTime
                            )
                            .frame(maxWidth: 365)
                            Spacer(minLength: 0)
                        }
                        if let stat = currentStat {
                            shootingBreakdown(stat)
                        }
                    } else {
                        VStack(spacing: 10) {
                            Text(errorText ?? "暂无该球员投篮分布数据")
                                .font(Theme.font(14))
                                .foregroundStyle(Theme.textSecondary)
                            Button("重试") { Task { await load() } }
                                .font(Theme.font(14, weight: .semibold))
                                .foregroundStyle(Theme.red)
                        }
                        .frame(maxWidth: .infinity, minHeight: 280)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Theme.cardBg)
        }
        .presentationSizing(.form)
        .task(id: target.id) {
            if data == nil { await load() }
        }
    }

    // MARK: - 头部

    private func header(close: @escaping () -> Void) -> some View {
        let displayName = data?.name.nilIfEmpty ?? target.name
        // 优先使用列表已带 OSS 缩略参数的头像，避免数据返回后把 URL 切换成未压缩大图导致重载闪烁
        let rawAvatar = target.avatar.nilIfEmpty ?? data?.avatar ?? ""
        let team = data?.teamName.nilIfEmpty ?? target.teamName
        let pos = data?.position.nilIfEmpty ?? target.position
        let num = data?.shirtNumber.nilIfEmpty ?? (target.number.isEmpty ? "" : "\(target.number)号")
        let tags = [team, pos, num].filter { !$0.isEmpty }

        let resolvedPlayerId = data?.playerId.nilIfEmpty ?? target.playerId
        let canOpenDetail = !resolvedPlayerId.isEmpty && onOpenPlayerDetail != nil
        let openDetailAction = {
            guard canOpenDetail else { return }
            let route = PlayerRoute(
                playerId: resolvedPlayerId,
                name: displayName,
                league: target.league,
                avatar: rawAvatar,
                teamName: team
            )
            close()
            onOpenPlayerDetail?(route)
        }

        return HStack(alignment: .center, spacing: 12) {
            Button(action: openDetailAction) {
                HStack(alignment: .center, spacing: 12) {
                    let secureAvatar = optimizedAvatarUrl(rawAvatar)
                    AsyncImage(url: URL(string: secureAvatar)) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        } else {
                            Theme.placeholder
                        }
                    }
                    .frame(width: 52, height: 52)
                    .background(Theme.placeholder)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 4) {
                            Text(displayName)
                                .font(Theme.font(18, weight: .bold))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            if canOpenDetail {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }

                        if !tags.isEmpty {
                            HStack(spacing: 8) {
                                ForEach(Array(tags.enumerated()), id: \.offset) { idx, tag in
                                    if idx > 0 {
                                        Rectangle()
                                            .fill(Theme.textTertiary.opacity(0.4))
                                            .frame(width: 1, height: 11)
                                    }
                                    Text(tag)
                                        .font(Theme.font(13))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canOpenDetail)

            Spacer(minLength: 8)

            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 34, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭")
        }
    }

    // MARK: - 分节切换条

    private var quarterBar: some View {
        HStack(spacing: 2) {
            ForEach(quarterTabs, id: \.self) { q in
                let sel = selectedQuarter == q
                Button {
                    withAnimation(.easeInOut(duration: 0.14)) { selectedQuarter = q }
                } label: {
                    Text(q)
                        .font(Theme.font(13, weight: sel ? .semibold : .regular))
                        .foregroundStyle(sel ? Theme.textPrimary : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if sel {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Theme.cardBg)
                                    .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.appBg, in: RoundedRectangle(cornerRadius: 9))
    }

    // MARK: - 7 项基础数据

    private func primaryStatsRow(_ s: PlayerQuarterStat) -> some View {
        let cols: [(String, String)] = [
            ("\(s.min)", "时间"),
            ("\(s.pts)", "得分"),
            ("\(s.reb)", "篮板"),
            ("\(s.ast)", "助攻"),
            ("\(s.stl)", "抢断"),
            ("\(s.blk)", "盖帽"),
            ("\(s.pf)", "犯规")
        ]
        return HStack(spacing: 0) {
            ForEach(Array(cols.enumerated()), id: \.offset) { _, col in
                VStack(spacing: 3) {
                    Text(col.0)
                        .font(Theme.font(16, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                    Text(col.1)
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: - 底部两行投篮细分

    private func shootingBreakdown(_ s: PlayerQuarterStat) -> some View {
        let row1: [(String, String)] = [
            ("\(s.fgm)/\(s.fga)", "投篮"),
            (s.fgp, "命中率"),
            ("\(s.twopm)/\(s.twopa)", "两分球"),
            ("\(s.tpm)/\(s.tpa)", "三分球"),
            ("\(s.ftm)/\(s.fta)", "罚球"),
            ("", "")
        ]
        let row2: [(String, String)] = [
            ("\(s.jump)/\(s.jumpa)", "跳投"),
            ("\(s.dunk)/\(s.dunka)", "扣篮"),
            ("\(s.layup)/\(s.layupa)", "上篮"),
            ("\(s.tip)/\(s.tipa)", "补篮"),
            ("\(s.hook)/\(s.hooka)", "勾手"),
            ("\(s.other)/\(s.othera)", "其他")
        ]
        return VStack(spacing: 14) {
            breakdownRow(row1)
            breakdownRow(row2)
        }
        .padding(.top, 2)
    }

    private func breakdownRow(_ items: [(String, String)]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(spacing: 4) {
                    Text(item.0)
                        .font(Theme.font(14, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(item.1)
                        .font(Theme.font(11))
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func optimizedAvatarUrl(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        let secure = raw.hasPrefix("http://") ? "https://" + raw.dropFirst(7) : raw
        if secure.contains("hoopchina.com.cn"), !secure.contains("?") {
            return secure + "?x-oss-process=image/resize,m_lfit,w_300"
        }
        return secure
    }

    private func scoreLine(_ d: PlayerMatchShotData) -> String {
        if d.homeFrontTeam {
            return "\(d.homeTeamName)\(d.homeScore) - \(d.awayScore)\(d.awayTeamName)"
        }
        return "\(d.awayTeamName)\(d.awayScore) - \(d.homeScore)\(d.homeTeamName)"
    }

    private func load() async {
        loading = true
        errorText = nil
        do {
            let fetched = try await Deps.shared.matchScraper.fetchPlayerMatchShotData(
                matchId: target.matchId,
                playerId: target.playerId
            )
            data = fetched
            if fetched == nil {
                errorText = "该比赛暂未提供投篮分布数据"
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

// MARK: - 690x646 半场木地板投篮点位画布（严格按虎扑坐标比例绘制）

private struct ShotCourtView: View {
    let points: [PlayerShotPoint]
    let dotColor: Color
    let scoreSummary: String
    let matchTime: String

    private var amoled: Bool { ThemeSettings.shared.amoled }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let sx = w / 690.0
            let sy = h / 646.0

            ZStack {
                // 暖色木地板底色 + 细腻纵向木纹
                Canvas { ctx, size in
                    let baseTop = amoled ? Color(hex: 0x261E16) : Color(hex: 0xFBE4C2)
                    let baseBottom = amoled ? Color(hex: 0x1D1711) : Color(hex: 0xF8DDA8)
                    let rect = CGRect(origin: .zero, size: size)
                    ctx.fill(
                        Path(rect),
                        with: .linearGradient(
                            Gradient(colors: [baseTop, baseBottom]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )

                    // 木板条纹
                    let plankCount = 26
                    let plankW = size.width / CGFloat(plankCount)
                    for i in 0..<plankCount where i % 2 == 1 {
                        let plank = CGRect(x: CGFloat(i) * plankW, y: 0, width: plankW, height: size.height)
                        ctx.fill(Path(plank), with: .color((amoled ? Color.white : Color(hex: 0xC8965A)).opacity(0.05)))
                    }

                    // 三秒区微深底色（NBA 16ft x 19ft -> x: 234.6..455.4, y: 0..261）
                    let paintRect = CGRect(x: 234.6 * sx, y: 0, width: 220.8 * sx, height: 261.0 * sy)
                    ctx.fill(Path(paintRect), with: .color((amoled ? Color.white : Color(hex: 0xB87E43)).opacity(0.08)))

                    let lineColor = amoled ? Color(hex: 0x8F6D48) : Color(hex: 0xAD7E4E)
                    let stroke = StrokeStyle(lineWidth: max(1.1, 1.4 * sx), lineCap: .round, lineJoin: .round)
                    let dashed = StrokeStyle(lineWidth: max(1.0, 1.2 * sx), dash: [5 * sx, 4 * sx])

                    // 三秒区边框
                    ctx.stroke(Path(paintRect), with: .color(lineColor), style: stroke)

                    // 罚球圈（中心 345, 261，半径 82.5）：下半实线、上半虚线
                    let ftCenter = CGPoint(x: 345.0 * sx, y: 261.0 * sy)
                    let ftRadius = 82.5 * sx
                    var ftBottom = Path()
                    ftBottom.addArc(center: ftCenter, radius: ftRadius, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                    ctx.stroke(ftBottom, with: .color(lineColor), style: stroke)

                    var ftTop = Path()
                    ftTop.addArc(center: ftCenter, radius: ftRadius, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    ctx.stroke(ftTop, with: .color(lineColor.opacity(0.8)), style: dashed)

                    // 合理冲撞区半圆（篮筐 345, 72，半径 55）
                    let hoop = CGPoint(x: 345.0 * sx, y: 72.0 * sy)
                    var ra = Path()
                    ra.addArc(center: hoop, radius: 55.0 * sx, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                    ctx.stroke(ra, with: .color(lineColor), style: stroke)

                    // 篮板 + 篮筐
                    var board = Path()
                    board.move(to: CGPoint(x: 304.0 * sx, y: 55.0 * sy))
                    board.addLine(to: CGPoint(x: 386.0 * sx, y: 55.0 * sy))
                    ctx.stroke(board, with: .color(lineColor.opacity(0.9)), style: StrokeStyle(lineWidth: max(1.6, 2.0 * sx)))

                    let rimR = 10.5 * sx
                    let rimRect = CGRect(x: hoop.x - rimR, y: hoop.y - rimR, width: rimR * 2, height: rimR * 2)
                    ctx.stroke(Path(ellipseIn: rimRect), with: .color(lineColor), style: stroke)

                    // 三分线（底角直线 x=41.4 / 648.6 到 y=192.5 + 半径 327.75 圆弧）
                    let cornerXLeft = 41.4 * sx
                    let cornerXRight = 648.6 * sx
                    let arcR = 327.75 * sx
                    let dx = hoop.x - cornerXLeft
                    let dy = sqrt(max(0, arcR * arcR - dx * dx))
                    let cornerEndY = hoop.y + dy
                    let leftAngle = atan2(dy, -dx)
                    let rightAngle = atan2(dy, dx)

                    var threePt = Path()
                    threePt.move(to: CGPoint(x: cornerXLeft, y: 0))
                    threePt.addLine(to: CGPoint(x: cornerXLeft, y: cornerEndY))
                    threePt.addArc(
                        center: hoop,
                        radius: arcR,
                        startAngle: .radians(leftAngle),
                        endAngle: .radians(rightAngle),
                        clockwise: true
                    )
                    threePt.addLine(to: CGPoint(x: cornerXRight, y: 0))
                    ctx.stroke(threePt, with: .color(lineColor), style: stroke)

                    // 两侧边线短刻度
                    var ticks = Path()
                    ticks.move(to: CGPoint(x: 0, y: 384 * sy))
                    ticks.addLine(to: CGPoint(x: 28 * sx, y: 384 * sy))
                    ticks.move(to: CGPoint(x: size.width, y: 384 * sy))
                    ticks.addLine(to: CGPoint(x: size.width - 28 * sx, y: 384 * sy))
                    ctx.stroke(ticks, with: .color(lineColor), style: stroke)

                    // 底部中圈半圆
                    let midCenter = CGPoint(x: 345.0 * sx, y: size.height)
                    var midCircle = Path()
                    midCircle.addArc(center: midCenter, radius: 82.5 * sx, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                    ctx.stroke(midCircle, with: .color(lineColor), style: stroke)

                    // 绘制全部出手点（实心圆=命中，空心圆=未中）
                    let dotR = max(4.2, 5.2 * sx)
                    for pt in points {
                        let cx = CGFloat(pt.x) * sx
                        let cy = CGFloat(pt.y) * sy
                        let dotRect = CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)
                        let path = Path(ellipseIn: dotRect)
                        if pt.made {
                            ctx.fill(path, with: .color(dotColor))
                            ctx.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: 0.7)
                        } else {
                            ctx.stroke(path, with: .color(dotColor), lineWidth: 1.5)
                        }
                    }
                }

                // 球场左下角比分/日期水印 + 右下角图例
                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            if !scoreSummary.isEmpty {
                                Text(scoreSummary)
                                    .font(Theme.font(11, weight: .medium))
                            }
                            if !matchTime.isEmpty {
                                Text(matchTime)
                                    .font(Theme.font(10))
                            }
                        }
                        .foregroundStyle(amoled ? Color.white.opacity(0.55) : Color(hex: 0x9C754A))

                        Spacer()

                        HStack(spacing: 8) {
                            HStack(spacing: 3) {
                                Circle().fill(dotColor).frame(width: 7, height: 7)
                                Text("命中")
                            }
                            HStack(spacing: 3) {
                                Circle().stroke(dotColor, lineWidth: 1.3).frame(width: 7, height: 7)
                                Text("未中")
                            }
                        }
                        .font(Theme.font(10, weight: .medium))
                        .foregroundStyle(amoled ? Color.white.opacity(0.65) : Color(hex: 0x8A643B))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background((amoled ? Color.black : Color.white).opacity(0.35), in: Capsule())
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            }
        }
        .aspectRatio(690.0 / 646.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder((amoled ? Color.white : Color(hex: 0xB88B58)).opacity(0.22), lineWidth: 1)
        )
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
