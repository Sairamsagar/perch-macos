import SwiftUI
import Carbon.HIToolbox

final class AppController: NSObject, NSApplicationDelegate {
    let store = Store()
    private lazy var tray = ExpandedTray(store:store)
    private(set) var widgets: [DisplayWidget] = []
    private(set) var activeWidget: DisplayWidget?
    var shortcut: EventHotKeyRef?
    var click: Any?
    var local: Any?
    private var autoHide: DispatchWorkItem? {
        willSet {autoHide?.cancel()}
    }
    var expansionTime = Date.distantPast
    private struct StripDrag {
        let widget: DisplayWidget
        let start: CGPoint
        var grab: CGPoint
        var moved = false
    }
    private var drag: StripDrag?
    var pointer: ()->CGPoint = {NSEvent.mouseLocation}
    private var menuBar: MenuBarIcon?
    private var outside: OutsideClick?
    /// Set while the panel is only open because the pointer rests on it.
    private var stay: HoverStay? {
        didSet {if stay == nil {hoverTimer?.invalidate();hoverTimer = nil}}
    }
    private var hoverTimer: Timer?

    #if QUINDEO_MOTION
    private var probeWidget: DisplayWidget {activeWidget ?? widgets[0]}
    var panel: NotchWindow! {probeWidget.window}
    var motion: PanelMotion! {
        get {probeWidget.motion}
        set {probeWidget.motion = newValue}
    }
    var expanded: Bool {activeWidget != nil}
    func motionSettle() {for widget in widgets where widget !== activeWidget {widget.motion.show(false,animated:false)}}
    var screen: NSScreen {
        NSScreen.screens.first { DisplayPlacement.identifier($0) == probeWidget.placement.id } ?? NSScreen.screens[0]
    }
    #endif

    func application(_ application: NSApplication,open urls: [URL]) {
        guard let url = urls.first(where:{ !$0.isFileURL }) else {return}
        // The strip may not exist yet when the link starts Quindeo.
        DispatchQueue.main.async {self.store.open(url)}
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        #if QUINDEO_PREVIEW
        if CommandLine.arguments.contains("--preview") {preview(); return}
        #endif
        if let id = Bundle.main.bundleIdentifier, let existing = NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where: { $0.processIdentifier != getpid() }) {
            existing.activate(options:[]); NSApp.terminate(nil); return
        }
        #if QUINDEO_MOTION
        if CommandLine.arguments.contains("--motion") {
            store.rankAgents()
            let displays = currentDisplays()
            if CommandLine.arguments.contains("--displays") {
                reconcile(displays)
            } else {
                let probe = CommandLine.arguments.contains("--external") ?
                    displays.first(where:{ !$0.compact.attached }) : (displays.first(where:{$0.compact.attached}) ?? displays.first)
                if let probe {reconcile([probe])}
            }
            guard !widgets.isEmpty else {print("FAIL no AppKit displays");exit(1)}
            MotionProbe.start(self)
            return
        }
        if Bundle.main.bundleIdentifier == "local.quindeo.motiontest" {exit(0)}
        #endif

        store.show = { [weak self] in self?.open($0) }
        store.hide = { [weak self] in self?.collapse() }
        store.panelOpen = { [weak self] in self?.activeWidget != nil }
        store.flash = { [weak self] in self?.announce() }
        // Settings lives in a window this can replace, so let its menu finish first.
        store.displaysChanged = { [weak self] in self?.perform(#selector(AppController.display),with:nil,afterDelay:0,inModes:[.common]) }
        var hot = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,_ in delegateApp.toggle(); return noErr },1,&hot,nil,nil)
        store.shortcut = RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey | optionKey),EventHotKeyID(signature:0x5155494E,id:1),GetApplicationEventTarget(),0,&shortcut) == noErr
        click = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            guard let self, self.activeWidget != nil, !self.store.pinned, !self.store.choosing else { return }
            self.collapse()
            self.outside = OutsideClick(point:NSEvent.mouseLocation,time:Date())
        }
        installPanelInput()
        NotificationCenter.default.addObserver(self,selector:#selector(display),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(motionSettings),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        // First, so that the strip opens at its final width.
        store.rankAgents()
        display()
        store.monitor()
        store.phone.resume(store)
        watchActivity()
    }

    func installPanelInput() {
        local = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.leftMouseUp,.keyDown,.scrollWheel,.rightMouseDown]) { [weak self] event in
            guard let self else {return event}
            if event.type == .leftMouseDragged || event.type == .leftMouseUp {
                return self.continueDrag(ended:event.type == .leftMouseUp) ? nil:event
            }
            let widget = self.widgets.first { $0.window === event.window }
            // App-directed keyboard events can bypass Carbon's system hotkey.
            if event.type == .keyDown, event.window == nil || widget != nil || event.window is PopOutWindow,
               event.keyCode == UInt16(kVK_Space),
               event.modifierFlags.intersection([.command,.shift,.control,.option]) == [.control,.option] {
                if !event.isARepeat {self.toggle()}
                return nil
            }
            guard let widget else {return event}
            if self.activeWidget !== widget {
                if event.type == .scrollWheel || event.type == .rightMouseDown {return event}
                if event.type == .leftMouseDown && !self.store.choosing {self.press(widget)}
                return nil
            }
            self.autoHide = nil
            let hovering = self.stay != nil
            // From here on the user works in it, so it stays open.
            if event.type != .scrollWheel {self.stay = nil}
            if event.type == .keyDown,widget.window.isKeyWindow,
               event.keyCode == UInt16(kVK_ANSI_U),
               event.modifierFlags.intersection([.command,.shift,.control,.option]) == [.command,.option],
               !(widget.window.firstResponder is NSTextView),self.store.canCycleStrip {
                if !event.isARepeat {self.store.cycleStrip()}
                return nil
            }
            if event.type == .keyDown && event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "v" && self.store.pasteImage() {return nil}
            if event.type == .keyDown && event.keyCode == 53 && !self.store.choosing { self.collapse(); return nil }
            // A click destined for the editor must never authorize a newly appeared request.
            if event.type == .leftMouseDown && Date().timeIntervalSince(self.expansionTime) < 0.35 {
                // This one was meant for the strip.
                if hovering {widget.window.makeKeyAndOrderFront(nil)}
                return nil
            }
            return event
        }
    }

    /// A strip beside the camera opens at once. One that can move waits for the
    /// button to come up, because the same press may start a drag.
    private func press(_ widget: DisplayWidget) {
        guard !widget.placement.compact.attached else {openByHand(on:widget);return}
        let point = pointer(), frame = widget.placement.compact.frame
        // A press on the wider hover preview still lands inside the strip.
        drag = StripDrag(widget:widget,start:point,
                         grab:CGPoint(x:max(0,min(frame.width,point.x-frame.minX)),
                                      y:max(0,min(frame.height,point.y-frame.minY))))
    }

    private func continueDrag(ended: Bool) -> Bool {
        guard var current = drag else {return false}
        // A review may have opened this strip, or its display may be gone.
        guard activeWidget !== current.widget, widgets.contains(where:{$0 === current.widget}) else {
            drag = nil
            return true
        }
        let point = pointer()
        if !current.moved && hypot(point.x-current.start.x,point.y-current.start.y) > 4 {
            current.moved = true
            current.widget.motion.show(false,animated:false)
        }
        if current.moved {current.widget.drag(to:CGPoint(x:point.x-current.grab.x,y:point.y-current.grab.y))}
        drag = ended ? nil:current
        guard ended else {return true}
        if current.moved {
            let key = current.widget.placement.key, anchor = current.widget.draggedAnchor
            if store.displayPreferences[key].anchor == anchor {
                // Dropped where it started, so there is no change to reconcile.
                current.widget.motion.show(false,animated:false)
            } else {store.displayPreferences[key].anchor = anchor}
        } else {openByHand(on:current.widget)}
        return true
    }

    /// Strips set to appear with activity leave the screen while agents are idle, and hidden ones are only there for their panel.
    private func presents(_ widget: DisplayWidget) -> Bool {
        widget === activeWidget || widget === drag?.widget || widget.placement.resting(icon:store.menuBarIcon,activity:store.hasActivity)
    }

    func updatePresence() {
        for widget in widgets where widget !== activeWidget {
            if presents(widget) {
                if !widget.window.isVisible {widget.motion.show(false,animated:false)}
            } else if widget.window.isVisible, widget.motion.current == .compact, !widget.motion.moving {
                widget.window.orderOut(nil)
            }
        }
    }

    private func watchActivity() {
        withObservationTracking { _ = store.hasActivity } onChange: { [weak self] in
            self?.performSelector(onMainThread:#selector(AppController.activityChanged),with:nil,waitUntilDone:false)
        }
    }

    @objc private func activityChanged() {
        updatePresence()
        watchActivity()
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        openByHand()
        return true
    }

    func applicationWillTerminate(_ notification:Notification) {
        if let shortcut { UnregisterEventHotKey(shortcut) }
        if let click { NSEvent.removeMonitor(click) }
        if let local { NSEvent.removeMonitor(local) }
        PopOuts.shared.closeAll()
        store.stopAll()
        if store.ready { unlink(Bridge.path) }
    }

    func widget(at point: CGPoint,clicked: Bool = false) -> DisplayWidget? {
        guard let display = DisplayPlacement.target(in:widgets.map(\.placement),at:point,clicked:clicked) else {return nil}
        return widgets.first { $0.placement.id == display.id }
    }

    func toggle(at point: CGPoint = NSEvent.mouseLocation) {
        // The icon can open a display whose strip is hidden. The same keys close it there.
        let here = activeWidget.flatMap { $0.placement.compact.screen.contains(point) ? $0:nil }
        guard !store.choosing,let target = here ?? widget(at:point) else {return}
        if activeWidget === target {collapse()}
        else {openByHand(on:target)}
    }

    private func openByHand(on target: DisplayWidget? = nil) {
        if activeWidget == nil {store.raiseRequest()}
        open(true,on:target)
    }

    private func iconPressed(at point: CGPoint) {
        let same = outside?.closed(point) == true
        outside = nil
        guard !store.choosing,!same,let target = widget(at:point,clicked:true) else {return}
        if activeWidget === target {collapse()}
        else {openByHand(on:target)}
    }

    private func iconChose(_ choice: MenuBarIcon.Choice,at point: CGPoint) {
        if choice == .quit {NSApp.terminate(nil);return}
        guard !store.choosing else {return}
        store.prepare(choice)
        open(true,on:widget(at:point,clicked:true))
    }

    /// Opens the whole panel for a pointer that rests on the strip. The keyboard stays with the
    /// app the user is in until they click.
    private func hoverOpen(_ widget: DisplayWidget) -> Bool {
        guard store.hoverOpens,store.peekEnabled,!store.choosing,drag == nil,activeWidget !== widget,activeWidget == nil || stay != nil else {return false}
        if activeWidget == nil {store.raiseRequest()}
        open(false,on:widget)
        autoHide = nil
        // A click on the strip can arrive just after the panel took its place.
        expansionTime = Date()
        stay = HoverStay(store)
        hoverTimer?.invalidate()
        let timer = Timer(timeInterval:HoverStay.step,repeats:true) { [weak self] _ in self?.checkHover() }
        timer.tolerance = 0.05
        RunLoop.main.add(timer,forMode:.common)
        hoverTimer = timer
        return true
    }

    private func checkHover() {
        guard var current = stay else {return}
        guard let widget = activeWidget,!widget.window.isKeyWindow,!current.taken(store) else {stay = nil;return}
        let held = store.choosing || NSEvent.pressedMouseButtons != 0 || RunLoop.main.currentMode == .eventTracking
        if current.leaves(inside:HoverStay.contains(widget.placement.expanded.frame,pointer()),held:held) {collapse()} else {stay = current}
    }

    /// Show a short message in the hover preview of every strip, then put it away. If the user hid
    /// them all, it appears once, where the pointer is.
    private func announce() {
        guard activeWidget == nil,drag == nil else {return}
        let shown = widgets.filter { $0.placement.visibility != .hidden }
        for widget in shown.isEmpty ? [widget(at:NSEvent.mouseLocation)].compactMap({ $0 }):shown {
            if !widget.window.isVisible {widget.motion.show(false,animated:false)}
            widget.motion.announce(for:7)
        }
    }

    func collapse() {
        autoHide = nil
        stay = nil
        guard let widget = activeWidget else {return}
        activeWidget = nil
        widget.relinquishFocus()
        widget.motion.show(false)
    }

    func open(_ manual:Bool, on requested:DisplayWidget? = nil) {
        // Notifications and file-picker returns keep the open editor on its display.
        guard let target = requested ?? activeWidget ?? widget(at:NSEvent.mouseLocation) else {return}
        let delay = store.completionDuration.delay(manual:manual,awaitingReply:store.requestHoldsPanel,
                                                   alreadyOpen:activeWidget != nil,timerPending:autoHide != nil)
        autoHide = nil
        if manual {stay = nil}
        if !manual && !store.requests.isEmpty { expansionTime = Date() }
        let previous = activeWidget
        if previous !== target {
            if let previous {
                previous.relinquishFocus()
                // Return the old display to its compact strip before moving the live editor.
                previous.motion.show(false,animated:false)
            }
            activeWidget = target
            target.window.acceptsFocus = true
            // A strip that isn't on screen appears first, so the panel grows from its usual spot.
            if !target.window.isVisible {target.motion.show(false,animated:false)}
            target.motion.show(true)
            store.detectChanges()
        }
        if manual { target.window.makeKeyAndOrderFront(nil) }
        else if let delay {
            let job = DispatchWorkItem { [weak self] in
                guard let self else {return}
                self.autoHide = nil
                guard let widget = self.activeWidget,!self.store.requestHoldsPanel,!self.store.pinned,!self.store.choosing,
                      !widget.window.frame.contains(NSEvent.mouseLocation) else { return }
                self.collapse()
            }
            autoHide = job
            DispatchQueue.main.asyncAfter(deadline:.now()+delay,execute:job)
        }
    }

    private func currentDisplays() -> [DisplayPlacement] {
        var ids = Set<CGDirectDisplayID>()
        let screens = NSScreen.screens.filter { screen in
            DisplayPlacement.identifier(screen).map { ids.insert($0).inserted } ?? false
        }
        let keys = ConnectedDisplay.unique(screens.map { ConnectedDisplay.hardwareKey(DisplayPlacement.identifier($0)!) })
        let found = zip(screens,keys).compactMap { screen, key in
            DisplayPlacement(screen:screen,key:key,preference:store.displayPreferences[key],wide:store.stripIsWide,row:store.stripRow)
        }
        let listed = zip(screens,found).map { screen, placement in
            ConnectedDisplay(key:placement.key,name:screen.localizedName,movable:!placement.compact.attached)
        }
        if store.displays != listed {store.displays = listed}
        return DisplayPlacement.kept(found,icon:store.menuBarIcon)
    }

    func reconcile(_ displays: [DisplayPlacement]) {
        let previous = widgets
        let previousActive = activeWidget
        let wasKey = previousActive?.window.isKeyWindow == true
        widgets = displays.map { placement in
            previous.first { $0.placement == placement } ?? DisplayWidget(placement:placement,store:store,tray:tray)
        }
        for widget in widgets where !widget.window.isVisible && presents(widget) {
            widget.motion.show(false,animated:false)
        }
        // Close replaced windows last so that a moved strip never blinks.
        for widget in previous where !widgets.contains(where:{$0 === widget}) {
            widget.relinquishFocus()
            widget.motion.retire()
            widget.window.close()
        }
        for widget in widgets {
            widget.motion.collapsed = { [weak self] in
                // The panel reports before it finishes settling.
                DispatchQueue.main.async {self?.updatePresence()}
            }
            widget.motion.hovered = { [weak self,weak widget] in widget.map { self?.hoverOpen($0) ?? false } ?? false }
        }
        if let previousActive, !widgets.contains(where:{$0 === previousActive}) {
            activeWidget = widgets.first { $0.placement.id == previousActive.placement.id } ?? widget(at:NSEvent.mouseLocation)
            if let activeWidget {
                activeWidget.window.acceptsFocus = true
                activeWidget.motion.show(true,animated:false)
                if wasKey {activeWidget.window.makeKeyAndOrderFront(nil)}
            } else {autoHide = nil}
        } else if previous.isEmpty {
            widget(at:NSEvent.mouseLocation)?.motion.prewarm()
        }
        // A strip that was only kept because nothing else was left may go once there is an icon.
        updatePresence()
    }

    @objc func display() {
        if store.menuBarIcon != (menuBar != nil) {
            menuBar = store.menuBarIcon ? MenuBarIcon(store,click:{ [weak self] in self?.iconPressed(at:$0) },choose:{ [weak self] in self?.iconChose($0,at:$1) }):nil
        }
        reconcile(currentDisplays())
    }

    @objc func motionSettings() {
        guard NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {return}
        for widget in widgets where widget.window.isVisible {widget.motion.show(widget === activeWidget,animated:false)}
    }
}
signal(SIGPIPE,SIG_IGN)
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--hook" {
    Bridge.hook(CommandLine.arguments[2]); exit(0)
}
if CommandLine.arguments.dropFirst().first == "--usage" { Bridge.usage();exit(0) }
if let action = CommandLine.arguments.dropFirst().first,["usage","notify","watch","proof","photos","--help"].contains(action) { exit(Bridge.cli(Array(CommandLine.arguments.dropFirst()))) }
#if !QUINDEO_TEST
Moved.settings()
let leftBehind = Moved.files(to:Bridge.directory)
#endif
let app = NSApplication.shared
let delegateApp = AppController()
#if !QUINDEO_TEST
if !leftBehind.isEmpty {delegateApp.store.notice = "Quindeo could not copy "+leftBehind.joined(separator:", ")+" from Perch. The originals are still in Perch’s folder."}
#endif
app.setActivationPolicy(.accessory)
app.delegate = delegateApp
app.run()
