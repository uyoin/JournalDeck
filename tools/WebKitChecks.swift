import AppKit
import WebKit

// Load local documents only. A script-local fixture URL represents the
// dashboard without navigating to the publisher or using account data.
@main
struct WebKitChecks {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        let view = WKWebView(frame:NSRect(x:0,y:0,width:1150,height:760), configuration:config)
        let script = try String(contentsOfFile:"source/TaylorPortal.js",encoding:.utf8)
        let source = "const location = {origin:'https://rp.tandfonline.com', pathname:'/dashboard/'}; return " + script
        func read(_ html:String, expected:String) async throws {
            view.loadHTMLString("<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'\">"+html,baseURL:nil)
            for _ in 0..<100 {
                try await Task.sleep(nanoseconds:150_000_000)
                if view.isLoading { continue }
                if let raw = try await view.callAsyncJavaScript(source, arguments:[:], in:nil, contentWorld:.defaultClient) as? String,
                   raw.contains(expected) { return }
            }
            throw NSError(domain:"DemoDashboard",code:1)
        }
        func page(_ state:String) -> String {
            """
            <h1>My Articles</h1><ul><li><div class="submission-list-item">
            <div>Submission</div><div>100001</div><div>Title</div><div>Example manuscript</div>
            <div>Journal</div><div>Example journal</div>
            <div class="detail status"><div>Status</div><div>\(state)</div></div>
            <div>Charges</div><button>CONTACT</button></div></li></ul>
            """
        }
        let host = NSWindow(contentRect:view.frame,styleMask:[.titled],backing:.buffered,defer:false)
        host.isReleasedWhenClosed = false
        host.contentView = view
        try await read(page("With Editor"),expected:"With Editor")
        host.contentView = nil
        host.close()
        try await read(page("Under Review"),expected:"Under Review")
        try await read("<h1>Sign in to your account</h1>",expected:"\"login\":true")
        print("WebKit checks passed for attached view, detached refresh and expired session")
    }
}
