import AppKit
import SwiftUI

func testWindow() throws {
    testHiddenStrips()
    try testSmallerPanel()
    testHoverStay()
    testQuietRequests()
    testPopOuts()
}

private func windowStore() -> Store {
    let store = Store()
    store.local = LocalStateFile();store.frontApp = {nil}
    store.expandForApprovals = true;store.expandForQuestions = true;store.pinned = false
    return store
}

private func testHiddenStrips() {
    func display(_ id: UInt32,_ x: CGFloat,_ visibility: StripVisibility) -> DisplayPlacement {
        func layout(_ open: Bool) -> NotchLayout {.fixture(1920,1080,0,0,expanded:open,origin:CGPoint(x:x,y:0))}
        return DisplayPlacement(id:id,compact:layout(false),expanded:layout(true),key:"\(id)",visibility:visibility)
    }
    let hidden = [display(1,0,.hidden),display(2,1920,.hidden)], mixed = [display(1,0,.hidden),display(2,1920,.active)]
    check(DisplayPlacement.kept(hidden,icon:false) == [hidden[0]] && hidden[0].resting(icon:false,activity:false),"without the icon, hiding every strip leaves one on screen")
    check(DisplayPlacement.kept(hidden,icon:true) == hidden && !hidden.contains { $0.resting(icon:true,activity:true) },"with the icon, every strip can stay hidden, even while agents work")
    check(DisplayPlacement.kept(mixed,icon:false) == [mixed[1]] && DisplayPlacement.kept([],icon:true).isEmpty && DisplayPlacement.kept([],icon:false).isEmpty,"a hidden display needs no window without the icon")
    check(!mixed[1].resting(icon:true,activity:false) && mixed[1].resting(icon:true,activity:true) && display(3,0,.always).resting(icon:true,activity:false),"the icon changes nothing for the other choices")
    let left = CGPoint(x:900,y:500), right = CGPoint(x:2900,y:500)
    check(DisplayPlacement.target(in:hidden,at:left)?.id == 1 && DisplayPlacement.target(in:hidden,at:right)?.id == 2,"with every strip hidden, the panel opens where the pointer is")
    check(DisplayPlacement.target(in:mixed,at:left)?.id == 2 && DisplayPlacement.target(in:mixed,at:left,clicked:true)?.id == 1,"only the icon opens a display whose strip is hidden while another strip shows")
    check(DisplayPlacement.target(in:[],at:left) == nil,"no display, no panel")

    let idle = MenuBarStatus(waiting:0,busy:0), working = MenuBarStatus(waiting:0,busy:2), one = MenuBarStatus(waiting:1,busy:2), many = MenuBarStatus(waiting:3,busy:0)
    check(idle.symbol == working.symbol && one.symbol != idle.symbol && one.count.isEmpty && many.count == "3" && MenuBarStatus(waiting:400,busy:0).count == "99","the icon changes when a request waits")
    check(idle.text == "Quindeo · No agent working" && working.text == "Quindeo · 2 agents working" && one.text == "Quindeo · 1 request waits for you" && many.text == "Quindeo · 3 requests wait for you","the icon's tooltip says what happens")
    check([idle.symbol,one.symbol].allSatisfy { NSImage(systemSymbolName:$0,accessibilityDescription:nil) != nil },"the icon's symbols exist")
    check(MenuBarIcon.Choice.allCases.map(\.title) == ["Open Quindeo","New chat","Settings","Quit Quindeo"],"the icon's menu")
    let then = Date(), press = OutsideClick(point:left,time:then)
    check(press.closed(CGPoint(x:left.x+3,y:left.y),now:then.addingTimeInterval(0.2)),"the click that closed the panel doesn't open it again")
    check(!press.closed(right,now:then.addingTimeInterval(0.2)) && !press.closed(left,now:then.addingTimeInterval(3)),"a new click on the icon does")

    let store = windowStore()
    store.startNew(.claude);store.draft = "Half a thought"
    store.prepare(.chat);check(store.screen == .composer && store.draft == "Half a thought","New chat in the menu keeps a chat the user already began")
    store.prepare(.settings);check(store.screen == .composer && store.draft == "Half a thought" && !store.notice.isEmpty,"so does Settings")
    store.draft = "";store.prepare(.settings);check(store.screen == .settings,"Settings opens from the menu")
    store.prepare(.chat);check(store.screen == .composer && store.draft.isEmpty,"a new chat opens from the menu")
}

private func testSmallerPanel() throws {
    var preference = DisplayPreference()
    check(preference.size == .standard,"displays start at the standard size")
    preference.size = .smaller;check(preference.small == true && preference.roomy == nil,"choose the smaller panel")
    preference.size = .larger;check(preference.roomy == true && preference.small == nil,"choose the larger panel")
    preference.small = true;check(preference.size == .larger,"larger wins if both are saved")
    preference.size = .standard;check(preference == DisplayPreference(),"the standard size saves nothing")
    let old = try JSONDecoder().decode(DisplayPreference.self,from:Data(#"{"visibility":"always","roomy":true}"#.utf8))
    check(old.size == .larger,"a larger panel saved before still is one")

    func content(_ layout: NotchLayout) -> CGFloat { layout.frame.width-2*layout.shoulder-layout.railWidth-32 }
    let tightest = content(.fixture(1280,800,160,27))
    for (w,h) in [(1024,768),(1280,720),(1920,1080),(2560,1440),(3840,2160),(1080,1920)] {
        let small = NotchLayout.fixture(CGFloat(w),CGFloat(h),0,0,small:true), normal = NotchLayout.fixture(CGFloat(w),CGFloat(h),0,0)
        check(small.frame.height < normal.frame.height && small.frame.width <= normal.frame.width && (400...430).contains(small.frame.height),"a smaller panel is lower at \(w) points")
        check(content(small) >= tightest,"its pages are as wide as on the smallest camera display at \(w) points")
        // Ten rows of 31, the line, the gaps and the edges of the sidebar.
        check(small.dense && small.bodyHeight >= 310+15+22+2+30,"every page fits its sidebar at \(w) points")
    }
    check(NotchLayout.fixture(1512,982,185,32,small:true) == NotchLayout.fixture(1512,982,185,32),"a camera display keeps its size")
    check(NotchLayout.fixture(1920,1080,0,0,roomy:true,small:true) == NotchLayout.fixture(1920,1080,0,0,roomy:true),"larger wins in the layout too")
    let origin = CGPoint(x:-1920,y:140)
    for spot in StripAnchor.presets.map(\.anchor)+[StripAnchor(x:0.31,y:0.62)] {
        func layout(_ open: Bool,_ small: Bool = true) -> NotchLayout {.fixture(1920,1080,0,0,expanded:open,origin:origin,anchor:spot,wide:true,row:StripRow(count:4,cell:AgentRow.cell),small:small)}
        let strip = layout(false), panel = layout(true), peek = PeekLayout(strip).frame
        check(strip.frame == layout(false,false).frame && strip.usable == panel.usable && strip.home == layout(false,false).home,"the strip stays put when the panel gets smaller, "+StripAnchor.name(spot))
        check(strip.screen.contains(panel.frame) && panel.frame.contains(peek) && peek.contains(strip.frame),"the smaller panel opens around its strip and preview, "+StripAnchor.name(spot))
    }
}

private func testHoverStay() {
    let store = windowStore(), now = Date()
    func at(_ seconds: Double) -> Date { now.addingTimeInterval(seconds) }
    var stay = HoverStay(store)
    check(!stay.leaves(inside:true,held:false,now:at(0)) && !stay.leaves(inside:false,held:false,now:at(1)) && !stay.leaves(inside:false,held:false,now:at(1.4)),"a short way out keeps the hovered panel open")
    check(!stay.leaves(inside:true,held:false,now:at(1.5)) && !stay.leaves(inside:false,held:false,now:at(1.7)) && !stay.leaves(inside:false,held:false,now:at(2.2)),"coming back starts the wait again")
    check(stay.leaves(inside:false,held:false,now:at(2.4)),"it closes once the pointer stays away")
    stay = HoverStay(store)
    check(!stay.leaves(inside:false,held:true,now:at(0)) && !stay.leaves(inside:false,held:true,now:at(9)) && !stay.leaves(inside:false,held:false,now:at(9.1)),"an open menu or file picker holds it")
    let frame = CGRect(x:100,y:100,width:200,height:100)
    check(HoverStay.contains(frame,CGPoint(x:200,y:200)) && HoverStay.contains(frame,CGPoint(x:95,y:150)) && !HoverStay.contains(frame,CGPoint(x:80,y:150)),"the edge of the panel is part of it")

    check(!stay.taken(store),"a panel nobody touched may close")
    store.pinned = true;check(stay.taken(store),"a pinned one stays");store.pinned = false
    store.draft = "Fix";check(stay.taken(store),"so does one with a message being written")
    check(!HoverStay(store).taken(store),"a message from earlier doesn't hold it open");store.draft = ""
    store.requests = [Request(agent:.claude,folder:"/p",name:"Bash",details:"",decide:{_,_ in})]
    check(stay.taken(store) && !HoverStay(store).taken(store),"a request that appeared holds it open")
}

private func testQuietRequests() {
    let store = windowStore()
    defer {store.expandForApprovals = true;store.expandForQuestions = true}
    var opened = 0;store.show = {_ in opened += 1}
    func request(_ kind: String,expires: Date? = nil) -> Request {
        var request = Request(agent:.claude,folder:"/gone/p",name:kind,details:"",sessionID:"s") {_,_ in}
        if kind == "question" {request.questions = [Question(id:"q",text:"Which?",options:[])]}
        if kind == "plan" {request.plan = "1. Do it"}
        request.expires = expires
        return request
    }
    func reset(_ screen: Screen = .home) {store.requests = [];store.screen = screen;opened = 0;store.draft = ""}
    check(["approval","question","plan"].map { request($0).isQuestion } == [false,true,true],"a plan waits like a question")
    store.ask(request("approval"));check(opened == 1 && store.screen == .approval && store.requestHoldsPanel,"an approval opens the panel by default")
    reset();store.expandForApprovals = false;store.ask(request("approval"))
    check(opened == 0 && store.screen == .home && store.requests.count == 1 && store.mood() == .waiting && store.hasActivity && !store.requestHoldsPanel,"a quiet approval only shows in the strip")
    store.ask(request("question"));check(opened == 1 && store.requestHoldsPanel,"questions have their own switch")
    reset();store.expandForQuestions = false;store.ask(request("plan"));check(opened == 0 && store.screen == .home,"a quiet plan stays quiet")
    store.raiseRequest();check(store.screen == .approval,"it comes first once the user opens the panel")
    reset(.composer);store.ask(request("question"));store.raiseRequest();check(store.screen == .composer,"but never covers a new chat")
    reset(.settings);store.ask(request("question"));check(store.screen == .settings,"nor the page the user is reading")

    let before = store.sounds;defer {store.sounds = before}
    store.sounds = [.needsYou:"Glass"];store.played = [];reset()
    store.ask(request("approval",expires:Date(timeIntervalSinceNow:Request.lastCall+0.2)))
    let end = Date(timeIntervalSinceNow:5)
    while store.played.count < 2,Date() < end {RunLoop.current.run(until:Date(timeIntervalSinceNow:0.02))}
    check(store.played.count == 2 && opened == 0,"a quiet request still plays both sounds and never opens the panel")
    reset();store.expandForApprovals = true;store.ask(request("approval"));store.screen = .home;store.raiseRequest()
    check(store.screen == .home,"a request the user already saw doesn't push itself forward again")
}

private func testPopOuts() {
    var list = PopOutList()
    check(["a","b","c","d"].map { list.add($0) } == [0,1,2,3] && list.add("e") == nil && list.add("b") == 1,"four windows, one for each session")
    list.remove("b");check(list.add("e") == 1 && list.place(of:"b") == nil,"a closed window makes room")
    check(list.move("a",to:"a2") && list.place(of:"a2") == 0 && !list.move("c",to:"d") && list.place(of:"c") == 2 && !list.move("gone",to:"x"),"a window follows its session to a new ID")
    for room in [CGRect(x:0,y:0,width:1280,height:770),CGRect(x:-2560,y:300,width:2560,height:1415)] {
        let frames = (0..<PopOutList.most).map { PopOutList.frame($0,in:room) }
        check(frames.allSatisfy { room.contains($0) && $0.width >= PopOutWindow.least.width && $0.height >= PopOutWindow.least.height } && !frames.indices.contains { i in frames[..<i].contains { $0.intersects(frames[i]) } },"new windows start apart from each other at \(Int(room.width)) points")
    }
    let screens = [CGRect(x:0,y:0,width:1440,height:875)]
    check(PopOutList.reachable(CGRect(x:1300,y:100,width:370,height:400),on:screens) && !PopOutList.reachable(CGRect(x:1420,y:100,width:370,height:400),on:screens) && !PopOutList.reachable(CGRect(x:100,y:700,width:370,height:400),on:screens),"a window from a display that is gone comes back")

    let saved = Agent.standIns
    Agent.standIns[.claude] = "/usr/bin/true"
    defer {Agent.standIns = saved}
    let store = windowStore();store.refreshProviders()
    var opened = 0;store.show = {_ in opened += 1}
    let one = Session(id:"one",agent:.claude,folder:"/gone/one",title:"First",phase:.working), two = Session(id:"two",agent:.claude,folder:"/gone/two",title:"Second",phase:.finished)
    store.sessions = [one,two]
    store.selected = "two";store.screen = .detail;store.draft = "My reply to two"
    let item = PopOut("one")
    item.draft = "  ";store.reply(from:item,to:one);check(store.local.queue.isEmpty,"nothing empty is sent")
    item.draft = "And tests";store.reply(from:item,to:one)
    check(store.local.queue.map(\.text) == ["And tests"] && store.local.queue[0].session.id == "one" && item.draft.isEmpty && item.note.hasPrefix("Queued"),"a reply in a window waits for the turn")
    check(store.selected == "two" && store.draft == "My reply to two" && store.screen == .detail && opened == 0,"it leaves the panel's page, selection and message alone")
    let other = PopOut("two");other.draft = "More";store.notice = "Copied";store.reply(from:other,to:two)
    check(other.draft == "More" && other.note.contains("folder") && store.notice == "Copied" && store.selected == "two" && store.draft == "My reply to two","a reply that can't be sent stays in its window with the reason")
    item.insert("first");item.insert("second");check(item.draft == "first\n\nsecond" && !PopOuts.shared.insert("x"),"text chosen in a window joins its own reply")

    store.bringBack(one);check(store.selected == "one" && store.screen == .detail && store.draft.isEmpty && opened == 1,"open a window's session in Quindeo")
    store.bringBack(two);check(store.draft == "My reply to two","the unsent reply of the other session is kept")
    store.startNew(.claude);store.draft = "A new idea";store.bringBack(one)
    check(store.screen == .composer && store.draft == "A new idea" && !store.notice.isEmpty,"a new chat being written stays")
    store.requests = ["x","y"].map { id in Request(agent:.claude,folder:"/p",name:"Bash",details:"",sessionID:id) {_,_ in} }
    store.review(store.requests[1]);check(store.requests.map(\.sessionID) == ["y","x"] && store.screen == .approval,"review a window's own request first")
    let run = UUID();store.owned[run] = Session(id:"real",agent:.claude)
    check(store.renamed(run) == "real" && store.renamed(nil) == nil && store.renamed(UUID()) == nil,"find the ID a new chat got")
    store.owned = [:];store.requests = []
}
