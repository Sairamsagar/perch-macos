import Foundation
import Darwin

if CommandLine.arguments.dropFirst().first == "--test-hook" {
    signal(SIGPIPE,SIG_IGN)
    Bridge.hook("codex")
    exit(0)
}
setvbuf(stdout,nil,_IOLBF,0)
if CommandLine.arguments.dropFirst().first == "--measure",let folder = CommandLine.arguments.last {
    for turn in ["first","unchanged","one file changed"] {
        if turn == "one file changed" {try Data("changed\n".utf8).write(to:URL(fileURLWithPath:folder+"/quindeo-measure.txt"))}
        let begun = Date()
        let saved = RestorePoints.queue.sync {RestorePoints.capture(folder,session:"",agent:"",prompt:turn)} != nil
        print("Restore point",turn,saved,String(format:"%.0f ms",Date().timeIntervalSince(begun)*1000))
    }
    try? FileManager.default.removeItem(atPath:folder+"/quindeo-measure.txt")
    exit(0)
}
// Asks a real reviewer about a project's changes. This uses the account's own plan.
if CommandLine.arguments.count == 4,CommandLine.arguments[1] == "--review",let agent = Reviewer.agents.first(where:{$0.cli == CommandLine.arguments[2]}) {
    if let other = ProcessInfo.processInfo.environment["REVIEW_CLI"] {Agent.standIns[agent] = other}
    let store = Store(), folder = CommandLine.arguments[3];store.local = LocalStateFile();store.trust(folder)
    guard case .success(let changes) = GitReader.read(folder) else {fatalError("changes")}
    let session = Session(id:"review",agent:.codex,folder:folder,title:"Return the average of the numbers",phase:.finished)
    store.review(session,by:agent,files:changes.files)
    let end = Date(timeIntervalSinceNow:90)
    while store.reviews["review"]?.running == true && Date() < end {RunLoop.current.run(until:Date(timeIntervalSinceNow:0.05))}
    print(agent.rawValue,store.reviews["review"]?.message ?? "",store.changeComments["review"]?.map {"\($0.path):\($0.line ?? 0) \($0.text)"} ?? [])
    store.stopAll()
    exit(0)
}
// Like the app: a program that ends early must not end this one.
signal(SIGPIPE,SIG_IGN)
if CommandLine.arguments.dropFirst().first == "--work" {
    try testWork()
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "--top" {try testTopAgents();exit(0)}
if CommandLine.arguments.dropFirst().first == "--trust" {try testTrust();exit(0)}
if CommandLine.arguments.dropFirst().first == "--six" {try testBatchSix();exit(0)}
if CommandLine.arguments.dropFirst().first == "--options" {try testChatOptions();exit(0)}
if CommandLine.arguments.dropFirst().first == "--ways" {try testChatWays();exit(0)}
if CommandLine.arguments.dropFirst().first == "--tools" {try testChatTools();exit(0)}
if CommandLine.arguments.dropFirst().first == "--helpers" {try testHelpers();exit(0)}
if CommandLine.arguments.dropFirst().first == "--forges" {try testForges();exit(0)}
if CommandLine.arguments.dropFirst().first == "--reading" {try testReading();exit(0)}
if CommandLine.arguments.dropFirst().first == "--diffs" {try testDiffs();exit(0)}
if CommandLine.arguments.dropFirst().first == "--sorting" {try testSorting();exit(0)}
if CommandLine.arguments.dropFirst().first == "--writing" {try testWriting();exit(0)}
if CommandLine.arguments.dropFirst().first == "--window" {try testWindow();exit(0)}
if CommandLine.arguments.dropFirst().first == "--five" {try testBatchFive();exit(0)}
if CommandLine.arguments.dropFirst().first == "--costs" {try testCosts();exit(0)}
if CommandLine.arguments.dropFirst().first == "--accounts" {try testAccounts();exit(0)}
if CommandLine.arguments.dropFirst().first == "--remote" {try testRemote();exit(0)}
if CommandLine.arguments.dropFirst().first == "--hostile" {try testHostile();exit(0)}
if CommandLine.arguments.dropFirst().first == "--phone" {try testPhone();exit(0)}
if ["--share","--connectors"].contains(CommandLine.arguments.dropFirst().first ?? "") {
    try CommandLine.arguments[1] == "--share" ? testShare():testConnectors()
    exit(0)
}
// Times the token history on this Mac's own logs. Prints totals only.
if CommandLine.arguments.dropFirst().first == "--usage" {
    let history = History(), since = Calendar.current.date(byAdding:.day,value:-31,to:Calendar.current.startOfDay(for:.now))!
    var start = Date();let count = history.poll().count;print("sessions",count,String(format:"%.2fs",-start.timeIntervalSinceNow))
    for pass in ["first","again"] {
        start = Date();let rows = history.usage(since:since)
        print(pass,String(format:"%.2fs",-start.timeIntervalSinceNow),"rows",rows.count,"new tokens",Dictionary(grouping:rows,by:\.agent.short).mapValues{$0.total(\.fresh)})
    }
    // How close the estimate comes to totals Claude Code wrote itself.
    for s in history.poll() where s.agent == .claude && s.costs?.reported != nil {
        var costs = s.costs!
        if let more = history.subagents[s.id] {costs += more}
        print(String(format:"cost: Claude Code %.2f, later %.2f, estimate from the log %.2f",costs.reported!,costs.later,costs.estimate))
    }
    for (agent,list) in Dictionary(grouping:history.poll(),by:\.agent.short) {
        print("cost",agent,"known for",list.filter { $0.cost != nil }.count,"of",list.count,String(format:"%.2f",list.compactMap(\.cost).reduce(0,+)))
    }
    print("month",String(format:"%.2f",history.usage(since:since).cost.estimate),"unpriced",history.usage(since:since).cost.unpriced)
    start = Date();let found = SessionSearch.find("restore point");print("search",found.count,String(format:"%.2fs",-start.timeIntervalSinceNow))
    exit(0)
}
func check(_ condition:Bool,_ name:String) {
    guard condition else { fatalError(name) }
    print("PASS",name)
}
let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let sub = dir.appendingPathComponent(".codex/sessions")
try FileManager.default.createDirectory(at:sub,withIntermediateDirectories:true)
defer { try? FileManager.default.removeItem(at:dir) }
let log = sub.appendingPathComponent("session.jsonl")
let rows: [JSON] = [
    ["type":"session_meta","payload":["id":"xyz","cwd":"/tmp/Orchard"]],
    ["type":"event_msg","payload":["type":"task_started"]],
    ["type":"event_msg","payload":["type":"token_count","info":["total_token_usage":["total_tokens":321]],"rate_limits":["primary":["used_percent":7.5,"window_minutes":300,"resets_at":1797596536]]] as JSON]
]
var bytes = Data()
for row in rows { bytes.append(try JSONSerialization.data(withJSONObject:row)); bytes.append(10) }
bytes.append(Data("{\"type\":\"event_msg\",".utf8))
try bytes.write(to:log)
let h = History(base:dir.path)
let s = h.poll().first!
check(s.tokens == 321 && s.phase == .working && s.limits.first?.used == 7.5,"Codex log and rate window")
let f = try FileHandle(forWritingTo:log)
try f.seekToEnd()
try f.write(contentsOf:Data("\"payload\":{\"type\":\"task_complete\",\"last_agent_message\":\"ready\"}}\n".utf8))
try f.close()
let canonicalLog = log.resolvingSymlinksInPath().path
check(h.poll(changes:[canonicalLog]).first?.last == "ready" && h.poll(changes:[]).first?.phase == .finished,"incremental split line and completion")
check(History.affectsHistory(canonicalLog,base:dir.path),"transcript change is relevant")
check(!History.affectsHistory(sub.appendingPathComponent("subagents/sample.jsonl").resolvingSymlinksInPath().path,base:dir.path),"nested subagents ignored")
let optional = ["--history","--file-events","--server","--bridge","--providers","--plans","--windows"].filter { !CommandLine.arguments.contains($0) }
if !optional.isEmpty {print("NOTE not run, add to the command to include: "+optional.joined(separator:" "))}
if CommandLine.arguments.contains("--history") || CommandLine.arguments.contains("--file-events") {
    // macOS excludes some temporary directories from FSEvents.
    let fixture = URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".quindeo-events-"+UUID().uuidString).resolvingSymlinksInPath()
    let logs = fixture.appendingPathComponent(".codex/sessions")
    try FileManager.default.createDirectory(at:logs,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:fixture) }
    let history = History(base:fixture.path)
    var events = Set<String>()
    let watcher = HistoryEvents(base:fixture.path) { changed in
        events.formUnion(changed ?? [])
    }
    check(watcher.running,"file event stream starts")
    let newLog = logs.appendingPathComponent("later.jsonl")
    RunLoop.current.run(until:Date(timeIntervalSinceNow:0.25))
    try bytes.write(to:newLog)
    let started = Date()
    while !events.contains(newLog.path) && Date().timeIntervalSince(started) < 8 {
        RunLoop.current.run(until:Date(timeIntervalSinceNow:0.05))
    }
    check(events.contains(newLog.path),"macOS delivers new transcript file event")
    check(history.poll(changes:[newLog.path]).count == 1,"event adds newly created transcript")
    try FileManager.default.removeItem(at:newLog)
    check(history.poll(changes:[newLog.path]).isEmpty,"event removes deleted transcript")
    withExtendedLifetime(watcher) {}
}
var t = Transcript(session:Session(agent:.claude))
let e:JSON = ["type":"assistant","message":["id":"m","usage":["input_tokens":250,"output_tokens":10],"content":[["type":"text","text":"done"]]] as JSON]
t.consume(e); t.consume(e)
check(t.session.tokens == 260 && t.session.last == "done","Claude token deduplication")
let cache = PromptUsage.codex(["inputTokens":2000,"cachedInputTokens":1800,"outputTokens":100])
check(cache?.hitRate == 0.9 && cache?.output == 100,"Codex cached input and generated output tracked separately")
let cacheRead = PromptUsage.claude(["input_tokens":100,"cache_read_input_tokens":700,"cache_creation_input_tokens":200,"output_tokens":30])
check(cacheRead?.input == 1000 && cacheRead?.cached == 700,"Claude cache writes count as input without counting as hits")
var old = Session(agent:.codex)
let oldBytes = try JSONEncoder().encode(old)
old = try JSONDecoder().decode(Session.self,from:oldBytes)
check(old.promptUsage == nil && old.costs == nil,"legacy sessions open without cache metrics")
let run = Run(agent:.codex,folder:dir.path,prompt:"test",resume:"abc")
var out = [JSON](), req:Request?
run.send = { out.append($0) }
run.ask = { req = $0 }
run.begin()
run.handle(["id":1,"result":JSON()])
run.handle(["id":2,"result":["thread":["id":"abc"]]])
check(out.map{$0.str("method")} == ["initialize","initialized","thread/resume","turn/start"],"Codex handshake and follow-up")
run.handle(["id":"r","method":"item/commandExecution/requestApproval","params":["command":"echo test"]])
check(req?.details.contains("echo test") == true,"approval disclosure")
req!.decide(true,[:]); req!.decide(false,[:])
check(out.count == 5 && out.last?.obj("result").str("decision") == "accept","codex single-use allow")
run.handle(["id":9,"method":"item/commandExecution/requestApproval","params":["command":"echo test"]])
req!.decide(false,[:])
check(out.last?.obj("result").str("decision") == "decline","codex denial")
run.handle(["id":12,"method":"item/tool/requestUserInput","params":["questions":[["id":"q","question":"Pick one"]]]])
req!.decide(true,["q":"ok"])
check((out.last?.obj("result").obj("answers").obj("q")["answers"] as? [String]) == ["ok"],"codex answer")
run.handle(["method":"turn/completed","params":["turn":["status":"completed"]]])
check(run.session.phase == .finished,"completion")
let claude = Run(agent:.claude,folder:dir.path,prompt:"test")
claude.send = { out.append($0) }; claude.ask = { req = $0 }
claude.begin()
claude.handle(["type":"control_request","request_id":"1","request":["subtype":"can_use_tool","tool_name":"Bash","input":["command":"echo demo"]] as JSON])
req!.decide(true,[:])
check(out.last?.obj("response").obj("response").obj("updatedInput").str("command") == "echo demo","Claude preserved arguments")
claude.handle(["type":"result","is_error":false,"total_cost_usd":0.02,"result":"done"])
check(claude.session.cost == 0.02 && claude.session.last == "done","Claude result")
if CommandLine.arguments.contains("--history") {
    let live = History()
    let records = live.poll()
    print("Parsed local sessions:",records.count,"with tokens:",records.filter{$0.tokens>0}.count,"with limits:",records.filter{!$0.limits.isEmpty}.count)
    check(live.poll().count == records.count && !records.isEmpty,"local read-only log scan")
}
if CommandLine.arguments.contains("--bridge") {
    signal(SIGPIPE,SIG_IGN)
    check(Bridge.listenForRequests(ask:{ r in
        check(r.details.contains("echo test"),"Unix socket receives command")
        r.decide(false,[:])
    },expired:{ _ in }),"bridge listen")
    defer { unlink(Bridge.path) }
    let child = Process(), writer = Pipe(), reader = Pipe()
    child.executableURL = URL(fileURLWithPath:CommandLine.arguments[0])
    child.arguments = ["--test-hook"]
    child.environment = ProcessInfo.processInfo.environment.merging(["QUINDEO_TEST_SOCKET_ROOT":Bridge.directory]) { _, test in test }
    child.standardInput = writer; child.standardOutput = reader
    try child.run()
    try writer.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:["hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":["command":"echo test"]] as JSON))
    writer.fileHandleForWriting.closeFile()
    let end = Date(timeIntervalSinceNow:5)
    while child.isRunning && Date() < end { RunLoop.current.run(until:Date(timeIntervalSinceNow:0.05)) }
    if child.isRunning { child.terminate() }
    let response = json(reader.fileHandleForReading.readDataToEndOfFile())
    check(response?.obj("hookSpecificOutput").obj("decision").str("behavior") == "deny","hook round trip")
}
let installer = Connections(base:dir.path)
for a in Agent.allCases where a.settings != nil {
    let target = installer.path(a)
    try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
    let seed = Data(#"{"custom":3,"hooks":{"PermissionRequest":[{"hooks":[{"type":"command","command":"unrelated"}]}]}}"#.utf8)
    try seed.write(to:target)
    try installer.set(a,enabled:true)
    try installer.set(a,enabled:true)
    let updated = try installer.read(a).1
    check(installer.connected(a) && updated.obj("hooks").rows("PermissionRequest").count == (a.events.contains("PermissionRequest") ? 2:1) && updated.num("custom") == 3,"\(a) preserve other settings and install once")
    let backups = try FileManager.default.contentsOfDirectory(at:target.deletingLastPathComponent(),includingPropertiesForKeys:nil).filter{$0.pathExtension == "bak"}
    let restored = try Data(contentsOf:backups.first!)
    check(backups.count == 1 && restored == seed,"\(a) byte-for-byte backup")
    try installer.set(a,enabled:false)
    let removed = try installer.read(a).1
    check(!installer.connected(a) && pretty(removed) == pretty(json(seed)!),"\(a) remove only this hook")
    try Data("broken".utf8).write(to:target)
    do { try installer.set(a,enabled:true); fatalError("unsafe overwrite") } catch {}
    let untouched = try Data(contentsOf:target)
    check(untouched == Data("broken".utf8),"\(a) reject invalid config")
}
check(Agent.allCases.count == 13 && Set(Agent.allCases.map{$0.cli}).count == 13,"thirteen distinct adapters")
do {try installer.set(.opencode,enabled:true);fatalError("Unsupported hook") } catch {}
check(!FileManager.default.fileExists(atPath:installer.path(.opencode).path),"unsupported agent refuses config")
let claudeFile = installer.path(.claude)
try Data("{}".utf8).write(to:claudeFile)
try installer.enableLimits(true)
check(installer.hasLimits(),"Claude status line install")
try installer.enableLimits(false)
check(!installer.hasLimits(),"Claude status line removal")
var metered = Session(agent:.claude)
metered.setLimits(["five_hour":["used_percentage":74.5,"resets_at":2000000000],"seven_day":["used_percentage":62,"resets_at":2000000300]])
check(metered.limits.count == 2 && metered.limits[0].used == 74.5,"Claude rate windows")
for agent in Agent.allCases where agent.acp != nil {
    let client = Run(agent:agent,folder:dir.path,prompt:"test")
    var packets = [JSON](), action: Request?
    client.ask = {action = $0}
    client.send = {packets.append($0)}
    client.begin()
    client.handle(["id":1,"result":["agentCapabilities":["loadSession":true]]])
    client.handle(["id":2,"result":["sessionId":"test-1"]])
    client.handle(["id":"42","method":"session/request_permission","params":["toolCall":["title":"view"],"options":[["kind":"allow_always","optionId":"forever"],["kind":"reject_once","optionId":"denied"],["kind":"allow_once","optionId":"once"]]] as JSON])
    action?.decide(true,[:])
    check(packets.last?.obj("result").obj("outcome").str("optionId") == "once","\(agent) chooses one-time grant")
    client.handle(["method":"session/update","params":["update":["sessionUpdate":"agent_message_chunk","content":["text":"ready"]] as JSON]])
    client.handle(["id":3,"result":["stopReason":"end_turn"]])
    check(client.session.phase == .finished && client.session.last == "ready" && client.session.id == "test-1","\(agent) completes")
}
let rule = Rule(agent:.claude,folder:dir.path,pattern:"pnpm run build:*")
var testRequest = Request(agent:.claude,folder:dir.path,name:"bash",details:"",command:"pnpm run build --check",decide:{_,_ in})
check(rule.matches(testRequest),"project pattern")
testRequest.folder = "/unrelated"
check(!rule.matches(testRequest),"rule scoped to folder")
testRequest.folder = dir.path
testRequest.command = "pnpm run build && echo unsafe"
check(!rule.matches(testRequest),"compound commands never match")
let sim = Simulator.booted(["devices":["com.apple.CoreSimulator.SimRuntime.iOS-27":[["udid":"foo","state":"Booted","name":"iPhone"],["udid":"bar","state":"Shutdown","name":"iPad"]]]])
check(sim == ["foo":"iPhone"],"filter simulator devices")
let project = dir.appendingPathComponent("project")
try FileManager.default.createDirectory(at:project,withIntermediateDirectories:true)
try Data(#"{"scripts":{"dev":"node demo.js","test":"echo test"}}"#.utf8).write(to:project.appendingPathComponent("package.json"))
try Data("console.log('ready');setInterval(()=>{},2000)".utf8).write(to:project.appendingPathComponent("demo.js"))
let scripts = try Script.discover(project)
let server = Server(scripts[0])
check(scripts.count == 2 && server.script.command == "npm run dev","package script discovery")
server.append((0..<700).map(String.init).joined(separator:"\n"))
check(server.logs.count == 500 && server.logs.first == "200","500-line log buffer")
if CommandLine.arguments.contains("--server") {
    func waitFor(_ ok:()->Bool) -> Bool {
        let end = Date(timeIntervalSinceNow:10)
        while !ok() && Date() < end { RunLoop.current.run(until:Date(timeIntervalSinceNow:0.05)) }
        return ok()
    }
    server.start()
    let pid = server.process?.processIdentifier
    guard waitFor({ server.logs.contains("ready") }) else {server.stop();print("Start failed",server.status,server.logs.suffix(6));exit(1)}
    server.stop(true)
    guard waitFor({server.process?.processIdentifier != pid && server.running && server.logs.filter{$0=="ready"}.count == 2}) else {server.stop();print("Restart failed",server.status,server.logs.suffix(6));exit(1)}
    server.stop()
    check(waitFor({ !server.running }),"start, stream, restart, stop a temporary npm process")
}
LocalStateFile.file = dir.appendingPathComponent("data.json")
let baseline = Session(id:"q",agent:.claude,folder:dir.path,phase:.finished)
let due = Date(timeIntervalSinceNow:40)
let scheduled = Turn(session:baseline,text:"continue",at:due)
check(scheduled.action(baseline,at:due) == .deliver && scheduled.action(baseline,at:Date()) == .wait,"single reset delivery time")
var newer = baseline
newer.time = Date(timeIntervalSinceNow:1)
check(scheduled.action(newer,at:due) == .hold && scheduled.action(baseline,at:due.addingTimeInterval(1850)) == .hold,"pause changed and stale scheduled sessions")
var pending = baseline
pending.phase = .working
let store = Store()
store.local.queue = [Turn(session:pending,text:"next message")]
store.local.save()
check(LocalStateFile.read().queue.first?.held == true,"hold on relaunch")
let stop:JSON = ["kind":"finish","agent":"claude","session":"q","folder":dir.path,"text":"done"]
let delivered = store.receive(stop)
check(delivered.str("reply") == "next message" && store.local.queue.isEmpty,"queued terminal follow-up")
check(store.receive(stop).str("reply").isEmpty && store.local.cards.count == 1,"no duplicate send")
let ask = Request(agent:.codex,folder:dir.path,name:"Request",details:"",decide:{_,_ in})
store.ask(ask);store.remove(ask.id)
check(store.requests.isEmpty,"clear resolved approval")

// Edit a middle item without moving it or allowing another follow-up to pass it.
do {
    let queue = Store()
    queue.local = LocalStateFile()
    var other = pending
    other.id = "different"
    let first = Turn(session:pending,text:"first")
    let middle = Turn(session:pending,text:"original",image:dir.appendingPathComponent("test.png"))
    let last = Turn(session:pending,text:"last")
    let unrelated = Turn(session:other,text:"unrelated")
    let paused = Turn(session:pending,text:"paused",held:true)
    let turns = [first,unrelated,middle,paused,last,scheduled]
    queue.local.queue = turns
    queue.local.save()
    queue.editQueued(paused.id)
    queue.editQueued(scheduled.id)
    check(queue.queueDrafts.isEmpty,"held and scheduled messages are not editable")
    queue.editQueued(middle.id)
    queue.queueDrafts[middle.id] = "  "
    queue.finishQueuedEdit(middle.id,save:true)
    check(queue.editingQueue(for:pending) && !queue.editingQueue(for:other),"blank edits stay open and pause only their own chat")
    queue.queueDrafts[middle.id] = " corrected "
    check(LocalStateFile.read().queue[2].text == "original","unsaved queue drafts stay in memory")
    queue.moveQueued(last.id,earlier:true)
    queue.finishQueuedEdit(middle.id,save:true)
    let saved = LocalStateFile.read().queue
    check(saved.map(\.id) == turns.map(\.id) && saved[2].image == middle.image && saved[2].text == "corrected" && saved.allSatisfy(\.held),"editing preserves position and image, and relaunch still pauses everything")
    queue.moveQueued(middle.id,earlier:false)
    check(queue.local.queue.map(\.id) == [first,unrelated,last,paused,middle,scheduled].map(\.id),"reorder skips held, scheduled and unrelated turns")
    queue.moveQueued(middle.id,earlier:true)
    queue.editQueued(first.id)
    queue.queueDrafts[first.id] = "discard this"
    queue.finishQueuedEdit(first.id,save:false)
    check(queue.local.queue.map(\.id) == turns.map(\.id) && queue.local.queue.first?.text == "first","keep original and move back")
    queue.local.queue = [first,unrelated,last]
    queue.editQueued(last.id)
    queue.queueDrafts[last.id] = "fixed"
    var otherStop = stop
    otherStop["session"] = other.id
    check(queue.receive(otherStop).str("reply") == "unrelated","other chats can still deliver during an edit")
    check(queue.receive(stop).str("reply").isEmpty && queue.local.queue.count == 2,"neither terminal finish nor background drain can overtake an edit")
    queue.finishQueuedEdit(last.id,save:true)
    check(queue.receive(stop).str("reply") == "first" && queue.receive(stop).str("reply") == "fixed" && queue.local.queue.isEmpty,"deliver the corrected text exactly once, in order")
    queue.editQueued(last.id)
    check(queue.queueDrafts.isEmpty,"a stale edit cannot requeue a delivered turn")
    store.local.save()
}

do {
    let file = LocalStateFile.file
    LocalStateFile.file = dir.appendingPathComponent("drafts.json")
    defer {LocalStateFile.file = file}
    let desk = Store()
    var a = Session(id:"one",agent:.claude,folder:dir.path,phase:.finished)
    let b = Session(id:"two",agent:.codex,folder:dir.path,phase:.working)
    desk.sessions = [a,b];desk.selected = a.id;desk.screen = .detail
    desk.draft = "Do not send";desk.attachment = dir.appendingPathComponent("missing.png")
    desk.selected = b.id
    check(desk.draft.isEmpty && desk.attachment == nil,"drafts are private to each session")
    desk.draft = "Other reply";desk.goHome()
    let again = Store()
    again.sessions = [a,b];again.selected = a.id;again.screen = .detail
    check(again.draft == "Do not send" && again.missingDraftImage && again.runs.isEmpty,"restore a draft and flag its missing image without sending")
    again.send()
    check(again.runs.isEmpty && again.draft == "Do not send","a missing image blocks sending")
    a.account = "second";again.sessions = [a,b]
    check(again.draft.isEmpty && again.attachment == nil,"the same ID on a different account cannot inherit a draft")
    a.account = nil;a.folder += "/other";again.sessions = [a,b]
    check(again.draft.isEmpty,"do not restore a draft into another folder")
    a.folder = dir.path;again.sessions = [a,b]
    check(again.draft == "Do not send" && again.keptSessions.contains("one"),"drafts survive navigation and protect chats from cleanup")
    again.discardDraft(for:a);again.selected = b.id
    check(again.draft == "Other reply" && LocalStateFile.read().replyDrafts?.count == 1,"clear one draft and keep the other")
    var named = b;named.id = "permanent"
    again.draft = "Edited while starting";again.move(b.id,to:named);again.sessions = [a,named]
    check(again.selected == named.id && again.draft == "Edited while starting","draft follows a temporary session ID")
    again.send()
    check(again.local.queue.last?.text == "Edited while starting" && LocalStateFile.read().replyDrafts?.isEmpty != false,"queue exactly once and clear saved draft")
    again.draft = "Half written"
    let paused = Turn(session:named,text:"Paused message",held:true)
    again.local.queue = [paused];again.goHome();again.review(paused)
    check(again.draft.contains("Half written") && again.draft.contains("Paused message") && again.local.queue.isEmpty,"reviewing a paused message keeps the saved draft")
    again.attachment = dir.appendingPathComponent("mine.png")
    let pictured = Turn(session:named,text:"With a picture",image:dir.appendingPathComponent("other.png"),held:true)
    again.local.queue = [pictured];again.review(pictured)
    check(again.local.queue.map(\.id) == [pictured.id] && again.attachment?.lastPathComponent == "mine.png","a second image never replaces the one in a draft")
    again.local.queue = [];again.attachment = nil
    again.draft = "Last edit";again.stopAll()
    check(LocalStateFile.read().replyDrafts?.first?.text == "Last edit","quit flushes pending draft edits")
}

do {
    let project = dir.appendingPathComponent("branch-fixture").path
    try FileManager.default.createDirectory(atPath:project,withIntermediateDirectories:true)
    func runGit(_ args: [String]) {
        precondition(Git.act(project,["-c","user.name=Test","-c","user.email=test@example.invalid","-c","commit.gpgSign=false"]+args)?.status == 0)
    }
    runGit(["init","-b","main"])
    runGit(["commit","--allow-empty","-m","Base"])
    runGit(["branch","topic/start"])
    runGit(["commit","--allow-empty","-m","Next"])
    let choice = CopyBranch.list(project).first { $0.name == "topic/start" }!
    let original = Git.text(Git.read(project,["rev-parse","HEAD"]))
    let workspace = try Workspaces.create(project,name:"Branch test",from:choice,in:dir.path+"/copies").get().workspace
    check(workspace.base == choice.commit && Git.text(Git.read(workspace.path,["rev-parse","HEAD"])) == choice.commit && original != choice.commit,"start a separate copy at the exact chosen local commit")
    check(Workspaces.merge(workspace,into:"main") != nil && Git.text(Git.read(project,["rev-parse","HEAD"])) == original,"never switch or merge into a different source branch")
    var task = BoardTask(agent:.codex,folder:project,text:"test",separate:true)
    task.copyBranch = choice
    let decoded = try JSONDecoder().decode(BoardTask.self,from:JSONEncoder().encode(task))
    check(decoded.copyBranch == choice,"queued tasks retain their branch and commit")
    runGit(["branch","-f","topic/start","main"])
    check((try? Workspaces.create(project,name:"Moved",from:choice,in:dir.path+"/copies").get()) == nil,"a moved branch requires a new selection")
    runGit(["branch","-d","topic/start"])
    check(!choice.matches(project),"a deleted branch cannot fall back to HEAD")
}

// Display fixtures are global points, including a scaled MacBook to the left
// of an external display. Both compact and expanded hosts clear the camera.
for (label,w,height,gap,inset,x,y) in [
    ("14-inch",1512,982,185,32,0,0),("16-inch",1728,1117,185,32,0,0),
    ("scaled 14-inch",1280,800,160,27,-1280,64),("scaled 16-inch",2056,1329,223,38,1920,-210),
    ("external",1920,1080,0,0,-1920,-80)
] {
    for expanded in [true,false] {
        let layout = NotchLayout.fixture(CGFloat(w),CGFloat(height),CGFloat(gap),CGFloat(inset),expanded:expanded,origin:CGPoint(x:x,y:y))
        check(layout.frame.minX.rounded() == layout.frame.minX && layout.screen.contains(layout.frame) && layout.frame.maxY == layout.screen.maxY-(inset > 0 ? 0:28),label+" anchored inside display")
        check(layout.frame.midX == layout.camera.midX && layout.gap == CGFloat(gap) && layout.frame.minX+layout.shoulder+layout.wing == layout.camera.minX && layout.frame.maxX-layout.shoulder-layout.wing == layout.camera.maxX,label+" centered controls clear camera")
        check(inset == 0 ? !layout.attached : layout.crown == CGFloat(inset),label+" top inset exact")
        if expanded {
            check(layout.bodyHeight >= 425 && layout.frame.width-2*layout.shoulder-layout.railWidth-32 >= 395,label+" room for 13 providers")
        } else {
            check(layout.frame.height == layout.crown && layout.wing >= 38,label+" compact status fits")
        }
    }
}
let displayFixtures = [(-1920,120,1920,1080,0,0),(0,0,1512,982,185,32),(1512,-140,2560,1440,0,0)]
    .enumerated().map { index, values -> DisplayPlacement in
        let (x,y,w,h,gap,inset) = values
        let origin = CGPoint(x:x,y:y)
        func layout(_ expanded:Bool) -> NotchLayout {
            .fixture(CGFloat(w),CGFloat(h),CGFloat(gap),CGFloat(inset),expanded:expanded,origin:origin)
        }
        return DisplayPlacement(id:UInt32(index+1),compact:layout(false),expanded:layout(true))
    }
for display in displayFixtures {
    let bounds = display.compact.screen
    check(DisplayPlacement.preferred(in:displayFixtures,at:CGPoint(x:bounds.midX,y:bounds.midY)) == display,
          "pointer routes to display \(display.id)")
}
check(DisplayPlacement.preferred(in:displayFixtures,at:CGPoint(x:-5000,y:0)) == displayFixtures[1],
      "pointer outside all displays falls back to the notched screen")
check(DisplayPlacement.preferred(in:[],at:.zero) == nil,"display routing tolerates an empty topology")
let summed = UsageSummary(agent:.claude,sessions:[Session(agent:.claude,tokens:52),Session(agent:.codex,tokens:10),Session(agent:.claude,tokens:170)])
check(summed.tokens == 222 && summed.sessions.count == 2,"usage is per provider")
check(UsageSummary(agent:.amp,sessions:[Session(agent:.amp)]).tokens == nil,"unreported usage is absent")
for a in Agent.allCases {
    store.startNew(a)
    check(store.screen == .composer && store.agent == a && store.selected.isEmpty,"new chat for "+a.rawValue)
    store.draft = "unsent"
    store.navigate(.usage)
    check(store.draft.isEmpty && store.attachment == nil && store.page == .usage,"isolate draft when leaving "+a.rawValue)
    if CommandLine.arguments.contains("--providers") {check(a.binary != nil,"installed "+a.rawValue)}
}
check(Agent.allCases.filter{$0.acp != nil}.count == 10,"ten ACP transports")

// Live streams can emit many packets per display refresh. Preserve all text
// while keeping UI invalidations bounded, including a synchronous completion.
let streaming = Run(agent:.codex,folder:dir.path,prompt:"summary")
var updates = 0
var finishes = 0
streaming.changed = {updates += 1}
streaming.done = {finishes += 1}
for _ in 0..<500 {streaming.handle(["method":"item/agentMessage/delta","params":["delta":"x"]])}
check(streaming.session.last.count == 500 && updates == 0,"batch 500 model deltas without dropping data")
RunLoop.current.run(until:Date(timeIntervalSinceNow:0.08))
check(updates == 1,"one invalidation for a burst of 500 packets")
streaming.handle(["method":"turn/completed","params":["turn":["status":"completed"]]])
check(finishes == 1 && streaming.session.phase == .finished,"publish completion without an animation delay")
let amp = Run(agent:.amp,folder:dir.path,prompt:"draft")
amp.handle(["type":"system","session_id":"T-456"])
amp.handle(["type":"result","result":"ready","usage":["input_tokens":120,"output_tokens":10]])
check(amp.session.id == "T-456" && amp.session.last == "ready" && amp.session.tokens == 130,"Amp thread and token totals")

for (w,h,cut,inset) in [(1512,982,185,32),(1728,1117,185,32),(1280,800,160,27),(2056,1329,223,38),(1920,1080,0,0)] {
    let compact = NotchLayout.fixture(CGFloat(w),CGFloat(h),CGFloat(cut),CGFloat(inset),expanded:false,origin:CGPoint(x:-w,y:130))
    let layout = PeekLayout(compact)
    check(layout.frame.contains(compact.frame) && layout.frame.midX == compact.frame.midX && layout.frame.maxY == compact.frame.maxY,"peek stays aligned on \(w)-point display")
    check(layout.wing >= 90 && layout.gap == CGFloat(cut) && layout.crown == compact.crown,"peek clears camera at \(w)")
}
let intent = HoverIntent()
var point = CGPoint(x:50,y:14)
var down = true
var changes = [Bool]()
intent.frame = CGRect(x:0,y:0,width:100,height:30)
intent.peekFrame = CGRect(x:-40,y:-70,width:180,height:100)
intent.pointer = {point}
intent.buttonsDown = {down}
intent.changed = {changes.append($0)}
func advance(_ seconds:Double) {RunLoop.current.run(until:Date(timeIntervalSinceNow:seconds))}
intent.track();advance(0.16)
check(changes.isEmpty,"ignore drags")
down = false
intent.track();point.x = 180;intent.track();advance(0.16)
check(changes.isEmpty,"fly-by cancels pending peek")
point = CGPoint(x:40,y:30);intent.enterDelay = {0.6}
intent.track();advance(0.35)
check(changes.isEmpty,"no preview before the chosen delay")
point.x += 1;intent.track();advance(0.45)
check(changes == [true],"upper edge activates preview after dwell")
point.y = -45;intent.track();advance(0.25)
check(changes == [true],"keep preview open over expanded region")
point.y = -100;intent.track();advance(0.04);point.y = -35;intent.track();advance(0.25)
check(changes == [true],"grace period survives reentry")
point.y = -140;intent.track();advance(0.25)
check(changes == [true,false],"dismiss preview on exit")
point.y = 17;intent.track();intent.cancel(suppressUntilExit:true);intent.track();advance(0.80)
check(changes == [true,false],"no reopen after escape while the pointer stays inside")
point.y = -144;intent.track();point.y = 12;intent.track();advance(0.8)
check(changes == [true,false,true],"new hover after leaving")
intent.cancel()
intent.track();advance(0.12);intent.cancel();advance(0.70)
check(changes == [true,false,true] && !intent.peeking,"click during dwell cancels the pending preview")
intent.enterDelay = {0.1}
point = CGPoint(x:400,y:400);intent.track();changes = []
point = CGPoint(x:40,y:20);intent.track();advance(0.2)
check(changes == [true],"a tenth of a second opens the preview")
intent.cancel()
check(Store.hover(typed:"99") == 99 && Store.hover(typed:"0.1") == 0.1 && Store.hover(typed:"1,5 s") == 1.5,"typed hover delays")
check(["","0","0.05","-1","abc","nan","99999"].allSatisfy { Store.hover(typed:$0) == nil },"reject unusable hover delays")
check(Store.hover(0) == 0.1 && Store.hover(1e9) == 3600 && Store.hover(.nan) == 0.5,"clamp stored hover delays")

let checked = Date(timeIntervalSince1970:1_797_980_000)
func planned(_ agent:Agent,_ text:String)->PlanReport? {
    guard let line = json(Data(text.utf8)),let answer = PlanReader.answer(agent,line),case .success(let report) = PlanReader.parse(agent,answer,now:checked) else {return nil}
    return report
}
let claudePlan = planned(.claude,#"{"type":"control_response","response":{"subtype":"success","request_id":"2","response":{"subscription_type":"pro","rate_limits":{"five_hour":{"utilization":15,"resets_at":"2026-12-23T03:10:00+00:00"},"seven_day":{"utilization":23,"resets_at":"2026-12-25T17:00:00.123+00:00"},"seven_day_opus":null,"extra_usage":{"is_enabled":false}}}}}"#)
check(claudePlan?.plan == "Pro" && claudePlan?.windows.map(\.label) == ["5-hour","Week"] && claudePlan?.windows.compactMap(\.used) == [15,23] && claudePlan?.windows.allSatisfy { $0.reset != nil } == true,"Claude plan report")
let codexPlan = planned(.codex,#"{"id":2,"result":{"rateLimits":{"limitId":"codex","primary":{"usedPercent":99,"windowDurationMins":300,"resetsAt":1797984047},"secondary":{"usedPercent":15,"windowDurationMins":10080,"resetsAt":1798570847},"credits":{"hasCredits":false,"unlimited":false,"balance":"0"},"planType":"plus"},"rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":99,"windowDurationMins":300,"resetsAt":1797984047}},"other":{"limitId":"other","limitName":"Large model","primary":{"usedPercent":4,"windowDurationMins":300,"resetsAt":1797984047}}},"rateLimitResetCredits":{"availableCount":1,"credits":[{"id":"x","status":"available","expiresAt":1798265058}]}}}"#)
check(codexPlan?.plan == "ChatGPT Plus" && codexPlan?.windows.map(\.label) == ["5-hour","Week","5-hour · Large model"],"Codex plan report")
check(codexPlan?.notes.first?.hasPrefix("1 free reset · next expires") == true && codexPlan?.limits.count == 2,"Codex free resets")
let geminiPlan = planned(.agy,#"{"status":"SUCCESS","num_turns":0,"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"weekly","remaining_fraction":0.75,"reset_time":"2026-12-29T22:40:56Z"},{"window":"five_hour"}]}]}}}"#)
check(geminiPlan?.windows.first?.used == 25 && geminiPlan?.windows.last?.used == nil,"Antigravity quota, with missing data left unknown")
let grokPlan = planned(.grok,#"{"jsonrpc":"2.0","id":2,"result":{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-24T00:00:00+00:00"}},"subscription_tier":"Free"}}"#)
check(grokPlan?.plan == "Free" && grokPlan?.windows.first?.label == "Weekly credits" && grokPlan?.windows.first?.used == nil,"Grok free plan has no percentage")
check(planned(.codex,#"{"id":2,"error":{"code":-32600,"message":"not signed in"}}"#) == nil && planned(.claude,#"{"type":"system"}"#) == nil,"no report without limits")
if case .failure = PlanReader.read(.agy,binary:"/usr/bin/true",seconds:5) {check(true,"silent CLI is a clear failure")} else {check(false,"silent CLI is a clear failure")}
let slow = Date()
if case .failure(let failure) = PlanReader.read(.codex,binary:"/usr/bin/yes",seconds:1) {check(Date().timeIntervalSince(slow) < 4 && !failure.message.isEmpty,"a runaway CLI is stopped")} else {check(false,"a runaway CLI is stopped")}
let metering = Store()
metering.local.plans = ["codex":codexPlan!]
check(metering.limits?.limits.first?.used == 99,"plan reports reach Next and Autopilot")
var fresher = Session(agent:.codex);fresher.time = checked.addingTimeInterval(60)
fresher.setLimits(["primary":["used_percent":3.0,"window_minutes":300,"resets_at":1797999000]])
metering.sessions = [fresher]
check(metering.plan(.codex)?.windows.first?.used == 3 && metering.plan(.codex)?.windows[1].used == 15,"a fresher session log updates its window")
check((try? JSONDecoder().decode(LocalStateFile.self,from:JSONEncoder().encode(metering.local)))?.plans == metering.local.plans,"plan reports survive a restart")
if CommandLine.arguments.contains("--plans") {
    for agent in PlanReader.agents {
        guard let binary = agent.binary else {continue}
        let start = Date()
        switch PlanReader.read(agent,binary:binary) {
        case .success(let report): print("Plan",agent.rawValue,report.plan,report.windows.map { "\($0.label) \($0.used.map { "\(Int($0))%" } ?? "—")" },report.notes,String(format:"%.1fs",Date().timeIntervalSince(start)))
        case .failure(let failure): print("Plan",agent.rawValue,"FAILED",failure.message)
        }
    }
}
check(store.installed.allSatisfy{store.providerPaths[$0] == $0.binary},"cached provider paths match current discovery")
let sample = Store()
sample.sessions = [Session(agent:.copilot,folder:"/Private",title:"Sensitive",tokens:201,phase:.working)]
let runningSummary = PeekSummary(store:sample)
check(!runningSummary.title.contains("Private") && !runningSummary.detail.contains("Sensitive") && runningSummary.agent == .copilot,"peek hides project and prompt text")
sample.requests = [Request(agent:.droid,folder:"/Confidential",name:"Review",details:"Private",decide:{_,_ in})]
check(PeekSummary(store:sample).attention && PeekSummary(store:sample).agent == .droid,"pending review takes priority")

// Eight displays of different shapes, each with a strip in every preset and
// a dragged spot. One rule has to hold for any number of monitors.
let wall = [(0,0,1920,1080),(1920,0,2560,1440),(-2560,-300,2560,1440),(4480,0,1080,1920),
            (0,1080,3440,1440),(0,-1080,1280,720),(-3840,1140,3840,2160),(5560,200,1024,768)]
let spots = StripAnchor.presets.map(\.anchor)+[StripAnchor(x:0.31,y:0.62)]
for (index,(x,y,w,h)) in wall.enumerated() {
    let origin = CGPoint(x:x,y:y)
    var fits = true, grows = true, returns = true
    for spot in spots {
        let strip = NotchLayout.fixture(CGFloat(w),CGFloat(h),0,0,expanded:false,origin:origin,anchor:spot)
        let tray = NotchLayout.fixture(CGFloat(w),CGFloat(h),0,0,expanded:true,origin:origin,anchor:spot)
        let peek = PeekLayout(strip).frame
        fits = fits && [strip.frame,peek,tray.frame].allSatisfy { strip.screen.contains($0) && $0.origin.x == $0.origin.x.rounded() && $0.origin.y == $0.origin.y.rounded() }
        grows = grows && peek.contains(strip.frame) && tray.frame.contains(peek) && strip.frame.size == strip.home.size
        guard let spot else {fits = fits && strip.frame == strip.home;continue}
        let saved = NotchLayout.anchor(for:strip.frame,in:strip.screen)
        returns = returns && NotchLayout.place(strip.frame.size,at:saved,in:strip.screen) == strip.frame && abs(saved.x-spot.x) < 0.01
    }
    check(fits,"display \(index+1) of 8 keeps every strip, preview and tray on screen")
    check(grows,"display \(index+1) of 8 opens the tray around its strip")
    check(returns,"display \(index+1) of 8 restores a dropped position")
}
let corner = StripAnchor(x:1,y:1)
for (w,h) in [(2560,1440),(1280,720)] {
    let moved = NotchLayout.fixture(CGFloat(w),CGFloat(h),0,0,expanded:false,anchor:corner).frame
    check(moved.maxX == CGFloat(w)-NotchLayout.edge && moved.minY == NotchLayout.edge,"corner strip stays in the corner at \(w) points")
}
check(NotchLayout.fixture(1512,982,185,32,expanded:false,anchor:corner) == .fixture(1512,982,185,32,expanded:false),"camera display ignores a saved position")
check(StripAnchor(x:.nan,y:7) == StripAnchor(x:0.5,y:1),"unsafe saved position is clamped")

let suite = "quindeo.tests."+UUID().uuidString
let defaults = UserDefaults(suiteName:suite)!
var wanted = DisplayPreferences()
wanted["left"].anchor = corner
wanted["right"].visibility = .active
wanted.save(defaults)
check(DisplayPreferences.read(defaults) == wanted && DisplayPreferences.read(defaults)["left"].anchor == corner,"each display remembers its own settings")
check(wanted["never seen"] == DisplayPreference(),"a new monitor starts with the default strip")
wanted["left"].anchor = nil
check(wanted.displays.count == 1,"a reset display is no longer stored")
defaults.set(Data("broken".utf8),forKey:DisplayPreferences.storageKey)
check(DisplayPreferences.read(defaults) == DisplayPreferences(),"unreadable display settings fall back to defaults")
defaults.removePersistentDomain(forName:suite)
check(ConnectedDisplay.unique(["a","b","a","a"]) == ["a","b","a#2","a#3"],"identical monitors keep separate positions")

// The dashboard orders work by what it blocks, and never by provider.
let desk = Store()
desk.local = LocalStateFile()
let clock = Date()
func sample(_ id:String,_ phase:Phase,_ age:TimeInterval,parent:String = "")->Session {
    Session(parent:parent,id:id,agent:.claude,folder:"/Projects/"+id,title:"Task "+id,phase:phase,time:clock.addingTimeInterval(-age))
}
desk.sessions = [sample("older",.finished,900),sample("newer",.finished,60),sample("live",.working,5),
                 sample("child",.finished,30,parent:"live"),sample("broken",.failed,300),sample("stale",.finished,13*3600)]
desk.local.queue = [Turn(session:sample("older",.finished,900),text:"follow up",held:true)]
var askFirst = Request(agent:.codex,folder:"/Projects/Orchard",name:"Run a command",details:"",decide:{_,_ in})
askFirst.sessionID = "live"
desk.requests = [askFirst,Request(agent:.gemini,folder:"/Projects/Tide",name:"Edit a file",details:"",decide:{_,_ in})]
var plan = NextSteps(store:desk,now:clock)
check(plan.steps.filter { $0.kind != .setup }.map(\.kind) == [.review,.review,.failed,.paused,.reply],"next steps put blocked agents first")
check(plan.steps.last { $0.kind == .reply }?.target == .session("newer"),"a paused message replaces its session’s reply")
check(!plan.steps.contains { $0.target == .session("child") } && !plan.steps.contains { $0.target == .session("stale") },"subagents and old sessions stay out of Next")
check(plan.working.isEmpty && plan.waiting.count == 4,"a session waiting on a review is not listed as working")
desk.open(plan.steps[1])
check(desk.screen == .approval && desk.requests.first?.agent == .gemini && desk.requests.count == 2,"open the chosen review")
desk.requests = []
plan = NextSteps(store:desk,now:clock)
check(plan.working.map(\.id) == ["live"],"working list follows the answer")
desk.clear(plan.steps)
plan = NextSteps(store:desk,now:clock)
check(!plan.steps.contains(where:\.clearable) && LocalStateFile.read().reviewed?.count == 2,"cleared replies stay cleared after a relaunch")
desk.sessions[1].time = clock.addingTimeInterval(5)
check(NextSteps(store:desk,now:clock.addingTimeInterval(6)).steps.contains { $0.target == .session("newer") },"a new reply makes a session unread")
var capped = Session(agent:.codex)
capped.setLimits(["primary":["used_percent":91.0,"window_minutes":300,"resets_at":Int(clock.timeIntervalSince1970)+600]])
desk.sessions.append(capped)
check(NextSteps(store:desk,now:clock).steps.contains { $0.kind == .limit } && NextSteps(store:desk,now:clock).tightest?.limit.used == 91,"warn before a plan window runs out")
check(!NextSteps(store:desk,now:clock.addingTimeInterval(700)).steps.contains { $0.kind == .limit },"drop the warning after the reset")
let before = desk.local.cards.count
desk.finished(sample("child",.finished,0,parent:"live"))
check(desk.local.cards.count == before,"a finished subagent does not interrupt")
desk.review(Turn(session:sample("gone",.stopped,10),text:"keep this text",held:true))
check(desk.screen == .composer && desk.draft == "keep this text" && desk.folder == "/Projects/gone","paused message survives a missing session")
desk.requests = [askFirst]
check(desk.hasActivity,"a request brings back strips that hide while idle")

// Read a file from before 2.0. A failed decode would erase the user’s inbox.
let legacy = Data(#"{"cards":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"Old","message":"m","time":0,"session":"","paths":[]}],"queue":[],"rules":[],"chats":[],"messages":{},"keepImages":true}"#.utf8)
try legacy.write(to:LocalStateFile.file)
check(LocalStateFile.read().cards.count == 1 && LocalStateFile.read().keepImages && LocalStateFile.read().reviewed == nil,"1.4 inbox opens in 2.0")

// Changes
let patch = """
diff --git a/Sources/App.swift b/Sources/App.swift
index 1..2 100644
--- a/Sources/App.swift
+++ b/Sources/App.swift
@@ -10,3 +10,4 @@ struct App
 keep
--- not a header
+++ also not a header
+second
 end
diff --git a/old name.txt b/new name.txt
similarity index 90%
rename from old name.txt
rename to new name.txt
diff --git a/pic.png b/pic.png
new file mode 100644
Binary files /dev/null and b/pic.png differ
diff --git a/gone.txt b/gone.txt
deleted file mode 100644
--- a/gone.txt
+++ /dev/null
@@ -1 +0,0 @@
-bye
"""
let parsed = Diff.parse(patch)
check(parsed.map(\.path) == ["Sources/App.swift","new name.txt","pic.png","gone.txt"] && parsed.map(\.state) == [.modified,.renamed,.added,.deleted],"diff files and states")
check(parsed[0].added == 2 && parsed[0].removed == 1 && parsed[0].lines.last?.number == 13 && parsed[0].lines[1].text == "-- not a header","diff lines that look like headers stay lines")
check(Diff.parse(patch.replacingOccurrences(of:"\n",with:"\r\n")).first?.added == 2,"diff with Windows line endings")
let swap = Diff.edits(tool:"Edit",input:["file_path":"/a.swift","old_string":"one\ntwo\nthree","new_string":"one\n2\nthree"])
check(swap.first?.lines.map(\.kind) == [.context,.removed,.added,.context],"a permission request shows its edit as a diff")
check(Diff.edits(tool:"Bash",input:["command":"ls"]).isEmpty && Diff.edits(codex:[["path":"n.txt","kind":["type":"add"],"diff":"a\nb"]]).first?.added == 2,"Codex additions show their content")
check(ChangeComment.message([ChangeComment(path:"a.swift",line:4,code:"  let x = `1`",text:"Rename this"),ChangeComment(path:"b.swift",text:"Undo this file")]).hasSuffix("- a.swift:4 (`let x = '1'`): Rename this\n- b.swift: Undo this file"),"comments name the file, line and code")
if let tool = GitReader.binary {
    let repo = dir.appendingPathComponent("repo with space")
    try FileManager.default.createDirectory(at:repo,withIntermediateDirectories:true)
    func git(_ arguments:String...) { _ = Command.run(tool,["-C",repo.path,"-c","user.name=t","-c","user.email=t@example.com","-c","commit.gpgsign=false"]+arguments,environment:["GIT_CONFIG_GLOBAL":"/dev/null"],seconds:20,limit:100_000) }
    func write(_ name:String,_ text:String) throws { try Data(text.utf8).write(to:repo.appendingPathComponent(name)) }
    func changes(since:Date? = nil) -> ChangeSet? { if case .success(let set) = GitReader.read(repo.path,since:since) {return set};return nil }
    if case .failure = GitReader.read(repo.path) {check(true,"a folder without Git is explained")} else {check(false,"a folder without Git is explained")}
    git("init","-q")
    try write("first.txt","a\nb\n")
    check(changes()?.files.map(\.path) == ["first.txt"],"changes before the first commit")
    git("add",".");git("commit","-q","-m","one")
    check(changes()?.files.isEmpty == true,"a clean folder has no changes")
    try write("first.txt","a\nc\n");try write("zwei ü.txt","new\n")
    // A repository can name a program for Git to start. Reading must not start it.
    git("config","core.fsmonitor","touch '\(dir.path)/ran'; false")
    git("config","diff.external","touch '\(dir.path)/ran'")
    let set = changes()
    check(set?.files.map(\.path) == ["first.txt","zwei ü.txt"] && set?.files.first?.added == 1 && set?.files.last?.state == .added,"edited and new files")
    check(!FileManager.default.fileExists(atPath:dir.path+"/ran"),"reading changes starts no program from repository settings")
    git("config","--unset","core.fsmonitor");git("config","--unset","diff.external")
    git("add",".");git("commit","-q","-m","two")
    check(changes()?.files.isEmpty == true && changes(since:Date(timeIntervalSinceNow:-86400))?.files.count == 2,"committed work shows since the session started")
}

// Limits
let pacific = TimeZone(identifier:"America/Los_Angeles")!
var west = Calendar(identifier:.gregorian);west.timeZone = pacific
let evening = west.date(from:DateComponents(year:2026,month:12,day:22,hour:22,minute:5))!
func clockTime(_ text:String) -> DateComponents? { LimitStop.reset(in:text,at:evening).map { west.dateComponents([.year,.month,.day,.hour,.minute],from:$0) } }
check(clockTime("You've hit your 5-hour limit · resets 2:10am (America/Los_Angeles)") == DateComponents(year:2026,month:12,day:23,hour:2,minute:10),"reset after midnight")
check(clockTime("You've hit your session limit · resets 10:20pm (America/Los_Angeles)") == DateComponents(year:2026,month:12,day:22,hour:22,minute:20),"reset later today")
check(clockTime("You've hit your weekly limit · resets Jan 3 at 9am (America/Los_Angeles)") == DateComponents(year:2027,month:1,day:3,hour:9,minute:0),"reset on a date next year")
check(clockTime("resets soon") == nil && !LimitStop.matches("The rate limiter is fixed") && LimitStop.matches("You’ve hit your usage limit."),"other text is not a limit stop")
var stopped = Transcript(session:Session(agent:.claude))
stopped.consume(["type":"user","sessionId":"cap","cwd":"/Projects/Cap","message":["content":"go"]])
stopped.consume(["type":"assistant","isApiErrorMessage":true,"error":"rate_limit","timestamp":"2026-12-23T06:05:00.000Z",
                 "message":["content":[["type":"text","text":"You've hit your 5-hour limit · resets 2:10am (America/Los_Angeles)"]]]])
check(stopped.session.limited == true && stopped.session.phase == .failed && stopped.session.limitReset == west.date(from:DateComponents(year:2026,month:12,day:23,hour:2,minute:10)),"Claude session stopped by its plan")
stopped.consume(["type":"user","message":["content":"continue"]])
check(stopped.session.limited == nil && stopped.session.phase == .working,"a new turn clears the stop")
var codexStop = Transcript(session:Session(agent:.codex))
codexStop.consume(["type":"event_msg","payload":["type":"task_complete","error":["message":"You’ve hit your usage limit.","codex_error_info":"usage_limit_exceeded"]]])
check(codexStop.session.limited == true && codexStop.session.last.contains("usage limit"),"Codex session stopped by its plan")

check(LimitWatch.levels(typed:"90, 75%") == [75,90] && LimitWatch.levels(typed:"") == nil && LimitWatch.levels(typed:"75, x") == nil && LimitWatch.levels(typed:"0") == nil,"typed alert levels")
func window(_ used:Double,_ hours:Double) -> PlanReport { PlanReport(agent:.claude,plan:"Pro",windows:[PlanWindow(label:"5-hour",minutes:300,used:used,reset:clock.addingTimeInterval(hours*3600))]) }
var step = LimitWatch.check(window(74,3),levels:[75,90],marks:[:],now:clock)
check(step.alerts.isEmpty && step.marks.isEmpty,"no alert below the first level")
step = LimitWatch.check(window(76,3),levels:[75,90],marks:step.marks,now:clock)
check(step.alerts.map(\.title) == ["Claude 5-hour limit is at 76%"],"alert at the first level")
step = LimitWatch.check(window(88,3.01),levels:[75,90],marks:step.marks,now:clock)
check(step.alerts.isEmpty,"no repeat within a level")
step = LimitWatch.check(window(97,3),levels:[75,90],marks:step.marks,now:clock)
check(step.alerts.count == 1 && step.marks.values.first?.level == 90,"one alert at the second level")
check(LimitWatch.check(window(97,3),levels:[75,90],marks:step.marks,now:clock.addingTimeInterval(4*3600)).alerts.map(\.title) == ["Claude 5-hour limit has reset"],"alert when the time passes")
let renewed = LimitWatch.check(window(2,8),levels:[75,90],marks:step.marks,now:clock.addingTimeInterval(60))
check(renewed.alerts.map(\.title) == ["Claude 5-hour limit has reset"] && renewed.marks.isEmpty,"alert when the provider resets early")

LocalStateFile().save()
let relay = Store()
let soon = Date(timeIntervalSinceNow:3600)
var capSession = Session(id:"cap",agent:.claude,folder:"/Projects/Cap",title:"t",last:"You've hit your limit",phase:.failed)
capSession.limited = true;capSession.limitReset = soon
relay.sessions = [capSession]
check(NextSteps(store:relay).steps.first?.target == .resume("cap"),"Next offers to continue a stopped session")
relay.continueStopped()
check(relay.local.queue.isEmpty,"nothing continues by itself until the setting is on")
relay.autoContinue = true
check(relay.local.queue.count == 1 && relay.local.queue[0].resume == true && abs(relay.local.queue[0].at!.timeIntervalSince(soon)-60) < 1,"continue one minute after the reset")
relay.local.queue = []
relay.continueStopped()
check(relay.local.queue.isEmpty,"a cancelled continuation stays cancelled")
relay.autoContinue = false
relay.local.plans = ["claude":PlanReport(agent:.claude,plan:"Pro",windows:[PlanWindow(label:"Week",minutes:10080,used:100,reset:soon.addingTimeInterval(86400))])]
check(relay.opens(capSession) == soon.addingTimeInterval(86400),"a used-up weekly limit delays the continuation")
relay.local.queue = [Turn(session:capSession,text:"Continue",at:Date(timeIntervalSinceNow:-5),resume:true)]
relay.drain()
check(relay.local.queue.count == 1 && relay.local.queue[0].at! > soon,"a due message waits for the weekly limit")

// The live reset can't be undone, so a stand-in CLI answers here.
func standIn(_ name:String,_ answer:String) throws -> String {
    let url = dir.appendingPathComponent(name)
    try Data("#!/bin/sh\ncat > '\(dir.path)/\(name).in' &\necho '{\"id\":1,\"result\":{}}'\necho '\(answer)'\nsleep 1\n".utf8).write(to:url)
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
    return url.path
}
check(PlanReader.redeem(binary:try standIn("spent",#"{"id":2,"result":{"outcome":"reset"}}"#),key:"key-1",seconds:5) == .success(.reset),"redeem a free reset")
check(PlanReader.redeem(binary:try standIn("none",#"{"id":2,"result":{"outcome":"noCredit"}}"#),key:"key-2",seconds:5) == .success(.noCredit),"no reset left")
if case .failure(let failure) = PlanReader.redeem(binary:try standIn("bad",#"{"id":2,"error":{"message":"offline"}}"#),key:"key-3",seconds:5) {check(failure.message.contains("offline"),"a failed reset shows why")} else {check(false,"a failed reset shows why")}

// Windows
let terminal = AgentWindow.Host(bundle:"com.apple.Terminal",url:URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app"))
let thread = Session(id:"019B0000-0000-7000-8000-000000000001",agent:.codex,folder:"/Projects/Orchard")
check(AgentWindow.target(for:thread,host:terminal,tty:"/dev/ttys004") == .terminal(bundle:"com.apple.Terminal",app:terminal.url,tty:"/dev/ttys004"),"a terminal session selects its tab")
check(AgentWindow.target(for:thread,host:.init(bundle:"com.openai.codex",url:terminal.url),tty:nil) == .link(URL(string:"codex://threads/019b0000-0000-7000-8000-000000000001")!),"a Codex app session opens its thread")
check(AgentWindow.target(for:thread,host:.init(bundle:"dev.zed.Zed",url:terminal.url),tty:"/dev/ttys004") == .editor(app:terminal.url,folder:"/Projects/Orchard"),"an editor session opens its folder window")
check(AgentWindow.codexLink("../../x?y") == nil,"only a thread ID becomes a link")
let me = RunningProcess(getpid())
check(RunningProcess.parent(getpid()) == getppid() && RunningProcess(1) == nil && RunningProcess.parent(1) == 0 && RunningProcess.parent(0) == nil,"the way up to a terminal passes processes of other users")
check(me?.parent == getppid() && RunningProcess.all().contains(getpid()) && RunningProcess.folder(getpid()) == URL(fileURLWithPath:FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path,"process parent and folder")
check(AgentWindow.codexResumes(["codex","codex","resume","t1"],"t1") && !AgentWindow.codexResumes(["codex","codex","resume","t2"],"t1") && !AgentWindow.codexResumes(["vim","t1"],"t1") &&
      AgentWindow.codexDaemon("/u/.codex/packages/app-server-daemon/releases/1/bin/codex") && !AgentWindow.codexDaemon("/opt/homebrew/bin/codex"),"a Codex chat belongs to the window that shows it, not to Codex's background service")
let helper = Process()
let bench = dir.appendingPathComponent("bench");try FileManager.default.createDirectory(at:bench,withIntermediateDirectories:true)
try Data("sleep 20\n".utf8).write(to:bench.appendingPathComponent("gemini"))
helper.executableURL = URL(fileURLWithPath:"/bin/sh");helper.arguments = [bench.path+"/gemini"];helper.currentDirectoryURL = bench
try helper.run()
usleep(200_000)
check(AgentWindow.processes(Session(agent:.gemini,folder:bench.path)) == [helper.processIdentifier] && AgentWindow.processes(Session(agent:.qwen,folder:bench.path)).isEmpty,"find an agent by its folder and name")
let records = dir.appendingPathComponent(".claude/sessions");try FileManager.default.createDirectory(at:records,withIntermediateDirectories:true)
try JSONSerialization.data(withJSONObject:["pid":Int(helper.processIdentifier),"sessionId":"s1"]).write(to:records.appendingPathComponent("1.json"))
check(AgentWindow.claudeProcess("s1",base:dir.path) == nil,"a reused process number is not trusted")
helper.terminate()
for bundle in AgentWindow.terminals {
    let out = dir.appendingPathComponent("tab.scpt").path
    if bundle == "com.apple.Terminal" {check(Command.run("/usr/bin/osacompile",["-o",out,"-e",AgentWindow.script(bundle)],seconds:20,limit:1000)?.status == 0,"tab script compiles")}
}
if CommandLine.arguments.contains("--windows") {
    for session in History().poll().filter({ $0.time.timeIntervalSinceNow > -86400 && $0.parent.isEmpty }).prefix(12) {
        let begun = Date(), target = AgentWindow.find(session)
        let kind:String
        switch target {
        case .link:kind = "link";case .terminal(let b,_,_):kind = "tab in "+b;case .editor(let a,_):kind = "folder in "+a.lastPathComponent
        case .app(let a):kind = "app "+a.lastPathComponent;case .tmux:kind = "tmux pane";case nil:kind = "none"
        }
        print("Window",session.agent.rawValue,kind,String(format:"%.0f ms",Date().timeIntervalSince(begun)*1000))
    }
}

// The strip grows by the same amount on both sides of the camera.
for (w,h,cut,inset) in [(1512,982,185,32),(1728,1117,185,32),(1280,800,160,27),(1920,1080,0,0)] {
    let slim = NotchLayout.fixture(CGFloat(w),CGFloat(h),CGFloat(cut),CGFloat(inset),expanded:false)
    let wide = NotchLayout.fixture(CGFloat(w),CGFloat(h),CGFloat(cut),CGFloat(inset),expanded:false,wide:true)
    let open = NotchLayout.fixture(CGFloat(w),CGFloat(h),CGFloat(cut),CGFloat(inset),expanded:true,wide:true)
    let peek = PeekLayout(wide).frame
    check(wide.frame.width >= slim.frame.width+27 && abs(wide.frame.midX-slim.frame.midX) < 0.6 && peek.insetBy(dx:-0.6,dy:-0.6).contains(wide.frame) && open.frame.insetBy(dx:-0.6,dy:-0.6).contains(peek),"usage strip \(w)")
}
