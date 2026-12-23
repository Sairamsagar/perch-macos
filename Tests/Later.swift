import Foundation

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
    let top = files.temporaryDirectory.appendingPathComponent("perch-six-"+UUID().uuidString)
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
    store.local.workspaces = [Workspace(project:shop,source:shop,path:top.path+"/copy",folder:top.path+"/copy",branch:"perch/x",base:"0")]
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
    let top = files.temporaryDirectory.appendingPathComponent("perch-options-"+UUID().uuidString).resolvingSymlinksInPath()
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
    check(wait {store.runs.isEmpty} && read("claude.args").split(separator:"\n").last?.contains("--resume c1 --model haiku --effort high") == true && store.usualOptions(.claude)?.model == "opus","change them for one session's next message")
    store.startNew(.codex);store.folder = shop;store.options = ChatOptions(model:"gpt-x",effort:"low");store.draft = "Hi";store.send()
    check(wait {store.runs.isEmpty} && read("codex.in").contains(#""model":"gpt-x""#) && read("codex.in").contains(#""effort":"low""#),"tell Codex too")
    store.local.options = nil;store.startNew(.codex);store.options = ChatOptions();store.draft = "Hi";store.send()
    check(wait {store.runs.isEmpty} && !(read("codex.in").split(separator:"\n").last?.contains("effort") ?? true) && store.options(for:"t1") == ChatOptions(),"without a choice the CLI's own settings apply")
}
