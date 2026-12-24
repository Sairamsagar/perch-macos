import AppKit
import SwiftUI

private func made(_ id: String,_ folder: String = "/Projects/One",_ agent: Agent = .codex,_ phase: Phase = .finished,_ time: Date) -> Session {
    var session = Session(id:id,agent:agent,folder:folder,title:"Task "+id,phase:phase)
    session.time = time
    return session
}

private func made(_ id: String,_ time: Date) -> Session { made(id,"/Projects/One",.codex,.finished,time) }

func testSorting() throws {
    testColorsAndPins()
    testArchive()
    testMoveRules()
    try testMovedProject()
    try testFolderFacts()
    try testAsideAndPlans()
}

private func testColorsAndPins() {
    let store = Store();store.local = LocalStateFile()
    store.local.workspaces = [Workspace(project:"/Projects/One",source:"/Projects/One",path:"/Copies/one",folder:"/Copies/one",branch:"quindeo/one",base:"0")]
    store.setProjectColor(.blue,for:"/Copies/one")
    check(store.local.projectColors == ["/Projects/One":"blue"] && store.projectColor("/Projects/One") == .blue && store.projectColor("/Copies/one") == .blue && store.projectColor("/Projects/Two") == nil,"a copy shares the color of its project")
    check(LocalStateFile.read().projectColors == ["/Projects/One":"blue"],"project colors are saved")
    store.local.projectColors?["/Projects/Two"] = "beige"
    check(store.projectColor("/Projects/Two") == nil,"ignore a color this version doesn't know")
    store.local.projectColors = ["/Projects/One":"blue"]
    store.setProjectColor(nil,for:"/Projects/One");store.setProjectColor(.red,for:"")
    check(store.local.projectColors == nil && Set(ProjectColor.allCases.map(\.title)).count == 8,"take a color back")

    let a = made("a",.now), b = made("b",.now), c = made("c",.now), d = made("d",.now)
    store.sessions = [a,b,c,d]
    for one in [c,a,b] {store.pin(one)}
    check(store.pinnedFirst(store.sessions).map(\.id) == ["c","a","b","d"],"pins keep the user's order, and a new one goes last")
    let all: Set = ["a","b","c","d"]
    store.movePin(b,up:true,among:all)
    check(store.local.pins == ["c","b","a"] && LocalStateFile.read().pins == ["c","b","a"],"move a pin up")
    store.movePin(c,up:false,among:all)
    check(store.local.pins == ["b","c","a"],"move a pin down")
    store.movePin(b,up:true,among:all);store.movePin(a,up:false,among:all);store.movePin(d,up:true,among:all)
    check(store.local.pins == ["b","c","a"],"pins stop at both ends, and others don't move")
    check(Store.pins(["a","x","b"],moving:"b",up:true,among:["a","b"]) == ["b","a","x"] && Store.pins(["a","x","b"],moving:"a",up:false,among:["a","b"]) == ["x","b","a"],"step over pins that aren't in view")
    check(Store.pins(["a","x"],moving:"a",up:false,among:["a"]) == nil && Store.pins([],moving:"a",up:true,among:[]) == nil,"no step without a neighbor")
}

private func testArchive() {
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.spaceID = nil
    // Whole seconds, so the exact limit can be tested.
    let now = Date(timeIntervalSinceReferenceDate:Date().timeIntervalSinceReferenceDate.rounded(.down)), day = 86400.0
    func ago(_ days: Double) -> Date { now.addingTimeInterval(-days*day) }
    var child = made("child","/Projects/One",.claude,.finished,ago(40));child.parent = "old"
    var all = [made("old",ago(40)),child,made("edge",ago(30)),made("recent",ago(2)),made("dead","/Projects/One",.codex,.working,ago(50))]
    for id in ["pinned","queued","reminded","tagged","drafted","asked","onboard"] {all.append(made(id,ago(60)))}
    store.sessions = all
    func find(_ id: String) -> Session { store.sessions.first { $0.id == id }! }
    store.local.pins = ["pinned"]
    store.local.queue = [Turn(session:find("queued"),text:"Later",held:true)]
    store.local.sessionNotes = ["reminded":SessionNotes(reminder:true),"tagged":SessionNotes(tags:["keep"])]
    store.local.replyDrafts = [ReplyDraft(key:ReplyDraft.Key(find("drafted")),text:"Half a thought")]
    store.local.tasks = [BoardTask(agent:.codex,folder:"/Projects/One",text:"x",session:"onboard")]
    store.requests = [Request(agent:.codex,folder:"/Projects/One",name:"Run?",details:"",sessionID:"asked",decide:{ _,_ in })]
    check(store.archivedIDs(at:now,days:0).isEmpty,"nothing is archived by itself unless the user wants it")
    check(store.archivedIDs(at:now,days:30) == ["old","child","dead"],"archive quiet sessions, but none that something still needs or that is right at the limit")
    check(store.local.archived == nil,"the rule for quiet sessions saves nothing")

    store.restore(find("old"),at:now,days:30)
    check(!store.archivedIDs(at:now,days:30).contains("old") && !store.archivedIDs(at:now.addingTimeInterval(200*day),days:30).contains("old"),"a restored old session stays in view")
    check(store.archivedIDs(at:now,days:30) == ["dead"],"its helpers come back with it, and nothing else does")
    let index = store.sessions.firstIndex { $0.id == "old" }!
    store.sessions[index].time = now.addingTimeInterval(day)
    check(!store.archivedIDs(at:now.addingTimeInterval(20*day),days:30).contains("old") && store.archivedIDs(at:now.addingTimeInterval(32*day),days:30).contains("old"),"after new work the rule counts again")

    // By hand
    let recent = find("recent")
    store.archive(recent,at:now)
    check(store.archivedIDs(at:now,days:0) == ["recent"] && LocalStateFile.read().archived?["recent"] != nil,"put a session away")
    check(store.local.archived?[Archive.back+"old"] == nil,"dates that newer work has overtaken are dropped")
    check(!store.listed(at:now,store.archivedIDs(at:now,days:0)).contains(recent),"an archived session leaves the lists")
    store.showArchived = true
    check(store.listed(at:now,store.archivedIDs(at:now,days:0)) == [recent] && store.projects(now:now).first?.sessions == [recent],"the archive shows only what is in it")
    store.navigate(.sessions)
    check(!store.showArchived && store.projects(now:now).first?.sessions.contains(recent) == false,"another page leaves the archive")
    let at = store.sessions.firstIndex { $0.id == "recent" }!
    store.sessions[at].time = now.addingTimeInterval(60)
    check(store.archivedIDs(at:now,days:0).isEmpty,"newer activity brings a session back")
    store.sessions[at].time = recent.time
    store.restore(recent,at:now,days:0)
    check(store.archivedIDs(at:now,days:0).isEmpty && store.local.archived == nil,"restore by hand leaves nothing behind")

    store.archive(find("queued"),at:now);store.archive(find("asked"),at:now)
    check(store.local.archived == nil && store.archiveProblem(find("queued")) != nil && store.archiveProblem(recent) == nil,"a session with waiting work can't be put away")
    store.sessions.append(made("busy","/Projects/One",.codex,.working,Date()))
    store.archive(find("busy"),at:now)
    check(store.local.archived == nil,"a working session can't be put away")
    store.archive(find("pinned"),at:now);store.archive(find("reminded"),at:now)
    check(store.local.pins == [] && store.local.sessionNotes?["reminded"] == nil && store.archivedIDs(at:now,days:0) == ["pinned","reminded"],"archiving ends a pin and a reminder")
    store.pin(find("pinned"))
    check(store.archivedIDs(at:now,days:0) == ["reminded"] && store.local.archived?["pinned"] == nil,"pinning takes a session out of the archive")

    let fresh = made("fresh",now)
    store.sessions.append(fresh)
    func next() -> Bool { NextSteps(store:store,now:now).steps.contains { $0.target == .session("fresh") } }
    check(next(),"a finished chat waits in Next")
    store.archive(fresh,at:now)
    check(!next(),"an archived one doesn't")

    let entries = ["gone":now,Archive.back+"gone":now,"fresh":now.addingTimeInterval(-60)]
    check(Archive.pruned(entries,[fresh],complete:true) == ["gone":now,Archive.back+"gone":now],"keep dates of sessions that aren't loaded")
    let many = Dictionary(uniqueKeysWithValues:(0...Archive.most).map { ("s\($0)",now) })
    check(Archive.pruned(many,[fresh],complete:true).isEmpty && Archive.pruned(many,[fresh],complete:false).count == many.count,"forget unknown sessions once there are many and every log was read")
}

private func testMoveRules() {
    func add(_ old: String,_ new: String,_ map: [String:String] = [:]) -> [String:String]? { try? FolderMoves.adding(old,new,to:map).get() }
    check(FolderMoves.resolve("/a/x",["/a":"/b"]) == "/b/x" && FolderMoves.resolve("/a",["/a":"/b"]) == "/b" && FolderMoves.resolve("/ab",["/a":"/b"]) == "/ab","follow a move for the folder and what is inside, not for one with a similar name")
    check(FolderMoves.resolve("/a/sub/x",["/a":"/b","/a/sub":"/c"]) == "/c/x","the closest move counts")
    check(FolderMoves.resolve("/a",["/a":"/b","/b":"/a"]) == "/a","a circle leads nowhere")
    check(add("/b","/c",["/a":"/b/in"]) == ["/a":"/c/in","/b":"/c"],"a second move takes the first one along")
    check(add("/a","/a") == nil && add("/a","/a/sub") == nil,"refuse a move into itself")
    check(add("/b","/a",["/a":"/b"]) == ["/b":"/a"],"a folder can come back")
    check(add("/q/x","/p/x",["/p":"/q"]) == nil,"refuse moves that lead in a circle")
    check(FolderMoves.map([FolderMove(old:"/a",new:"/b"),FolderMove(old:"/b",new:"/c")]) == ["/a":"/c","/b":"/c"],"rebuild the map from its moves")
    check(!FolderMoves.gone("/Volumes/quindeo-\(UUID().uuidString)/app") && !FolderMoves.gone("host:/app") && !FolderMoves.gone("/"),"a drive that isn't connected and another computer are not moved folders")
}

private func testMovedProject() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-sorting-"+UUID().uuidString).path
    defer {try? files.removeItem(atPath:top)}
    let old = top+"/old/app", new = top+"/new/app", newer = top+"/newer/app", other = top+"/other"
    for folder in [new,newer,other] {try files.createDirectory(atPath:folder,withIntermediateDirectories:true)}
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.spaceID = nil
    let time = Date(timeIntervalSinceNow:-3600)
    let codex = made("c1",old,.codex,.finished,time), claude = made("k1",old+"/web",.claude,.finished,time), stays = made("o1",other,.claude,.finished,time)
    store.disk = [codex,claude,stays]
    store.merge()
    check(store.sessions.count == 3 && store.sessions.allSatisfy(\.resumable) && store.movedFrom.isEmpty,"without a move every session keeps its folder")

    store.local.trusted = [old]
    store.local.rules = [Rule(agent:.codex,folder:old,pattern:"make test")]
    store.local.checks = [old:ProjectCheck(),other:ProjectCheck()]
    store.local.setups = [old:"npm ci",new:"yarn install"]
    store.local.projectColors = [old:"red",old+"/web":"blue"]
    store.local.reviewGuides = [old:"Look at errors"]
    store.local.diffCommands = [old:"git diff main"]
    store.local.projectAccounts = ["codex|"+old:"/accounts/work"]
    store.local.budgets = [Budget(folder:old,limit:5),Budget(agent:.codex,limit:20)]
    store.local.spaces = [Space(name:"Work",folders:[other,old]),Space(name:"Both",folders:[old,new])]
    store.local.jobs = [Job(agent:.codex,folder:old,text:"Nightly",options:ChatOptions(also:[old+"/web",other]))]
    store.local.tasks = [BoardTask(agent:.codex,folder:old,text:"Next")]
    store.local.options = ["o1":ChatOptions(model:"m",also:[old])]
    store.local.queue = [Turn(session:codex,text:"Go on")]
    store.local.replyDrafts = [ReplyDraft(key:ReplyDraft.Key(codex),text:"Draft")]
    store.usageRows = [UsageRow(day:time,agent:.codex,folder:old,session:"c1",model:"m",usage:PromptUsage(input:1,cached:0,output:1))]
    let before = store.local

    check(store.moveFolder(other,to:new) != nil && store.moveFolder(old,to:top+"/nowhere") != nil && store.moveFolder(old,to:"/") != nil && store.local.movedFolders == nil,"refuse a project that is still there, a missing folder and the whole disk")
    check(store.moveFolder(old,to:new) == nil && store.local.movedFolders == [old:new],"save where a project is now")
    func find(_ id: String) -> Session { store.sessions.first { $0.id == id }! }
    check(find("c1").folder == new && find("c1").resumable && find("k1").folder == new+"/web" && find("o1").folder == other,"sessions show the new folder")
    check(!find("k1").resumable && store.movedFrom == ["c1":old,"k1":old+"/web"] && store.asideProblem(find("k1")) == "its project moved","a Claude Code chat can't go on after a move, and a Codex one can")
    check(store.disk.first?.folder == old,"what the logs say stays as it is")
    let after = store.local
    check(after.checks?[new] != nil && after.checks?[old] == nil && after.checks?[other] != nil && after.projectColors == [new:"red",new+"/web":"blue"] && after.reviewGuides == [new:"Look at errors"] && after.diffCommands == [new:"git diff main"] && after.projectAccounts == ["codex|"+new:"/accounts/work"],"settings of the project come along")
    check(after.setups == [old:"npm ci",new:"yarn install"],"what the new folder already had stays")
    check(after.budgets?.map(\.folder) == [new,""] && after.spaces?.map(\.folders) == [[other,new],[new]] && after.jobs?.first?.folder == new && after.jobs?.first?.options?.also == [new+"/web",other] && after.tasks?.first?.folder == new && after.options?["o1"] == ChatOptions(model:"m",also:[new]),"lists that name the project follow")
    check(after.queue.first?.session.folder == new && after.queue.first?.held == true && after.replyDrafts?.first?.key == ReplyDraft.Key(find("c1")),"a queued message waits for the user, and a draft stays with its chat")
    check(after.trusted == [old] && after.rules.first?.folder == old && !store.trusts(new),"trust and always-allow rules stay behind")
    check(store.usageRows.first?.folder == new,"usage counts for the new folder")
    check(LocalStateFile.read().movedFolders == [old:new] && LocalStateFile.read().folderMoves == after.folderMoves,"a move survives a restart")

    check(store.untrusted(find("c1")) == new && store.launch(.codex,new,"Go on",nil,find("c1"),foreground:false) == nil && store.runs.isEmpty,"a follow-up doesn't run in a new folder before the user trusts it")
    check(store.untrusted(find("o1")) == new,"one more folder of a chat counts too")
    store.trust(new)
    check(store.untrusted(find("c1")) == nil && store.untrusted(find("o1")) == nil,"it can after that")

    // Moved once more, then undone step by step.
    try files.removeItem(atPath:new)
    check(store.moveFolder(new,to:newer) == nil && store.local.movedFolders == [old:newer,new:newer] && find("c1").folder == newer,"a second move leads on from the first")
    check(store.lastMove(to:new) == nil,"the first move can't be undone under the second")
    if let move = store.lastMove(to:newer) {store.undoMove(move)}
    check(store.local.movedFolders == [old:new] && find("c1").folder == new && store.local.projectColors == [new:"red",new+"/web":"blue"],"undo the second move")
    if let move = store.lastMove(to:new) {store.undoMove(move)}
    let back = store.local
    check(back.movedFolders == nil && back.folderMoves == nil && find("c1").folder == old && find("k1").resumable && store.movedFrom.isEmpty,"undo the first move")
    check(back.setups == before.setups && back.projectColors == before.projectColors && back.projectAccounts == before.projectAccounts && back.reviewGuides == before.reviewGuides && back.diffCommands == before.diffCommands && back.budgets == before.budgets && back.jobs == before.jobs && back.tasks == before.tasks && back.options == before.options,"undo gives every setting back")
    check(back.spaces?.map { Set($0.folders) } == before.spaces?.map { Set($0.folders) } && back.queue.first?.session.folder == old && back.replyDrafts == before.replyDrafts,"undo gives spaces, queued messages and drafts back")

    // Something new at the old place is a project of its own.
    try files.createDirectory(atPath:new,withIntermediateDirectories:true)
    check(store.moveFolder(old,to:new) == nil && find("c1").folder == new,"move it again")
    try files.createDirectory(atPath:old,withIntermediateDirectories:true)
    store.merge()
    check(find("c1").folder == old && find("k1").resumable,"a folder that exists again is used as it is")
}

private func testFolderFacts() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-facts-"+UUID().uuidString).path
    defer {try? files.removeItem(atPath:top)}
    try files.createDirectory(atPath:top+"/app/.git",withIntermediateDirectories:true)
    try files.createDirectory(atPath:top+"/plain",withIntermediateDirectories:true)
    try "ref: refs/heads/feature/rows\n".write(toFile:top+"/app/.git/HEAD",atomically:true,encoding:.utf8)
    check(FolderFacts.load(top+"/app") == FolderFact(branch:"feature/rows") && FolderFacts.load(top+"/plain").missing == false,"read the branch of a folder")
    check(FolderFacts.load(top+"/app/none") == FolderFact(missing:true),"a missing folder has no branch, even inside a project")
    let now = Date(), fact = FolderFact(branch:"one")
    FolderFacts.keep(fact,top,at:now)
    check(FolderFacts.fresh(top,at:now.addingTimeInterval(FolderFacts.life-1)) == fact && FolderFacts.fresh(top,at:now.addingTimeInterval(FolderFacts.life+1)) == nil && FolderFacts.known(top) == fact,"remember an answer for a short time")
    FolderFacts.forget()
    check(FolderFacts.known(top) == nil,"forget the answers after a move")
}

private func testAsideAndPlans() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-aside-"+UUID().uuidString).path
    try files.createDirectory(atPath:top,withIntermediateDirectories:true)
    defer {try? files.removeItem(atPath:top)}
    let tool = top+"/claude"
    try "#!/bin/sh\nexit 0\n".write(toFile:tool,atomically:true,encoding:.utf8)
    try files.setAttributes([.posixPermissions:0o755],ofItemAtPath:tool)
    let earlier = Agent.standIns[.claude]
    Agent.standIns[.claude] = tool
    defer {Agent.standIns[.claude] = earlier}
    let store = Store();store.local = LocalStateFile();store.alerts = false
    let working = made("w",top,.claude,.working,Date())
    var planner = made("p",top,.claude,.finished,Date());planner.last = "  1. Read\n2. Write  "
    let grok = made("g",top,.grok,.finished,Date())
    store.sessions = [working,planner,grok]
    check(store.asideProblem(working) == nil && store.asideProblem(grok) != nil,"ask on the side while the agent works, where a fork is possible")
    store.askAside(grok)
    check(store.fork == nil && store.screen == .home,"other agents can't")
    store.askAside(working)
    check(store.screen == .composer && store.fork?.aside == true && store.fork?.session.id == "w" && store.planFirst && store.composed.plan == true && store.folder == top && store.agent == .claude && store.runs.isEmpty,"a side question opens a fork that only reads, and sends nothing")
    store.goHome()
    check(!store.planFirst && store.fork == nil,"leaving it forgets both")

    check(OfferedPlan.text(last:" Done. ",offered:"The whole plan") == "The whole plan" && OfferedPlan.text(last:"A long final plan",offered:"Short") == "A long final plan" && OfferedPlan.text(last:" Plan\n",offered:nil) == "Plan","find the plan's own text")
    check(store.planText(planner) == "1. Read\n2. Write","copy the plan without the space around it")
    var request = Request(agent:.claude,folder:top,name:"Claude has a plan",details:"",sessionID:"p",decide:{ _,_ in })
    request.plan = "A plan that is longer than the last reply"
    OfferedPlan.note(request,title:planner.title)
    check(store.planText(planner) == request.plan,"use the plan from the request when the last reply is only a remark")
    var later = planner;later.title = "Another message"
    check(store.planText(later) == "1. Read\n2. Write","a plan from an earlier message is out of date")

    store.local.planned = ["p"];store.setOptions(ChatOptions(model:"opus",effort:"high"),for:"p")
    store.selected = "p";store.screen = .detail;store.planFirst = true
    store.carryOutFresh(planner)
    check(store.screen == .composer && store.draft == "Carry out this plan:\n\n"+request.plan && store.folder == top && store.agent == .claude && !store.planFirst && store.composed == ChatOptions(model:"opus",effort:"high") && store.fork == nil && store.runs.isEmpty,"carry out a plan in a new chat that starts only when the user sends it")
    var empty = planner;empty.id = "e";empty.last = ""
    store.goHome();store.carryOutFresh(empty)
    check(store.screen == .home,"nothing to carry out without a plan")
}
