import AppKit
import SwiftUI

private struct PaperResizeGrip: NSViewRepresentable {
    let onResize: (NSSize) -> Void
    let onEnd: () -> Void

    func makeNSView(context: Context) -> GripView { GripView() }

    func updateNSView(_ view: GripView, context: Context) {
        view.onResize = onResize
        view.onEnd = onEnd
    }

    final class GripView: NSView {
        var onResize: ((NSSize) -> Void)?
        var onEnd: (() -> Void)?
        private var start: (point: NSPoint, size: NSSize)?
        private var dragged = false

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            start = (NSEvent.mouseLocation, window.frame.size)
            dragged = false
        }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let current = NSEvent.mouseLocation
            dragged = true
            onResize?(NSSize(width: start.size.width + current.x - start.point.x,
                             height: start.size.height + start.point.y - current.y))
        }

        override func mouseUp(with event: NSEvent) {
            if dragged { onEnd?() }
            start = nil
            dragged = false
        }
    }
}

private struct AuthoredTitle: View {
    let title: String
    var roles: [AuthorRole] = []

    var body: some View {
        let marks = [
            roles.contains(.first) ? AuthorRole.first.marker : "",
            roles.contains(.second) ? AuthorRole.second.marker : "",
            roles.contains(.corresponding) || roles.contains(.last) ? AuthorRole.corresponding.marker : ""
        ].joined()
        let labels = roles.map(\.label).joined(separator: "、")
        Text(marks.isEmpty ? title : marks + " " + title)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(labels.isEmpty ? title : title + "，" + labels)
            .help(labels.isEmpty ? title : labels)
    }
}

private struct AuthorRoleLegend: View {
    let rolesByPaper: [[AuthorRole]]
    let selected: AuthorRole?
    var compact = false
    let choose: (AuthorRole?) -> Void

    private func chip(_ role: AuthorRole, _ label: String) -> some View {
        let count = rolesByPaper.filter { $0.contains(role) }.count
        let active = role == selected
        return Button { choose(active ? nil : role) } label: {
            Text("\(role.marker) \(label) \(count)")
                .font(.caption.monospacedDigit().weight(active ? .semibold : .regular))
                .foregroundStyle(active ? accent : Color.white.opacity(0.78))
                .lineLimit(1).minimumScaleFactor(0.74)
                .padding(.horizontal, compact ? 2 : 5).frame(minHeight: 24)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? accent.opacity(0.16) : Color.clear))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("\(role.label) \(count) 篇")
            .accessibilityAddTraits(active ? .isSelected : [])
            .help(active ? "再次点击取消筛选" : "只看\(role.label)的在投和录用论文")
    }

    var body: some View {
        if compact {
            HStack(spacing: 0) {
                chip(.first, "一作")
                Spacer(minLength: 1)
                chip(.second, "二作")
                Spacer(minLength: 1)
                chip(.corresponding, "通讯")
                Spacer(minLength: 1)
                chip(.last, "尾作")
            }.frame(height: 24)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    chip(.first, "第一作者")
                    chip(.second, "第二作者")
                    chip(.corresponding, "通讯作者")
                    chip(.last, "尾作者")
                }.fixedSize(horizontal: true, vertical: false)
                HStack(spacing: 1) {
                    chip(.first, "一作")
                    chip(.second, "二作")
                    chip(.corresponding, "通讯")
                    chip(.last, "尾作")
                }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 0) {
                    HStack { chip(.first, "第一作者"); chip(.second, "第二作者") }
                    HStack { chip(.corresponding, "通讯作者"); chip(.last, "尾作者") }
                }
            }
        }
    }
}

@MainActor private final class TransferChoices: ObservableObject {
    static let shared = TransferChoices()
    @Published private(set) var values = UserDefaults.standard.dictionary(forKey: SubmissionIndex.choiceKey) as? [String: String] ?? [:]

    func choose(_ id: String?, for group: String) {
        values[group] = id
        UserDefaults.standard.set(values, forKey: SubmissionIndex.choiceKey)
    }
}

private struct TransferCommands: View {
    let index: SubmissionIndex
    let id: String

    var body: some View {
        if let decision = index.decisions[id] {
            Button("只统计这次投稿") { TransferChoices.shared.choose(id, for: decision.group) }
            Button("同名但不同论文，分开统计") {
                TransferChoices.shared.choose(SubmissionIndex.separate, for: decision.group)
            }
            if decision.manual {
                Button("恢复自动识别") { TransferChoices.shared.choose(nil, for: decision.group) }
            }
        }
    }
}

private extension View {
    @ViewBuilder func submissionStyle(_ index: SubmissionIndex, _ id: String) -> some View {
        let excluded = index.excluded(id)
        let row = self.strikethrough(excluded, color: .secondary)
            .opacity(excluded ? 0.57 : 1)
            .contentShape(Rectangle())
        if let decision = index.decisions[id] {
            let message = decision.current == nil ? "同名论文分开统计" :
                (decision.estimated ? "日期不全或相同，暂计入 " : "已计入 ") + decision.currentLabel
            row.help(message + "。右键可调整计数。")
                .accessibilityHint(message)
        } else if excluded {
            row.help("历史记录，不计入统计").accessibilityHint("不计入统计")
        } else {
            row
        }
    }
}

private struct SourceDisclosure: View {
    let title, source, summary: String
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .bold)).frame(width: 12)
                Text(title).font(.subheadline.weight(.semibold))
                Text(source).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(summary).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.vertical, 6).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(accent)
            .accessibilityLabel((expanded ? "收起 " : "展开 ") + title + " · " + source)
            .accessibilityValue(summary)
    }
}

// Keep data visibility separate from the set of accounts eligible to refresh.
struct PanelFeed: Identifiable {
    let id: String
    let name: String
    let total: Int
    let records: Int
    let timestamp: String
    let status: SubmissionRefreshStatus
    var unresolved = 0
    var historyOnly: Bool { total == 0 && records > 0 && unresolved == 0 }
    func showSection(filtered:Bool, showHistory:Bool) -> Bool {
        total > 0 || (!filtered && (unresolved > 0 || (historyOnly && showHistory)))
    }
    var priority:Int {
        switch status {
        case .failed, .partial, .retryReady: return 0
        case .running: return 1
        default: return 2
        }
    }
    static func updates(_ feeds:[Self]) -> [Self] {
        let current=feeds.filter { $0.total > 0 || $0.unresolved > 0 || $0.priority < 2 }
        return current.count > 2 ? current.sorted { $0.priority < $1.priority } : current
    }
    @MainActor static func list(_ index:SubmissionIndex, _ taylor:TaylorStore, _ tracker:ElsevierStore) -> [Self] {

        func journal(_ id:String, _ store:TaylorStore, _ count:Int) -> Self {
            Self(id:id,name:store.platform,total:count,records:store.snapshot?.manuscripts.count ?? 0,
                 timestamp:store.snapshot.map { SubmissionUpdateTime.format($0.date) } ?? "尚未同步",status:store.status)
        }
        return [

            journal("taylor",taylor,index.taylorTotals.total),

            Self(id:"elsevier",name:"Elsevier",total:index.elsevierTotals.total,records:tracker.papers.count,
                 timestamp:tracker.updatedAt.map(SubmissionUpdateTime.format) ?? "尚未同步",status:tracker.status,
                 unresolved:tracker.entries.count-tracker.papers.count)
        ]
    }
}

@MainActor
struct PanelConnections {
    static let symbol = "square.grid.2x2"

    let taylor:TaylorStore

    let tracker:ElsevierStore
    var canRefresh:Bool { taylor.active || !tracker.entries.isEmpty }
    func refresh() {

        if taylor.active { taylor.refresh() }

        tracker.refresh()
    }
    func open(_ id:String) {
        switch id {

        case "taylor":taylor.connect()

        case "elsevier":tracker.addTrackingLink()
        default:break
        }
    }
}

private struct SubmissionUpdate: View {
    let source: String
    let timestamp: String
    let status: SubmissionRefreshStatus

    private var result: (label: String, detail: String?, color: Color) {
        let warning = Color(red: 1, green: 0.73, blue: 0.49)
        switch status {
        case .idle: return ("", nil, .secondary)
        case .retryReady: return ("可重试", "等待已结束，点击刷新重试", accent)
        case .running(let detail):
            return ("刷新中", detail, Color(red: 0.48, green: 0.76, blue: 1))
        case .succeeded(let detail):
            return ("刷新成功", detail, Color(red: 0.48, green: 0.88, blue: 0.61))
        case .partial(let detail): return ("部分成功", detail, warning)
        case .failed(let detail): return (detail.contains("限流") ? "官网限流" : "刷新失败", detail, warning)
        case .cancelled: return ("已取消", nil, .secondary)
        }
    }

    var body: some View {
        let feedback = result
        let prefix = source + "更新时间 · " + timestamp
        let suffix = feedback.label.isEmpty ? "" : " · " + feedback.label
        let summary = prefix + suffix
        let full = summary + (feedback.detail.map { " · " + $0 } ?? "")
        let stamp = timestamp.prefix { $0 != "（" }
        let clock = stamp.count == 19 ? String(stamp.suffix(8)) : String(stamp)
        ViewThatFits(in: .horizontal) {
            Text(full).fixedSize()
            Text(summary).fixedSize()
            Text(source + " " + clock + suffix).minimumScaleFactor(0.88)
        }
        .lineLimit(1)
        .font(.caption2.monospacedDigit().weight(.medium))
        .foregroundStyle(feedback.color)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(full)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(full)
    }
}

private struct PaperTotalBadge: View {
    let total: Int
    var compact = false

    var body: some View {
        Text(compact ? "\(total) 篇" : "共 \(total) 篇")
            .bold().monospacedDigit().lineLimit(1).foregroundStyle(accent)
            .padding(.horizontal, compact ? 6 : 8).padding(.vertical, compact ? 2 : 3)
            .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 0.7))
    }
}

private enum SubmissionTableStyle {
    static let background = RoundedRectangle(cornerRadius: 7, style: .continuous)
        .fill(Color(red: 0.115, green: 0.106, blue: 0.118))
    static var rule: some View {
        Rectangle().fill(PaperInk.muted.opacity(0.19)).frame(height: 0.7)
    }
    static func status(_ value: PaperStatus?) -> Color {
        switch value {
        case .pending: return PaperInk.amber
        case .accepted: return PaperInk.mint
        case .rejected, .deskRejected: return Color(red: 1, green: 0.57, blue: 0.57)
        case .withdrawn, nil: return PaperInk.muted
        }
    }
}

private struct JournalReference: View {
    let publication: String
    let number: String
    let compact: Bool

    var body: some View {
        let id = number.isEmpty ? "待分配稿号" : number
        let full = publication.isEmpty ? id : publication + " · " + id
        Text(compact ? id : full)
            .font(.caption2).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .help(full)
            .accessibilityLabel(full)
    }
}

private struct JournalSection: View {
    let compact: Bool
    let index: SubmissionIndex
    @ObservedObject var store: TaylorStore
    let showHistory: Bool
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        let count = index.taylorTotals.total
        HStack(spacing: 4) {
            SourceDisclosure(title: "期刊投稿", source: store.platform,
                             summary: count > 0 ? "\(count) 篇" : "历史 \(store.snapshot?.manuscripts.count ?? 0) 篇",
                             expanded: expanded, toggle: toggle)
            Button(action: store.connect) {
                Image(systemName: store.snapshot == nil ? "person.crop.circle.badge.plus" : "arrow.up.right")
                    .frame(width: 22, height: 26)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent)
                .help("打开 \(store.platform) 登录或投稿后台")
                .accessibilityLabel("打开 \(store.platform) 登录或投稿后台")
        }.font(.subheadline)

        if expanded {
            VStack(alignment: .leading, spacing: 0) {
                if let snapshot = store.snapshot {
                    if snapshot.manuscripts.isEmpty {
                        Text("\(store.platform) 暂无投稿").font(.caption).padding(.vertical, 6)
                    } else {
                        HStack {
                            Text(compact ? "论文标题 / 编号" : "论文标题 / 期刊 / 编号")
                            Spacer()
                            Text("投稿状态")
                        }.font(.caption2.weight(.semibold)).foregroundStyle(PaperInk.muted).padding(.vertical, 5)
                        ForEach(snapshot.manuscripts.filter { index.visible($0.attemptID) && (showHistory || !index.excluded($0.attemptID)) }, id: \.attemptID) { paper in
                            SubmissionTableStyle.rule
                            HStack(alignment: .top, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    AuthoredTitle(title: paper.title, roles: index.resolved(paper.attemptID,paper.authorRoles))
                                    JournalReference(publication: paper.publication, number: paper.displayNumber, compact: compact)
                                    if paper.retained == true {
                                        Text("官网本次未返回 · 上次记录").font(.caption2).foregroundStyle(.orange)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                Text(paper.status).fontWeight(.semibold)
                                    .foregroundStyle(SubmissionTableStyle.status(paper.category)).multilineTextAlignment(.trailing)
                                    .fixedSize(horizontal: false, vertical: true).frame(width: 98, alignment: .trailing)
                            }.font(.caption).padding(.vertical, 5)
                                .submissionStyle(index, paper.attemptID)
                                .contextMenu { TransferCommands(index: index, id: paper.attemptID) }
                        }
                    }
                } else {
                    Button("登录 \(store.platform) 以读取作者投稿", action: store.connect)
                        .buttonStyle(.link).font(.caption).padding(.vertical, 6)
                }
            }.padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SubmissionTableStyle.background)
                .padding(.bottom, 5)
        }
        Divider()
    }
}

private struct ElsevierSection: View {
    let showHistory: Bool
    let compact: Bool
    let index: SubmissionIndex
    @ObservedObject var store: ElsevierStore
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        let unresolved = index.filtering ? 0 : store.entries.count - store.papers.count
        let tracked = index.elsevierTotals.total
        let summary = [tracked > 0 ? "\(tracked) 篇" : nil, unresolved > 0 ? "\(unresolved) 待读取" : nil]
            .compactMap { $0 }.joined(separator:" · ")
        HStack(spacing: 4) {
            SourceDisclosure(title: "期刊投稿", source: "Elsevier",
                             summary: summary.isEmpty ? "历史 \(store.papers.count) 篇" : summary,
                             expanded: expanded, toggle: toggle)
            Button(action: store.addTrackingLink) {
                Image(systemName: "plus").frame(width: 22, height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(accent).disabled(store.refreshing)
                .help("添加 Elsevier 投稿追踪链接").accessibilityLabel("添加 Elsevier 投稿")
        }.font(.subheadline)

        if expanded {
            VStack(alignment: .leading, spacing: 0) {
                if store.entries.isEmpty {
                    Button("添加 Track your submission 链接", action: store.addTrackingLink)
                        .buttonStyle(.link).font(.caption).padding(.vertical, 6)
                } else {
                    HStack {
                        Text(compact ? "论文标题 / 编号" : "论文标题 / 期刊 / 编号")
                        Spacer()
                        Text("投稿状态")
                    }.font(.caption2.weight(.semibold)).foregroundStyle(PaperInk.muted).padding(.vertical, 5)
                    ForEach(store.sortedEntries.filter { index.visible($0.paper?.attemptID ?? "") && (showHistory || !index.excluded($0.paper?.attemptID ?? "")) }) { entry in
                        SubmissionTableStyle.rule
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                if let paper = entry.paper {
                                    AuthoredTitle(title: paper.title, roles: index.resolved(paper.attemptID,paper.authorRoles))
                                    JournalReference(publication: paper.publication, number: paper.number, compact: compact)
                                    if let completed = paper.reviewsCompleted {
                                        Text(["审回 \(completed)", paper.reviewsAccepted.map { "接受 \($0)" },
                                              paper.reviewsInvited.map { "邀请 \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    if let activity = paper.lastReviewActivity {
                                        Text("最近审稿活动 · \(activity)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                } else {
                                    Text("Elsevier 稿件待读取")
                                }
                                if let error = entry.error {
                                    Text(error).font(.caption2).foregroundStyle(Color.orange)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Text(entry.paper?.status ?? "—").fontWeight(.semibold)
                                .foregroundStyle(SubmissionTableStyle.status(entry.paper?.category)).multilineTextAlignment(.trailing)
                                .fixedSize(horizontal: false, vertical: true).frame(width: 98, alignment: .trailing)
                            Link(destination: entry.trackingURL) {
                                Image(systemName: "arrow.up.right").frame(width: 16)
                            }.foregroundStyle(accent).accessibilityLabel("打开 Elsevier 追踪页面")
                        }.font(.caption).padding(.vertical, 5)
                            .submissionStyle(index, entry.paper?.attemptID ?? "")
                            .contextMenu {
                                if let paper = entry.paper { TransferCommands(index: index, id: paper.attemptID) }
                                Button("从组件移除") { store.remove(entry) }.disabled(store.refreshing)
                            }
                    }
                }
            }.padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SubmissionTableStyle.background)
                .padding(.bottom, 5)
        }
        Divider()
    }
}

// Both windows observe the same stores. A cached snapshot alone does not imply a successful refresh.
private struct SyncBadge {
    let source: String
    let label: String
    let color: Color
    let tooltip: String
    let time: String

    init(_ source: String, _ status: SubmissionRefreshStatus, _ timestamp: String,
         limited: Bool = false, paused: Bool = false) {
        self.source = source
        let stamp = timestamp.prefix { $0 != "（" }
        if stamp.count >= 10, stamp.dropFirst(4).first == "-" {
            time = stamp.dropFirst(5).replacingOccurrences(of: "-", with: "/")
        } else { time = "—" }
        let detail: String
        switch status {
        case .retryReady:
            (label, color, detail) = ("可重试", .cyan, "等待已结束，点击刷新重试")
        case .running(let progress):
            (label, color, detail) = ("更新中", .cyan, progress)
        case .succeeded(let message):
            (label, color, detail) = ("正常", .mint, message ?? "刷新成功")
        case .partial(let error):
            (label, color, detail) = ("部分", .orange, error)
        case .failed(let error):
            (label, color, detail) = (limited ? "受限" : "失败", Color(red: 1, green: 0.5, blue: 0.46), error)
        case .cancelled:
            (label, color, detail) = ("取消", .gray, "刷新已取消")
        case .idle:
            if limited { (label, color, detail) = ("受限", .orange, "访问受限") }
            else if paused { (label, color, detail) = ("暂停", .orange, "自动登录已暂停") }
            else if timestamp.isEmpty || timestamp == "尚未同步" {
                (label, color, detail) = ("未同步", .gray, "尚未同步")
            } else {
                (label, color, detail) = ("缓存", .white.opacity(0.72), "显示上次保存的数据")
            }
        }
        tooltip = source + " · " + detail + (timestamp.isEmpty || timestamp == "尚未同步" ? "" : "\n更新时间 · " + timestamp)
    }
}

enum CompactVenue {
    static func shortName(_ name: String, conference: Bool) -> String {
        guard name.count > 18 else { return name }
        let skip = Set(["of", "for", "in", "the", "and", "on", "a", "an", "to", "&"])
        let letters = name.split { !$0.isLetter && !$0.isNumber }
            .filter { !skip.contains($0.lowercased()) }
            .compactMap { $0.first }
        let acronym = String(letters).uppercased()
        if (3...9).contains(acronym.count) { return acronym }
        return String(name.prefix(17)) + "…"
    }
}

private struct MiniSource {
    let badge: SyncBadge
    let counts: SubmissionCounts
    let progress: String
    let distribution: [(name: String, count: Int)]

    init(_ badge: SyncBadge, _ counts: SubmissionCounts, _ progress: String, _ groups: [(String, Int)]) {
        self.badge = badge
        self.counts = counts
        self.progress = progress
        var sums = [String: Int]()
        for (name, count) in groups where count > 0 && !name.isEmpty {
            sums[name, default: 0] += count
        }
        distribution = sums.map { ($0.key, $0.value) }.sorted { lhs, rhs in
            if lhs.1 == rhs.1 { return lhs.0 < rhs.0 }
            return lhs.1 > rhs.1
        }
    }

    func summary(_ limit: Int) -> AttributedString {
        guard counts.total > 0 else {
            return AttributedString(badge.label == "未同步" ? "尚未读取投稿列表" : "暂无匹配稿件")
        }
        func quantity(_ label: String) -> AttributedString {
            var value = AttributedString(label)
            value.foregroundColor = accent
            value.font = Font.system(size: 11, weight: .bold).monospacedDigit()
            return value
        }
        var line = AttributedString()
        let shown = distribution.prefix(limit)
        for group in shown {
            if !line.characters.isEmpty { line += AttributedString("  ·  ") }
            line += AttributedString(CompactVenue.shortName(group.name, conference: badge.source == "会议") + " ")
            line += quantity("×" + String(group.count))
        }
        let others = counts.total - shown.reduce(0) { $0 + $1.count }
        if others > 0 {
            if !line.characters.isEmpty { line += AttributedString("  ·  ") }
            line += AttributedString("其余 ")
            line += quantity(String(others))
            line += AttributedString(" 篇")
        }
        return line
    }

    var help: String {
        let details = distribution.map { "\($0.name)  \($0.count)" }
        return ([badge.tooltip, "在投 \(counts.pending) · 录用 \(counts.accepted)"] + details).joined(separator: "\n")
    }
}

private struct MiniOverview: View {
    let totals: SubmissionCounts
    let sources: [MiniSource]
    let extra: Int
    let attention: Bool
    let roles: [[AuthorRole]]
    let selected: AuthorRole?
    let select: (AuthorRole?) -> Void
    let busy: Bool
    let restore: () -> Void
    let refresh: () -> Void
    private let hovering = State<Bool>(initialValue: false)
    private let pendingColor = Color(red: 1, green: 0.47, blue: 0.67)

    private func sourceRow(_ source: MiniSource) -> some View {
        let badge = source.badge
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Text(badge.source).fontWeight(.semibold)
                Text("\(source.counts.total)").fontWeight(.bold).foregroundStyle(accent)
                Text(source.progress).font(.system(size: 11)).foregroundStyle(.white.opacity(0.86))
                Spacer(minLength: 1)
                Circle().fill(badge.color).frame(width: 6, height: 6)
                Text(badge.label).foregroundStyle(badge.color).font(.system(size: 10, weight: .medium))
                Text(badge.time).font(.system(size: 10)).foregroundStyle(.white.opacity(0.8))
            }.font(.system(size: 12)).frame(height: 17)
            ViewThatFits(in: .horizontal) {
                ForEach([4, 3, 2, 1], id: \.self) { limit in
                    Text(source.summary(limit)).fixedSize()
                }
                Text(source.summary(1))
            }
            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.82))
            .frame(height: 15)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle()).help(source.help)
        .accessibilityElement(children: .combine).accessibilityHint(source.help)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button(action: restore) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(accent)
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable().interpolation(.high).frame(width: 22, height: 22)
                        PaperTotalBadge(total: totals.total, compact: true).font(.system(size: 16, weight: .bold))
                    }.frame(height: 26).contentShape(Rectangle())
                }.help("展开论文表格，保留当前筛选").accessibilityLabel("最大化").accessibilityValue("共 \(totals.total) 篇")
                Spacer(minLength: 1)
                if extra > 0 || attention {
                    Button(attention ? "!" : "+\(extra)",action:restore).help("展开查看全部平台状态")
                        .foregroundStyle(attention ? Color.orange : accent).accessibilityLabel(attention ? "刷新异常，展开查看" : "另有 \(extra) 个平台")
                }
                Text("在投 \(totals.pending)").foregroundStyle(pendingColor)
                Spacer(minLength: 2)
                Text("录用 \(totals.accepted)").foregroundStyle(accent)
                Spacer(minLength: 1)
                Button(action: refresh) {
                    Image(systemName: busy ? "hourglass" : "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 24, height: 26).contentShape(Rectangle())
                }.disabled(busy).foregroundStyle(accent).accessibilityLabel("刷新投稿状态").help("刷新投稿状态")
            }.font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.78)
            GeometryReader { geo in
                let unit = geo.size.width / CGFloat(max(1, totals.total))
                HStack(spacing: 0) {
                    Rectangle().fill(pendingColor).frame(width: unit * CGFloat(totals.pending))
                    Rectangle().fill(accent).frame(width: unit * CGFloat(totals.accepted))
                }
            }.frame(height: 3).background(.white.opacity(0.14)).clipShape(Capsule())
                .padding(.vertical, 4).accessibilityHidden(true)
            AuthorRoleLegend(rolesByPaper: roles, selected: selected, compact: true, choose: select)
            ForEach(sources, id: \.badge.source) { source in
                Rectangle().fill(.white.opacity(0.16)).frame(height: 1).padding(.vertical, 4)
                sourceRow(source)
            }
        }
        .buttonStyle(.plain).foregroundStyle(.white).monospacedDigit()
        .shadow(color: .black.opacity(0.65), radius: 1.3, y: 1)
        .padding(.horizontal, 12).frame(width: MiniPaperPanel.width)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous)
            .fill(Color(red: 0.08, green: 0.045, blue: 0.068).opacity(hovering.wrappedValue ? 0.88 : 0.56)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(.white.opacity(0.16)))
        .onHover { inside in withAnimation(.easeOut(duration: 0.16)) { hovering.wrappedValue = inside } }
        .preferredColorScheme(.dark)
    }
}

struct MiniPaperPanel: View {
    static let width: CGFloat = 322
    static func size(rows:Int) -> NSSize {
        NSSize(width:width,height:79 + CGFloat(min(2,rows)) * 43)
    }
    @ObservedObject private var choices = TransferChoices.shared

    @ObservedObject var taylor: TaylorStore

    @ObservedObject var elsevier: ElsevierStore
    @ObservedObject var sizing: PaperPanelSizing

    let resize: (NSSize) -> Void
    let restore: () -> Void

    private func sources(_ index: SubmissionIndex) -> [MiniSource] {
        func included(_ id: String) -> Bool { index.visible(id) && !index.excluded(id) }

        let journals = (taylor.snapshot?.manuscripts ?? []).filter { included($0.attemptID) }
        let reviewing = journals.filter { $0.status.localizedCaseInsensitiveContains("under review") }.count

        let journal = SyncBadge("T&F", taylor.status, taylor.snapshot.map { SubmissionUpdateTime.format($0.date) } ?? "")

        var rows = [

            MiniSource(journal, index.taylorTotals, "审稿中 \(reviewing)", journals.map { ($0.publication, 1) })
        ]

        if !elsevier.entries.isEmpty {
            let papers = elsevier.papers.filter { included($0.attemptID) }
            let completed = papers.filter { (Int($0.reviewsCompleted ?? "") ?? 0) > 0 }.count
            let badge = SyncBadge("Elsevier", elsevier.status, elsevier.updatedAt.map(SubmissionUpdateTime.format) ?? "")
            rows.append(MiniSource(badge, index.elsevierTotals, "有审回 \(completed)", papers.map { ($0.publication, 1) }))
        }
        return rows.filter { $0.counts.total > 0 }
    }

    private var submissionIndex: SubmissionIndex {
        SubmissionIndex(taylor: (taylor.snapshot?.manuscripts ?? []),
                                    elsevier: elsevier.papers, choices: choices.values, role: sizing.selectedRole)
    }

    var initialSize:NSSize { Self.size(rows:sources(submissionIndex).count) }

    var body:some View {
        let index=submissionIndex
        let rows = sources(index)
        let alerts=PanelFeed.list(index,taylor,elsevier).contains { $0.priority==0 }

        let connections=PanelConnections(taylor:taylor,tracker:elsevier)
        let panel = MiniOverview(totals: index.totals, sources: Array(rows.prefix(2)), extra:max(0,rows.count-2), attention:alerts, roles: index.roles,
                                 selected: sizing.selectedRole, select: { sizing.selectedRole = $0 },
                                 busy: taylor.refreshing || elsevier.refreshing,
                                 restore: restore) {
            if connections.canRefresh { connections.refresh() } else { restore() }
        }.onChange(of: rows.count, initial:true) { _, count in
            resize(Self.size(rows:count))
        }

        panel

    }
}

struct PaperPanel: View {
    @ObservedObject private var choices = TransferChoices.shared

    @ObservedObject var taylor: TaylorStore

    @ObservedObject var elsevier: ElsevierStore
    @ObservedObject var sizing: PaperPanelSizing

    let onHeightChange: (CGFloat) -> Void
    let onResize: (NSSize) -> Void
    let onResizeEnd: () -> Void
    private let compactJournals = State<Bool>(initialValue: true)
    private let tableHeight = State<CGFloat>(initialValue: 128)
    let minimize: () -> Void
    private let historyState=State(initialValue:false)
    private let platformState=State(initialValue:false)

    @AppStorage("showJournalSubmissions") private var journalsExpanded = true

    @AppStorage("showElsevierSubmissions") private var elsevierExpanded = true

    private let collapsedState = State<Set<String>>(initialValue: [])
    private var selectedRole: AuthorRole? { sizing.selectedRole }
    private var collapsed: Set<String> {
        get { collapsedState.wrappedValue }
        nonmutating set { collapsedState.wrappedValue = newValue }
    }

    private func select(_ role: AuthorRole?) {
        sizing.selectedRole = role
    }

    // Filtered results start expanded without changing saved disclosure settings.
    private func expanded(_ key: String, _ original: Bool) -> Bool {
        selectedRole == nil ? original : !collapsed.contains(key)
    }

    private func toggle(_ key: String, original: () -> Void) {
        guard selectedRole != nil else { original(); return }
        if !collapsed.insert(key).inserted { collapsed.remove(key) }
    }

    var body: some View {

        let index = SubmissionIndex(taylor: (taylor.snapshot?.manuscripts ?? []),
                                    elsevier: elsevier.papers, choices: choices.values, role: selectedRole)
        let totals = index.totals
        let showHistory=historyState.wrappedValue
        let feeds = PanelFeed.list(index,taylor,elsevier)
        let visible = Set(feeds.filter { $0.showSection(filtered:index.filtering,showHistory:showHistory) }.map(\.id))
        let connections = PanelConnections(taylor:taylor,tracker:elsevier)
        let history = !index.filtering && feeds.contains { $0.records > $0.total }
        // Filtering papers must not dismiss another account’s last update.
        let unfiltered = index.filtering ? SubmissionIndex(
            taylor:(taylor.snapshot?.manuscripts ?? []),
            elsevier:elsevier.papers,choices:choices.values) : index
        let updatesToShow = PanelFeed.updates(index.filtering ? PanelFeed.list(unfiltered,taylor,elsevier) : feeds)
        let openIDs = Set([journalsExpanded ? "taylor" : "", elsevierExpanded ? "elsevier" : ""])
        let allExpanded = selectedRole == nil ? visible.isSubset(of:openIDs) : collapsed.isDisjoint(with:visible)

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Button {
                    minimize()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 12, weight: .bold)).foregroundStyle(accent)
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable().interpolation(.high).scaledToFit()
                            .frame(width: 24, height: 24).accessibilityHidden(true)
                        ViewThatFits(in: .horizontal) {
                            Text("JournalDeck").font(.system(size: 21, weight: .bold)).fixedSize()
                            Text("JournalDeck").font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.75)
                        }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("最小化").help("最小化，显示缩略总览")
                Spacer(minLength: 0)

                Button { platformState.wrappedValue.toggle() } label: {
                    Image(systemName: PanelConnections.symbol)
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 21, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(accent).help("投稿平台 · 连接平台或查看同步详情")
                    .accessibilityLabel("管理投稿平台")
                    .popover(isPresented:platformState.projectedValue) {
                        VStack(alignment:.leading,spacing:8) {
                            Text("投稿平台").font(.headline)
                            ScrollView {
                                VStack(alignment:.leading,spacing:8) {
                                    ForEach(feeds) { feed in
                                        Divider()
                                        Button {
                                            platformState.wrappedValue=false
                                            connections.open(feed.id)
                                        } label: {
                                            HStack {
                                                Text(feed.name).bold()
                                                Spacer()
                                                Text(feed.id=="elsevier" ? "添加追踪链接 ＋" : "打开官网 ↗").foregroundStyle(accent)
                                            }.contentShape(Rectangle())
                                        }.buttonStyle(.plain)
                                        Text(SyncBadge(feed.name,feed.status,feed.timestamp).tooltip)
                                            .font(.caption).foregroundStyle(feed.priority==0 ? Color.orange : .secondary)
                                            .fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                                    }
                                }
                            }.frame(height:min(320,CGFloat(feeds.count)*70))
                        }.padding(14).frame(width:300).preferredColorScheme(.dark)
                    }
                if !visible.isEmpty {
                    Button {
                        if selectedRole != nil {
                            collapsed = allExpanded ? visible : []
                            return
                        }

                        if visible.contains("taylor") { journalsExpanded = !allExpanded }

                        if visible.contains("elsevier") { elsevierExpanded = !allExpanded }

                    } label: {
                        Label(allExpanded ? "全部收起" : "全部展开",
                              systemImage: allExpanded ? "chevron.up.2" : "chevron.down.2")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 5)
                            .frame(height: 26)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(accent)
                }
                Button {
                    if connections.canRefresh { connections.refresh() } else { platformState.wrappedValue=true }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 16, weight: .semibold))
                        .frame(width: 28, height: 26)
                }.buttonStyle(.plain).disabled(taylor.refreshing || elsevier.refreshing)
                    .help("刷新已连接的投稿来源").accessibilityLabel("刷新投稿状态")
            }
            HStack(spacing: 12) {
                PaperTotalBadge(total: totals.total)
                Text("\(totals.pending) 在投")
                Text("\(totals.accepted) 录用")
                if history {
                    Spacer(minLength:0)
                    Button(showHistory ? "隐藏历史稿件" : "历史稿件") { historyState.wrappedValue.toggle() }
                        .buttonStyle(.plain).font(.caption).help("查看已结束的稿件")
                }
                if selectedRole != nil {
                    Spacer(minLength: 0)
                    Button("清除筛选 ×") { select(nil) }.buttonStyle(.plain).font(.caption)
                }
            }.font(.subheadline.monospacedDigit()).foregroundStyle(accent)
            AuthorRoleLegend(rolesByPaper: index.roles, selected: selectedRole, choose: select)
            ScrollView {
                VStack(spacing: 0) {
                    Divider()
                    if visible.isEmpty && selectedRole == nil {
                        Button { platformState.wrappedValue=true } label: {
                            Label(connections.canRefresh ? "暂无在投或录用稿件 · 管理平台" : "连接投稿平台",
                                  systemImage: PanelConnections.symbol)
                        }
                            .buttonStyle(.plain).foregroundStyle(accent).padding(.vertical,10)
                    }
                    if let selectedRole, totals.total == 0 {
                        Text("暂无标记为\(selectedRole.label)的在投或录用论文")
                            .font(.caption).foregroundStyle(.secondary).padding(.vertical, 12)
                    }

                    if visible.contains("taylor") {
                        JournalSection(compact: compactJournals.wrappedValue, index: index, store: taylor, showHistory: showHistory, expanded: expanded("taylor", journalsExpanded)) {
                            toggle("taylor") { journalsExpanded.toggle() }
                        }
                    }

                    if visible.contains("elsevier") {
                        ElsevierSection(showHistory: showHistory, compact: compactJournals.wrappedValue, index: index, store: elsevier, expanded: expanded("elsevier", elsevierExpanded)) {
                            toggle("elsevier") { elsevierExpanded.toggle() }
                        }
                    }
                }.padding(.horizontal, 2)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { tableHeight.wrappedValue = $0 }
            }
            .onChange(of: selectedRole) { _, _ in collapsed.removeAll() }
            .id(selectedRole).frame(height: sizing.manual ? nil : min(tableHeight.wrappedValue, 380))
            HStack(alignment: .bottom, spacing: 4) {
                VStack(alignment:.leading,spacing:3) {
                    ForEach(updatesToShow.prefix(2)) { feed in
                        SubmissionUpdate(source:feed.name,
                                         timestamp:feed.timestamp,status:feed.status)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                if taylor.needsLogin {
                    Button("重新登录", action: taylor.connect).buttonStyle(.plain).foregroundStyle(accent).font(.caption.bold())
                }

                if updatesToShow.count > 2 {
                    Button("+\(updatesToShow.count-2)") { platformState.wrappedValue=true }
                        .buttonStyle(.plain).foregroundStyle(accent).font(.caption)
                        .help("查看全部平台的刷新状态")
                }
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 22, height: 16)
                    .overlay(PaperResizeGrip(onResize: onResize, onEnd: onResizeEnd))
                    .help("拖动以调整小组件宽高").accessibilityLabel("调整小组件宽高")
            }
        }.padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: !sizing.manual)
            .onGeometryChange(for: Bool.self) { $0.size.width < 520 } action: { compactJournals.wrappedValue = $0 }
            .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { onHeightChange($0) }
            .background(Color(red: 0.082, green: 0.075, blue: 0.086))
            .foregroundStyle(.white).preferredColorScheme(.dark)
    }

}

