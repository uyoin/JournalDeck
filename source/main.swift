import AppKit
import SwiftUI
import Combine
import WidgetKit

enum PaperStatus: String, Codable {
    case pending, accepted, withdrawn, rejected, deskRejected

    var label: String {
        switch self {
        case .pending: return "待定"
        case .accepted: return "录用"
        case .withdrawn: return "撤稿"
        case .rejected: return "拒稿"
        case .deskRejected: return "直接拒稿"
        }
    }
}

enum AuthorRole: String, Codable {
    case first, second, corresponding, last

    var marker: String {
        switch self {
        case .first: return "🔴"
        case .second: return "🟡"
        case .corresponding, .last: return "🟢"
        }
    }

    var label: String {
        switch self {
        case .first: return "第一作者"
        case .second: return "第二作者"
        case .corresponding: return "通讯作者"
        case .last: return "尾作者"
        }
    }

    static var trackedNames: String {
        UserDefaults.standard.string(forKey:"authorNames") ?? ""
    }

    static var secondAuthors: String {
        let defaults=UserDefaults.standard
        guard let privateRule=defaults.string(forKey:"legacyCorrespondenceRule"),
              let owner=defaults.string(forKey:"legacyCorrespondenceOwner"),
              !owner.isEmpty, !aliases(owner).isDisjoint(with:aliases(trackedNames))
        else {return ""}
        return privateRule
    }

    // Allow both surname-first and given-name-first spellings for two-part names.
    static func ruleNames(_ list: String) -> Set<String> {
        var names = aliases(list)
        for item in list.components(separatedBy: CharacterSet(charactersIn:",，;；")) {
            let parts = item.split(whereSeparator: { $0.isWhitespace })
            if parts.count == 2 { names.insert(normalizedName(parts.reversed().joined())) }
        }
        names.remove("")
        return names
    }

    static func aliases(_ names: String) -> Set<String> {
        Set(names.components(separatedBy: CharacterSet(charactersIn:",，;；"))
            .map(normalizedName).filter { !$0.isEmpty })
    }

    static func matches(_ name: String) -> Bool {
        aliases(trackedNames).contains(normalizedName(name))
    }

    static func resolve(in authors: [String]?, complete: Bool = true, confirmedCorresponding: Bool?,
                        previous: [AuthorRole] = [], previouslyInferred: Bool = false)
        -> (roles: [AuthorRole], inferred: Bool) {
        let knownAuthors = authors.flatMap { $0.isEmpty ? nil : $0 }
        var roles = knownAuthors.map { positions(in: $0, complete: complete) }
            ?? previous.filter { $0 != .corresponding }
        let confirmed = confirmedCorresponding ?? (previous.contains(.corresponding) && !previouslyInferred)
        let inferred = !confirmed && knownAuthors.map { names in
            names.count > 1 && ruleNames(secondAuthors).contains(normalizedName(names[1])) &&
                names.contains(where: matches)
        } == true
        if confirmed || inferred { roles.append(.corresponding) }
        return (roles, inferred)
    }

    private static func normalizedName(_ name: String) -> String {
        name.lowercased().filter(\.isLetter)
    }

    private static func positions(in authors: [String], complete: Bool) -> [AuthorRole] {
        var roles: [AuthorRole] = []
        if let first = authors.first, matches(first) { roles.append(.first) }
        if authors.count > 1, matches(authors[1]) { roles.append(.second) }
        if complete, let last = authors.last, matches(last) { roles.append(.last) }
        return roles
    }
}

// Previous snapshots contained only a role, without the names it was derived from.
struct AuthorByline: Codable {
    var names: [String]?
    var corresponding: [String]?
    var complete: Bool
    var assignment: (roles: [AuthorRole], inferred: Bool) {
        AuthorRole.resolve(in:names, complete:complete,
                           confirmedCorresponding:corresponding?.contains(where: AuthorRole.matches))
    }
}

protocol TrackedSubmission {
    var byline: AuthorByline? { get set }
    var authorRoles: [AuthorRole]? { get set }
    var correspondingFromRule: Bool? { get set }
}
extension TrackedSubmission {
    mutating func reassign() {
        if let byline {
            let result = byline.assignment
            authorRoles = result.roles
            correspondingFromRule = result.inferred ? true : nil
        } else if UserDefaults.standard.bool(forKey:"authorIdentityChanged") {
            authorRoles = nil
            correspondingFromRule = nil
        } else if correspondingFromRule == true {
            // A migrated label without its byline is only evidence for its original rule.
            let old = UserDefaults.standard.string(forKey:"legacyCorrespondenceRule") ?? ""
            if old.isEmpty || AuthorRole.ruleNames(old) != AuthorRole.ruleNames(AuthorRole.secondAuthors) {
                authorRoles?.removeAll { $0 == .corresponding }
                correspondingFromRule = nil
            }
        }
    }
}

struct SubmissionCounts {
    var pending = 0
    var accepted = 0
    var withdrawn = 0
    var rejected = 0
    var other = 0

    var total: Int { pending + accepted + withdrawn + rejected + other }

    static func from(_ statuses: [PaperStatus?]) -> Self {
        var counts = Self()
        for status in statuses {
            switch status {
            case .pending: counts.pending += 1
            case .accepted: counts.accepted += 1
            case .withdrawn: counts.withdrawn += 1
            case .rejected, .deskRejected: counts.rejected += 1
            case nil: counts.other += 1
            }
        }
        return counts
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(pending: lhs.pending + rhs.pending, accepted: lhs.accepted + rhs.accepted,
             withdrawn: lhs.withdrawn + rhs.withdrawn, rejected: lhs.rejected + rhs.rejected,
             other: lhs.other + rhs.other)
    }
}

let accent = Color(red: 1, green: 0.65, blue: 0.78)
final class PaperPanelSizing: ObservableObject {
    @Published var selectedRole: AuthorRole?
    private var authorObserver: NSObjectProtocol?
    init() {
        authorObserver = NotificationCenter.default.addObserver(forName:Notification.Name("JournalDeck.trackedNameChanged"),
            object:nil, queue:.main) { [weak self] _ in self?.selectedRole = nil }
    }
    deinit { if let authorObserver { NotificationCenter.default.removeObserver(authorObserver) } }
    @Published var manual = UserDefaults.standard.bool(forKey: "manualPaperWidgetSize") {
        didSet { UserDefaults.standard.set(manual, forKey: "manualPaperWidgetSize") }
    }
}

final class PaperWidget: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let defaultWidth: CGFloat = 392
    private let minimumWidth: CGFloat = 330
    private let minimumManualHeight: CGFloat = 140
    private let frameName = "JournalDeckWidget"
    private var initialVisibleFrame: NSRect?
    private let sizing = PaperPanelSizing()

    private var journalStore: TaylorStore?

    private var elsevierStore: ElsevierStore?
    var window: NSWindow!
    var tray: NSStatusItem!
    private var widgetChanges: AnyCancellable?
    private var widgetSettingsRequested = false
    private var widgetDetailsRequested = false
    private var widgetSelectionRequested = false
    @MainActor private lazy var widgetList = WidgetPaperList()
    private var widgetErrorShown = false
    private var desktopMenu: NSMenuItem!
    private var desktopShown: Bool {
        get { UserDefaults.standard.object(forKey: "showDesktopWidget") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showDesktopWidget") }
    }
    private var gallery: WidgetSnapshot.Placement?
    private var checkingGallery = false

    @MainActor private func observeWidgets(_ taylor: TaylorStore, _ tracker: ElsevierStore) {

        let choices = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .map { _ in UserDefaults.standard.dictionary(forKey: SubmissionIndex.choiceKey) as? [String:String] ?? [:] }
            .removeDuplicates().map { _ in Void() }.eraseToAnyPublisher()

        let picks = widgetList.$selection.dropFirst().removeDuplicates().map { _ in Void() }.eraseToAnyPublisher()
        let authors = NotificationCenter.default.publisher(for: Notification.Name("JournalDeck.trackedNameChanged"))
            .map { _ in Void() }.eraseToAnyPublisher()
        widgetChanges = Publishers.MergeMany([taylor.objectWillChange.eraseToAnyPublisher(),

            tracker.objectWillChange.eraseToAnyPublisher(), choices, authors, picks])
            .debounce(for: .milliseconds(350), scheduler: DispatchQueue.main)
            .sink { [weak self] in
                self?.publishWidget()
            }
        updateDesktop()
        checkGallery()
    }

    // WidgetKit owns placements. Query at launch, on activation and on the existing
    // wake/minute timer, even when automatic submission refresh has been disabled.
    @MainActor private func checkGallery() {
        guard !checkingGallery else { return }
        checkingGallery = true
        Task { @MainActor in
            defer { checkingGallery = false }
            guard let widgets = try? await WidgetCenter.shared.currentConfigurations() else { return }
            let placement = WidgetSnapshot.Placement(kinds: widgets.map(\.kind))
            if placement != gallery {
                gallery = placement
                publishWidget()
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if tray != nil { checkGallery() }
    }

    @MainActor private func publishWidget() {
        guard let taylor=journalStore, let tracker=elsevierStore else { return }
        var summary: WidgetSnapshot?
        if gallery == .overview || gallery == .details || widgetList.isVisible {
            let journals = taylor.snapshot?.manuscripts ?? []
            let index = SubmissionIndex(taylor: journals,
                elsevier: tracker.papers,
                choices: UserDefaults.standard.dictionary(forKey: SubmissionIndex.choiceKey) as? [String:String] ?? [:])
            let latest = [taylor.snapshot?.date, tracker.updatedAt].compactMap { $0 }.max()

            let issue = journals.contains { $0.retained == true } || [taylor.status, tracker.status].contains { status in
                switch status { case .partial, .failed: return true; default: return false }
            }
            summary = WidgetSnapshot(pending: index.totals.pending, accepted: index.totals.accepted,
                taylorCount: index.taylorTotals.total, elsevierCount: index.elsevierTotals.total,
                lastUpdate: latest, needsAttention: issue)
            if gallery == .details || widgetList.isVisible {
                let papers = WidgetPapers(index, journals: journals, trackers: tracker.papers)
                if gallery == .details { summary?.preview = papers.preview(selection: widgetList.selection) }
                if widgetList.notes != papers.notes { widgetList.notes = papers.notes }
                if widgetList.items != papers.items { widgetList.items = papers.items }
            }
        }
        if !widgetList.isVisible && gallery != .details { widgetList.clear() }
        guard let gallery else { return }
        do {
            if try WidgetSnapshot.publish(gallery == .noneInstalled ? nil : summary) {
                WidgetCenter.shared.reloadAllTimelines()
            }
            widgetErrorShown = false
        } catch {
            guard !widgetErrorShown else { return }
            widgetErrorShown = true
            DispatchQueue.main.async {
                let alert = NSAlert()
                alert.messageText = "通知中心统计更新失败"
                alert.informativeText = "请检查本机存储空间和权限。通知中心可能仍显示旧统计，可右键移除卡片。"
                alert.runModal()
            }
        }
    }

    @MainActor private func updateDesktop() {
        desktopMenu.title = desktopShown ? "隐藏桌面小组件" : "显示桌面小组件"
        if desktopShown {
            if !visiblePanel.isVisible { visiblePanel.orderFrontRegardless() }
        } else {
            visiblePanel.orderOut(nil)
        }
    }

    private var submissionTimer:Timer?

    @MainActor private func scheduleRefreshes() {
        let timer=Timer(timeInterval:60,target:self,selector:#selector(checkSubmissions(_:)),
                        userInfo:nil,repeats:true)
        timer.tolerance=5
        RunLoop.main.add(timer,forMode:.common)
        submissionTimer=timer
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(resumed(_:)),
            name:NSWorkspace.didWakeNotification,object:nil)
    }
    @MainActor @objc private func checkSubmissions(_ timer:Timer) { checkGallery(); refreshIfDue() }
    @MainActor @objc private func resumed(_ note:Notification) { checkGallery(); refreshIfDue() }
    @MainActor private func refreshIfDue() {
        guard SubmissionClock.enabled(), NSApp.modalWindow == nil, let journalStore, let elsevierStore else { return }
        if journalStore.active && journalStore.clock.due() && !journalStore.visible {
            journalStore.refresh(quiet:true)
        }

        if elsevierStore.clock.due(), !elsevierStore.entries.isEmpty { elsevierStore.refresh() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        Editing.install()
        SubmissionAlerts.shared.start()
        let prefs=UserDefaults.standard
        if prefs.string(forKey:"legacyCorrespondenceRule") != nil,
           prefs.string(forKey:"legacyCorrespondenceOwner") == nil, !AuthorRole.trackedNames.isEmpty {
            prefs.set(AuthorRole.trackedNames,forKey:"legacyCorrespondenceOwner")
        }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: defaultWidth, height: 232),
                          styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "JournalDeck"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: minimumWidth, height: 70)
        window.delegate = self
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }

        let journals = TaylorStore()

        let elsevier = ElsevierStore()

        journalStore = journals
        elsevierStore = elsevier
        let host = NSHostingView(rootView: PaperPanel(
            taylor: journals, elsevier: elsevier, sizing: sizing,
            onHeightChange: { [weak self] height in self?.fitHeight(height) },
            onResize: { [weak self] size in self?.dragResize(to: size) },
            onResizeEnd: { [weak self] in self?.saveSize() },
            minimize: { [weak self] in self?.minimizePanel() }
        ).environment(\.openURL, OpenURLAction { url in
            guard url.scheme == "https" else { return .discarded }
            NSWorkspace.shared.open(url)
            return .handled
        }).ignoresSafeArea())
        host.sizingOptions = []
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // Restore before enabling autosave, so a new frame never overwrites a saved position.
        let restored = window.setFrameUsingName(frameName)
        window.setFrameAutosaveName(frameName)
        if !restored { initialVisibleFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame }
        if sizing.manual {
            applySize(window.frame.size)
        } else {
            fitHeight(232)
        }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if UserDefaults.standard.bool(forKey: "compactPaperTable") {
            minimizePanel(restoring: true)
        }
        tray = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let icon = NSApp.applicationIconImage?.copy() as? NSImage {
            icon.size = NSSize(width: 18, height: 18)
            icon.accessibilityDescription = window.title
            tray.button?.image = icon
        }
        tray.button?.toolTip = window.title
        let menu = NSMenu()
        desktopMenu = menu.addItem(withTitle: "", action: #selector(toggle), keyEquivalent: "")
        desktopMenu.target = self
        menu.addItem(withTitle: "恢复自动大小", action: #selector(restoreAutomaticSize), keyEquivalent: "").target = self
        menu.addItem(withTitle: "导出跨端投稿备份…", action: #selector(exportRecords), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(platformMenuItem())
        menu.addItem(withTitle: "首选项…", action: #selector(setup), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "刷新期刊", action: #selector(refreshSubmissions), keyEquivalent: "").target = self
        menu.addItem(.separator())

        menu.addItem(withTitle: "退出 JournalDeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        tray.menu = menu
        observeWidgets(journals, elsevier)
        DispatchQueue.main.async {

            self.scheduleRefreshes()
            elsevier.importJournalWatchLinks()
            if !elsevier.entries.isEmpty { elsevier.refresh() }
            if journals.active { journals.refresh(quiet:true) }
            if self.widgetDetailsRequested { self.openWidgetDetails(choose:self.widgetSelectionRequested) }
            else if self.widgetSettingsRequested || CommandLine.arguments.contains("--preferences") { self.setup() }
            else if !journals.active { journals.connect() }

            // SwiftUI can report several heights before the initial table settles.
            if self.initialVisibleFrame != nil {
                host.layoutSubtreeIfNeeded()
                self.applySize(self.window.frame.size)
                self.initialVisibleFrame = nil
                self.saveSize()
            }
        }

    }

    // Keep the table mounted and its autosaved frame independent of the borderless overview.
    private var miniWindow: NSWindow?
    private var visiblePanel: NSWindow { miniWindow ?? window }

    @MainActor private func minimizePanel(restoring: Bool = false) {
        guard miniWindow == nil, let journalStore, let elsevierStore else { return }
        let overview = MiniPaperPanel(taylor: journalStore, elsevier: elsevierStore,
                                      sizing: sizing,
                                      resize: { [weak self] size in
                                          guard let self, let panel = self.miniWindow else { return }
                                          self.placeMini(panel, size, at: NSPoint(x: panel.frame.minX, y: panel.frame.maxY))
                                      },
                                      restore: { [weak self] in self?.maximizePanel() })
        let miniSize = overview.initialSize
        let mini = NSWindow(contentRect: NSRect(origin: .zero, size: miniSize),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        mini.isOpaque = false
        mini.backgroundColor = .clear
        mini.hasShadow = false
        mini.isReleasedWhenClosed = false
        mini.isMovableByWindowBackground = true
        mini.collectionBehavior = window.collectionBehavior
        mini.level = window.level
        mini.title = window.title + " · 缩略总览"
        let host = NSHostingView(rootView: overview)
        host.sizingOptions = []
        mini.contentView = host
        let miniFrame = frameName + "Overview"
        let previous = restoring && mini.setFrameUsingName(miniFrame)
        let topLeft = previous ? NSPoint(x: mini.frame.minX, y: mini.frame.maxY)
                               : NSPoint(x: window.frame.minX, y: window.frame.maxY)
        mini.setFrameAutosaveName(miniFrame)
        placeMini(mini, miniSize, at: topLeft)
        miniWindow = mini
        UserDefaults.standard.set(true, forKey: "compactPaperTable")
        window.orderOut(nil)
        if desktopShown { mini.orderFrontRegardless() }
    }

    @MainActor private func placeMini(_ panel: NSWindow, _ size: NSSize, at anchor: NSPoint) {
        var frame = NSRect(x: anchor.x, y: anchor.y - size.height, width: size.width, height: size.height)
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: anchor.x + 1, y: anchor.y - 1)) }
        if let area = (screen ?? window.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = max(area.minX, min(frame.minX, area.maxX - frame.width))
            frame.origin.y = max(area.minY, min(frame.minY, area.maxY - frame.height))
        }
        panel.setFrame(frame, display: true)
    }

    @MainActor private func maximizePanel() {
        guard let mini = miniWindow else { return }
        let anchor = NSPoint(x: mini.frame.minX, y: mini.frame.maxY)
        mini.orderOut(nil)
        mini.setFrameAutosaveName("")
        miniWindow = nil
        UserDefaults.standard.set(false, forKey: "compactPaperTable")
        window.setFrameTopLeftPoint(anchor)
        applySize(window.frame.size)
        if desktopShown { window.orderFrontRegardless() }
        saveSize()
    }

    private func fitHeight(_ height: CGFloat) {
        guard !sizing.manual, height > 0 else { return }
        applySize(NSSize(width: defaultWidth, height: height))
    }

    private func dragResize(to size: NSSize) {
        initialVisibleFrame = nil
        if !sizing.manual { sizing.manual = true }
        let old = window.frame
        let visible = window.screen?.visibleFrame
        let width = min(size.width, visible.map { $0.maxX - old.minX } ?? size.width)
        let height = min(size.height, visible.map { old.maxY - $0.minY } ?? size.height)
        applySize(NSSize(width: max(minimumWidth, width), height: max(minimumManualHeight, height)))
    }

    private func applySize(_ size: NSSize) {
        let old = window.frame
        var frame = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        if let screen = initialVisibleFrame ?? window.screen?.visibleFrame {
            frame.size.width = min(frame.width, screen.width)
            frame.size.height = min(frame.height, screen.height)
            if initialVisibleFrame != nil {
                frame.origin.x = (screen.midX - frame.width / 2).rounded()
                frame.origin.y = (screen.midY - frame.height / 2).rounded()
            }
            frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
            frame.origin.y = max(screen.minY, min(frame.minY, screen.maxY - frame.height))
        }
        if frame != old { window.setFrame(frame, display: true) }
    }

    private func saveSize() { window.saveFrame(usingName: frameName) }

    func windowWillMove(_ notification: Notification) { initialVisibleFrame = nil }

    func windowWillStartLiveResize(_ notification: Notification) {
        initialVisibleFrame = nil
        sizing.manual = true
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard sizing.manual else { return frameSize }
        return NSSize(width: max(minimumWidth, frameSize.width),
                      height: max(minimumManualHeight, frameSize.height))
    }

    func windowDidEndLiveResize(_ notification: Notification) { saveSize() }

    @objc private func restoreAutomaticSize() {
        sizing.manual = false
        fitHeight(window.frame.height)
    }

    @MainActor func platformMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: "投稿平台", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: PanelConnections.symbol, accessibilityDescription: nil)
        let submenu = NSMenu(title: item.title)
        for (title, action) in [
            ("打开 Taylor & Francis", #selector(openJournal)),

            ("添加 Elsevier 投稿…", #selector(addElsevierSubmission))
        ] {
            submenu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        item.submenu = submenu
        return item
    }

    @MainActor @objc private func exportRecords() {
        NSApp.activate(ignoringOtherApps:true)
        PortableExport.save(
                            journals:journalStore?.snapshot?.manuscripts ?? [],
                            trackers:elsevierStore?.papers ?? [])
    }

    @MainActor @objc private func setup() {
        if let journalStore { JournalSettings.show(journalStore) }

    }

    @MainActor @objc private func openJournal() { journalStore?.connect() }
    @MainActor @objc private func refreshSubmissions() {
        guard let journalStore, let elsevierStore else {return}

        let connections=PanelConnections(taylor:journalStore,tracker:elsevierStore)
        if connections.canRefresh { connections.refresh() } else { setup() }
    }

    @MainActor @objc private func addElsevierSubmission() { elsevierStore?.addTrackingLink() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if desktopShown { visiblePanel.orderFrontRegardless() } else { setup() }
        return false
    }
    @MainActor private func openWidgetDetails(choose: Bool = false) {
        widgetList.show()
        publishWidget()
        if choose { widgetList.beginChoosing() }
        checkGallery()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let choose = urls.contains { $0.absoluteString == "journaldeck://widget-selection" }
        if choose || urls.contains(where: { $0.absoluteString == "journaldeck://submissions" }) {
            if tray == nil {
                widgetDetailsRequested = true
                widgetSelectionRequested = choose
            } else { openWidgetDetails(choose: choose) }
        } else if urls.contains(where: { $0.absoluteString == "journaldeck://settings" }) {
            if tray == nil { widgetSettingsRequested = true } else { setup() }
        }
    }

    @MainActor @objc func toggle() {
        desktopShown.toggle()
        updateDesktop()
    }
}

if CommandLine.arguments.contains("--verify-journal-model") {
    try JournalModelChecks.run()
    exit(0)
}

let app = NSApplication.shared
let delegate = PaperWidget()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
