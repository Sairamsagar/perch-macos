import AppKit
import CoreGraphics

struct DisplayPlacement: Equatable {
    let id: CGDirectDisplayID
    let compact: NotchLayout
    let expanded: NotchLayout

    init(id: CGDirectDisplayID, compact: NotchLayout, expanded: NotchLayout) {
        self.id = id
        self.compact = compact
        self.expanded = expanded
    }

    init?(screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else {return nil}
        let id = number.uint32Value
        // A mirror already shows the source display's widget.
        guard CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else {return nil}
        self.init(id:id,compact:NotchLayout(on:screen,expanded:false),expanded:NotchLayout(on:screen,expanded:true))
    }

    static func preferred(in displays: [Self], at point: CGPoint) -> Self? {
        displays.first { $0.compact.screen.contains(point) } ??
        displays.first { $0.compact.attached } ??
        displays.first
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

    func relinquishFocus() {
        window.makeFirstResponder(nil)
        window.resignKey()
        window.acceptsFocus = false
    }
}
