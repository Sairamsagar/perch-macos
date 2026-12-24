import AppKit
import SwiftUI

/// What the icon in the menu bar says. Like the hover preview, it never names a project or a command.
struct MenuBarStatus: Equatable {
    let symbol: String
    let count: String
    let text: String
    init(waiting: Int,busy: Int) {
        symbol = waiting > 0 ? "bell.badge.fill":"rectangle.topthird.inset.filled"
        count = waiting > 1 ? "\(min(99,waiting))":""
        text = "Quindeo · "+(waiting > 0 ? (waiting == 1 ? "1 request waits for you":"\(waiting) requests wait for you"):
            busy > 0 ? (busy == 1 ? "1 agent working":"\(busy) agents working"):"No agent working")
    }
}

/// A click outside closes the panel when the button goes down. On the icon the same click would open it again.
struct OutsideClick {
    let point: CGPoint
    let time: Date
    func closed(_ point: CGPoint,now: Date = .now) -> Bool {
        now.timeIntervalSince(time) < 1.5 && hypot(point.x-self.point.x,point.y-self.point.y) < 14
    }
}

final class MenuBarIcon: NSObject {
    enum Choice: Int, CaseIterable {
        case open, chat, settings, quit
        var title: String {
            switch self {
            case .open: return "Open Quindeo"
            case .chat: return "New chat"
            case .settings: return "Settings"
            case .quit: return "Quit Quindeo"
            }
        }
    }
    private let store: Store
    private let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private let click: (CGPoint)->Void
    private let choose: (Choice,CGPoint)->Void
    private var shown: MenuBarStatus?
    private var place = CGPoint.zero

    init(_ store: Store,click: @escaping (CGPoint)->Void,choose: @escaping (Choice,CGPoint)->Void) {
        self.store = store;self.click = click;self.choose = choose
        super.init()
        item.autosaveName = "QuindeoIcon"
        item.button?.target = self
        item.button?.action = #selector(pressed)
        item.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        item.button?.imagePosition = .imageLeading
        refresh()
    }
    deinit {NSStatusBar.system.removeStatusItem(item)}

    private func refresh() {
        let status = withObservationTracking {MenuBarStatus(waiting:store.requests.count,busy:store.busy)} onChange: { [weak self] in
            DispatchQueue.main.async {self?.refresh()}
        }
        guard status != shown,let button = item.button else {return}
        shown = status
        let image = NSImage(systemSymbolName:status.symbol,accessibilityDescription:nil)
        image?.isTemplate = true
        button.image = image
        button.title = status.count
        button.toolTip = status.text
        button.setAccessibilityLabel(status.text)
    }

    @objc private func pressed() {
        // VoiceOver and the keyboard press it without moving the pointer.
        let event = NSApp.currentEvent, mouse = [.leftMouseUp,.rightMouseUp].contains(event?.type)
        let frame = item.button?.window?.frame ?? .zero
        place = mouse || frame.isEmpty ? NSEvent.mouseLocation:CGPoint(x:frame.midX,y:frame.midY)
        guard event?.type == .rightMouseUp || mouse && event?.modifierFlags.contains(.control) == true else {click(place);return}
        // A menu that stays set would also open on a normal click.
        item.menu = menu()
        item.button?.performClick(nil)
        item.menu = nil
    }
    private func menu() -> NSMenu {
        let menu = NSMenu()
        for choice in Choice.allCases {
            if choice == .quit {menu.addItem(.separator())}
            let row = NSMenuItem(title:choice.title,action:#selector(chosen),keyEquivalent:"")
            row.target = self;row.tag = choice.rawValue
            menu.addItem(row)
        }
        return menu
    }
    @objc private func chosen(_ row: NSMenuItem) {
        guard let choice = Choice(rawValue:row.tag) else {return}
        choose(choice,place)
    }
}

extension Store {
    /// The page a choice in the icon's menu opens. A new chat the user already began is kept.
    func prepare(_ choice: MenuBarIcon.Choice) {
        let writing = screen == .composer && !draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        switch choice {
        case .open: if !panelOpen() {raiseRequest()}
        case .chat: if !writing {startNew()}
        case .settings:
            guard !writing else {notice = "Send or clear your message first, then open Settings.";return}
            goHome();screen = .settings
        case .quit: break
        }
    }
}
