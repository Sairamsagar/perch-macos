import SwiftUI
import Carbon.HIToolbox

final class NotchWindow: NSPanel {
    // The compact widget and hover preview must never take keyboard focus.
    var acceptsFocus = false
    override var canBecomeKey:Bool { acceptsFocus }
    override var canBecomeMain:Bool { false }
    override func cancelOperation(_ sender: Any?) { delegateApp.collapse() }
}

final class AppController: NSObject, NSApplicationDelegate {
    let store = Store()
    var panel: NotchWindow!
    var motion:PanelMotion!
    var expanded = false
    var shortcut: EventHotKeyRef?
    var click: Any?
    var local: Any?
    var autoHide: DispatchWorkItem?
    var expansionTime = Date.distantPast
    var screen: NSScreen { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens[0] }

    func applicationDidFinishLaunching(_ notification:Notification) {
        #if PERCH_PREVIEW
        if CommandLine.arguments.contains("--preview") {preview(); return}
        #endif
        if let id = Bundle.main.bundleIdentifier, let existing = NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where: { $0.processIdentifier != getpid() }) {
            existing.activate(options:[]); NSApp.terminate(nil); return
        }
        panel = NotchWindow(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.level = .init(rawValue:NSWindow.Level.statusBar.rawValue+1)
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        panel.isMovable = false; panel.becomesKeyOnlyIfNeeded = false
        motion = PanelMotion(window:panel,store:store,screen:screen)
        #if PERCH_MOTION
        if CommandLine.arguments.contains("--motion") { MotionProbe.start(self);return }
        if Bundle.main.bundleIdentifier == "local.perch.motiontest" {exit(0)}
        #endif
        store.show = { [weak self] in self?.open($0) }
        store.hide = { [weak self] in self?.collapse() }
        var hot = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,_,_ in delegateApp.toggle(); return noErr },1,&hot,nil,nil)
        store.shortcut = RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey | optionKey),EventHotKeyID(signature:0x50524348,id:1),GetApplicationEventTarget(),0,&shortcut) == noErr
        click = NSEvent.addGlobalMonitorForEvents(matching:[.leftMouseDown,.rightMouseDown]) { [weak self] _ in
            guard let self, self.expanded, !self.store.pinned, !self.store.choosing else { return }
            self.collapse()
        }
        installPanelInput()
        NotificationCenter.default.addObserver(self,selector:#selector(display),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(motionSettings),name:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil)
        store.monitor()
        motion.show(false,animated:false)
    }
    func installPanelInput() {
        local = NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.keyDown]) { [weak self] event in
            guard let self else {return event}
            // App-directed keyboard events can bypass Carbon's system hotkey.
            // Handle that same chord if delivered locally with no key window.
            if event.type == .keyDown, event.window == nil || event.window == self.panel,
               event.keyCode == UInt16(kVK_Space),
               event.modifierFlags.intersection([.command,.shift,.control,.option]) == [.control,.option] {
                if !event.isARepeat {self.toggle()}
                return nil
            }
            guard event.window == self.panel else { return event }
            self.autoHide?.cancel()
            if event.type == .keyDown && event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "v" && self.store.pasteImage() {return nil}
            if !self.expanded {
                if event.type == .leftMouseDown {self.open(true)}
                return nil
            }
            if event.type == .keyDown && event.keyCode == 53 && !self.store.choosing { self.collapse(); return nil }
            // A click destined for the editor must never authorize a newly appeared request.
            if event.type == .leftMouseDown && Date().timeIntervalSince(self.expansionTime) < 0.35 { return nil }
            return event
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if panel != nil { open(true) }
        return true
    }
    func applicationWillTerminate(_ notification:Notification) {
        if let shortcut { UnregisterEventHotKey(shortcut) }
        store.stopAll()
        if store.ready { unlink(Bridge.path) }
    }
    func toggle() { if !store.choosing { expanded ? collapse() : open(true) } }
    func collapse() {
        autoHide?.cancel()
        guard expanded else {return}
        expanded = false
        panel.makeFirstResponder(nil)
        panel.resignKey()
        panel.acceptsFocus = false
        motion.show(false)
    }
    func open(_ manual:Bool) {
        autoHide?.cancel()
        if !manual && !store.requests.isEmpty { expansionTime = Date() }
        let wasOpen = expanded
        panel.acceptsFocus = true
        if !expanded { expanded = true; motion.show(true); store.detectChanges() }
        if manual { panel.makeKeyAndOrderFront(nil) }
        else if !wasOpen && store.requests.isEmpty {
            let job = DispatchWorkItem { [weak self] in
                guard let self, !self.store.pinned,!self.store.choosing, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.collapse()
            }
            autoHide = job
            DispatchQueue.main.asyncAfter(deadline:.now()+7,execute:job)
        }
    }
    @objc func display() {
        guard panel != nil, !NSScreen.screens.isEmpty else {return}
        motion = PanelMotion(window:panel,store:store,screen:screen)
        motion.show(expanded,animated:false)
    }
    @objc func motionSettings() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {motion.show(expanded,animated:false)}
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
