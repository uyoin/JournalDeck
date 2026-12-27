import AppKit
import SwiftUI
import WebKit

@MainActor
final class TaylorStore: NSObject, ObservableObject, NSWindowDelegate {
    let platform = "Taylor & Francis"
    static let dashboard = URL(string:"https://rp.tandfonline.com/dashboard/")!
    private let navigation = SubmissionNavigation()
    private let cache = FileManager.default.urls(for:.applicationSupportDirectory, in:.userDomainMask)[0]
        .appendingPathComponent("JournalDeck/taylor.json")
    private var task: Task<Void,Never>?
    private var loginWindow: NSWindow?
    private var verification: Task<Void,Never>?
    private var generation = 0
    var clock = SubmissionClock()
    var active: Bool { snapshot != nil || visible }
    var visible: Bool { loginWindow?.isVisible == true }
    @Published private(set) var snapshot: TaylorSnapshot?
    @Published private(set) var status = SubmissionRefreshStatus.idle
    @Published private(set) var refreshing = false
    @Published private(set) var needsLogin = false

    // Persistent WebKit data is local to this app. Reuse the exact view for
    // refreshes so that session-only cookies and sessionStorage can survive.
    private lazy var browser: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.inactiveSchedulingPolicy = .none
        let view = WKWebView(frame:NSRect(x:0,y:0,width:1150,height:760), configuration:configuration)
        navigation.allowedMainURL = { $0.scheme == "https" || $0.absoluteString == "about:blank" }
        view.navigationDelegate = navigation
        return view
    }()

    override init() {
        super.init()
        if let data = try? Data(contentsOf:cache) {
            snapshot = try? JSONDecoder().decode(TaylorSnapshot.self, from:data)
        }
    }

    func connect() {
        if clearing { return }
        NSApp.activate(ignoringOtherApps:true)
        if let window = loginWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            if !refreshing { start(interactive:true) }
            return
        }
        let window = NSWindow(contentRect:browser.frame, styleMask:[.titled,.closable,.resizable,.miniaturizable],
                              backing:.buffered, defer:false)
        window.isReleasedWhenClosed = false
        window.title = platform + " · 登录后请等待自动读取 My Articles"
        window.delegate = self
        window.contentView = browser
        window.center()
        loginWindow = window
        window.makeKeyAndOrderFront(nil)
        start(interactive:true)
    }

    func windowWillClose(_ notification: Notification) {
        if refreshing {
            generation += 1
            task?.cancel()
            browser.stopLoading()
            refreshing = false
            status = .cancelled
        }
        loginWindow?.contentView = nil
        loginWindow = nil
    }

    func refresh(quiet:Bool = false) {
        guard !refreshing, !visible else { return }
        if needsLogin {
            if !quiet { connect() }
            return
        }
        start(interactive:false)
    }

    private struct Response: Decodable {
        var papers:[TaylorManuscript]?
        var login:Bool?
        var error:String?
    }

    private func start(interactive:Bool) {
        generation += 1
        let request = generation
        task?.cancel()
        verification?.cancel()
        refreshing = true
        status = .running(interactive ? "等待登录…" : "读取 My Articles…")
        clock.started()
        navigation.load(Self.dashboard, in:browser)
        task = Task { [weak self] in
            guard let self else {return}
            defer { if generation == request { refreshing = false } }
            do {
                guard let url = Bundle.main.url(forResource:"TaylorPortal",withExtension:"js") else {
                    throw SubmissionReadError("缺少泰勒读取脚本")
                }
                let script = try String(contentsOf:url,encoding:.utf8)
                var previous = ""
                var lastIssue = "未取得完整列表，保留上次记录"
                var outside = 0
                var loginRequired = false
                for _ in 0..<(interactive ? 900 : 60) {
                    try await Task.sleep(nanoseconds:750_000_000)
                    guard generation == request else { return }
                    if let failure = navigation.failure { throw failure }
                    guard !browser.isLoading, let current = browser.url else { previous = ""; continue }
                    guard current.scheme == "https", current.host == "rp.tandfonline.com" else {
                        outside += 1
                        previous = ""
                        if !interactive && outside >= 8 { loginRequired = true; break }
                        continue
                    }
                    outside = 0
                    guard let raw = try? await browser.callAsyncJavaScript("return " + script, arguments:[:], in:nil, contentWorld:.defaultClient) as? String,
                          !raw.isEmpty, generation == request, current == browser.url, !browser.isLoading,
                          let reply = try? JSONDecoder().decode(Response.self, from:Data(raw.utf8)) else {
                        previous = ""
                        continue
                    }
                    loginRequired = reply.login == true || !current.path.hasPrefix("/dashboard")
                    if loginRequired && !interactive { break }
                    if let problem = reply.error { lastIssue = problem }
                    guard let papers = reply.papers, !papers.isEmpty, !loginRequired else { previous = ""; continue }
                    guard raw == previous else { previous = raw; continue }
                    try commit(papers)
                    needsLogin = false
                    refreshing = false
                    if interactive {
                        loginWindow?.close()
                        scheduleVerification()
                    }
                    return
                }
                needsLogin = loginRequired || interactive
                status = .failed(needsLogin ? "请重新登录泰勒 · 已保留上次记录" : lastIssue)
            } catch {
                guard generation == request else { return }
                status = .failed(error.localizedDescription)
            }
        }
    }

    private func commit(_ papers:[TaylorManuscript]) throws {
        let old = snapshot?.manuscripts ?? []
        let received = Set(papers.map(\.number))
        let missing = old.filter { !received.contains($0.number) }
        // A different account must never silently inherit another account's papers.
        if !old.isEmpty && missing.count == old.count {
            needsLogin = true
            throw SubmissionReadError("稿号全部不同，请确认账号。切换账号前请在首选项清除泰勒数据。")
        }
        let retained = missing.map { item -> TaylorManuscript in
            var copy = item
            copy.retained = true
            return copy
        }
        let next = TaylorSnapshot(date:Date(), manuscripts:papers + retained)
        try FileManager.default.createDirectory(at:cache.deletingLastPathComponent(), withIntermediateDirectories:true,
                                                attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(next).write(to:cache, options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600], ofItemAtPath:cache.path)
        snapshot = next
        status = missing.isEmpty ? .succeeded("已读取 \(papers.count) 篇") : .partial("\(missing.count) 篇未返回，已标记旧记录")
        func changes(_ items:[TaylorManuscript]) -> [SubmissionChange] {
            items.map { SubmissionChange(number:$0.number,status:$0.status) }
        }
        SubmissionAlerts.shared.report(platform, before:changes(old), after:changes(papers))
    }

    private func scheduleVerification() {
        guard SubmissionClock.enabled() else { return }
        verification = Task { [weak self] in
            do { try await Task.sleep(nanoseconds:90_000_000_000) } catch { return }
            guard let self, SubmissionClock.enabled(), self.active else { return }
            self.refresh(quiet:true)
        }
    }

    private var clearing = false
    func clear() {
        guard !clearing else {return}
        clearing = true
        verification?.cancel()
        generation += 1
        task?.cancel()
        browser.stopLoading()
        loginWindow?.close()
        refreshing = true
        status = .running("正在清除会话…")
        Task {
            do {
                if FileManager.default.fileExists(atPath:cache.path) { try FileManager.default.removeItem(at:cache) }
                snapshot = nil
                needsLogin = false
                await browser.configuration.websiteDataStore.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince:.distantPast)
                browser.loadHTMLString("",baseURL:nil)
                status = .idle
            } catch { status = .failed("清除缓存失败") }
            refreshing = false
            clearing = false
        }
    }
}
