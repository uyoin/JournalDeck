import AppKit

@MainActor enum JournalSettings {
    static func show(_ journals:TaylorStore) {
        NSApp.activate(ignoringOtherApps:true)
        let dialog = NSAlert()
        dialog.messageText = "JournalDeck · 首选项"
        dialog.informativeText = "保持应用运行即可定时检查。首次登录泰勒并成功读取后约 90 秒会再检查一次。登录失效时请在面板重新登录。"
        let pane = NSView(frame:NSRect(x:0,y:0,width:350,height:116))
        let refresh = NSButton(checkboxWithTitle:"每小时刷新，唤醒后补查",target:nil,action:nil)
        let alerts = NSButton(checkboxWithTitle:"稿件状态变化时通知我",target:nil,action:nil)
        let author = NSTextField(string:AuthorRole.trackedNames)
        author.placeholderString = "作者英文名（选填，用于作者标记）"
        refresh.state = SubmissionClock.enabled() ? .on : .off
        alerts.state = SubmissionAlerts.enabled ? .on : .off
        refresh.frame = NSRect(x:0,y:84,width:345,height:24)
        alerts.frame = NSRect(x:0,y:51,width:345,height:24)
        author.frame = NSRect(x:0,y:10,width:345,height:26)
        pane.addSubview(refresh)
        pane.addSubview(alerts)
        pane.addSubview(author)
        dialog.accessoryView = pane
        dialog.addButton(withTitle:"保存")
        dialog.addButton(withTitle:"取消")
        dialog.addButton(withTitle:"清除泰勒数据…")
        switch dialog.runModal() {
        case .alertFirstButtonReturn:
            let d = UserDefaults.standard
            d.set(refresh.state == .on,forKey:SubmissionClock.preference)
            d.set(alerts.state == .on,forKey:SubmissionAlerts.key)
            d.set(author.stringValue,forKey:"authorNames")
            NotificationCenter.default.post(name:.init("JournalDeck.trackedNameChanged"),object:nil)
            if SubmissionAlerts.enabled { SubmissionAlerts.shared.requestAccess(onSave:true) }
        case .alertThirdButtonReturn:
            let confirm = NSAlert()
            confirm.messageText = "清除此 Mac 上的泰勒登录和投稿缓存？"
            confirm.informativeText = "不会更改官网稿件或 Elsevier 链接。"
            confirm.addButton(withTitle:"取消")
            confirm.addButton(withTitle:"清除")
            if confirm.runModal() == .alertSecondButtonReturn { journals.clear() }
        default: break
        }
    }
}
