import SwiftUI

private func sh(_ folder:String,_ arguments:String...) -> Bool {
    Command.run(GitReader.binary!,["-C",folder,"-c","user.name=T","-c","user.email=t@localhost","-c","commit.gpgsign=false"]+arguments,errors:true,seconds:20,limit:1_000_000)?.status == 0
}
private func wait(_ done:()->Bool) -> Bool {
    let end = Date(timeIntervalSinceNow:15)
    while !done() && Date() < end {RunLoop.current.run(until:Date(timeIntervalSinceNow:0.02))}
    return done()
}

func testBatchSix() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-six-"+UUID().uuidString)
    try files.createDirectory(at:top,withIntermediateDirectories:true)
    defer {try? files.removeItem(at:top)}

    // Activity
    func write(_ url:URL,_ events:[JSON]) throws {
        try files.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try events.map { String(decoding:try JSONSerialization.data(withJSONObject:$0),as:UTF8.self) }.joined(separator:"\n").appending("\n").write(to:url,atomically:true,encoding:.utf8)
    }
    func at(_ second:Int) -> String { String(format:"2026-12-22T10:00:%02d.000Z",second) }
    let base = top.appendingPathComponent("home"), log = base.appendingPathComponent(".claude/projects/-x/main.jsonl")
    func claude(_ second:Int,_ type:String,_ content:Any) -> JSON { ["type":type,"timestamp":at(second),"sessionId":"main","cwd":"/x","message":["role":type,"content":content] as JSON] }
    try write(log,[claude(0,"user","Fix the bug"),claude(1,"assistant",[["type":"text","text":"Looking."],["type":"tool_use","id":"a","name":"Bash","input":["command":"npm test\n","description":"Run the tests"]]]),
                   claude(9,"user",[["type":"tool_result","tool_use_id":"a","is_error":true,"content":"no"]]),
                   claude(10,"assistant",[["type":"tool_use","id":"b","name":"Edit","input":["file_path":"/x/a.swift","old_string":"1\n2","new_string":"1\n3\n4"]],["type":"tool_use","id":"c","name":"Agent","input":["description":"Look around","prompt":"Please look"]],["type":"tool_use","id":"d","name":"mcp__my_server__get_it","input":["q":1]]]),
                   claude(20,"user","<system-reminder>hidden</system-reminder>")])
    let help = log.deletingPathExtension().appendingPathComponent("subagents/agent-1.jsonl")
    try write(help,[claude(12,"assistant",[["type":"tool_use","id":"e","name":"Grep","input":["pattern":"foo"]]])])
    try #"{"description":"Look around","agentType":"Explore"}"#.write(to:help.deletingPathExtension().appendingPathExtension("meta.json"),atomically:true,encoding:.utf8)
    let history = History(base:base.path)
    _ = history.poll()
    let trail = history.trail("main",.claude)
    check(trail?.1.map(\.1) == ["Look around"] && history.trail("other",.claude) == nil,"find a session's log and its helpers")
    let line = trail.map { Timeline.read(.claude,$0.0,helpers:$0.1) } ?? Timeline()
    check(line.steps.map(\.kind) == [.message,.reply,.command,.edit,.helper,.tool,.search] && line.steps.map(\.id) == Array(0..<7),"list every step in order, without hidden text")
    if line.steps.count == 7 {
        check(line.steps[2].title == "Run the tests" && line.steps[2].detail == "npm test\n" && line.steps[2].failed && line.steps[2].seconds == 8,"say what a command was, how long it took and that it failed")
        check(line.steps[3].path == "/x/a.swift" && line.steps[3].added == 2 && line.steps[3].removed == 1 && line.steps[5].title == "my server: get it" && line.steps[6].helper == "Look around","name files, tools and the helper")
    }
    func codex(_ second:Int,_ type:String,_ payload:JSON) -> JSON { ["type":type,"timestamp":at(second),"payload":payload] }
    let new = top.appendingPathComponent("new.jsonl")
    try write(new,[codex(0,"response_item",["type":"message","role":"user","content":[["type":"input_text","text":"Hi"]]]),
                   codex(0,"event_msg",["type":"item_completed","item":["type":"UserMessage","content":[["type":"text","text":"Hi"]]]]),
                   codex(1,"response_item",["type":"custom_tool_call","name":"exec","input":"tools.run()","call_id":"1"]),
                   codex(3,"event_msg",["type":"item_completed","started_at_ms":1782000000000,"item":["type":"CommandExecution","command":["/bin/zsh","-lc","ls -la"],"exit_code":2,"duration":["secs":1,"nanos":500000000]]]),
                   codex(4,"event_msg",["type":"item_completed","item":["type":"FileChange","status":"completed","changes":["/x/b":["type":"add","content":"1\n2"],"/x/c":["type":"update","unified_diff":"@@ -1 +1 @@\n-a\n+b\n"]]]])])
    let itemized = Timeline.read(.codex,new).steps
    check(itemized.map(\.kind) == [.message,.command,.edit,.edit] && itemized[1].title == "ls -la" && itemized[1].failed && itemized[1].seconds == 1.5 && itemized[2].added == 2 && itemized[3].added == 1 && itemized[3].removed == 1,"read what newer Codex logs say each step did")
    let old = top.appendingPathComponent("old.jsonl")
    try write(old,[codex(0,"event_msg",["type":"user_message","message":"Go"]),codex(1,"response_item",["type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"make\"}","call_id":"1"]),
                   codex(5,"response_item",["type":"function_call_output","call_id":"1","output":"{\"output\":\"\",\"metadata\":{\"exit_code\":1}}"]),
                   codex(6,"response_item",["type":"custom_tool_call","name":"apply_patch","call_id":"2","input":"*** Begin Patch\n*** Update File: a.txt\n@@\n-x\n+y\n+z\n*** Add File: b.txt\n+1\n*** End Patch"]),codex(7,"event_msg",["type":"agent_message","message":"Done"])])
    let earlier = Timeline.read(.codex,old).steps
    check(earlier.map(\.kind) == [.message,.command,.edit,.edit,.reply] && earlier[1].title == "make" && earlier[1].seconds == 4 && earlier[1].failed && earlier[2].path == "a.txt" && earlier[2].added == 2 && earlier[3].added == 1,"read older Codex logs from their calls")

    // Keep or undo each part
    let place = top.appendingPathComponent("repo"), path = place.path
    try files.createDirectory(at:place.appendingPathComponent("sub"),withIntermediateDirectories:true)
    func put(_ name:String,_ text:String) throws {try text.write(to:place.appendingPathComponent(name),atomically:true,encoding:.utf8)}
    func get(_ name:String) -> String? { try? String(contentsOf:place.appendingPathComponent(name),encoding:.utf8) }
    let numbers = (1...40).map(String.init)
    try put("a.txt",numbers.joined(separator:"\n"));try put("gone.sh","#!/bin/sh\n");try put("win.txt","1\r\n2\r\n3\r\n");try put("sub/c.txt","c\n")
    try files.setAttributes([.posixPermissions:0o755],ofItemAtPath:path+"/gone.sh")
    check(sh(path,"init","-q") && sh(path,"add","-A") && sh(path,"commit","-qm","one"),"prepare a project")
    var edited = numbers;edited[2] = "three";edited[39] = "forty";edited.insert("new",at:20)
    try put("a.txt",edited.joined(separator:"\n")+"\n");try put("fresh.txt","hello\n");try put("win.txt","1\r\n2\r\nx\r\n");try files.removeItem(atPath:path+"/gone.sh")
    try files.setAttributes([.posixPermissions:0o600],ofItemAtPath:path+"/a.txt")
    func blocks(_ name:String) -> [ChangeBlock] { (try? GitReader.read(path).get().files.first { $0.path == name }?.blocks) ?? [] }
    func undo(_ block:ChangeBlock) -> ChangeFailure? { Blocks.undo(block,in:path,since:nil,session:"s",agent:"Codex") }
    let parts = blocks("a.txt")
    check(parts.count == 3 && Set(parts.map(\.key)).count == 3,"split a file's changes into parts")
    check(parts.count == 3 && undo(parts[1]) == nil && get("a.txt") == edited.filter { $0 != "new" }.joined(separator:"\n")+"\n","undo one part and leave the others")
    check((try? files.attributesOfItem(atPath:path+"/a.txt")[.posixPermissions] as? Int) == 0o600,"keep the file's permissions")
    check(parts.count == 3 && undo(parts[1]) != nil && blocks("a.txt").map(\.key).contains(parts[0].key),"a part that is gone can't be undone twice")
    let end = blocks("a.txt").last
    check(end.flatMap(undo) == nil && get("a.txt")?.hasSuffix("\n39\n40") == true,"return a missing last line ending")
    if let first = blocks("a.txt").first {
        try put("a.txt",(get("a.txt") ?? "").replacingOccurrences(of:"three",with:"3!"))
        check(undo(first) != nil && get("a.txt")?.contains("3!") == true,"leave a file that changed after it was shown")
    }
    check(blocks("gone.sh").first.flatMap(undo) == nil && get("gone.sh") == "#!/bin/sh\n" && files.isExecutableFile(atPath:path+"/gone.sh"),"bring back a deleted file")
    check(blocks("win.txt").first.flatMap(undo) == nil && get("win.txt") == "1\r\n2\r\n3\r\n","keep Windows line endings")
    try files.removeItem(at:place.appendingPathComponent("sub"));try files.createDirectory(at:top.appendingPathComponent("outside"),withIntermediateDirectories:true)
    try files.createSymbolicLink(at:place.appendingPathComponent("sub"),withDestinationURL:top.appendingPathComponent("outside"))
    let refused = blocks("sub/c.txt").first.map { undo($0) != nil } == true
    check(try refused && files.contentsOfDirectory(atPath:top.path+"/outside").isEmpty,"never write through a link that leaves the project")
    check(RestorePoints.list(path).filter { $0.undo == true }.count >= 4,"save the project before each undo")
    check(Blocks.hunks(Data("@@ -1,2 +0,0 @@\n-a\n-b\n".utf8)) == [Blocks.Hunk(at:0,old:[Data("a\n".utf8),Data("b\n".utf8)],new:[])] && Blocks.reverse(Data(),Blocks.Hunk(at:3,old:[],new:[Data("x".utf8)])) == nil,"place a part that only removes lines")

    // Projects and spaces
    let shop = top.path+"/shop", blog = top.path+"/blog"
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.spaceID = nil
    func session(_ id:String,_ folder:String,_ agent:Agent,_ phase:Phase,_ minutes:Double) -> Session {
        var made = Session(id:id,agent:agent,folder:folder,title:id,phase:phase);made.time = Date(timeIntervalSinceNow:-60*minutes);return made
    }
    var child = session("child",shop,.claude,.finished,0);child.parent = "s1"
    store.sessions = [session("s1",shop,.claude,.finished,9),session("s2",shop,.codex,.finished,5),session("b1",blog,.codex,.working,1),child]
    store.local.workspaces = [Workspace(project:shop,source:shop,path:top.path+"/copy",folder:top.path+"/copy",branch:"quindeo/x",base:"0")]
    store.sessions.append(session("s3",top.path+"/copy",.claude,.finished,7))
    var spent = Cost();spent.input = 2
    store.usageRows = [UsageRow(day:Date(),agent:.claude,folder:top.path+"/copy",session:"s3",model:"x",usage:PromptUsage(input:1,cached:0,output:1),cost:spent)]
    let all = store.projects()
    check(all.map(\.name) == ["blog","shop"] && all.last?.sessions.map(\.id) == ["s2","s3","s1"] && all.last?.agents == [.codex,.claude] && all.first?.working == 1 && all.last?.cost == 2,"group sessions by project, with copies in their project and busy projects first")
    store.addSpace("  Work  ",with:shop);store.addSpace(" ")
    check(store.local.spaces?.map(\.name) == ["Work"] && store.space == nil,"make a space from a project without leaving the list")
    store.spaceID = store.local.spaces?.first?.id
    check(store.projects().map(\.name) == ["shop"] && store.sessions.filter(store.shows).map(\.id) == ["s1","s2","child","s3"],"a space shows only its projects")
    if let space = store.space {store.toggle(blog,in:space);store.toggle(shop,in:space)}
    check(store.projects().map(\.name) == ["blog"],"add and remove projects in a space")
    store.spaceID = nil;store.projectFilter = shop
    check(!store.shows(store.sessions[2]) && store.shows(store.sessions[0]),"open one project's sessions")
    store.navigate(.usage)
    check(store.projectFilter == nil,"another page forgets the open project")
    if let space = store.local.spaces?.first {store.spaceID = space.id;store.remove(space)}
    check(store.space == nil && store.spaceID == nil && store.projects().count == 2,"removing a space keeps its projects")

    // Both lists use the same rolling cutoff. Test the exact edge without sleeping.
    let reference = Date.now
    let archive = top.path+"/archive", waiting = top.path+"/waiting"
    store.sessions = [session("edge",shop,.codex,.finished,0),session("older",archive,.claude,.finished,0)]
    check(store.activityRange == .all,"sessions start without a time filter")
    for (range,days) in [(ActivityRange.day,1),(.threeDays,3),(.week,7),(.thirtyDays,30)] {
        store.activityRange = range
        let edge = reference.addingTimeInterval(-Double(days)*86400)
        store.sessions[0].time = edge
        store.sessions[1].time = edge.addingTimeInterval(-1)
        check(store.recentSessions(at:reference).map(\.id) == ["edge"] && store.projects(now:reference).map(\.folder) == [shop],"include the exact cutoff in both lists for "+range.title)
    }
    store.activityRange = .day
    store.local.spaces = [Space(name:"Archive",folders:[archive])]
    store.spaceID = store.local.spaces?.first?.id
    check(store.projects(now:reference).isEmpty,"a filtered space does not add inactive folders back")
    store.spaceID = nil
    store.requests = [Request(agent:.claude,folder:archive,name:"Review",details:"",sessionID:"older",decide:{ _,_ in })]
    store.local.queue = [Turn(session:store.sessions[0],text:"Check again",held:true)]
    store.local.tasks = [BoardTask(agent:.codex,folder:waiting,text:"New task")]
    store.sessions.append(session("running",blog,.codex,.working,0))
    let active = store.projects(now:reference)
    check(store.recentSessions(at:reference).map(\.id) == ["edge","older","running"],"retain pending follow-ups, approvals and live work")
    check(active.first?.waiting == 1 && active.first?.folder == archive && active.contains { $0.folder == waiting && $0.tasks == 1 },"keep approvals first and include projects with queued tasks")
    store.navigate(.usage)
    check(store.activityRange == .all && store.recentSessions(at:reference).count == 3,"reset last activity on page navigation")
}

/// A stand-in CLI that writes down its arguments and what it is sent, then answers each message with a script's lines.
func standIn(_ top:URL,_ name:String,_ body:String) throws -> String {
    let url = top.appendingPathComponent(name)
    try ("#!/bin/sh\nprintf '%s\\n' \"$*\" >> '\(top.path)/\(name).args'\n"+body).write(to:url,atomically:true,encoding:.utf8)
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:url.path)
    return url.path
}

func testChatOptions() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-options-"+UUID().uuidString).resolvingSymlinksInPath()
    defer {try? files.removeItem(at:top);Agent.standIns = [:]}
    let shop = top.path+"/shop"
    try files.createDirectory(atPath:shop,withIntermediateDirectories:true)
    func read(_ name:String) -> String { (try? String(contentsOfFile:top.path+"/"+name,encoding:.utf8)) ?? "" }

    let claude = ModelList.parse(.claude,["response":["models":[["value":"default","displayName":"Default","supportedEffortLevels":["low","max"]],["value":"opus","displayName":"Opus"],["value":"--evil"]]]])
    check(claude.map(\.id) == ["default","opus"] && claude[0].standard && claude[0].efforts == ["low","max"],"list Claude Code's models")
    let codex = ModelList.parse(.codex,["result":["data":[["model":"gpt-x","displayName":"X","isDefault":true,"supportedReasoningEfforts":[["reasoningEffort":"high"]]],["model":"old","hidden":true]]]])
    check(codex == [ModelChoice(id:"gpt-x",name:"X",efforts:["high"],standard:true)],"list Codex's models without hidden ones")
    check(ChatOptions.valid("opus[1m]") != nil && ChatOptions.valid("a b") == nil && ChatOptions.valid("-x") == nil && ChatOptions.valid("$(id)") == nil,"a model name can't add to the command")

    Agent.standIns[.claude] = try standIn(top,"claude","while read line; do printf '%s\\n' \"$line\" >> '\(top.path)/claude.in'\necho '{\"type\":\"result\",\"session_id\":\"c1\",\"result\":\"done\"}'; done\n")
    Agent.standIns[.codex] = try standIn(top,"codex","""
    while read line; do printf '%s\\n' "$line" >> '\(top.path)/codex.in'
    case "$line" in
    *'"id":1,'*|*'"id":1}'*) echo '{"id":1,"result":{}}';;
    *'"id":2,'*|*'"id":2}'*) echo '{"id":2,"result":{"thread":{"id":"t1"},"model":"m"}}';;
    *'"id":3,'*|*'"id":3}'*) echo '{"id":3,"result":{"turn":{"id":"u1"}}}'; echo '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}';;
    esac; done

    """)
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.trust(shop)
    store.startNew(.claude);store.folder = shop;store.separate = false;store.draft = "Hello"
    store.options = ChatOptions(model:"opus",effort:"high")
    store.send()
    check(wait {store.runs.isEmpty} && read("claude.args").contains("--model opus --effort high") && store.options(for:"c1") == ChatOptions(model:"opus",effort:"high"),"start a chat with its model and effort, and keep them with the session")
    store.selected = "c1";store.screen = .detail
    store.options.model = "haiku";store.draft = "More";store.send()
    check(wait {store.runs.isEmpty} && read("claude.args").split(separator:"\n").last.map { $0.contains("--resume c1 ") && $0.contains("--model haiku --effort high") } == true && store.usualOptions(.claude)?.model == "opus","change them for one session's next message")
    store.startNew(.codex);store.folder = shop;store.options = ChatOptions(model:"gpt-x",effort:"low");store.draft = "Hi";store.send()
    check(wait {store.runs.isEmpty} && read("codex.in").contains(#""model":"gpt-x""#) && read("codex.in").contains(#""effort":"low""#),"tell Codex too")
    store.local.options = nil;store.startNew(.codex);store.options = ChatOptions();store.draft = "Hi";store.send()
    check(wait {store.runs.isEmpty} && !(read("codex.in").split(separator:"\n").last?.contains("effort") ?? true) && store.options(for:"t1") == ChatOptions(),"without a choice the CLI's own settings apply")
}

func testChatWays() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-ways-"+UUID().uuidString).resolvingSymlinksInPath()
    defer {try? files.removeItem(at:top);Agent.standIns = [:]}
    func read(_ name:String) -> String { (try? String(contentsOfFile:top.path+"/"+name,encoding:.utf8)) ?? "" }
    func last(_ name:String) -> String { read(name).split(separator:"\n").last.map(String.init) ?? "" }
    let app = top.path+"/app", server = top.path+"/server", other = top.path+"/other"
    for folder in [app,server,other] {
        try files.createDirectory(atPath:folder,withIntermediateDirectories:true)
        try "one\n".write(toFile:folder+"/a.txt",atomically:true,encoding:.utf8)
        check(sh(folder,"init","-q") && sh(folder,"add","-A") && sh(folder,"commit","-qm","one"),"prepare "+URL(fileURLWithPath:folder).lastPathComponent)
    }
    // The stand-in answers a message, and "steer" waits for a second one first.
    let id = "id=$(printf '%s' \"$more\" | sed 's/.*\"uuid\":\"\\([^\"]*\\)\".*/\\1/')"
    Agent.standIns[.claude] = try standIn(top,"claude","""
    n=c1; case "$*" in *--fork-session*) n=c2;; esac
    done_="{\\"type\\":\\"result\\",\\"session_id\\":\\"$n\\",\\"result\\":\\"done\\"}"
    read line; printf '%s\\n' "$line" >> '\(top.path)/claude.in'
    echo '{"type":"system","subtype":"init","session_id":"'$n'"}'
    case "$line" in
    *during*) read more; \(id); echo '{"type":"user","isReplay":true,"uuid":"'$id'","session_id":"'$n'"}'; echo '{"type":"assistant","session_id":"'$n'","message":{"content":[{"type":"text","text":"both"}]}}'; echo "$done_";;
    *after*) read more; echo "$done_"; \(id); sleep 0.3; echo '{"type":"user","isReplay":true,"uuid":"'$id'","session_id":"'$n'"}'; echo "{\\"type\\":\\"result\\",\\"session_id\\":\\"$n\\",\\"result\\":\\"second\\"}";;
    *never*) read more; echo "$done_"; sleep 20;;
    *propose*) echo '{"type":"control_request","request_id":"p","request":{"subtype":"can_use_tool","tool_name":"ExitPlanMode","input":{"plan":"## Steps"}}}'; read more; printf '%s\\n' "$more" >> '\(top.path)/claude.in'; echo "$done_";;
    *) echo "$done_";;
    esac

    """)
    Agent.standIns[.codex] = try standIn(top,"codex","""
    while read line; do printf '%s\\n' "$line" >> '\(top.path)/codex.in'
    case "$line" in
    *'"method":"initialize"'*) echo '{"id":1,"result":{}}';;
    *stuck*) echo '{"id":2,"error":{"message":"thread stuck already has an active writer"}}';;
    *thread/resume*'busy'*|*'busy'*thread/resume*) if [ "$(grep -c thread/resume '\(top.path)/codex.in')" -lt 3 ]; then echo '{"id":2,"error":{"message":"thread busy already has an active writer"}}'; else echo '{"id":2,"result":{"thread":{"id":"busy"},"model":"m"}}'; fi;;
    *'"id":2,'*|*'"id":2}'*) echo '{"id":2,"result":{"thread":{"id":"t'$$'"},"model":"m"}}';;
    *'"id":3,'*|*'"id":3}'*) echo '{"method":"turn/started","params":{"turn":{"id":"u1"}}}'
       case "$line" in *wait*) ;; *) echo '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}';; esac;;
    *'"method":"turn/steer"'*) case "$line" in *late*) echo '{"id":'$(printf '%s' "$line" | sed 's/.*"id":\\([0-9]*\\).*/\\1/')',"error":{"message":"no active turn"}}';; *) echo '{"id":101,"result":{}}';; esac
       echo '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}';;
    esac; done

    """)
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.separate = false;store.restorePoints = true
    store.trust(app)

    store.restorePoints = false
    // A Codex that is still closing keeps its chat for a moment
    let closing = Session(id:"busy",agent:.codex,folder:app,title:"x",phase:.finished)
    store.launch(.codex,app,"next",nil,closing,foreground:false)
    check(wait {store.runs.isEmpty} && read("codex.in").components(separatedBy:"thread/resume").count == 4 && store.sessions.first { $0.id == "busy" }?.phase == .finished,"a follow-up waits until the last turn's Codex let go of the chat")
    Run.patience = 0.6;defer {Run.patience = 10}
    let stuck = Session(id:"stuck",agent:.codex,folder:app,title:"x",phase:.finished)
    store.launch(.codex,app,"keep this",nil,stuck,foreground:false)
    check(wait {store.runs.isEmpty} && store.local.queue.map(\.text) == ["keep this"] && store.local.queue[0].held && store.sessions.first { $0.id == "stuck" }?.last.contains("paused in the queue") == true,"a message for a chat Codex holds is kept, and explained")
    store.local.queue = []
    store.launch(.codex,app,"plan this",nil,stuck,foreground:false,options:ChatOptions(plan:true))
    check(wait {store.runs.isEmpty} && store.local.queue.isEmpty && store.sessions.first { $0.id == "stuck" }?.phase == .failed,"a plan is never sent later as an ordinary message")
    try files.removeItem(atPath:top.path+"/codex.in")

    store.restorePoints = true
    // Several folders
    store.startNew(.claude);store.folder = app;store.also = [server];store.draft = "Change both"
    store.send()
    check(store.runs.isEmpty && store.trustAsk?.folder == server,"ask before an agent may work in another folder")
    store.answerTrust(true)
    check(wait {store.runs.isEmpty && store.screen == .detail},"start after the answer")
    check(last("claude.args").contains("--add-dir "+server) && read("claude.in").contains("also covers these folders") && store.sessions.first { $0.id == "c1" }?.title == "Change both","tell the agent about the other folder, and keep the user's own words")
    check(store.options(for:"c1").also == [server] && RestorePoints.list(server).count == 1 && RestorePoints.list(app).count == 1,"remember the folders and save each of them first")
    var one = store.sessions.first { $0.id == "c1" }!
    check(store.launch(.claude,app,"x",nil,nil,foreground:false,options:ChatOptions(also:[other])) == nil,"no other way in skips the question")
    store.openChanges(one);one.folder = server
    store.changeComments["c1"] = [ChangeComment(path:"a.txt",line:1,code:"one",text:"Why?",folder:server)]
    store.sendComments(one)
    check(wait {store.runs.isEmpty} && last("claude.in").contains(server+#"/a.txt:1"#) && last("claude.args").contains("--resume c1") && store.sessions.first { $0.id == "c1" }?.folder == app,"a comment names its folder and goes to the same chat")
    var busy = one;busy.folder = app;busy.phase = .working;busy.time = Date()
    let watching = Store();watching.local = LocalStateFile();watching.sessions = [busy];watching.setOptions(ChatOptions(also:[server]),for:"c1")
    check(watching.working(in:server)?.id == "c1" && watching.working(in:other) == nil,"an agent blocks undo in every folder it works in")
    let both = Workspaces.create([app,server],name:"Pair",in:top.path+"/copies")
    check((try? both.get().map(\.workspace.branch)) == ["quindeo/pair","quindeo/pair"],"make a separate copy of each project")
    try files.createDirectory(atPath:top.path+"/plain",withIntermediateDirectories:true)
    if case .failure(let failure) = Workspaces.create([app,top.path+"/plain"],name:"Half",in:top.path+"/copies") {
        check(failure.message.hasPrefix("plain needs Git") && !files.fileExists(atPath:top.path+"/copies/app/half"),"make no copy when one of them can't have one")
    } else {check(false,"refuse a copy without Git")}

    // Messages during a turn
    func chat(_ agent:Agent,_ text:String) -> Run {
        store.startNew(agent);store.folder = app;store.draft = text;store.send()
        check(wait {store.steering(store.current) != nil && store.current?.id.hasPrefix(agent == .claude ? "c":"t") == true},"\(agent.short) can take a message while it works on "+text)
        return store.active!
    }
    var run = chat(.claude,"during")
    store.draft = "One more thing";store.steer()
    check(wait {store.runs.isEmpty} && run.session.last == "done" && store.local.queue.isEmpty && store.local.messages["c1"]?.contains("One more thing") == true,"the agent takes a message during its turn")
    run = chat(.claude,"after")
    store.draft = "Too late?";store.steer()
    check(wait {store.runs.isEmpty} && run.session.last == "second" && store.local.queue.isEmpty,"wait for the turn a late message starts")
    run = chat(.claude,"never")
    store.draft = "Lost?";store.steer()
    var back = ""
    run.bounced = { text,_ in back = text }
    check(wait {store.runs.isEmpty} && back == "Lost?","a message the agent never took comes back")
    run = chat(.codex,"wait")
    store.draft = "Codex too";store.steer()
    check(wait {store.runs.isEmpty} && read("codex.in").contains(#""expectedTurnId":"u1""#) && store.local.queue.isEmpty,"tell Codex which turn a message is for")
    run = chat(.codex,"wait")
    run.bounced = { text,_ in back = text }
    store.draft = "too late";store.steer()
    check(wait {store.runs.isEmpty} && back == "too late","a message Codex refuses comes back")

    // Plans
    store.startNew(.claude);store.folder = app;store.planFirst = true;store.draft = "propose";store.send()
    check(wait {!store.requests.isEmpty} && last("claude.args").contains("--permission-mode plan") && store.requests.first?.plan == "## Steps" && store.requests.first?.name == "Claude has a plan","show Claude's plan")
    if let ask = store.requests.first {ask.decide(false,["__denial":"Shorter"]);store.remove(ask.id)}
    check(wait {store.runs.isEmpty} && last("claude.in").contains("Shorter") && store.sessions.first { $0.id == "c1" }.map(store.planned) == true && !store.planFirst,"a refused plan changes nothing and can still be carried out")
    if let session = store.sessions.first(where:{ $0.id == "c1" }) {store.carryOut(session)}
    check(wait {store.runs.isEmpty} && last("claude.args").contains("--permission-mode default") && last("claude.in").contains("carry out the plan") && store.sessions.first { $0.id == "c1" }.map(store.planned) == false,"carry it out")
    store.startNew(.claude);store.folder = app;store.planFirst = true;store.draft = "propose";store.send()
    if wait({!store.requests.isEmpty}),let ask = store.requests.first {ask.decide(true,[:]);store.remove(ask.id)}
    check(wait {store.runs.isEmpty} && last("claude.in").contains(#""behavior":"allow""#) && store.sessions.first { $0.id == "c1" }.map(store.planned) == false,"an agreed plan is no longer only a plan")
    store.startNew(.codex);store.folder = app;store.also = [server];store.planFirst = true;store.draft = "Think";store.send()
    check(wait {store.runs.isEmpty} && read("codex.in").contains(#""sandbox":"read-only""#) && store.current.map(store.planned) == true && !read("codex.in").contains("writable_roots"),"Codex plans in its read-only sandbox")
    if let session = store.current {store.carryOut(session)}
    check(wait {store.runs.isEmpty} && read("codex.in").contains(#""sandbox_workspace_write.writable_roots":["\#(server)"]"#),"then it may write in every folder")

    // Forks
    let source = store.sessions.first { $0.id == "c1" }!
    var step = TimelineStep(kind:.reply,title:"An earlier reply");step.mark = "0c1d"
    store.fork(source,at:step)
    check(store.fork?.mark == "0c1d" && store.folder == app && store.agent == .claude && store.screen == .composer,"start a fork from a reply")
    store.draft = "Another way";store.send()
    check(wait {store.runs.isEmpty} && last("claude.args").contains("--resume c1 --fork-session --resume-session-at 0c1d") && store.current?.id == "c2" && store.sessions.contains { $0.id == "c1" } && store.fork == nil,"the fork is a second chat")
    store.startNew(.codex);store.folder = app;store.draft = "Hi";store.send();_ = wait {store.runs.isEmpty}
    store.fork(store.current!);store.draft = "Again";store.send()
    check(wait {store.runs.isEmpty} && read("codex.in").contains(#""method":"thread/fork""#) && !read("codex.in").contains("lastTurnId"),"Codex forks the whole chat")
    var evil = source;evil.id = "-x"
    store.fork = Fork(session:evil);store.folder = app;store.agent = .claude;store.screen = .composer;store.draft = "x";store.send()
    check(wait {store.runs.isEmpty} && store.current?.phase == .failed,"refuse an id that looks like an option")
    check(RichText.read("# A\n\nText\nmore\n- one\n  - two\n1. x\n```sh\nls\n```\n---\n> q") == [.heading("A",1),.text("Text\nmore"),.item("•","one",0),.item("•","two",1),.item("1.","x",0),.code("ls"),.rule,.quote("q")],"lay out an agent's text")
}

func testChatTools() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-tools-"+UUID().uuidString).resolvingSymlinksInPath()
    defer {try? files.removeItem(at:top);Agent.standIns = [:]}
    let app = top.path+"/app"
    try files.createDirectory(atPath:app,withIntermediateDirectories:true)
    try "one\n".write(toFile:app+"/a.txt",atomically:true,encoding:.utf8)
    check(sh(app,"init","-q") && sh(app,"add","-A") && sh(app,"commit","-qm","one"),"prepare a project for the chat tools")
    func answer(_ id:String) -> String {"read line\necho two >> a.txt\necho '{\"type\":\"result\",\"session_id\":\"'\(id)'\",\"result\":\"done\"}'\n"}
    Agent.standIns[.claude] = try standIn(top,"claude",answer("c$$"))
    Agent.standIns[.codex] = try standIn(top,"codex","""
    while read line; do case "$line" in
    *'"method":"initialize"'*) echo '{"id":1,"result":{}}';;
    *'"id":2,'*|*'"id":2}'*) echo two >> a.txt; echo '{"id":2,"result":{"thread":{"id":"t'$$'"},"model":"m"}}';;
    *'"id":3,'*|*'"id":3}'*) echo '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}';;
    esac; done

    """)
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.separate = false;store.spaceID = nil;store.trust(app)

    // Names and pins
    var a = Session(id:"a",agent:.claude,folder:app,title:"First",phase:.finished), b = Session(id:"b",agent:.codex,folder:app,title:"Second",phase:.finished)
    a.time = Date(timeIntervalSinceNow:-90);b.time = Date(timeIntervalSinceNow:-30)
    store.sessions = [b,a]
    store.rename(a,"  Checkout\n");store.pin(a)
    check(store.name(a) == "Checkout" && store.pinnedFirst(store.sessions).map(\.id) == ["a","b"] && store.keptSessions.contains("a"),"name a session and keep it at the top, safe from cleanup")
    store.move("a",to:Session(id:"a2",agent:.claude,folder:app))
    check(store.local.names == ["a2":"Checkout"] && store.local.pins == ["a2"],"a new ID keeps the name and pin")
    store.rename(Session(id:"a2",agent:.claude)," ");store.pin(Session(id:"a2",agent:.claude))
    check(store.local.names?.isEmpty == true && store.local.pins?.isEmpty == true,"take a name and pin back")

    try testSessionNotes()

    // Saved messages
    store.savePrompt("Review this\nin detail");store.savePrompt("Review this\nin detail ");store.savePrompt(" ")
    check(store.local.prompts?.map(\.name) == ["Review this"],"save a message once")
    store.draft = "";store.insert("Hello");store.insert("there");store.insert("x\ny")
    check(store.draft == "Hello there\n\nx\ny","add a saved message to the draft")
    store.local.messages["b"] = ["Older one","reply","Newer one","reply"]
    check(store.recentMessages == ["Second","Newer one","Older one","First"],"list recent messages, newest first")

    // Conversation and export
    store.local.messages["b"] = ["Q1","A1","Q2","A2"]
    check(store.keptMessages(b).map(\.detail) == ["Q1","A1","Q2","A2"],"show what Quindeo kept when there is no log")
    var steps = [TimelineStep(kind:.message,title:"Fix",detail:"Fix it"),TimelineStep(kind:.command,title:"npm test",detail:"npm test"),TimelineStep(kind:.edit,title:"a.swift"),TimelineStep(kind:.reply,title:"Done",detail:"**Done**"),TimelineStep(kind:.reply,title:"x",detail:"helper text",helper:"Look")]
    steps[1].failed = true;steps[2].path = "a.swift";steps[2].added = 3
    let short = SavedChat.markdown(b,name:"My chat",steps:steps,all:false), long = SavedChat.markdown(b,name:nil,steps:steps,all:true)
    check(short.hasPrefix("# My chat\n") && short.contains("## You\n\nFix it") && short.contains("## Codex\n\n**Done**") && !short.contains("npm test") && !short.contains("helper"),"save a conversation as Markdown")
    check(long.hasPrefix("# Second\n") && long.contains("- Command: `npm test`, failed\n- Edit: `a.swift` (+3 −0)") && long.contains("- Look: Reply: `x`"),"save every step when asked")
    check(SavedChat.filename("a/b:c\nd.") == "a-b-c-d.md","make a safe file name")

    // A fresh start
    let fresh = Handoff.brief(b,earlier:["Q1","A1"],files:[],fresh:true)
    check(fresh.hasPrefix("Continue this task.") && fresh.contains("Q1") && fresh.contains("Second") && !fresh.contains("Take over"),"a fresh chat gets a summary of the old one")

    // Several agents
    Workspaces.place = top.path+"/copies"
    defer {Workspaces.place = nil}
    store.sessions = [];store.startNew(.claude);store.folder = app;store.rivals = [.claude]
    store.toggleRival(.codex);store.toggleRival(.claude)
    check(store.rivals == [.codex] && store.agent == .codex,"the chat follows the chosen agents")
    store.toggleRival(.claude);store.draft = "Add two";store.send()
    check(wait {store.screen == .contest && store.runs.isEmpty && store.contest?.entries.count == 2},"give one task to two agents")
    let entries = store.contest.map { made in made.entries.compactMap { id in store.sessions.first { $0.id == id } } } ?? []
    check(entries.count == 2 && Set(entries.map(\.agent)) == [.claude,.codex] && Set(entries.map(\.folder)).count == 2 && entries.allSatisfy { store.workspace(for:$0.folder) != nil && store.contest(of:$0) != nil },"each agent has its own copy and stays in the comparison")
    check((try? String(contentsOfFile:app+"/a.txt",encoding:.utf8)) == "one\n" && entries.allSatisfy { (try? String(contentsOfFile:$0.folder+"/a.txt",encoding:.utf8)) == "one\ntwo\n" },"the project itself stays as it was")
    let plain = top.path+"/plain"
    try files.createDirectory(atPath:plain,withIntermediateDirectories:true);store.trust(plain)
    store.startNew(.claude);store.folder = plain;store.rivals = [.claude,.codex];store.draft = "x";store.send()
    check(wait {!store.preparing} && store.notice.contains("needs a Git project") && store.local.contests?.count == 1,"say why no agent could start")
}

func testHelpers() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-helpers-"+UUID().uuidString).resolvingSymlinksInPath()
    defer {try? files.removeItem(at:top);Agent.standIns = [:];Workspaces.place = nil}
    func read(_ name:String) -> String { (try? String(contentsOfFile:top.path+"/"+name,encoding:.utf8)) ?? "" }
    let app = top.path+"/app"
    try files.createDirectory(atPath:app+"/Sources/My View",withIntermediateDirectories:true)
    for name in ["a.txt","Sources/Store.swift","Sources/StoreTests.swift","Sources/My View/Row.swift",".gitignore","ignored.log"] {try (name == ".gitignore" ? "*.log\n":"one\n").write(toFile:app+"/"+name,atomically:true,encoding:.utf8)}
    check(sh(app,"init","-q") && sh(app,"config","user.email","t@localhost") && sh(app,"config","user.name","Me") && sh(app,"add","-A") && sh(app,"commit","-qm","Add the first files"),"prepare a project for the helpers")
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.spaceID = nil;store.trust(app)
    defer {store.keepAwake = false;store.awake.set(false)}

    // Files and skills
    check(Mention.at("look at @Sto") == .file("Sto") && Mention.at("@") == .file("") && Mention.at("a@b") == nil && Mention.at("done ") == nil && Mention.at("/rev") == .skill("rev") && Mention.at("see /rev") == nil && Mention.at("/usr/bin") == nil,"notice a file or skill being typed")
    let all = Mention.files(app)
    check(all.count == 5 && !all.contains("ignored.log"),"list project files without ignored ones")
    check(Mention.rank(all,"store") == ["Sources/Store.swift","Sources/StoreTests.swift"] && Mention.rank(all,"row.swift") == ["Sources/My View/Row.swift"] && Mention.rank(all,"zz").isEmpty,"put the closest file first")
    try files.createDirectory(atPath:top.path+"/plain/node_modules",withIntermediateDirectories:true)
    try "x".write(toFile:top.path+"/plain/node_modules/x.js",atomically:true,encoding:.utf8);try "x".write(toFile:top.path+"/plain/y.js",atomically:true,encoding:.utf8)
    check(Mention.files(top.path+"/plain") == ["y.js"],"list files without Git")
    store.startNew(.claude);store.folder = app;store.draft = "look at @Sto"
    store.complete(Suggestion(title:"",text:Mention.reference("Sources/My View/Row.swift",.claude)))
    check(store.draft == "look at @\"Sources/My View/Row.swift\" " && Mention.reference("a.txt",.codex) == "a.txt","write a file name the agent can open")
    store.draft = ""
    let picture = URL(fileURLWithPath:top.path+"/shot.png")
    check(store.drop([picture,URL(fileURLWithPath:app+"/a.txt"),URL(fileURLWithPath:top.path+"/plain/y.js")]) && store.attachment == picture && store.draft.contains("@a.txt") && store.draft.contains("@"+top.path+"/plain/y.js"),"drop a picture and two files")
    let home = top.path+"/home"
    try files.createDirectory(atPath:home+"/.claude/skills/review",withIntermediateDirectories:true)
    try files.createDirectory(atPath:home+"/.claude/commands",withIntermediateDirectories:true)
    try "---\nname: review\ndescription: \"Check a change\"\n---\nx".write(toFile:home+"/.claude/skills/review/SKILL.md",atomically:true,encoding:.utf8)
    try "Do it".write(toFile:home+"/.claude/commands/deploy.md",atomically:true,encoding:.utf8)
    let skills = Mention.skills(.claude,[AgentSetup(home:home,project:nil)])
    check(skills.map(\.text) == ["/deploy","/review"] && skills.last?.note == "Check a change" && Mention.skills(.codex,[AgentSetup(home:home,project:nil)]).isEmpty && Mention.rank(skills,"change").map(\.title) == ["review"],"list skills and commands with what they do")
    store.goHome()

    // Setup for copies
    Workspaces.place = top.path+"/copies"
    check(CopySetup.port([]) == 4100 && CopySetup.port([4100,4110]) == 4120 && CopySetup.port(Set(stride(from:4100,through:4990,by:10))) == nil,"give each copy its own ports")
    try "{}".write(toFile:app+"/package-lock.json",atomically:true,encoding:.utf8)
    check(CopySetup.suggestions(app) == ["npm ci"],"suggest a setup command")
    Agent.standIns[.claude] = try standIn(top,"claude","read line\necho \"$QUINDEO_PORT $QUINDEO_PROJECT $(cat ready 2>/dev/null)\" >> '\(top.path)/env'\necho '{\"type\":\"result\",\"session_id\":\"h'$$'\",\"result\":\"done\"}'\n")
    store.setSetup(" echo ok-$QUINDEO_PORT > ready ",for:app);store.separate = true
    func start(_ text:String) {store.startNew(.claude);store.folder = app;store.draft = text;store.send()}
    start("One");check(wait {!store.preparing && store.runs.isEmpty && !read("env").isEmpty},"start after the setup")
    check(read("env") == "4100 \(app) ok-4100\n","the setup ran first, and the agent knows its port")
    check(store.workspace(for:store.current?.folder ?? "").flatMap { store.setup(for:$0.folder) } == "echo ok-$QUINDEO_PORT > ready","a copy uses its project's setup")
    store.setSetup("echo broken; exit 3",for:app);start("Two")
    check(wait {!store.preparing && store.runs.isEmpty && read("env").contains("4110")} && store.local.cards.contains { $0.title.hasPrefix("Setup failed") && $0.message.contains("broken") } && store.notice.contains("started anyway"),"report a failed setup and start anyway")
    store.setSetup("",for:app)
    check(store.local.setups?.isEmpty == true,"remove the setup")
    store.separate = false

    // Staying awake
    store.keepAwake = false
    check(!store.needsAwake,"let the Mac sleep unless asked")
    store.keepAwake = true
    check(!store.awake.on,"let it sleep when nothing runs")
    var busy = Session(id:"w",agent:.codex,folder:app,title:"Long job",phase:.working);busy.time = Date()
    store.external = ["w":busy];store.merge()
    check(store.awake.on,"stay awake while an agent works")
    busy.phase = .finished;store.external = ["w":busy];store.merge()
    check(!store.awake.on,"sleep again when it is done")

    // Recap
    let calendar = Calendar.current, noon = calendar.date(bySettingHour:12,minute:0,second:0,of:.now)!
    let yesterday = Recap.Span.yesterday.range(now:noon), today = Recap.Span.today.range(now:noon)
    check(yesterday.upperBound == today.lowerBound && calendar.isDate(yesterday.lowerBound,inSameDayAs:noon.addingTimeInterval(-86400)),"cut the days at midnight")
    var early = Session(id:"r1",agent:.claude,folder:app,title:"Fix it\nplease",phase:.finished), late = Session(id:"r2",agent:.codex,folder:app,title:"Old",phase:.finished)
    early.started = noon.addingTimeInterval(-600);early.time = noon.addingTimeInterval(-60);late.started = noon.addingTimeInterval(-90000);late.time = noon.addingTimeInterval(-88000)
    var tokens = PromptUsage.zero;tokens.input = 900;tokens.output = 100
    let cost = Cost(tokens,model:"claude-haiku-4-5")
    let used = UsageRow(day:calendar.startOfDay(for:noon),agent:.claude,folder:app,session:"r1",model:"m",usage:cost.usage,cost:cost)
    var recap = Recap.make(.today,sessions:[early,late],usage:[used],folder:{ $0 },name:{ _ in nil },now:noon)
    check(recap.rows.count == 1 && recap.rows[0].asked == ["Fix it"] && recap.rows[0].agents == [.claude] && recap.rows[0].tokens == 1000,"add up what happened today")
    check(Recap.make(.yesterday,sessions:[early,late],usage:[used],folder:{ $0 },name:{ _ in "Named" },now:noon).rows.first?.asked == ["Named"],"yesterday has its own work")
    recap.rows[0].commits = Recap.commits(app,Date(timeIntervalSinceNow:-3600)..<Date(timeIntervalSinceNow:60))
    check(recap.rows[0].commits == ["Add the first files"] && Recap.commits(app,Date(timeIntervalSinceNow:-9000)..<Date(timeIntervalSinceNow:-8000)).isEmpty,"list the user's own commits")
    check(recap.markdown("Today") == "## Today\n\n### app\n- Fix it\n\nCommits:\n- Add the first files\n","copy the recap as text")

    // Links
    func link(_ text:String) -> QuindeoLink? { URL(string:text).flatMap(QuindeoLink.init) }
    check(link("quindeo://new?agent=codex&folder=\(app)&text=Fix%20it") == .new(.codex,folder:app,text:"Fix it") && link("quindeo://usage") == .page(.usage) && link("quindeo://session/abc") == .session("abc"),"read a link")
    check(link("quindeo://new?folder=/no/such/place") == nil && link("quindeo://new?folder=\(app)/a.txt") == nil && link("quindeo://run?text=x") == nil && link("https://new?text=x") == nil && link("quindeo://new?folder=user@host:/x") == nil,"refuse a link to anything else")
    check(QuindeoLink.clean("a\u{202E}b\u{200B}c\u{1B}[0m\nd\u{E0041}") == "abc[0m\nd","show everything a link wrote")
    store.open(URL(string:"quindeo://new?agent=claude&folder=\(app)&text=Hello")!)
    check(store.screen == .composer && store.draft == "Hello" && store.linked == "Hello" && store.runs.isEmpty,"a link fills in a chat and sends nothing")
    store.open(URL(string:"quindeo://new?text=Other")!)
    check(store.draft == "Hello" && store.notice.contains("Send or clear"),"a link never replaces what is being written")
    store.goHome();check(store.linked == nil,"forget the link afterwards")

    // Settings file
    let before = store.settingsFile, delay = store.hoverDelay
    store.savePrompt("Mine");store.trust(app)
    let written = store.settingsFile.data
    check(SettingsFile.read(written) == store.settingsFile && !String(decoding:written,as:UTF8.self).contains(app),"save the settings without trusted folders")
    check(SettingsFile.read(Data("{\"a\":1}".utf8)) == nil && SettingsFile.read(Data("[]".utf8)) == nil,"refuse another file")
    var foreign = SettingsFile();foreign.hoverDelay = -5;foreign.taskLimit = 9999;foreign.bird = 400;foreign.alertLevels = [0,500];foreign.sounds = ["finished":"/tmp/x"]
    foreign.models = ["claude":ChatOptions(model:"--danger x",effort:"high",also:["/"],plan:true),"droid":ChatOptions(model:"x")];foreign.messages = [SavedPrompt(name:"n",text:"Theirs"),SavedPrompt(name:"m",text:"Mine")]
    let slots = store.taskLimit, bird = store.bird, trusted = store.local.trusted
    store.apply(foreign)
    check(store.hoverDelay == 0.1 && store.taskLimit == slots && store.bird == bird && store.sounds.isEmpty && store.alertLevels == before.alertLevels,"keep only values that make sense")
    check(store.local.defaults?["claude"] == ChatOptions(effort:"high") && store.local.defaults?["droid"] == nil && store.local.prompts?.map(\.text) == ["Mine","Theirs"] && store.local.trusted == trusted && store.local.rules.isEmpty,"a file can't give permission")
    store.apply(before,replace:true)
    check(store.hoverDelay == delay && store.local.prompts == nil,"undo a loaded file")

    // Connectors
    let listed = ConnectorHealth.claude("Checking MCP server health…\n\nplugin:a:docs: https://x.test/mcp (HTTP) - ✔ Connected\nlocal: npx - y - ✘ Failed to connect — ENOENT: not found\nmail: https://m.test - ! Needs authentication\nold: x - Not configured\n")
    check(listed == ["plugin:a:docs":.good(""),"local":.failed("ENOENT: not found"),"mail":.signIn,"old":.off],"read Claude Code's connector check")
    let codex: JSON = ["result":["data":[["name":"a","tools":["x":JSON()] as JSON,"authStatus":"unsupported"] as JSON,["name":"b","tools":JSON(),"authStatus":"notLoggedIn"] as JSON,["name":"c","tools":JSON(),"toolsError":"boom"] as JSON]] as JSON]
    check(ConnectorHealth.codex(codex) == ["a":.good("1 tool"),"b":.signIn,"c":.failed("boom")],"read Codex's connector check")

    // Companion
    store.sessions = [];store.local.cards = [];store.useCompanion = true
    check(store.mood() == .idle,"the companion waits")
    var failed = Session(id:"f",agent:.codex,folder:app,title:"x",phase:.failed);failed.time = Date();store.sessions = [failed]
    check(store.mood() == .failed && store.mood(now:Date(timeIntervalSinceNow:1200)) == .idle,"it shows a recent failure for a while")
    failed.limited = true;failed.limitReset = Date(timeIntervalSinceNow:3600);store.sessions = [failed]
    check(store.mood() == .resting,"it rests at a plan limit")
    var working = failed;working.phase = .working;working.limited = nil;working.activity = "Editing a.txt";store.sessions = [working]
    check(store.mood() == .working && store.moodText() == "Codex in app: Editing a.txt","it says what the agent does")
    store.useCompanion = false
}

func testForges() throws {
    let files = FileManager.default
    let top = files.temporaryDirectory.appendingPathComponent("quindeo-forges-"+UUID().uuidString).resolvingSymlinksInPath()
    let real = Forge.tools
    try files.createDirectory(at:top,withIntermediateDirectories:true)
    defer {try? files.removeItem(at:top);Forge.tools = real}
    func calls(_ name:String) -> String { (try? String(contentsOfFile:top.path+"/"+name+".args",encoding:.utf8)) ?? "" }
    // Remotes
    let lab = Forge(kind:.gitlab,host:"gitlab.com",path:"team/web/app")
    check(["https://gitlab.com/team/web/app.git","git@gitlab.com:team/web/app.git","ssh://git@gitlab.com:22/team/web/app","https://oauth2:x@gitlab.com/team/web/app/"].allSatisfy { Forge.read($0) == lab },"read a GitLab remote")
    check(Forge.read("https://gitlab.example.org:8443/a/b")?.host == "gitlab.example.org:8443" && Forge.read("git@github.com:me/app.git")?.kind == .github,"read a GitLab of one's own")
    let azure = Forge(kind:.azure,host:"dev.azure.com",path:"org/My Project/app")
    check(["https://org@dev.azure.com/org/My%20Project/_git/app","git@ssh.dev.azure.com:v3/org/My%20Project/app","https://org.visualstudio.com/DefaultCollection/My%20Project/_git/app"].allSatisfy { Forge.read($0) == azure },"read an Azure DevOps remote")
    check(["https://bitbucket.org/a/b","git@evil.com:a/b","https://gitlab.com/a","https://gitlab.com/../b","https://dev.azure.com/a/b/c","https://dev.azure.com/a/%2D%2Dx/_git/c","https://notgitlab.com/a/b","file:///tmp/x"].allSatisfy { Forge.read($0) == nil },"leave other remotes alone")
    let token = ["GITLAB_TOKEN":"x"]
    check(Forge.environment(.gitlab,"gitlab.com",token).isEmpty && Forge.environment(.gitlab,"gitlab.evil.test",token)["GITLAB_TOKEN"] == "" && Forge.environment(.gitlab,"gitlab.own.test",["GITLAB_HOST":"https://gitlab.own.test"]).isEmpty && Forge.environment(.gitlab,"gitlab.com",["GL_HOST":"gitlab.own.test"])["GITLAB_TOKEN"] == "","a token goes only to its own server")
    check(["/net/evil.test/x","//net/evil.test","/tmp/../net/evil.test","/Network/x"].allSatisfy { QuindeoLink(URL(string:"quindeo://new?folder="+$0)!) == nil },"a link can't name a network path")
    check(azure.web == "https://dev.azure.com/org/My%20Project/_git/app" && lab.project == "projects/team%2Fweb%2Fapp","name the project")
    check(["@/etc/passwd","x=@/etc/passwd"].map(Forge.safe) == [" @/etc/passwd","x= @/etc/passwd"] && Forge.safe("mail a@b =@c") == "mail a@b =@c","az never reads a file named in a message")

    // A project with a stand-in server
    func project(_ name:String,_ remote:String) throws -> String {
        let folder = top.path+"/"+name, store = top.path+"/"+name+".git"
        try files.createDirectory(atPath:folder,withIntermediateDirectories:true)
        try "one\n".write(toFile:folder+"/a.txt",atomically:true,encoding:.utf8)
        check(sh(folder,"init","-q","-b","main") && sh(folder,"add","-A") && sh(folder,"commit","-qm","one") && sh(folder,"init","-q","--bare",store) && sh(folder,"remote","add","origin",remote) && sh(folder,"config","url."+store+".insteadOf",remote) && sh(folder,"push","-q","-u","origin","main") && sh(folder,"config","user.email","t@localhost") && sh(folder,"config","user.name","T"),"prepare "+name)
        try "two\n".write(toFile:folder+"/a.txt",atomically:true,encoding:.utf8)
        return folder
    }
    let plan = Ship.Plan(branch:"quindeo/x",create:true,base:"main",files:["a.txt"],title:"@me fix",body:"Why",draft:true)
    Forge.tools[.gitlab] = try standIn(top,"glab","""
    case "$*" in
    *"POST"*) echo '{"iid":7,"web_url":"https://gitlab.com/team/web/app/-/merge_requests/7"}';;
    *"/merge_requests?"*) echo '[{"iid":3,"state":"merged"},{"iid":7,"state":"opened"}]';;
    *"/merge_requests/7/merge"*) case "$*" in *sha=abc*) echo '{}';; *) echo '{"message":"SHA does not match HEAD of source branch"}'; exit 1;; esac;;
    *"/merge_requests/7") echo '{"iid":7,"state":"opened","draft":true,"title":"Fix","web_url":"https://gitlab.com/team/web/app/-/merge_requests/7","target_branch":"main","sha":"abc","has_conflicts":false,"detailed_merge_status":"mergeable","head_pipeline":{"id":9,"status":"failed","web_url":"x"}}';;
    *"/pipelines/9/jobs"*) echo '[{"name":"test","status":"failed","allow_failure":false,"web_url":"https://gitlab.com/team/web/app/-/jobs/55"},{"name":"lint","status":"failed","allow_failure":true,"web_url":""},{"name":"build","status":"success","web_url":""},{"name":"deploy","status":"manual","web_url":""}]';;
    *"/jobs/55/trace") printf 'section_start:1:x\\nassert failed\\n';;
    *"/issues?"*) echo '[{"iid":4,"title":"Slow","description":"It is slow","web_url":"https://gitlab.com/team/web/app/-/issues/4","author":{"username":"sam"}},{"iid":5,"title":"No","web_url":"https://evil.test/5"}]';;
    *"mr update"*) echo ok;;
    *) echo '{"squash_option":"default_off"}';;
    esac

    """)
    let web = try project("web","https://gitlab.com/team/web/app.git")
    guard case .success(let state) = Ship.state(web) else {return check(false,"read the GitLab project")}
    check(state.forge == lab && state.repository == "team/web/app" && state.needsBranch,"know that it is on GitLab")
    let opened = Ship.publish(web,plan)
    check((try? opened.get()) == "https://gitlab.com/team/web/app/-/merge_requests/7" && calls("glab").contains("source_branch=quindeo/x") && calls("glab").contains("title=Draft: @me fix"),"open a draft merge request")
    guard let pull = Ship.pull(web) else {return check(false,"read the merge request")}
    check(pull.number == 7 && pull.open && pull.draft && pull.head == "abc" && pull.mergeable == "MERGEABLE" && pull.checks.map(\.bucket) == ["fail","skipping","pass","skipping"],"read its jobs, and forgive the optional one")
    check(Ship.message(web,pull).contains("assert failed") && !Ship.message(web,pull).contains("section_start"),"send the failed job's output")
    check(Ship.methods(web) == ["squash","merge"] && Ship.merge(web,pull,"squash") == nil && calls("glab").contains("squash=true"),"merge the commit on screen")
    var moved = pull;moved.head = "old"
    check(Ship.merge(web,moved,"merge")?.message.contains("SHA does not match") == true && Ship.merge(web,pull,"rebase") != nil && Ship.ready(web,pull) == nil,"never merge another commit")
    let issues = try Issues.project(web,search:"a b&c").get()
    check(issues.map(\.key) == ["4"] && issues[0].closing == "Closes #4" && issues[0].label == "#4" && calls("glab").contains("search=a%20b%26c"),"start from a GitLab issue")

    Forge.tools[.azure] = try standIn(top,"az","""
    H=$(cat '\(top.path)/head' 2>/dev/null || echo abc)
    R='{"pullRequestId":12,"status":"active","isDraft":false,"title":"Fix","targetRefName":"refs/heads/main","mergeStatus":"succeeded","lastMergeSourceCommit":{"commitId":"'$H'"}}'
    case "$*" in
    *"pr create"*|*"pr show"*|*"pr update"*) echo "$R";;
    *"pr list"*) echo "[$R]";;
    *"policy list"*) echo '[{"status":"running","configuration":{"isEnabled":true,"type":{"displayName":"Build"},"settings":{"displayName":"CI"}}},{"status":"queued","configuration":{"isEnabled":true,"type":{"displayName":"Minimum number of reviewers"}}}]';;
    esac

    """)
    let desk = try project("desk","https://org@dev.azure.com/org/My%20Project/_git/app")
    check((try? Ship.publish(desk,plan).get()) == "https://dev.azure.com/org/My%20Project/_git/app/pullrequest/12" && calls("az").contains("--title= @me fix") && calls("az").contains("--project My Project"),"open a pull request on Azure DevOps")
    guard let other = Ship.pull(desk) else {return check(false,"read the Azure pull request")}
    check(other.number == 12 && other.base == "main" && other.pending && other.checks.map(\.name) == ["CI"],"follow its build, not its reviewers")
    check(Ship.merge(desk,other,"merge") == nil && calls("az").contains("--status completed --squash false"),"complete it")
    try "def".write(toFile:top.path+"/head",atomically:true,encoding:.utf8)
    check(Ship.merge(desk,other,"merge")?.message.contains("changed since") == true,"look again before completing")

    var odd = plan;odd.branch = "a@b=@/etc/hosts"
    _ = azure.open(desk,odd);check(calls("az").contains("--source-branch=a@b=@/etc/hosts --target-branch=main"),"a branch name is one word with its option")
    odd.branch = "@/etc/hosts";if case .failure = azure.open(desk,odd) {} else {check(false,"az never reads a file named as a branch")}
    // Links in an agent's text
    let linked = RichText.inline("[a](https://a.test) and [Open the README](file:///tmp/x.command) or <quindeo://new?text=x>")
    check(linked.runs.allSatisfy { $0.link == nil } && String(linked.characters).contains("Open the README (file:///tmp/x.command)") && String(linked.characters).contains("a (https://a.test)"),"every link becomes text")
    let far = QuindeoLink.clean("Fix it"+String(repeating:"\n \u{3164}",count:200)+"\nrm all"+String(repeating:" ",count:300)+"now")
    check(far == "Fix it\n\nrm all now" && QuindeoLink.clean("a\n\n    b") == "a\n\n    b","a link can't push its text out of sight")

    // Several agents and a folder nobody trusted
    let store = Store();store.local = LocalStateFile();Workspaces.place = top.path+"/copies";defer {Workspaces.place = nil}
    try files.createDirectory(atPath:top.path+"/other",withIntermediateDirectories:true)
    check(sh(top.path+"/other","init","-q") && sh(top.path+"/other","commit","-q","--allow-empty","-m","x"),"another project")
    store.trust(web);store.folder = web;store.agent = .gemini;store.rivals = [.gemini,.claude];store.also = [top.path+"/other"];store.draft = "Do it";store.screen = .composer
    store.send();check(store.trustAsk?.folder == top.path+"/other" && !files.fileExists(atPath:top.path+"/copies"),"ask about each folder before several agents start")
    store.trustAsk = nil
    var refused = false;store.startSeparate(.claude,web,"x",nil,name:"x",options:ChatOptions(also:[top.path+"/other"])) { if case .failure = $0 {refused = true} }
    check(refused && !files.fileExists(atPath:top.path+"/copies"),"make no copy of a folder nobody trusted")

    // Pages keep to the panel
    let wideView = NSHostingView(rootView:Text(String(repeating:"wide",count:80)).fixedSize().fitted("Test").frame(width:300,height:40))
    wideView.frame = NSRect(x:0,y:0,width:300,height:40);wideView.layoutSubtreeIfNeeded()
    check(wideView.fittingSize.width == 300 && Fitted.wide["Test"] != nil,"a page can't widen the panel, and a test can tell");Fitted.wide = [:]
    check("billing-and-invoicing".shortened(9) == "bill…cing" && "short".shortened(9) == "short","shorten a menu's title")

    // Messages Quindeo wrote for after a limit
    let later = Store(), then = Date(timeIntervalSinceNow:-900);later.local = LocalStateFile()
    func chat(_ id:String,_ title:String,_ phase:Phase,_ time:Date,_ folder:String = "/Projects/app") -> Session {Session(id:id,agent:.claude,folder:folder,title:title,phase:phase,time:time)}
    let stopped = ["on","still","mine"].map { chat($0,"Fix the import "+$0,.failed,then) }
    later.sessions = [chat("on","Fix the import on",.finished,.now),stopped[1],chat("mine","Fix the import mine",.finished,.now),chat("t","Try",.finished,.now,"/private/tmp/try"),chat("f","Try",.failed,.now,"/private/tmp/try")]
    later.local.queue = [Turn(session:stopped[0],text:"Continue where you left off.",at:then,held:true,resume:true),Turn(session:stopped[1],text:"Continue where you left off.",at:then,held:true,resume:true),Turn(session:stopped[2],text:"my own words",held:true)]
    later.dropContinued()
    check(later.local.queue.map(\.session.id) == ["still","mine"],"drop a continue message once its chat went on, and never the user's own")
    let list = NextSteps(store:later).steps.filter { $0.kind == .paused || $0.kind == .reply }
    check(list.filter { $0.kind == .paused }.map(\.title) == ["Continue “Fix the import still”","Send or drop your paused message"] && list.contains { $0.detail.contains("“my own words” · for “Fix the import mine”") },"say which chat a paused message is for")
    check(!list.contains { $0.target == .session("t") } && NextSteps(store:later).finishedToday == 2,"a test in a temporary folder stays out of Next")
    check(NextSteps(store:later).steps.contains { $0.target == .session("f") },"a failure in a temporary folder still shows")
    check(later.chatName(chat("x","<cross message>",.finished,then)).isEmpty && later.chatName(chat("x","@/a/b.png look at this",.finished,then)) == "look at this","only name a chat after words a person wrote")
    later.local.queue = [Turn(session:stopped[0],text:"Continue, but skip the tests",at:then,held:true,resume:true)];later.dropContinued()
    check(later.local.queue.count == 1,"keep a continue message the user changed")
    later.local.queue = [Turn(session:stopped[1],text:Turn.goOn,at:Date(timeIntervalSinceNow:600),resume:true)]
    later.local.save();check(LocalStateFile.read().queue.map(\.held) == [true],"a message that waits for a reset is still held after a relaunch")

    // Undo behind a link
    let hooks = web+"/.git/hooks"
    try files.createDirectory(atPath:web+"/x",withIntermediateDirectories:true);try "run".write(toFile:web+"/x/post-commit",atomically:true,encoding:.utf8)
    check(sh(web,"add","-A") && sh(web,"commit","-qm","x"),"commit a folder");try files.removeItem(atPath:web+"/x");try files.createDirectory(atPath:hooks,withIntermediateDirectories:true)
    try files.createSymbolicLink(atPath:web+"/x",withDestinationPath:hooks)
    for path in ["x/post-commit",".git/hooks/post-commit"] {check(Blocks.undo(ChangeBlock(path:path,state:.deleted,start:0,lines:[]),in:web,since:nil,session:"",agent:"") != nil && !files.fileExists(atPath:hooks+"/post-commit"),"never write into .git")}

    // Without the tools
    Forge.tools = [:]
    check(Forge.isForm(lab.form(plan)) && lab.form(plan).contains("quindeo/x") && Forge.isForm(azure.form(plan)) && !Forge.isForm(pull.url),"fall back to the site's own form")

    // Moving from Perch, the app's first name
    let perch = top.path+"/Support/Perch", kept = top.path+"/Support/Quindeo"
    try files.createDirectory(atPath:perch+"/Captures",withIntermediateDirectories:true)
    try files.createDirectory(atPath:perch+"/Providers/bin",withIntermediateDirectories:true)
    try "x".write(toFile:perch+"/Captures/a.png",atomically:true,encoding:.utf8)
    try files.createSymbolicLink(atPath:perch+"/Providers/bin/tool",withDestinationPath:"../tool")
    let saved = "{\"a\":\"\(perch)/Captures/a.png\",\"b\":\"\(perch.replacingOccurrences(of:"/",with:"\\/"))\\/Captures\\/a.png\"}"
    try saved.write(toFile:perch+"/activity.json",atomically:true,encoding:.utf8)
    check(mkfifo(perch+"/events.sock",0o600) == 0 && Moved.files(from:perch,to:kept).isEmpty,"copy what Perch saved")
    let copied = json(try Data(contentsOf:URL(fileURLWithPath:kept+"/activity.json"))) ?? [:]
    check(copied.str("a") == kept+"/Captures/a.png" && copied.str("b") == copied.str("a") && files.fileExists(atPath:copied.str("a")),"saved cards point at the copied images")
    check((try? files.destinationOfSymbolicLink(atPath:kept+"/Providers/bin/tool")) == "../tool" && !files.fileExists(atPath:kept+"/events.sock") && !files.fileExists(atPath:kept+".moving"),"keep the tools' links and leave the socket")
    check((try? String(contentsOfFile:perch+"/activity.json",encoding:.utf8)) == saved && (try? files.attributesOfItem(atPath:kept)[.posixPermissions] as? Int) == 0o700,"leave Perch's own files alone and keep the copy private")
    try "new".write(toFile:kept+"/activity.json",atomically:true,encoding:.utf8)
    check(Moved.files(from:perch,to:kept).isEmpty && (try? String(contentsOfFile:kept+"/activity.json",encoding:.utf8)) == "new","never copy over newer data")
    check(Moved.files(from:top.path+"/none",to:top.path+"/Support/Other").isEmpty && !files.fileExists(atPath:top.path+"/Support/Other"),"without Perch there is nothing to copy")
    let oldDomain = "quindeo.tests."+UUID().uuidString, newDomain = "quindeo.tests."+UUID().uuidString
    let olds = UserDefaults(suiteName:oldDomain)!, news = UserDefaults(suiteName:newDomain)!
    olds.set(1.5,forKey:"hoverDelay");olds.set("x",forKey:"NSNavPanel");olds.set("codex",forKey:"stripUsage");news.set("claude",forKey:"stripUsage")
    Moved.settings(from:oldDomain,to:news)
    check(news.double(forKey:"hoverDelay") == 1.5 && news.string(forKey:"stripUsage") == "claude" && news.persistentDomain(forName:newDomain)?["NSNavPanel"] == nil,"copy Perch's settings, except what was already set")
    olds.set(3,forKey:"hoverDelay");news.removeObject(forKey:"hoverDelay");Moved.settings(from:oldDomain,to:news)
    check(news.object(forKey:"hoverDelay") == nil,"copy the settings only once")
    olds.removePersistentDomain(forName:oldDomain);news.removePersistentDomain(forName:newDomain)
    check(QuindeoLink(URL(string:"perch://usage")!) == .page(.usage) && SettingsFile.read(Data("{\"perch\":1,\"hoverDelay\":1}".utf8))?.hoverDelay == 1,"old links and settings files still work")
}


private func testSessionNotes() throws {
    let store = Store();store.local = LocalStateFile()
    let now = Date()
    var a = Session(id:"work",agent:.claude,folder:"/Projects/First",phase:.finished,time:now.addingTimeInterval(-48*3600))
    let b = Session(id:"personal",agent:.codex,folder:"/Projects/Second",phase:.finished,time:now)
    store.sessions = [a,b]
    func reminder() -> Bool {
        NextSteps(store:store,now:now).steps.contains { $0.target == .session(a.id) && $0.kind == .reply }
    }
    store.markReviewed([a])
    check(!reminder(),"old replies expire normally")
    store.markUnread(a)
    check(reminder() && LocalStateFile.read().sessionNotes?[a.id]?.reminder == true,"manual unread persists past the twelve-hour cutoff")
    store.markReviewed([a])
    check(!reminder() && store.local.sessionNotes?[a.id] == nil,"opening the session clears the manual reminder")
    store.markUnread(a)
    store.clear(NextSteps(store:store,now:now).steps)
    check(!reminder(),"clear replies also clears a manual reminder")
    a.phase = .working;store.markUnread(a)
    check(!store.notes(a).reminder,"do not put working sessions in the unread replies list")
    a.phase = .finished

    store.annotate(a) { $0.tags = SessionNotes.parseTags(" Release,   other  team, ,release ") }
    store.annotate(b) { $0.tags = ["release"] }
    check(store.sessionTags == ["other team","release"],"combine tags case-insensitively across projects and providers")
    store.tagFilter = "release"
    check(store.sessions.filter(store.shows).count == 2,"find sessions across two projects by tag")
    store.projectFilter = b.folder
    check(store.sessions.filter(store.shows) == [b],"combine a project and tag")
    store.projectFilter = nil;store.activityRange = .day
    check(store.recentSessions(at:now).filter(store.shows) == [b],"combine a date and tag")
    store.tagFilter = "other team"
    store.annotate(a) { $0.tags = ["release"] }
    check(store.tagFilter == nil,"removing the last use of a tag clears the filter")

    let step = TimelineStep(id:1,kind:.reply,time:now,title:"Reply",detail:"A private decision")
    var later = step;later.id = 99
    let indexed = ConversationMessage.index([step,later])
    let shifted = ConversationMessage.index([TimelineStep(kind:.command,title:"check"),later])
    check(indexed[0].id != indexed[1].id && shifted.first?.id == indexed[0].id,"bookmark repeated messages and tolerate changed step numbers")
    store.toggleBookmark(indexed[0].id,in:a)
    let data = try JSONEncoder().encode(store.notes(a))
    check(!String(decoding:data,as:UTF8.self).contains("private decision") && LocalStateFile.read().sessionNotes?[a.id]?.bookmarks == [indexed[0].id],"save a bookmark reference without copying message text")
    check(ConversationMessage.index([]).isEmpty && store.notes(a).bookmarks.count == 1,"a missing log cannot discard the saved reference")
    var moved = a;moved.id = "final"
    store.move(a.id,to:moved)
    check(store.notes(moved).bookmarks.count == 1 && store.notes(moved).tags == ["release"] && store.notes(a).empty,"session annotations follow permanent provider IDs")
    store.toggleBookmark(indexed[0].id,in:moved)
    check(store.notes(moved).bookmarks.isEmpty && !store.notes(moved).tags.isEmpty,"removing a bookmark preserves tags")

    check(SessionKey(.downArrow,[]) == .next && SessionKey("n",.control) == .next && SessionKey(.upArrow,[]) == .previous && SessionKey("p",.control) == .previous,"support arrows and Control N/P")
    check(SessionKey(.return,[]) == .open && SessionKey(.return,.command) == nil && SessionKey("n",[]) == nil,"leave composer shortcuts and unmodified letters alone")
    check(SessionKey.next.destination(nil,in:[a,b]) == a && SessionKey.previous.destination(nil,in:[a,b]) == b,"navigate from either end")
    check(SessionKey.next.destination(a.id,in:[b]) == b && SessionKey.next.destination(b.id,in:[a,b]) == b && SessionKey.next.destination(nil,in:[]) == nil,"keyboard selection follows the filtered list and stops at its edges")
}
