import Foundation

// Second accounts, agents on other computers and the phone page. Everything
// uses temporary folders and stand-ins, never a real account.
func testAccounts() throws {
    try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
    let files = FileManager.default, base = work.path
    func save(_ path:String,_ text:String) throws {
        let url = URL(fileURLWithPath:path)
        try files.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(text.utf8).write(to:url)
    }
    func read(_ path:String) -> String { (try? String(contentsOfFile:path,encoding:.utf8)) ?? "" }
    guard case .success(let made) = Account.make(.claude,"Side Work",home:base) else {return check(false,"make an account")}
    check(made.folder == base+"/.claude-side-work" && (try? files.attributesOfItem(atPath:made.folder)[.posixPermissions]) as? Int == 0o700,"an account gets a private folder of its own")
    func refused(_ agent:Agent,_ name:String,_ known:[Account] = []) -> Bool { if case .failure = Account.make(agent,name,home:base,known:known) {return true};return false }
    try save(base+"/.codex-taken","x")
    check(refused(.claude,"  ") && refused(.claude,"../..") && refused(.gemini,"Work") && refused(.claude,"side work",[made]) && refused(.claude,"Side-Work",[made]) && refused(.codex,"taken") && refused(.claude,"a name that is far too long"),"refuse unusable names, duplicates and files in the way")
    check(Account.signIn(.claude,"/a b/.claude-x",binary:"/bin/claude") == "CLAUDE_CONFIG_DIR='/a b/.claude-x' '/bin/claude' auth login" && Account.signIn(.codex,"/c",binary:"/bin/codex") == "CODEX_HOME='/c' '/bin/codex' login","write the sign-in command")
    check(Account.environment(.claude,nil).isEmpty && Session(agent:.codex,account:"/c",folder:"/p").handoff.contains("CODEX_HOME='/c'"),"a resume command names its account")

    // A stand-in that answers for whichever settings folder it is given.
    let claude = base+"/claude-stand-in"
    try save(claude,"""
    #!/bin/sh
    if [ "$1" = auth ]; then [ -f "$CLAUDE_CONFIG_DIR/signed-in" ]; exit $?; fi
    read line
    case "$line" in *get_usage*)
      used=20; [ -n "$CLAUDE_CONFIG_DIR" ] && used=100
      printf '{"type":"control_response","response":{"response":{"subscription_type":"pro","rate_limits":{"five_hour":{"utilization":%s,"resets_at":"2099-01-01T00:00:00Z"}}}}}\n' $used; exit;;
    esac
    echo "${CLAUDE_CONFIG_DIR:-main}" >> '\(base)/used'
    printf '{"type":"result","session_id":"s-%s","result":"done"}\n' $$
    """)
    try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:claude)
    Agent.standIns = [.claude:claude,.codex:"/usr/bin/true",.agy:"/usr/bin/true",.grok:"/usr/bin/true"]
    defer {Agent.standIns = [:]}
    unsetenv("CLAUDE_CONFIG_DIR")
    try files.createDirectory(atPath:base+"/shop",withIntermediateDirectories:true);try files.createDirectory(atPath:base+"/home",withIntermediateDirectories:true)
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.refreshProviders()
    check(store.planSources.map(\.key) == ["claude","codex","agy","grok"],"one sign-in by default")
    check(store.addAccount(.claude,"Work",home:base) == nil && store.addAccount(.claude,"work",home:base) != nil && store.accounts.count == 1,"add an account once")
    let account = store.accounts[0]
    check(waitUntil {store.signIns[account.id] == false},"a new account is not signed in")
    try save(account.folder+"/signed-in","");store.checkSignIn(account)
    check(waitUntil {store.signIns[account.id] == true},"notice a sign-in")
    check(waitUntil {store.plan(.claude,account) != nil && store.plan(.claude) != nil},"read the plan of both accounts")
    check(store.plan(.claude)?.windows.first?.used == 20 && store.plan(.claude,account)?.windows.first?.used == 100 && store.usageAccounts().map(\.title) == ["Claude","Work"] && Set(store.usageAccounts().map(\.id)).count == 2,"keep their limits apart")
    check(store.blocked(.claude) == nil && store.blocked(.claude,account) != nil,"a used-up account does not block the other")
    check(store.stripLimit?.source.account == account && store.planLine?.contains("Claude Work 100%") == true,"name the account that is running out")
    store.limitAlerts = true;store.checkLimits()
    check(store.local.cards.contains{$0.title.hasPrefix("Claude Work")} && !store.local.cards.contains{$0.title.hasPrefix("Claude 5")},"alert about the right account")

    // Projects choose
    store.use(account,for:.claude,in:base+"/shop")
    store.local.workspaces = [Workspace(project:base+"/shop",source:base+"/shop",path:base+"/copy",folder:base+"/copy",branch:"b",base:"c")]
    check(store.account(.claude,in:base+"/copy") == account && store.account(.claude,in:base+"/home") == nil && store.account(.codex,in:base+"/shop") == nil,"a project and its copies share the choice")
    let first = store.launch(.claude,base+"/shop","hello",nil,nil,foreground:false)
    check(waitUntil {store.runs.isEmpty} && read(base+"/used") == account.folder+"\n" && first?.session.account == account.folder,"a chat runs with the project's account")
    let second = store.launch(.claude,base+"/home","hello",nil,nil,foreground:false)
    check(waitUntil {store.runs.isEmpty} && read(base+"/used").hasSuffix("\nmain\n") && second?.session.account == nil,"other projects use the main account")
    store.use(nil,for:.claude,in:base+"/shop")
    store.launch(.claude,base+"/shop","again",nil,first!.session,foreground:false)
    check(waitUntil {store.runs.isEmpty} && read(base+"/used").hasSuffix("main\n"+account.folder+"\n"),"a follow-up stays with the account that has the conversation")
    store.use(account,for:.claude,in:base+"/shop")
    store.local.tasks = [BoardTask(agent:.claude,folder:base+"/shop",text:"t"),BoardTask(agent:.claude,folder:base+"/home",text:"t")]
    store.tasksPaused = false;store.startTasks()
    check(store.local.tasks![0].note.contains("plan limit") && store.local.tasks![0].started == nil && store.local.tasks![1].started != nil,"a task waits for its own account and never moves to the other")
    check(waitUntil {store.runs.isEmpty},"the other task ends")

    // Logs
    let folder = base+"/shop"
    let line = "{\"type\":\"user\",\"cwd\":\"\(folder)\",\"sessionId\":\"abc\",\"timestamp\":\"2026-12-22T10:00:00.000Z\",\"message\":{\"role\":\"user\",\"content\":\"find the walnut\"}}\n"
    let log = account.folder+"/projects/shop/abc.jsonl"
    try save(log,line);try save(base+"/.claude/projects/shop/main.jsonl",line.replacingOccurrences(of:"abc",with:"main"))
    let history = History(base:base);let before = history.poll()
    history.accounts = [account];let after = history.poll()
    check(before.count == 1 && after.count == 2 && after.first{$0.id == "abc"}?.account == account.folder && after.first{$0.id == "main"}?.account == nil,"find the sessions of every account")
    let real = URL(fileURLWithPath:log).resolvingSymlinksInPath().path
    check(History.affectsHistory(real,base:base,accounts:[account]) && !History.affectsHistory(real,base:base),"follow the account's log folder")
    check(SessionSearch.find("walnut",base:base,accounts:[account]).count == 2 && SessionSearch.find("walnut",base:base).count == 1,"search the account's conversations")

    let data = try JSONEncoder().encode(store.local), copy = try JSONDecoder().decode(LocalStateFile.self,from:data)
    check(copy.accounts == [account] && copy.projectAccounts?.count == 1 && copy.plans?.count == 2,"accounts are kept")
    check(store.planSources[1].account == account,"list an account after its main one");store.stripUsage = store.planSources[1].key;store.removeAccount(account)
    check(store.accounts.isEmpty && store.local.projectAccounts == [:] && store.stripUsage == "auto" && store.local.plans?.count == 1 && files.fileExists(atPath:account.folder+"/signed-in"),"removing an account leaves its folder alone")
}

func testRemote() throws {
    try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
    let files = FileManager.default, base = work.path, there = base+"/there"
    func save(_ path:String,_ text:String,run:Bool = false) throws {
        let url = URL(fileURLWithPath:path)
        try files.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(text.utf8).write(to:url)
        if run {try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:path)}
    }
    func read(_ path:String) -> String { (try? String(contentsOfFile:path,encoding:.utf8)) ?? "" }
    check(["devbox","me@10.0.0.4","my-server.example.com","a_b"].allSatisfy(Remote.valid) && !["-oProxyCommand=x","a b","","me@-x","a;b","$(x)","a:b","a/b"].contains(where:Remote.valid),"accept only plain SSH names")
    check(Remote.split("devbox:/srv/app")?.path == "/srv/app" && Remote.split("me@box:~/app")?.host == "me@box" && Remote.split("/local:/x") == nil && Remote.split("devbox:app") == nil && Remote.split("-x:/a") == nil,"tell other computers' folders from local ones")
    let args = Remote.arguments("devbox","echo 'hi'")
    check(args.contains("BatchMode=yes") && args.contains("ForwardAgent=no") && args[args.count-3] == "--" && args[args.count-2] == "devbox","never ask for a password or forward keys")
    check(Remote.reason("Host key verification failed.","devbox").contains("Terminal") && Remote.reason("me@devbox: Permission denied (publickey).","devbox").contains("SSH key") && Remote.reason("","devbox").contains("reached"),"explain SSH failures")
    let odd = Session(id:"abc",agent:.claude,folder:"devbox:/srv/it's here")
    check(odd.project == "it's here" && odd.handoff.hasPrefix("ssh -t 'devbox' "),"write a resume command for another computer")

    // Hostile answers
    func parsed(_ text:String) -> Int? { Remote.logs(Data(text.utf8))?.logs.count }
    check(parsed("noise\nperch-logs 100\n+ 3 3 9 .claude/projects/a/b.jsonl\n{}\n\n= 5 9 .codex/sessions/c.jsonl\n") == 2 && parsed("perch-logs 100\n") == 0,"read the list of logs")
    check(["../x.jsonl",".claude/projects/../../x.jsonl","/etc/x.jsonl",".claude/projects/a/b.txt",".claude/projects//b.jsonl",".ssh/a.jsonl"].allSatisfy{parsed("perch-logs 1\n+ 1 1 1 "+$0+"\na\n") == nil},"refuse files outside the log folders")
    check(parsed("perch-logs 1\n+ 99999 1 1 .claude/projects/a/b.jsonl\nabc") == nil && parsed("perch-logs 1\n+ -4 1 1 .claude/projects/a/b.jsonl\nabc") == nil && parsed("hello") == nil,"refuse wrong lengths")

    // The stand-in runs the command here, with another home folder.
    let ssh = base+"/ssh-stand-in"
    try save(ssh,"""
    #!/bin/sh
    while [ "$1" != -- ]; do shift; done; shift; host=$1; shift
    [ "$host" = devbox ] || { echo "ssh: Could not resolve hostname $host: nodename nor servname provided" >&2; exit 255; }
    echo "$*" | grep -c PERCH_MANAGED_RUN >> '\(base)/calls'
    HOME='\(there)' PATH=/usr/bin:/bin:/usr/sbin:/sbin exec /bin/sh -c "$*"
    """,run:true)
    try save(there+"/.local/bin/claude","""
    #!/bin/sh
    pwd > '\(base)/where'; for a in "$@"; do printf '%s,' "$a"; done > '\(base)/args'
    read line
    case "$line" in *wait*) echo $$ > '\(base)/pid'; sleep 60;; esac
    echo '{"type":"control_request","request_id":"r1","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{"command":"npm test"}}}'
    read answer; echo "$answer" > '\(base)/answer'
    printf '{"type":"result","session_id":"far-1","result":"done over there"}\\n'
    """,run:true)
    try files.createDirectory(atPath:there+"/my app",withIntermediateDirectories:true)
    Remote.ssh = ssh;Remote.store = base+"/Remote"
    defer {Remote.ssh = "/usr/bin/ssh"}
    guard case .success(let found) = Remote.check("devbox","~/my app",.claude) else {return check(false,"find the folder")}
    check(found.hasSuffix("/there/my app") && found.hasPrefix("/"),"find the folder and its real path")
    func failure<T>(_ result:Result<T,ChangeFailure>) -> String { if case .failure(let failure) = result {return failure.message};return "" }
    check(failure(Remote.check("devbox","~/none",.claude)).contains("not there") && failure(Remote.check("devbox","~/my app",.codex)).contains("not installed") && failure(Remote.check("nowhere","~/",.claude)).contains("No computer"),"say what is missing")
    check((try? Remote.probe("devbox").get()) == [.claude],"see which agents are installed")

    let store = Store();store.local = LocalStateFile();store.alerts = false;store.watch = true;store.restorePoints = true
    check(store.addMachine("ssh devbox") == nil && store.addMachine("devbox") != nil && store.addMachine("-x") != nil && store.machines.map(\.host) == ["devbox"],"add a computer once")
    check(waitUntil {store.machineStates["devbox"]?.agents == [.claude]},"check it when it is added")
    store.startNew(.claude);store.choose(machine:"devbox");store.remoteFolder = "~/my app";store.draft = "Run the tests";store.send()
    check(waitUntil {!store.requests.isEmpty} && store.requests[0].name.contains("Bash") && store.requests[0].folder == "devbox:"+found,"its requests come to this Mac")
    check(Rule.suggested(store.requests[0]) == nil,"a request there can't become a standing rule here")
    func answer(_ yes:Bool) {let request = store.requests[0];request.decide(yes,[:]);store.remove(request.id)};answer(true)
    check(waitUntil {store.runs.isEmpty} && read(base+"/answer").contains("allow") && store.current?.last == "done over there" && store.current?.host == "devbox","answer it and get the reply")
    check(read(base+"/where").contains("/there/my app") && read(base+"/args").hasPrefix("--print,") && !files.fileExists(atPath:Bridge.directory+"/Restore/devbox"),"it ran in that folder")
    check(store.current.map{store.check(for:$0.folder) == nil && store.workspace(for:$0.folder) == nil} == true && !files.fileExists(atPath:store.current!.folder),"local features have nothing to act on")
    store.draft = "And again";store.send()
    check(waitUntil {!store.requests.isEmpty},"a follow-up runs there")
    answer(false)
    check(waitUntil {store.runs.isEmpty},"the follow-up ends");
    check(read(base+"/args").contains("--resume,far-1,") && read(base+"/answer").contains("deny"),"it resumes the same session")
    try? files.removeItem(atPath:base+"/pid")
    store.draft = "wait";store.send()
    check(waitUntil {!read(base+"/pid").isEmpty},"a long turn starts")
    let pid = Int32(read(base+"/pid").trimmingCharacters(in:.whitespacesAndNewlines))!
    store.active?.finish(.stopped)
    check(waitUntil {kill(pid,0) != 0},"stopping ends the agent over there")
    store.startNew(.claude);store.choose(machine:"devbox");store.remoteFolder = "~/none";store.draft = "x";store.send()
    check(waitUntil {!store.preparing} && store.notice.contains("not there") && store.draft == "x" && store.screen == .composer,"keep the message when the folder is wrong")

    // Its own sessions
    let now = ISO8601DateFormatter().string(from:.now)
    func log(_ id:String,_ text:String) -> String { "{\"type\":\"user\",\"cwd\":\"/srv/app\",\"sessionId\":\"\(id)\",\"timestamp\":\"\(now)\",\"message\":{\"role\":\"user\",\"content\":\"\(text)\"}}\n" }
    try save(there+"/.claude/projects/app/s1.jsonl",log("s1","first job"))
    try save(there+"/.claude/projects/app/s2.jsonl",log("s2",String(repeating:"long ",count:200))+String(repeating:log("s2",String(repeating:"x",count:900)),count:900)+log("s2","the end"))
    try save(there+"/.claude/projects/app/subagents/s3.jsonl",log("s3","helper"))
    try save(there+"/.claude/projects/app/old.jsonl",log("old","old job"))
    try files.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-9*86400)],ofItemAtPath:there+"/.claude/projects/app/old.jsonl")
    let mirror = Remote.Mirror(Machine(host:"devbox"))
    let sessions = try mirror.read().get()
    check(Set(sessions.map(\.id)) == ["s1","s2"] && sessions.allSatisfy{$0.folder == "devbox:/srv/app" && $0.limits.isEmpty} && sessions.first{$0.id == "s2"}?.title.contains("the end") == true,"read recent sessions, long ones from both ends")
    let copy = base+"/Remote/devbox/.claude/projects/app/s2.jsonl", size = (try files.attributesOfItem(atPath:copy))[.size] as! Int
    try check(size == 600001 && (files.attributesOfItem(atPath:copy))[.posixPermissions] as? Int == 0o600,"keep a short private copy")
    try save(copy,"kept");try files.removeItem(atPath:there+"/.claude/projects/app/s1.jsonl")
    let again = try mirror.read().get()
    check(read(copy) == "kept" && !again.contains{$0.id == "s1"} && !files.fileExists(atPath:base+"/Remote/devbox/.claude/projects/app/s1.jsonl"),"fetch only what changed and drop what is gone")
    try save(there+"/.claude/projects/app/s4.jsonl",log("s4","from the terminal"));store.refreshRemote(store.machines[0])
    check(waitUntil {store.sessions.contains{$0.id == "s4" && $0.host == "devbox"}} && !store.usageRows.contains{$0.session == "s4"},"list its sessions beside local ones")
    store.removeMachine(store.machines[0])
    check(waitUntil {!files.fileExists(atPath:base+"/Remote/devbox")} && !store.sessions.contains{$0.id == "s4"} && store.machine == nil && files.fileExists(atPath:there+"/.claude/projects/app/s4.jsonl"),"removing a computer removes only the copies")
}
