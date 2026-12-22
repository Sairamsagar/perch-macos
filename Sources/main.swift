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
    var autoHide: DispatchWorkItem?
    var expansionTime = Date.distantPast

    #if PERCH_MOTION
    private var probeWidget: DisplayWidget {activeWidget ?? widgets[0]}
    var panel: NotchWindow! {probeWidget.window}
    var motion: PanelMotion! {
        get {probeWidget.motion}
        set {probeWidget.motion = newValue}
    }
    var expanded: Bool {activeWidget != nil}
    var screen: NSScreen {
        NSScreen.screens.first { DisplayPlacement(screen:$0)?.id == probeWidget.placement.id } ?? NSScreen.screens[0]
    }
    #endif

    func applicationDidFinishLaunching(_ notification:Notification) {
        #if PERCH_PREVIEW
        if CommandLine.arguments.contains("--preview") {preview(); return}
        #endif
        if let id = Bundle.main.bundleIdentifier, let existing = NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where: { $0.processIdentifier != getpid() }) {
            existing.activate(options:[]); NSApp.terminate(nil); return
        }
        #if PERCH_MOTION
        if CommandLine.arguments.contains("--motion") {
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
        if Bundle.main.bundleIdentifier == "local.perch.motiontest" {exit(0)}
        #endif

        store.show = { [weak self] in self?.open($0) }
        store.hide = { [weak self] in self?.collapse() }
        var hot = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,_ in delegateApp.toggle(); return noErr },1,&hot,nil,nil)
        store.shortcut = RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey | optionKey),EventHotKeyID(signature:0x50524348,id:1),GetApplicationEventTarget(),0,&shortcut) == noErr
        click = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            guard let self, self.activeWidget != nil, !self.store.pinned, !self.store.choosing else { return }
            self.collapse()
        }
        installPanelInput()
        NotificationCenter.default.addObserver(self,selector:#selector(display),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(motionSettings),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        display()
        store.monitor()
    }

    func installPanelInput() {
        local = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.keyDown]) { [weak self] event in
            guard let self else {return event}
            let widget = self.widgets.first { $0.window === event.window }
            // App-directed keyboard events can bypass Carbon's system hotkey.
            if event.type == .keyDown, event.window == nil || widget != nil,
               event.keyCode == UInt16(kVK_Space),
               event.modifierFlags.intersection([.command,.shift,.control,.option]) == [.control,.option] {
                if !event.isARepeat {self.toggle()}
                return nil
            }
            guard let widget else {return event}
            if self.activeWidget !== widget {
                if event.type == .leftMouseDown && !self.store.choosing {self.open(true,on:widget)}
                return nil
            }
            self.autoHide?.cancel()
            if event.type == .keyDown && event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "v" && self.store.pasteImage() {return nil}
            if event.type == .keyDown && event.keyCode == 53 && !self.store.choosing { self.collapse(); return nil }
            // A click destined for the editor must never authorize a newly appeared request.
            if event.type == .leftMouseDown && Date().timeIntervalSince(self.expansionTime) < 0.35 { return nil }
            return event
        }
    }

    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        open(true)
        return true
    }

    func applicationWillTerminate(_ notification:Notification) {
        if let shortcut { UnregisterEventHotKey(shortcut) }
        if let click { NSEvent.removeMonitor(click) }
        if let local { NSEvent.removeMonitor(local) }
        store.stopAll()
        if store.ready { unlink(Bridge.path) }
    }

    func widget(at point: CGPoint) -> DisplayWidget? {
        guard let display = DisplayPlacement.preferred(in:widgets.map(\.placement),at:point) else {return nil}
        return widgets.first { $0.placement.id == display.id }
    }

    func toggle(at point: CGPoint = NSEvent.mouseLocation) {
        guard !store.choosing,let target = widget(at:point) else {return}
        if activeWidget === target {collapse()}
        else {open(true,on:target)}
    }

    func collapse() {
        autoHide?.cancel()
        guard let widget = activeWidget else {return}
        activeWidget = nil
        widget.relinquishFocus()
        widget.motion.show(false)
    }

    func open(_ manual:Bool, on requested:DisplayWidget? = nil) {
        // Notifications and file-picker returns keep the open editor on its display.
        guard let target = requested ?? activeWidget ?? widget(at:NSEvent.mouseLocation) else {return}
        autoHide?.cancel()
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
            target.motion.show(true)
            store.detectChanges()
        }
        if manual { target.window.makeKeyAndOrderFront(nil) }
        else if previous == nil && store.requests.isEmpty {
            let job = DispatchWorkItem { [weak self] in
                guard let self, let widget = self.activeWidget, !self.store.pinned,!self.store.choosing,
                      !widget.window.frame.contains(NSEvent.mouseLocation) else { return }
                self.collapse()
            }
            autoHide = job
            DispatchQueue.main.asyncAfter(deadline:.now()+7,execute:job)
        }
    }

    private func currentDisplays() -> [DisplayPlacement] {
        var ids = Set<CGDirectDisplayID>()
        return NSScreen.screens.compactMap(DisplayPlacement.init(screen:)).filter { ids.insert($0.id).inserted }
    }

    func reconcile(_ displays: [DisplayPlacement]) {
        let previous = widgets
        let previousActive = activeWidget
        let wasKey = previousActive?.window.isKeyWindow == true
        widgets = displays.map { placement in
            previous.first { $0.placement == placement } ?? DisplayWidget(placement:placement,store:store,tray:tray)
        }
        for widget in previous where !widgets.contains(where:{$0 === widget}) {
            widget.relinquishFocus()
            widget.motion.retire()
            widget.window.close()
        }
        for widget in widgets where !widget.window.isVisible {
            widget.motion.show(false,animated:false)
        }
        if let previousActive, !widgets.contains(where:{$0 === previousActive}) {
            activeWidget = widgets.first { $0.placement.id == previousActive.placement.id } ?? widget(at:NSEvent.mouseLocation)
            if let activeWidget {
                activeWidget.window.acceptsFocus = true
                activeWidget.motion.show(true,animated:false)
                if wasKey {activeWidget.window.makeKeyAndOrderFront(nil)}
            } else {autoHide?.cancel()}
        } else if previous.isEmpty {
            widget(at:NSEvent.mouseLocation)?.motion.prewarm()
        }
    }

    @objc func display() {reconcile(currentDisplays())}

    @objc func motionSettings() {
        guard NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {return}
        for widget in widgets {widget.motion.show(widget === activeWidget,animated:false)}
    }
}
signal(SIGPIPE,SIG_IGN)
if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--hook" {
    Bridge.hook(CommandLine.arguments[2]); exit(0)
}
if CommandLine.arguments.dropFirst().first == "--usage" { Bridge.usage();exit(0) }
if let action = CommandLine.arguments.dropFirst().first,["notify","watch","proof","photos","--help"].contains(action) { exit(Bridge.cli(Array(CommandLine.arguments.dropFirst()))) }
let app = NSApplication.shared
let delegateApp = AppController()
app.setActivationPolicy(.accessory)
app.delegate = delegateApp
app.run()
