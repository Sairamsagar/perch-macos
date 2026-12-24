import AppKit
import CoreGraphics

struct DisplayPlacement: Equatable {
    let id: CGDirectDisplayID
    let compact: NotchLayout
    let expanded: NotchLayout
    let key: String
    let visibility: StripVisibility

    init(id: CGDirectDisplayID, compact: NotchLayout, expanded: NotchLayout,
         key: String = "", visibility: StripVisibility = .always) {
        self.id = id
        self.key = key
        self.visibility = visibility
        self.compact = compact
        self.expanded = expanded
    }

    static func identifier(_ screen: NSScreen) -> CGDirectDisplayID? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {return nil}
        let id = number.uint32Value
        // A mirror already shows the source display's widget.
        return CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay ? id:nil
    }

    init?(screen: NSScreen, key: String = "", preference: DisplayPreference = DisplayPreference(), wide: Bool = false, row: StripRow = .none) {
        guard let id = Self.identifier(screen) else {return nil}
        self.init(id:id,compact:NotchLayout(on:screen,expanded:false,anchor:preference.anchor,wide:wide,row:row,size:preference.size),
                  expanded:NotchLayout(on:screen,expanded:true,anchor:preference.anchor,wide:wide,row:row,size:preference.size),
                  key:key,visibility:preference.visibility)
    }

    static func preferred(in displays: [Self], at point: CGPoint) -> Self? {
        displays.first { $0.compact.screen.contains(point) } ??
        displays.first { $0.compact.attached } ??
        displays.first
    }

    /// The displays that need a widget. With the menu bar icon, even a hidden one can open the panel.
    /// Without it one strip always stays, so unplugging a display never leaves Quindeo unreachable.
    static func kept(_ displays: [Self], icon: Bool) -> [Self] {
        let shown = displays.filter { $0.visibility != .hidden }
        return icon ? displays:shown.isEmpty ? Array(displays.prefix(1)):shown
    }

    /// Whether the strip is on screen while its panel is closed.
    func resting(icon: Bool, activity: Bool) -> Bool {
        switch visibility {
        case .always: return true
        case .active: return activity
        case .hidden: return !icon
        }
    }

    /// Where the panel opens. A hidden strip gives way to a visible one, unless the user clicked the icon
    /// on that display or every strip is hidden.
    static func target(in displays: [Self], at point: CGPoint, clicked: Bool = false) -> Self? {
        let shown = displays.filter { $0.visibility != .hidden }
        return preferred(in:clicked || shown.isEmpty ? displays:shown,at:point)
    }
}

final class NotchWindow: NSPanel {
    // The compact widget and hover preview must never take keyboard focus.
    var acceptsFocus = false
    override var canBecomeKey:Bool { acceptsFocus }
    override var canBecomeMain:Bool { false }
}

final class DisplayWidget {
    let placement: DisplayPlacement
    let window: NotchWindow
    var motion: PanelMotion

    init(placement: DisplayPlacement, store: Store, tray: ExpandedTray) {
        self.placement = placement
        let window = NotchWindow(contentRect:placement.compact.frame,
                                 styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        self.window = window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .init(rawValue:NSWindow.Level.statusBar.rawValue+1)
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.isMovable = false
        window.becomesKeyOnlyIfNeeded = false
        motion = PanelMotion(window:window,store:store,large:placement.expanded,small:placement.compact,tray:tray)
    }

    /// Move the strip with the pointer, kept inside its own display. It catches
    /// on the original spot so that a user can put it back exactly.
    func drag(to origin: CGPoint) {
        let layout = placement.compact, room = NotchLayout.roaming(layout.usable), size = layout.frame.size
        var target = CGPoint(x:max(room.minX,min(room.maxX-size.width,origin.x)).rounded(),
                             y:max(room.minY,min(room.maxY-size.height,origin.y)).rounded())
        if hypot(target.x-layout.home.minX,target.y-layout.home.minY) < 14 {target = layout.home.origin}
        window.setFrameOrigin(target)
    }

    var draggedAnchor: StripAnchor? {
        window.frame.origin == placement.compact.home.origin ? nil :
            NotchLayout.anchor(for:window.frame,in:placement.compact.usable)
    }

    func relinquishFocus() {
        window.makeFirstResponder(nil)
        window.resignKey()
        window.acceptsFocus = false
    }
}
