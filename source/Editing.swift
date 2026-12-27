import AppKit

// Accessory apps have no Edit menu by default. Delegate all editing to the
// field editor, including its secure text rules and selection handling.
@MainActor
enum Editing {
    static func install() {
        let main = NSMenu()
        main.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = NSMenu(title:"JournalDeck")
        let edit = NSMenu(title:"编辑")
        for (title,action,key) in [("剪切",#selector(NSText.cut(_:)),"x"),
                                   ("复制",#selector(NSText.copy(_:)),"c"),
                                   ("粘贴",#selector(NSText.paste(_:)),"v"),
                                   ("全选",#selector(NSText.selectAll(_:)),"a")] {
            edit.addItem(withTitle:title,action:action,keyEquivalent:key)
        }
        main.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = edit
        NSApp.mainMenu = main
    }
    static func handle(_ event:NSEvent, field:NSTextField) -> Bool {
        guard event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command,
              let editor=field.currentEditor(), field.window?.firstResponder === editor else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": editor.paste(nil)
        case "a": editor.selectAll(nil)
        default: return false
        }
        return true
    }
    static func addPaste(_ field:NSTextField, to area:NSView) {
        let button=NSButton(title:"粘贴",target:field,action:#selector(NSTextField.pasteEntry(_:)))
        button.frame=NSRect(x:345,y:field.frame.minY-1,width:66,height:28)
        button.bezelStyle = .rounded
        button.setAccessibilityLabel("粘贴"+(field.placeholderString ?? "内容"))
        field.frame.size.width=339
        area.addSubview(button)
        let menu=NSMenu()
        menu.addItem(withTitle:"粘贴",action:#selector(NSTextField.pasteEntry(_:)),keyEquivalent:"").target=field
        field.menu=menu
    }
}
extension NSTextField {
    @objc func pasteEntry(_ sender:Any?) {
        guard let window,window.makeFirstResponder(self) else { return }
        currentEditor()?.paste(sender)
    }
}
final class EntryField:NSTextField {
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        Editing.handle(event,field:self) || super.performKeyEquivalent(with:event)
    }
}

