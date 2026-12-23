import AppKit
import QuartzCore

// A separate, temporary app bundle with synthetic content. No key bindings,
// server, filesystem monitor, model calls or screen-capture permission.
final class MotionProbe:NSObject {
    static var probe:MotionProbe?
    static func start(_ app:AppController) {
        let p = MotionProbe(app)
        probe = p
        p.run()
    }
    let app:AppController
    var link:CADisplayLink!
    var at:Double = 0
    var last:Double = 0
    var section = ""
    var samples = [String:[Double]]()
    var times = [Double]()
    var progress = [CGFloat]()
    var transitions = 0
    var reversals = 0
    var visibleRows = Set<String>()
    var reduced = false
    var firstSessions:[Double] = []
    var routeName = ""
    var tabIndex = 0
    var anchoredFrames = 0
    init(_ app:AppController){ self.app = app }

    func run() {
        setbuf(stdout,nil)
        app.store.local = LocalStateFile()
        app.store.shortcut = true
        app.store.sessions = (0..<150).map { i in
            Session(agent:Agent.allCases[i%Agent.allCases.count],folder:"/Projects/Orchard",title:"Gallery keyboard navigation",tokens:351+i,phase:i == 0 ? .working:.idle)
        }
        // Where a refresh reads them, so opening a page keeps the samples.
        app.store.disk = app.store.sessions
        app.store.reading = false
        app.store.hoverDelay = 0.5
        if CommandLine.arguments.contains("--displays") { testDisplays();return }
        if CommandLine.arguments.contains("--settings") { testSettings();return }
        app.motion.show(false,animated:false)
        if CommandLine.arguments.contains("--idle-providers") {
            let now = Date()
            for index in app.store.sessions.indices {
                let finished = now.addingTimeInterval(-Double(18 + index*7))
                app.store.sessions[index].started = finished.addingTimeInterval(-45)
                app.store.sessions[index].time = finished
                app.store.sessions[index].phase = .finished
            }
            app.store.local.chats = Array(app.store.sessions.prefix(12))
            app.store.local.cards = (0..<24).map { index in
                Card(title:"Sample completion",message:"Sample completion text",
                     time:now.addingTimeInterval(-Double(21 + 6*index)))
            }
            app.motion.show(true,animated:true)
            print("Ready",getpid(),"Providers visible, 150 sessions, 24 inbox cards, 12 chats")
            DispatchQueue.main.asyncAfter(deadline:.now()+55){exit(0)}
            return
        }
        link = app.screen.displayLink(target:self,selector:#selector(frame(_:)))
        link.add(to:.main,forMode:.common)
        if CommandLine.arguments.contains("--inspect") {
            app.motion.freezeMidway()
            DispatchQueue.main.asyncAfter(deadline:.now()+60){exit(0)}
            return
        }
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        print("screen",app.screen.frame,"refresh ceiling",app.screen.maximumFramesPerSecond,"reduceMotion",reduced,"stage flipped",app.motion.stageFlipped,"mask flipped",app.motion.maskFlipped)
        if CommandLine.arguments.contains("--show-peek") {
            app.motion.testPeek()
            DispatchQueue.main.asyncAfter(deadline:.now()+25){exit(0)}
            return
        }
        if CommandLine.arguments.contains("--local-key") {
            app.installPanelInput()
            DispatchQueue.main.asyncAfter(deadline:.now()+40){exit(0)}
            return
        }
        if CommandLine.arguments.contains("--live-click") { app.installPanelInput();liveHover();return }
        if CommandLine.arguments.contains("--live-hover") { liveHover();return }
        var t = 0.55
        func after(_ time:Double,_ block:@escaping()->Void) {
            // Dispatch asyncAfter coalesces long deadlines and can reorder
            // nearby checks. Keep each stimulus on its own common-mode timer.
            RunLoop.main.add(Timer(timeInterval:time,repeats:false){_ in block()},forMode:.common)
        }
        let compact = NotchLayout(on:app.screen,expanded:false,wide:app.store.stripIsWide,row:app.store.stripRow)
        let peek = PeekLayout(compact)
        let driver = app.motion.hover
        let enter = CGPoint(x:compact.frame.minX+23,y:compact.frame.midY)
        let lower = CGPoint(x:peek.frame.midX+58,y:peek.frame.minY+16)
        let away = CGPoint(x:peek.frame.maxX+100,y:peek.frame.minY)
        var cursor = away
        driver.pointer = {cursor}
        driver.buttonsDown = {false}
        func move(_ p:CGPoint) {
            cursor = p
            self.app.motion.testTracking()
        }
        func expectPeek() {
            guard self.app.motion.current == .peek, !self.app.motion.moving, self.app.panel.frame == peek.frame, !self.app.panel.isKeyWindow else {
                print("FAIL peek",self.app.motion.current,self.app.motion.destination,self.app.motion.moving,"actual",self.app.panel.frame,"expected",peek.frame,"key",self.app.panel.isKeyWindow,"pointer",cursor)
                exit(1)
            }
        }
        after(t){self.at = CACurrentMediaTime();self.section = "peek";move(enter)}
        after(t+0.055){move(away)}
        after(t+0.24){self.verify(false);move(enter)}
        after(t+0.30){
            self.verify(false)
            guard self.app.motion.destination == .compact else {print("FAIL early peek");exit(1)}
        }
        after(t+1.30){expectPeek();move(lower)}
        after(t+3.25){move(away)}
        after(t+3.36){move(lower)}
        after(t+3.70){expectPeek();move(away)}
        after(t+4.24){self.verify(false);move(enter)}
        after(t+6.85){
            guard self.app.motion.destination == .peek else {print("FAIL no peek");exit(1)}
            self.app.motion.show(true)
        }
        after(t+7.30){self.verify(true);self.app.motion.show(false)}
        after(t+7.70){move(enter)}
        after(t+7.92){
            self.verify(false);move(away)
            print("PASS pass-through, dwell, pointer retention, leave grace, collapse, promotion, focus and suppression")
        }
        t += 8.10
        after(t) { self.section = "warmup"; self.app.motion.show(true) }
        t += 0.46
        after(t) { self.app.motion.show(false) }
        t += 0.43
        for i in 0..<8 {
            let open = i.isMultiple(of:2)
            after(t) {
                self.section = open ? "open":"close"
                self.progress = []
                let start = CACurrentMediaTime()
                self.app.motion.show(open)
                self.times.append((CACurrentMediaTime()-start)*1000)
                self.at = start
            }
            t += open ? 0.46:0.38
            after(t-0.025) {
                self.verify(open)
                if i<2 { print(self.section,"height samples",self.progress.map{Int($0)}) }
                self.transitions += 1
                self.section = ""
            }
        }
        after(t){self.section = "reversal";self.app.motion.show(true)}
        t += 0.082
        after(t){self.app.motion.show(false);self.reversals += 1}
        t += 0.077
        after(t){self.app.motion.show(true);self.reversals += 1}
        t += 0.48
        after(t){self.verify(true);self.section = "tabs"}
        t += 0.04
        for page in [Page.usage,.sessions,.providers,.chats,.inbox,.providers,.sessions,.usage,.providers] {
            after(t){self.tabIndex += 1; self.at = CACurrentMediaTime(); self.app.store.navigate(page)}
            t += 0.25
        }
        after(t){self.tabIndex += 1;self.at = CACurrentMediaTime();self.app.store.navigate(.sessions)}
        t += 0.28
        for idx in [5,10,15,10,5,0] {
            after(t){
                self.section = "scroll"
                NotificationCenter.default.post(name:Notification.Name("QuindeoScrollProbe"),object:idx)
            }
            t += 0.51
        }
        func route(_ label:String,_ action:@escaping()->Void) {
            after(t){self.section = "routes";self.at = CACurrentMediaTime();self.routeName = label;action()}
            t += 0.36
        }
        let store = app.store
        route("detail"){store.selected = store.sessions[0].id;store.screen = .detail}
        route("sessions"){store.goHome()}
        route("provider"){store.choose(.codex)}
        route("composer"){store.startNew(.codex)}
        route("settings"){store.goHome();store.screen = .settings}
        route("compare"){store.navigate(.compare)}
        route("servers"){store.scanning = false;store.page = .ports}
        route("simulator"){store.page = .simulator}
        route("providers"){store.navigate(.providers)}
        route("approval"){
            store.requests = [Request(agent:.codex,folder:"/Projects/Orchard",name:"Sample review",details:"Test",decide:{_,_ in})]
            store.screen = .approval
        }
        route("return"){store.requests = [];store.goHome()}
        after(t){
            self.section = ""
            self.app.motion.show(false,animated:false)
            self.verify(false)
            self.app.motion.show(true,animated:false)
            self.verify(true)
            self.app.motion.show(false,animated:false)
            self.verify(false)
            self.app.motion = PanelMotion(window:self.app.panel,store:self.app.store,screen:self.app.screen,reduceMotion:{true})
            self.app.motion.testPeek()
            expectPeek()
            self.app.motion.show(true)
            self.verify(true)
            self.app.motion.show(false)
            self.verify(false)
            self.report()
        }
    }

    /// Put the real tracking area beneath the stationary system pointer. No
    /// pointer override, posted events, screen recording or global monitors.
    func testDisplays() {
        let widgets = app.widgets
        let placements = widgets.map(\.placement)
        guard !widgets.isEmpty else {exit(1)}
        app.installPanelInput()
        app.store.draft = "Draft survives display changes"

        func verify(_ expected: DisplayWidget? = nil) {
            guard app.activeWidget === expected else {print("FAIL wrong active display");exit(1)}
            for widget in app.widgets {
                let placement = widget.placement
                let isActive = widget === expected
                let frame = isActive ? placement.expanded.frame:placement.compact.frame
                guard widget.window.isVisible,widget.window.frame == frame,!widget.motion.moving,
                      widget.window.acceptsFocus == isActive,widget.motion.settled == isActive else {
                    print("FAIL display window state",placement.id,widget.window.frame,frame);exit(1)
                }
            }
            guard app.store.draft == "Draft survives display changes" else {print("FAIL draft changed");exit(1)}
        }

        verify()
        for widget in widgets {
            print("Display",widget.placement.id,"screen",widget.placement.compact.screen,"strip",widget.window.frame)
        }

        func mouse(_ kind: NSEvent.EventType, _ widget: DisplayWidget) {
            guard let event = NSEvent.mouseEvent(with:kind,location:CGPoint(x:12,y:12),
                modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:widget.window.windowNumber,
                context:nil,eventNumber:1,clickCount:1,pressure:1) else {exit(1)}
            NSApp.sendEvent(event)
        }
        func click(_ widget: DisplayWidget) {
            let frame = widget.window.frame
            app.pointer = {CGPoint(x:frame.minX+12,y:frame.minY+12)}
            mouse(.leftMouseDown,widget)
            mouse(.leftMouseUp,widget)
        }

        // Press, move and release each strip through the app's event path, then
        // open the tray from the new spot. Settings stay in the test app's domain.
        func dragStrips() {
            app.store.displaysChanged = {[weak app] in app?.display()}
            app.store.displayPreferences = DisplayPreferences()
            app.display()
            for id in app.widgets.map(\.placement.id) {
                func current() -> DisplayWidget {app.widgets.first { $0.placement.id == id }!}
                let widget = current(), start = widget.window.frame, layout = widget.placement.compact
                if layout.attached {
                    print("PASS strip beside the camera stays fixed on display",id)
                    continue
                }
                var hand = CGPoint(x:start.midX,y:start.midY)
                app.pointer = {hand}
                mouse(.leftMouseDown,widget)
                hand.x += 2
                mouse(.leftMouseDragged,widget)
                guard widget.window.frame == start else {print("FAIL strip moved on a tiny jitter");exit(1)}
                hand = CGPoint(x:layout.screen.minX+layout.screen.width*0.3,y:layout.screen.minY+layout.screen.height*0.25)
                mouse(.leftMouseDragged,widget)
                mouse(.leftMouseUp,widget)
                let dropped = current().window.frame
                guard app.activeWidget == nil,abs(dropped.midX-hand.x) <= 3,abs(dropped.midY-hand.y) <= 1,
                      app.store.displayPreferences[current().placement.key].anchor != nil else {
                    print("FAIL drag",dropped,"pointer",hand);exit(1)
                }
                app.toggle(at:hand)
                let tray = current().window.frame
                guard tray == current().placement.expanded.frame,layout.screen.contains(tray),tray.contains(dropped) else {
                    print("FAIL tray at dropped strip",tray,dropped);exit(1)
                }
                app.collapse()
                app.motionSettle()
                // Far outside the display, then back beside the original spot.
                hand = CGPoint(x:dropped.midX,y:dropped.midY)
                mouse(.leftMouseDown,current())
                hand = CGPoint(x:layout.screen.maxX+4000,y:layout.screen.minY-4000)
                mouse(.leftMouseDragged,current())
                guard layout.screen.contains(current().window.frame) else {print("FAIL strip left its display");exit(1)}
                hand = CGPoint(x:start.midX+6,y:start.midY-5)
                mouse(.leftMouseDragged,current())
                mouse(.leftMouseUp,current())
                guard current().window.frame == start,app.store.displayPreferences[current().placement.key].anchor == nil else {
                    print("FAIL strip did not catch on its original spot",current().window.frame,start);exit(1)
                }
                print("PASS drag, drop, open in place, edge clamp and reset on display",id)
            }
            app.store.sessions = []
            var quiet = app.store.displayPreferences
            for display in app.store.displays {quiet[display.key].visibility = .active}
            app.store.displayPreferences = quiet
            app.updatePresence()
            guard app.widgets.allSatisfy({ !$0.window.isVisible }) else {print("FAIL idle strips still visible");exit(1)}
            app.store.sessions = [Session(agent:.codex,phase:.working)]
            app.updatePresence()
            guard app.widgets.allSatisfy(\.window.isVisible) else {print("FAIL busy strips hidden");exit(1)}
            for display in app.store.displays {quiet[display.key].visibility = .hidden}
            app.store.displayPreferences = quiet
            guard app.widgets.count == 1 else {print("FAIL hiding every display must leave one strip");exit(1)}
            app.store.displayPreferences = DisplayPreferences()
            print("PASS idle strips hide, return with activity, and one always remains reachable")
        }

        func advance(_ index: Int) {
            if index == widgets.count {
                guard let current = app.activeWidget else {exit(1)}
                if widgets.count > 1 {
                    let remaining = placements.filter { $0.id != current.placement.id }
                    app.reconcile(remaining)
                    guard let replacement = app.activeWidget,
                          app.widgets.count == remaining.count, !current.window.isVisible,
                          replacement.placement.id != current.placement.id else {print("FAIL display removal");exit(1)}
                    verify(replacement)
                    app.reconcile(placements)
                    guard app.widgets.count == placements.count else {print("FAIL display addition");exit(1)}
                    verify(replacement)
                    print("PASS simulated unplug/reconnect retained the full tray and draft")
                }
                app.collapse()
                DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                    verify()
                    dragStrips()
                    print("PASS",widgets.count,"real display windows, per-window clicks, pointer routing and one shared tray")
                    exit(0)
                }
                return
            }
            let widget = widgets[index]
            if index.isMultiple(of:2) {
                click(widget)
            } else {
                let bounds = widget.placement.compact.screen
                app.toggle(at:CGPoint(x:bounds.midX,y:bounds.midY))
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
                verify(widget)
                print("PASS opened on display",widget.placement.id,widget.window.frame)
                advance(index+1)
            }
        }
        advance(0)
    }

    /// Clicks each display choice through the real panel, scanning up its column to find it.
    func testSettings() {
        let store = app.store
        store.displays = [ConnectedDisplay(key:"test-a",name:"One",movable:true)]
        app.motion.show(true,animated:false)
        store.screen = .settings
        let layout = NotchLayout(on:app.screen,expanded:true,wide:app.store.stripIsWide,row:app.store.stripRow)
        let left = layout.shoulder+layout.railWidth+16
        let width = layout.frame.width-layout.shoulder-16-left
        let steps:[(StripVisibility,CGFloat)] = [(.hidden,0.78),(.active,0.5),(.always,0.2)]
        for (index,(choice,column)) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline:.now()+1+Double(index)*0.8) {
                let window = self.app.panel!
                for y in stride(from:CGFloat(290),through:170,by:-8) where store.displayPreferences["test-a"].visibility != choice {
                    let point = CGPoint(x:left+width*column,y:window.frame.height-y)
                    for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                        window.sendEvent(NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                            windowNumber:window.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!)
                    }
                }
                guard store.displayPreferences["test-a"].visibility == choice else {print("FAIL click did not choose",choice);exit(1)}
                print("PASS click chooses",choice.label)
                if index == steps.count-1 {exit(0)}
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+8) {print("FAIL settings timed out");exit(1)}
    }

    func liveHover() {
        let motion = app.motion!
        var entered:Double?
        var opened:Double?
        var exited:Double?
        let onChange = motion.hover.changed
        motion.observeTracking = { inside in
            if inside && entered == nil { entered = CACurrentMediaTime();print("Native entry") }
            if !inside && entered != nil && exited == nil {exited = CACurrentMediaTime();print("Native exit")}
        }
        motion.hover.changed = { value in
            let now = CACurrentMediaTime()
            if value,let start = entered {
                opened = now
                print(String(format:"Live dwell %.3f s",now-start))
                guard (0.49...0.9).contains(now-start) else {exit(1)}
            }
            if !value,let start = exited {print(String(format:"Live exit %.3f s",now-start))}
            onChange(value)
        }
        section = "live"
        DispatchQueue.main.asyncAfter(deadline:.now()+0.4){
            guard motion.placeForTest(underPointer:true) else {
                print("SKIP live hover: pointer is too close to the Dock or display edge")
                exit(2)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.75){
            guard entered != nil, opened == nil, motion.current == .compact else {print("FAIL initial hover");exit(1)}
            print("PASS compact during dwell")
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+2.2){
            guard opened != nil,motion.current == .peek,!motion.moving,!self.app.panel.isKeyWindow,
                  self.app.panel.frame.contains(NSEvent.mouseLocation) else {print("FAIL live peek");exit(1)}
            print("PASS retained peek without focus")
            if CommandLine.arguments.contains("--live-click") { print("Click the preview to expand");return }
            motion.placeForTest(underPointer:false)
        }
        if CommandLine.arguments.contains("--live-click") {
            DispatchQueue.main.asyncAfter(deadline:.now()+40){print("FAIL no click");exit(1)}
            return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+3.0){
            guard exited != nil,motion.current == .compact,!motion.moving else {print("FAIL live exit");exit(1)}
            print("PASS native tracking and dismissal")
            exit(0)
        }
    }

    @objc func frame(_ link:CADisplayLink) {
        let now = CACurrentMediaTime()
        defer {last = now}
        guard last > 0,!section.isEmpty else {return}
        if section != "live" {
            let compact = NotchLayout(on:app.screen,expanded:false,wide:app.store.stripIsWide,row:app.store.stripRow)
            let bounds = app.panel.frame
            guard abs(bounds.maxY-compact.frame.maxY) < 0.5,
                  abs(bounds.midX-compact.frame.midX) < 0.5 else {
                print("FAIL panel left its display anchor",bounds)
                exit(1)
            }
            anchoredFrames += 1
        }
        let name = section == "peek" && !app.motion.moving && app.motion.current == .compact ? "compact":section
        samples[name,default:[]].append((now-last)*1000)
        if section == "live" && app.expanded && app.motion.settled && !app.motion.moving {
            section = ""
            print("PASS native click opened full tray",app.panel.frame.size,"key",app.panel.isKeyWindow)
            DispatchQueue.main.asyncAfter(deadline:.now()+3){exit(0)}
        }
        if section == "peek" && now-last > 0.018 {
            print("Peek",app.motion.destination,"gap ms",Int((now-last)*1000),"elapsed",now-at)
        }
        if section == "tabs",tabIndex == 2 { firstSessions.append((now-last)*1000) }
        if section == "routes" && now-last > 0.018 {
            print("Route",routeName,"gap ms",Int((now-last)*1000),"after selection ms",Int((now-at)*1000))
        }
        if section == "tabs" && now-last > 0.018 {
            print("Change",tabIndex,app.store.page.rawValue,"gap ms",Int((now-last)*1000),"after selection ms",Int((now-at)*1000))
        }
        if app.motion.moving, let path = app.motion.pathBounds {
            if section == "open" || section == "close" {
                progress.append(path.height)
                if abs(path.minY)>0.51 || abs(path.midX-app.panel.frame.width/2)>0.51 {
                    print("FAIL moved off camera edge",path);exit(1)
                }
            }
        }
    }
    func verify(_ expanded:Bool) {
        let desired = NotchLayout(on:app.screen,expanded:expanded,wide:app.store.stripIsWide,row:app.store.stripRow)
        guard !app.motion.moving, app.motion.settled == expanded, app.panel.frame == desired.frame else {
            print("FAIL wrong end frame",app.panel.frame,"expected",desired.frame,app.motion.moving,app.motion.settled)
            exit(1)
        }
        if !reduced && ["open","close"].contains(section) && Set(progress.map{Int($0)}).count < 3 {print("FAIL no intermediate paths");exit(1)}
    }
    func report() {
        link.invalidate()
        for (name,values) in samples.sorted(by:{$0.key<$1.key}) {
            let sorted = values.sorted()
            let p95 = sorted[Int(Double(sorted.count-1)*0.95)]
            print(String(format:"%@ display-link intervals n=%d median %.2f ms p95 %.2f ms max %.2f ms >25 ms %d",name,values.count,sorted[values.count/2],p95,sorted.last!,values.filter{$0>25}.count))
        }
        guard let longest = firstSessions.max() else {print("FAIL no Sessions callbacks");exit(1)}
        print(String(format:"First Sessions max %.2f ms",longest))
        print(String(format:"toggle dispatch median %.2f ms max %.2f ms",times.sorted()[times.count/2],times.max()!))
        guard visibleRows.count >= 16 else {print("FAIL insufficient scroll coverage",visibleRows.count);exit(1)}
        print("Distinct session rows rendered",visibleRows.count)
        print("PASS top-center anchor,",anchoredFrames,"display samples,",
              "display top",app.screen.frame.maxY,"panel top",app.panel.frame.maxY)
        print("PASS",transitions,"transitions,",reversals,"reversals, 10 tab changes, 11 routes, 6 scrolls, instant endpoints, injected Reduce Motion")
        exit(0)
    }
}
