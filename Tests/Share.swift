import Foundation

private func testCompletionDuration(_ store: Store) {
    let previous = store.completionDuration
    defer {store.completionDuration = previous}
    func delay(_ duration: CompletionDuration, manual: Bool = false, waiting: Bool = false,
               open: Bool = false, pending: Bool = false) -> TimeInterval? {
        duration.delay(manual:manual,awaitingReply:waiting,alreadyOpen:open,timerPending:pending)
    }
    check(CompletionDuration.allCases.compactMap {delay($0)} == [7,15,30,60],"offer four completion timers")
    check(delay(.untilDismissed) == nil,"keep completions open until dismissed")
    check(delay(.thirty,open:true,pending:true) == 30,"restart the countdown for a second completion")
    check(delay(.seven,open:true) == nil && delay(.seven,manual:true,open:true,pending:true) == nil,
          "do not time out a panel the user opened or interacted with")
    check(delay(.seven,waiting:true) == nil && delay(.seven,waiting:true,open:true,pending:true) == nil,
          "never start or extend a countdown during an approval")
    store.apply(SettingsFile(completionDuration:0))
    check(store.completionDuration == .untilDismissed && SettingsFile.read(store.settingsFile.data)?.completionDuration == 0,
          "save the choice to dismiss completions manually")
    store.apply(SettingsFile(completionDuration:123))
    store.apply(SettingsFile())
    check(store.completionDuration == .untilDismissed,"ignore an invalid or missing completion duration")
}

// The task board, search, usage history, budgets, limits as the designs draw
// them, and the shared agent setup. Everything runs on temporary files.
func testShare() throws {
    try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
    let files = FileManager.default
    func save(_ path:String,_ text:String) throws {
        let url = work.appendingPathComponent(path)
        try files.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(text.utf8).write(to:url)
    }
    func read(_ path:String) -> String? { try? String(contentsOf:work.appendingPathComponent(path),encoding:.utf8) }

    // Task board. The stand-in works until a file named after the message exists.
    for name in ["one","two","three"] {_ = try makeRepository(name);shell(work.appendingPathComponent(name),"echo a > a; git add -A; git commit -qm first")}
    let agent = work.appendingPathComponent("claude-stand-in")
    try Data("#!/bin/sh\nread line\nw=$(printf '%s' \"$line\" | sed 's/.*word-\\([a-z]*\\).*/\\1/')\necho $w >> '\(work.path)/order'\nwhile [ ! -f '\(work.path)/go-'$w ]; do sleep 0.05; done\nprintf '{\"type\":\"result\",\"session_id\":\"s-%s\",\"result\":\"done\"}\\n' $w\n".utf8).write(to:agent)
    try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:agent.path)
    Agent.standIns[.claude] = agent.path
    defer {Agent.standIns[.claude] = nil}
    let board = Store();board.local = LocalStateFile();board.alerts = false
    testCompletionDuration(board)
    try testRoomyDisplays()
    testStripCycle()
    for name in ["one","two","three"] {board.trust(work.path+"/"+name)}
    func order() -> [String] { (read("order") ?? "").split(separator:"\n").map(String.init) }
    func add(_ word:String,_ folder:String) {
        board.startNew(.claude);board.folder = work.path+"/"+folder;board.separate = false;board.draft = "Do word-"+word;board.addTask()
    }
    func task(_ word:String) -> BoardTask { board.local.tasks!.first{$0.text.hasSuffix("word-"+word)}! }
    board.tasksPaused = true;board.taskLimit = 2
    add("a","one");add("b","one");add("c","two");add("d","three")
    check(board.local.tasks?.count == 4 && board.runs.isEmpty && board.page == .chats && board.tasksTab == .board && board.screen == .home,"line up tasks without starting them")
    board.move(task("d"),by:-1);board.move(task("a"),by:-1)
    check(board.local.tasks?.map{$0.text.suffix(1)} == ["a","b","d","c"],"reorder waiting tasks")
    board.edit(task("c"));board.draft = "Now do word-c";board.addTask()
    check(board.local.tasks?.last?.text == "Now do word-c" && board.local.tasks?.count == 4,"edit a waiting task in place")
    board.tasksPaused = false;board.startTasks()
    check(waitUntil {order().count == 2} && Set(order()) == ["a","d"] && board.state(task("a")) == .running && board.state(task("c")) == .waiting,"start as many as allowed, one for each folder")
    check(task("b").note.contains("other agent in this folder"),"say why a task waits")
    try save("go-a","")
    check(waitUntil {order().count == 3} && order().last == "b" && waitUntil {board.state(task("a")) == .done} && task("a").session == "s-a","the next task starts when one ends")
    try save("go-d","")
    check(waitUntil {order().count == 4} && order().last == "c","tasks run in order")
    try save("go-b","");try save("go-c","")
    check(waitUntil {["a","b","c","d"].allSatisfy {board.state(task($0)) == .done}},"every task finishes")
    board.clearTasks();check(board.local.tasks == [],"clear finished tasks")
    board.local.budgets = [Budget(folder:work.path+"/one",limit:100,holds:true)];board.usageLoaded = .now
    let today = Calendar.current.startOfDay(for:.now)
    board.usageRows = [UsageRow(day:today,agent:.claude,folder:work.path+"/one",session:"x",model:"",usage:PromptUsage(input:500,cached:450,output:60))]
    add("e","one")
    check(board.runs.isEmpty && task("e").note.contains("budget") && board.state(task("e")) == .waiting,"a spent budget holds tasks")
    board.usageRows = [];board.startTasks()
    check(waitUntil {order().last == "e"},"a held task starts once there is room")
    try save("go-e","");check(waitUntil {board.runs.isEmpty},"the held task ends")
    board.local.tasks = [BoardTask(agent:.claude,folder:work.path+"/gone",text:"word-z")];board.startTasks()
    check(board.local.tasks![0].note.contains("folder is gone") && board.runs.isEmpty,"a missing folder never starts")

    // Budgets
    board.local.cards = [];board.local.budgets = []
    board.usageRows = [UsageRow(day:today,agent:.codex,folder:work.path+"/two",session:"y",model:"",usage:PromptUsage(input:900,cached:0,output:200))]
    board.saveBudget(Budget(folder:work.path+"/two",limit:1000));board.checkBudgets()
    check(board.local.cards.count == 1 && board.local.cards[0].title.contains("two, each week"),"warn once when a budget is reached")
    board.saveBudget(Budget(folder:work.path+"/two",limit:5000))
    check(board.local.budgets?.count == 1 && board.overBudget(.codex,work.path+"/two") == nil,"a new budget replaces the old one")

    // Search
    let userLine = #"{"type":"user","message":{"content":"Please fix the \"Mango\" parser\nnow"}}"#
    try save("home/.claude/projects/p/11111111-aaaa.jsonl",userLine+"\n"+#"{"type":"assistant","message":{"content":[{"type":"text","text":"Fixed it"},{"type":"tool_use","input":{"command":"grep papaya"}}]}}"#+"\n")
    try save("home/.claude/projects/p/11111111-aaaa/subagents/x.jsonl",#"{"type":"user","message":{"content":"mango"}}"#)
    let codexID = "0199aaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    try save("home/.codex/sessions/2026/06/rollout-2026-06-01T10-00-00-\(codexID).jsonl",#"{"type":"response_item","payload":{"type":"function_call_output","output":"mango"}}"#+"\n"+#"{"type":"event_msg","payload":{"type":"agent_message","message":"The MANGO tree is ready. Café."}}"#+"\n")
    let home = work.path+"/home"
    check(SessionSearch.find("mango",base:home).keys.sorted() == [codexID,"11111111-aaaa"].sorted(),"search both agents, any letter case")
    check(SessionSearch.find("papaya",base:home).isEmpty && SessionSearch.find("\"mango\" parser",base:home).count == 1 && SessionSearch.find("CAFÉ.",base:home).count <= 1 && SessionSearch.find("m",base:home).isEmpty,"search skips tool output and handles quotes")
    check(SessionSearch.find("mango",base:home)[codexID]?.contains("MANGO tree is ready") == true,"show the words around a match")

    // Usage by day
    var utc = Calendar(identifier:.gregorian);utc.timeZone = TimeZone(identifier:"UTC")!
    func stamp(_ day:Int,_ hour:Int) -> String { String(format:"2026-06-%02dT%02d:15:00.000Z",day,hour) }
    func said(_ id:String,_ time:String,_ input:Int,_ cached:Int,_ output:Int) -> String {
        #"{"type":"assistant","timestamp":"\#(time)","cwd":"/p","sessionId":"c1","message":{"id":"\#(id)","model":"m1","usage":{"input_tokens":\#(input),"cache_read_input_tokens":\#(cached),"output_tokens":\#(output)},"content":[]}}"#+"\n"
    }
    try save("log/.claude/projects/p/c1.jsonl",said("m-1",stamp(1,23),10,90,5)+said("m-1",stamp(1,23),10,90,20)+said("m-2",stamp(2,1),30,0,7))
    // A resumed chat repeats the first message.
    try save("log/.claude/projects/p/c2.jsonl",said("m-1",stamp(1,23),10,90,20)+said("m-3",stamp(2,5),1,0,1))
    try save("log/.claude/projects/p/c1/subagents/agent-1.jsonl",said("m-4",stamp(2,6),100,0,1))
    func counted(_ time:String,_ total:(Int,Int,Int),_ last:(Int,Int,Int)) -> String {
        #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total.0),"cached_input_tokens":\#(total.1),"output_tokens":\#(total.2)},"last_token_usage":{"input_tokens":\#(last.0),"cached_input_tokens":\#(last.1),"output_tokens":\#(last.2)},"model_context_window":1000}}}"#+"\n"
    }
    let codexCounts = [counted(stamp(1,10),(100,40,10),(100,40,10)),counted(stamp(1,10),(100,40,10),(100,40,10)),counted(stamp(2,10),(900,140,30),(800,100,20))].joined()
    try save("log/.codex/sessions/rollout-\(codexID).jsonl",#"{"timestamp":"\#(stamp(1,10))","type":"session_meta","payload":{"id":"\#(codexID)","cwd":"/q"}}"#+"\n"+codexCounts)
    let logs = History(base:work.path+"/log")
    let sessions = logs.poll()
    let rows = logs.usage(since:utc.date(from:DateComponents(year:2026,month:6,day:1))!,calendar:utc)
    func fresh(_ agent:Agent,_ day:Int) -> Int { rows.filter{$0.agent == agent && utc.component(.day,from:$0.day) == day}.total(\.fresh) }
    check(fresh(.claude,1) == 30 && fresh(.claude,2) == 37+2+101,"count each Claude message once, with subagents")
    check(fresh(.codex,1) == 70 && fresh(.codex,2) == 720,"split Codex totals by day")
    let codexSession = sessions.first{$0.agent == .codex}
    check(codexSession?.context == 800 && codexSession?.contextWindow == 1000 && codexSession?.contextFull == true && codexSession?.contextText == "80% of context used","show how full the context is")
    check(logs.usage(since:utc.date(from:DateComponents(year:2026,month:6,day:2))!,calendar:utc).allSatisfy{utc.component(.day,from:$0.day) == 2},"leave out older days")
    check((try? JSONDecoder().decode(Session.self,from:JSONEncoder().encode(Session(agent:.codex))))?.context == nil,"older sessions still open")

    // Plan history
    let now = utc.date(from:DateComponents(year:2026,month:6,day:10,hour:15))!, week = utc.date(from:DateComponents(year:2026,month:6,day:13))!
    func weekWindow(_ used:Double,_ reset:Date) -> PlanWindow { PlanWindow(label:"Week",minutes:10080,used:used,reset:reset) }
    var samples = PlanLog.adding(PlanReport(agent:.claude,plan:"",windows:[weekWindow(30,week)]),to:[],now:now.addingTimeInterval(-20*3600))
    samples = PlanLog.adding(PlanReport(agent:.claude,plan:"",windows:[weekWindow(30,week)]),to:samples,now:now.addingTimeInterval(-20*3600+60))
    check(samples.count == 1,"skip a repeated answer")
    samples = PlanLog.adding(PlanReport(agent:.claude,plan:"",windows:[weekWindow(42,week.addingTimeInterval(30))]),to:samples,now:now)
    check(PlanLog.today(.claude,weekWindow(42,week.addingTimeInterval(60)),samples,now:now,calendar:utc) == 12,"work out today's share of the week")
    check(PlanLog.today(.claude,weekWindow(5,now.addingTimeInterval(6.9*86400)),samples,now:now,calendar:utc) == 5,"a week that began today counts in full")
    PlanLog.write(samples);check(PlanLog.read(now:now) == samples && PlanLog.read(now:now.addingTimeInterval(90*86400)).isEmpty,"keep plan history for two months")

    // Limits as the designs draw them
    func limit(_ label:String,_ minutes:Int,_ used:Double?,_ hours:Double?) -> UsageLimit {
        UsageLimit(agent:.claude,window:PlanWindow(label:label,minutes:minutes,used:used,reset:hours.map{now.addingTimeInterval($0*3600)}),now:now)
    }
    let fast = limit("5-hour",300,80,2.5)
    check(fast.elapsed == 0.5 && fast.runsOut.map{abs($0.timeIntervalSince(now)-0.625*3600) < 1} == true && fast.forecast.contains("early"),"estimate when a fast limit runs out")
    check(limit("5-hour",300,40,2.5).runsOut == nil && limit("5-hour",300,2,4.9).forecast.hasPrefix("Too early") && limit("5-hour",300,100,2).forecast.hasPrefix("Used up"),"no estimate when it lasts, is new or is used up")
    let past = limit("5-hour",300,64,-1), odd = limit("Credits",0,50,20)
    check(past.used == nil && past.elapsed == nil && past.countdown == "Reset" && past.forecast.contains("Check again"),"a passed reset hides the old percentage")
    check(odd.elapsed == nil && odd.runsOut == nil && odd.name == "Credits" && limit("Gemini Models · week",0,6,120).name == "Week" && limit("Gemini Models · week",0,6,120).scope == "Gemini Models","never guess the length of a limit")
    let account = UsageAccount(agent:.claude,report:PlanReport(agent:.claude,plan:"Max",windows:[weekWindow(20,week),PlanWindow(label:"Week · Opus",minutes:0,used:90,reset:week),PlanWindow(label:"5-hour",minutes:300,used:30,reset:week)],notes:["1 free reset · next expires Fri","Extra usage 4%"],resets:1),model:"",now:now)
    check(account.five?.used == 30 && account.long?.used == 20 && account.others.map(\.window.label) == ["Week · Opus"] && account.tight?.used == 30 && account.notes == ["Extra usage 4%"] && account.resets == 0,"no limit is left out")
    check(percent(nil) == "—" && percent(99.9) == "99%" && limit("Week",10080,99.9,2).left == 1 && tone(nil) == tone(0),"a missing percentage is never zero")

    // Shared instructions
    var setup = AgentSetup(home:work.path+"/setup",project:work.path+"/proj")
    func result(_ change:SetupResult) -> String { switch change {case .success(let made): return made.message;case .failure(let failure): return "FAILED "+failure.message} }
    check(setup.sharing() == .none,"no instructions yet")
    try save("proj/CLAUDE.md","Use tabs.\n")
    check(setup.sharing() == .claudeOnly,"find instructions only Claude Code has")
    guard case .success(let moved) = setup.share() else {fatalError("share")}
    check(read("proj/AGENTS.md") == "Use tabs.\n" && read("proj/CLAUDE.md") == "@AGENTS.md\n" && setup.sharing() == .shared,"one file for both agents")
    check(moved.undo().hasPrefix("Put") && read("proj/CLAUDE.md") == "Use tabs.\n" && read("proj/AGENTS.md") == nil,"undo puts the files back")
    _ = setup.share();try save("proj/AGENTS.md","Mine now\n")
    check(moved.undo().contains("left them alone") && read("proj/AGENTS.md") == "Mine now\n","undo never overwrites later edits")
    try save("proj/CLAUDE.md","Only Claude.\n");check(setup.sharing() == .separate,"tell two files apart")
    _ = setup.share();check(read("proj/CLAUDE.md") == "@AGENTS.md\n\nOnly Claude.\n" && read("proj/AGENTS.md") == "Mine now\n","join files and keep both texts")
    try files.removeItem(atPath:work.path+"/proj/AGENTS.md");try save("proj/CLAUDE.md","See @docs/style.md first\n")
    check(result(setup.share()).contains("can’t read") && read("proj/CLAUDE.md") == "See @docs/style.md first\n" && !AgentSetup.includesFiles("Ask @mira or a@b.com"),"refuse a file that includes others")
    try files.removeItem(atPath:work.path+"/proj/CLAUDE.md");try save("elsewhere.md","x\n")
    try files.createSymbolicLink(atPath:work.path+"/proj/CLAUDE.md",withDestinationPath:work.path+"/elsewhere.md")
    check(result(setup.share()).hasPrefix("FAILED") && read("elsewhere.md") == "x\n","never write through a link")
    let kept = try files.contentsOfDirectory(atPath:Bridge.directory+"/setup-backups")
    let mode = try files.attributesOfItem(atPath:Bridge.directory+"/setup-backups/"+kept[0])[.posixPermissions] as? Int
    check(mode == 0o600,"backups are private")
    setup.project = nil
    try save("setup/.codex/AGENTS.md","Be brief.\n");_ = setup.share()
    check(read("setup/.claude/CLAUDE.md") == "@~/.codex/AGENTS.md\n" && setup.sharing() == .shared,"share personal instructions")
    try save("setup/.codex/AGENTS.override.md","Other\n");try save("setup/.claude/CLAUDE.md","");check({if case .blocked = setup.sharing() {return true};return false}(),"notice an override file")

    // Shared skills
    for path in ["setup/.claude/skills/notes/SKILL.md","setup/.agents/skills/deploy/SKILL.md","setup/.claude/skills/both/SKILL.md","setup/.agents/skills/both/SKILL.md","proj/.claude/skills/lint/SKILL.md"] {try save(path,"x")}
    try files.createDirectory(atPath:work.path+"/setup/.claude/skills/empty",withIntermediateDirectories:true)
    check(setup.skills().map(\.name) == ["both","deploy","notes"] && setup.skills()[0].linked == false,"list skills from both agents")
    guard case .success(let linked) = setup.share(setup.skills()[2]) else {fatalError("skill")}
    check(setup.skills()[2].linked && read("setup/.agents/skills/notes/SKILL.md") == "x","one skill folder for both agents")
    check(linked.undo().hasPrefix("Removed") && setup.skills()[2].codex == nil && read("setup/.claude/skills/notes/SKILL.md") == "x","undo removes the link only")
    check(result(setup.share(setup.skills()[0])).hasPrefix("FAILED"),"never replace a skill")
    setup.project = work.path+"/proj";_ = setup.share(setup.skills()[0])
    check(try files.destinationOfSymbolicLink(atPath:work.path+"/proj/.agents/skills/lint") == "../../.claude/skills/lint" && read("proj/.agents/skills/lint/SKILL.md") == "x","project links work in every clone")
    setup.project = nil

    // Connectors
    try save("setup/.claude.json",#"{"other":1,"mcpServers":{"docs":{"type":"http","url":"https://docs.example.com/mcp"},"tickets":{"command":"tick","args":["-a","b \"c\""],"env":{"KEY":"s\\1"}},"key":{"type":"http","url":"https://x.example/mcp?token=1"},"head":{"type":"http","url":"https://x.example","headers":{"A":"b"}},"vars":{"command":"run","args":["${HOME}/x"]},"old":{"type":"sse","url":"https://x.example/sse"}}}"#)
    let found = setup.claudeConnectors()
    check(found.filter{$0.blocked == nil}.map(\.name) == ["docs","tickets"] && found.count == 6 && found[0].detail == "docs.example.com","copy only connectors that work in both")
    check(AgentSetup.block(found.first{$0.name == "tickets"}!) == "\n[mcp_servers.\"tickets\"]\ncommand = \"tick\"\nargs = [\"-a\", \"b \\\"c\\\"\"]\n\n[mcp_servers.\"tickets\".env]\n\"KEY\" = \"s\\\\1\"\n" && AgentSetup.toml("a\nb") == "\"a\\u000Ab\"","write Codex settings safely")
    let refuses = work.appendingPathComponent("codex-stand-in")
    try Data("#!/bin/sh\necho '[]'\n".utf8).write(to:refuses);try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:refuses.path)
    setup.codexBinary = refuses.path;try save("setup/.codex/config.toml","model = \"x\"")
    try files.setAttributes([.posixPermissions:0o600],ofItemAtPath:work.path+"/setup/.codex/config.toml")
    check(result(setup.copyToCodex(found[0])).contains("put its settings back") && read("setup/.codex/config.toml") == "model = \"x\"","restore Codex's settings when it doesn't accept a connector")
    let claude = work.appendingPathComponent("claude-mcp")
    try Data("#!/bin/sh\necho \"$@\" >> '\(work.path)/claude.args'\nif [ $2 = add-json ]; then printf '{\"mcpServers\":{\"%s\":%s}}' \"$5\" \"$(cat)\" > \"$CLAUDE_CONFIG_DIR/.claude.json\"; else echo '{}' > \"$CLAUDE_CONFIG_DIR/.claude.json\"; fi\n".utf8).write(to:claude)
    try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:claude.path)
    try save("setup/.claude.json","{}");setup.claudeBinary = claude.path
    let tool = AgentSetup.Connector(name:"tickets",command:"tick",arguments:["-a","b \"c\""],variables:["KEY":"secret-value"])
    guard case .success(let added) = setup.copyToClaude(tool) else {fatalError("copy to Claude")}
    check(setup.claudeConnectors() == [tool] && read("claude.args")?.contains("secret-value") == false,"Claude Code gets values through its input only")
    check(added.undo().hasPrefix("Removed") && setup.claudeConnectors().isEmpty,"undo removes a connector from Claude Code")
}

/// Uses the real Codex with a temporary home. Nothing in the user's settings changes.
/// Claude Code refuses this command inside one of its own sessions, so it has a stand-in above.
func testConnectors() throws {
    let home = work.path+"/real"
    try FileManager.default.createDirectory(atPath:home+"/.codex",withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
    try Data("model = \"x\"\n".utf8).write(to:URL(fileURLWithPath:home+"/.codex/config.toml"))
    let setup = AgentSetup(home:home,project:nil,codexBinary:Agent.codex.binary)
    let tool = AgentSetup.Connector(name:"tickets",command:"tick",arguments:["-a","b \"c\" é"],variables:["KEY":"s\\1\nx"]), web = AgentSetup.Connector(name:"docs",url:"https://docs.example.com/mcp")
    func made(_ result:SetupResult) -> SetupChange { switch result {case .success(let change): return change;case .failure(let failure): fatalError(failure.message)} }
    let first = made(setup.copyToCodex(tool));_ = made(setup.copyToCodex(web))
    check(setup.codexConnectors().first{$0.name == "tickets"}?.variables == tool.variables,"Codex reads back a copied connector")
    check(first.undo().hasPrefix("Removed") && setup.codexConnectors().map(\.name) == ["docs"],"undo removes one connector from Codex")
}


private func testRoomyDisplays() throws {
    let suite = "quindeo.size."+UUID().uuidString
    let defaults = UserDefaults(suiteName:suite)!
    defer {defaults.removePersistentDomain(forName:suite)}
    defaults.set(Data(#"{"displays":{"studio":{"visibility":"active"}}}"#.utf8),forKey:DisplayPreferences.storageKey)
    var prefs = DisplayPreferences.read(defaults)
    check(prefs["studio"].visibility == .active && prefs["studio"].roomy == nil,"older display preferences retain the standard size")
    prefs["studio"].roomy = true
    prefs.save(defaults)
    let restored = DisplayPreferences.read(defaults)
    check(restored["studio"].roomy == true && restored["projector"].roomy == nil,"a larger panel follows just its own display")
    let large = NotchLayout.fixture(1920,1080,0,0,roomy:true)
    let normal = NotchLayout.fixture(1920,1080,0,0)
    check(large.frame.width > normal.frame.width && large.frame.height > normal.frame.height,"a larger external panel has more room in both directions")
    check(NotchLayout.fixture(1512,982,185,32,roomy:true) == NotchLayout.fixture(1512,982,185,32),"a saved large setting cannot enlarge a camera display")
    let origin = CGPoint(x:-800,y:-100)
    let visible = CGRect(x:-725,y:-36,width:725,height:612)
    for point in [nil,StripAnchor(x:0,y:0),StripAnchor(x:1,y:1),StripAnchor(x:0.37,y:0.51)] {
        func layout(_ open: Bool) -> NotchLayout {
            .fixture(800,700,0,0,expanded:open,origin:origin,anchor:point,wide:true,row:StripRow(count:4,cell:AgentRow.cell),roomy:true,visibleFrame:visible)
        }
        let panel = layout(true), strip = layout(false)
        check(visible.contains(panel.frame) && panel.frame.contains(PeekLayout(strip).frame) && panel.frame.contains(strip.frame),"the large panel and hover stay inside a scaled display’s usable area")
        check(strip.screen.origin == origin && strip.usable == visible,"screen selection still covers the menu bar and Dock")
    }
}

private func testStripCycle() {
    let saved = Agent.standIns
    for agent in PlanReader.agents {Agent.standIns[agent] = "/usr/bin/true"}
    let store = Store(), original = store.stripUsage, top = store.showTopAgents
    defer {Agent.standIns = saved;store.stripUsage = original;store.showTopAgents = top}
    store.local = LocalStateFile()
    let account = Account(agent:.claude,name:"Work",folder:"/example/alternate")
    store.local.accounts = [account]
    func report(_ agent: Agent,_ used: Double?,_ reset: TimeInterval = 3600) -> PlanReport {
        PlanReport(agent:agent,plan:"Sample",windows:[PlanWindow(label:"Day",minutes:1440,used:used,reset:Date(timeIntervalSinceNow:reset))])
    }
    let key = PlanSource(agent:.claude,account:account).key
    store.local.plans = ["claude":report(.claude,45),key:report(.claude,70),"codex":report(.codex,5),"agy":report(.agy,95,-1),"grok":report(.grok,nil)]
    store.stripUsage = "auto";store.showTopAgents = true;store.topAgents = [.claude,.codex]
    check(store.stripCycleSources.map(\.key) == ["claude",key,"codex"],"skip expired and unreported percentages")
    store.cycleStrip()
    check(store.stripUsage == "claude" && store.stripRow == .none,"a specific provider replaces the automatic agent row")
    store.cycleStrip()
    check(store.stripUsage == key && store.stripLimit?.source.account == account,"cycle through each account separately")
    store.cycleStrip();store.cycleStrip()
    check(store.stripUsage == "auto" && store.stripRow.count == 2,"cycle back to automatic and restore the agent row")
    store.signIns[account.folder] = false;store.planErrors["codex"] = "Offline"
    check(store.stripCycleSources.map(\.key) == ["claude"],"skip signed-out and unavailable sources")
    store.stripUsage = key;store.cycleStrip()
    check(store.stripUsage == "auto","recover from an unavailable source")
    store.screen = .approval;store.cycleStrip()
    check(store.stripUsage == "auto","an approval blocks the strip shortcut")
    store.screen = .home;store.choosing = true;store.cycleStrip()
    check(store.stripUsage == "auto","the shortcut leaves open dialogs alone")
    store.choosing = false;store.stripUsage = "off";store.local.plans = [:];store.cycleStrip()
    check(store.stripUsage == "off" && store.stripRow.count == 2,"no active percentages leaves a hidden plan hidden")
}
