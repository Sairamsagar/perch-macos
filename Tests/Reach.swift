import CryptoKit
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
    store.trust(base+"/shop");store.trust(base+"/home")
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
    check(parsed("noise\nquindeo-logs 100\n+ 3 3 9 .claude/projects/a/b.jsonl\n{}\n\n= 5 9 .codex/sessions/c.jsonl\n") == 2 && parsed("quindeo-logs 100\n") == 0,"read the list of logs")
    check(["../x.jsonl",".claude/projects/../../x.jsonl","/etc/x.jsonl",".claude/projects/a/b.txt",".claude/projects//b.jsonl",".ssh/a.jsonl"].allSatisfy{parsed("quindeo-logs 1\n+ 1 1 1 "+$0+"\na\n") == nil},"refuse files outside the log folders")
    check(parsed("quindeo-logs 1\n+ 99999 1 1 .claude/projects/a/b.jsonl\nabc") == nil && parsed("quindeo-logs 1\n+ -4 1 1 .claude/projects/a/b.jsonl\nabc") == nil && parsed("hello") == nil,"refuse wrong lengths")

    // The stand-in runs the command here, with another home folder.
    let ssh = base+"/ssh-stand-in"
    try save(ssh,"""
    #!/bin/sh
    while [ "$1" != -- ]; do shift; done; shift; host=$1; shift
    [ "$host" = devbox ] || { echo "ssh: Could not resolve hostname $host: nodename nor servname provided" >&2; exit 255; }
    echo "$*" | grep -c QUINDEO_MANAGED_RUN >> '\(base)/calls'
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

    let store = Store();store.local = LocalStateFile();store.alerts = false;store.watch = true
    check(store.addMachine("ssh devbox") == nil && store.addMachine("devbox") != nil && store.addMachine("-x") != nil && store.machines.map(\.host) == ["devbox"],"add a computer once")
    check(waitUntil {store.machineStates["devbox"]?.agents == [.claude]},"check it when it is added")
    store.startNew(.claude);store.choose(machine:"devbox");store.remoteFolder = "~/my app";store.draft = "Run the tests";store.send()
    check(waitUntil {store.trustAsk != nil} && store.trustAsk?.folder == "devbox:"+found && store.runs.isEmpty,"ask before a chat starts in a folder on another computer")
    store.answerTrust(true)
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
    // The chats above started a read of their own, and a second one is ignored until it ends.
    _ = waitUntil {store.readingRemote.isEmpty}
    try save(there+"/.claude/projects/app/s4.jsonl",log("s4","from the terminal"));store.refreshRemote(store.machines[0])
    check(waitUntil {store.sessions.contains{$0.id == "s4" && $0.host == "devbox"}} && !store.usageRows.contains{$0.session == "s4"},"list its sessions beside local ones")
    store.removeMachine(store.machines[0])
    check(waitUntil {!files.fileExists(atPath:base+"/Remote/devbox")} && !store.sessions.contains{$0.id == "s4"} && store.machine == nil && files.fileExists(atPath:there+"/.claude/projects/app/s4.jsonl"),"removing a computer removes only the copies")
}

/// A stand-in for the Tailscale program. It keeps what it was asked in `calls`.
func tailscaleStandIn(_ base: String,login: String = "Me@Example.com") throws -> String {
    let path = base+"/tailscale-stand-in"
    try Data("""
    #!/bin/sh
    echo "$TAILSCALE_BE_CLI $*" >> '\(base)/calls'
    case "$*" in
      "status --json") if [ -f '\(base)/down' ]; then echo '{"BackendState":"NeedsLogin"}'; else echo '{"BackendState":"Running","Self":{"DNSName":"mac.tail1234.ts.net.","UserID":42},"User":{"42":{"LoginName":"\(login)"}}}'; fi;;
      "serve status --json") cat '\(base)/served' 2>/dev/null || echo '{}';;
      *off) [ -f '\(base)/stuck' ] && exit 1; rm -f '\(base)/served';;
      serve*) [ -f '\(base)/stuck' ] && exit 1; [ -f '\(base)/slow' ] && sleep 2; if [ -f '\(base)/ask' ]; then echo 'Serve is not enabled on your tailnet. To enable, visit: https://login.tailscale.com/f/serve?node=abc'; exit 1; fi
        for a in "$@"; do t=$a; done; echo "{\\"Web\\":{\\"mac.tail1234.ts.net:8443\\":{\\"Handlers\\":{\\"/\\":{\\"Proxy\\":\\"$t\\"}}}}}" > '\(base)/served';;
    esac
    """.utf8).write(to:URL(fileURLWithPath:path))
    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:path)
    return path
}

func testPhone() throws {
    try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    try FileManager.default.createDirectory(atPath:Bridge.directory,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
    let files = FileManager.default, base = work.path
    func read(_ name:String) -> String { (try? String(contentsOfFile:base+"/"+name,encoding:.utf8)) ?? "" }

    // The example in RFC 8291, section 5.
    let phoneKey = "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4"
    let example = try WebPush.encrypt(Data("When I grow up, I want to be a watermelon".utf8),for:.init(endpoint:"",key:phoneKey,auth:"BTBZMqHH6r4Tts7J_aSIgg"),
        key:P256.KeyAgreement.PrivateKey(rawRepresentation:Data(web64:"yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw")!),salt:Data(web64:"DGv6ra1nlYgDCS1FRnbzlw")!)
    check(example.web64 == "DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN","encrypt an alert like the standard's example")
    check(["https://web.push.apple.com/abc","https://fcm.googleapis.com/fcm/send/x","https://updates.push.services.mozilla.com/wpush/v2/x"].allSatisfy{WebPush.trusted($0) != nil} &&
        ["http://web.push.apple.com/a","https://push.apple.com.evil.test/a","https://127.0.0.1/a","https://user@web.push.apple.com/a","https://web.push.apple.com:8080/a","file:///etc/passwd"].allSatisfy{WebPush.trusted($0) == nil},"send alerts only to browsers' own services")

    func parsed(_ text:String) -> String {
        switch PhoneServer.parse(Data(text.utf8)) {case .more: return "more";case .bad(let status): return String(status);case .call(let call): return call.method+call.path+String(decoding:call.body,as:UTF8.self)}
    }
    check(parsed("GET / HTTP/1.1\r\nHost: a\r\n\r\n") == "GET/" && parsed("POST /a HTTP/1.1\r\nContent-Length: 2\r\n\r\nhi") == "POST/ahi" && parsed("POST /a HTTP/1.1\r\nContent-Length: 3\r\n\r\nhi") == "more" && parsed("GET / HT") == "more","read requests")
    check(parsed("PUT / HTTP/1.1\r\n\r\n") == "400" && parsed("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n") == "413" && parsed("POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n") == "400" && parsed("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n") == "411" && parsed(String(repeating:"a",count:20000)) == "431" &&
        parsed("GET / HTTP/1.1\r\nTailscale-User-Login: a\r\nTailscale-User-Login: b\r\n\r\n") == "400","refuse malformed, large and doubled requests")

    Tailnet.program = try tailscaleStandIn(base)
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.sounds = [:]
    let phone = store.phone
    phone.resume(store)
    check(phone.state == .off && !read("calls").contains("serve"),"off until the user turns it on")
    try Data().write(to:URL(fileURLWithPath:base+"/down"));phone.turn(on:true)
    func problem() -> String { if case .problem(let text,_) = phone.state {return text};return "" }
    check(waitUntil {problem().contains("sign in")},"say when Tailscale isn't connected")
    try files.removeItem(atPath:base+"/down");try Data().write(to:URL(fileURLWithPath:base+"/ask"));phone.start()
    check(waitUntil {if case .problem(_,let link) = phone.state {return link?.host == "login.tailscale.com"};return false},"link to Tailscale's own page when Serve is off")
    try files.removeItem(atPath:base+"/ask")
    try Data(#"{"Web":{"mac.tail1234.ts.net:8443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:9"}}}}}"#.utf8).write(to:URL(fileURLWithPath:base+"/served"));phone.start()
    check(waitUntil {problem().contains("something else")},"never replace what the user already serves")
    try files.removeItem(atPath:base+"/served")
    let page = PhonePage.files, partial = URL(fileURLWithPath:base+"/page")
    try files.createDirectory(at:partial,withIntermediateDirectories:true)
    try Data("1".utf8).write(to:partial.appendingPathComponent("app.js"));try Data().write(to:partial.appendingPathComponent("sw.js"))
    PhonePage.files = PhonePage.load(from:partial) ?? [:];phone.start()
    check(page.count == 5 && problem().contains("missing from this copy"),"say when a file of the phone page is missing, instead of a blank page")
    PhonePage.files = page;phone.start()
    check(waitUntil {phone.state == .on("https://mac.tail1234.ts.net:8443")} && read("calls").contains("1 serve --bg --https=8443 http://127.0.0.1:\(phone.file.port)"),"serve a page on this Mac through Tailscale")
    check((try files.attributesOfItem(atPath:PhoneFile.file.path)[.posixPermissions] as? Int) == 0o600,"keep its file private")

    // A phone
    let port = phone.file.port, session = URLSession(configuration:.ephemeral)
    var cookie = ""
    func call(_ path:String,_ body:JSON? = nil,login:String? = "me@example.com",origin:String? = "https://mac.tail1234.ts.net:8443",with key:String? = nil) -> (status:Int,json:JSON,headers:[AnyHashable:Any],text:String) {
        var request = URLRequest(url:URL(string:"http://127.0.0.1:\(port)"+path)!);request.httpShouldHandleCookies = false
        if let login {request.setValue(login,forHTTPHeaderField:"Tailscale-User-Login")}
        let key = key ?? cookie
        if !key.isEmpty {request.setValue("other=1; "+key,forHTTPHeaderField:"Cookie")}
        if let body {
            request.httpMethod = "POST";request.httpBody = try! JSONSerialization.data(withJSONObject:body);request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            if let origin {request.setValue(origin,forHTTPHeaderField:"Origin")}
        }
        var result: (Int,JSON,[AnyHashable:Any],String)?
        session.dataTask(with:request) { data,response,_ in
            let http = response as? HTTPURLResponse, data = data ?? Data()
            DispatchQueue.main.async {result = (http?.statusCode ?? 0,((try? JSONSerialization.jsonObject(with:data)) as? JSON) ?? [:],http?.allHeaderFields ?? [:],String(decoding:data,as:UTF8.self))}
        }.resume()
        _ = waitUntil {result != nil}
        return result ?? (0,[:],[:],"")
    }
    let front = call("/")
    check(front.status == 200 && front.text.contains("/app.js") && (front.headers["Content-Security-Policy"] as? String)?.contains("default-src 'none'") == true && ["/app.js","/app.css","/sw.js","/manifest.webmanifest"].allSatisfy{ let r = call($0); return r.status == 200 && !r.text.isEmpty },"serve the page with a strict policy")
    check(call("/api/state").status == 401 && call("/api/state",login:nil).status == 403 && call("/api/state",login:"other@example.com").status == 403 && call("/../Phone.json").status == 404,"nothing without pairing, or for anyone else")
    let first = phone.code
    check(call("/api/pair",["code":first],login:nil).status == 403 && call("/api/pair",["code":first],origin:"https://evil.test").status == 403 && call("/api/pair",["code":first],origin:nil).status == 403 && phone.code == first,"pair only from its own page")
    for _ in 0..<5 {_ = call("/api/pair",["code":"WRONGONE"])}
    check(phone.code.isEmpty && call("/api/pair",["code":first]).status == 403,"five wrong codes end the code")
    phone.newCode();let good = phone.code
    let paired = call("/api/pair",["code":good.prefix(4).lowercased()+" "+good.suffix(4),"name":"iPhone<b>"])
    let header = (paired.headers["Set-Cookie"] as? String) ?? ""
    check(paired.status == 200 && ["__Host-quindeo=","Secure","HttpOnly","SameSite=Strict"].allSatisfy(header.contains) && phone.file.devices.first?.name == "iPhoneb" && phone.code.isEmpty,"pair with the code")
    cookie = header.components(separatedBy:";")[0]
    try check(call("/api/pair",["code":good]).status == 403 && !(String(contentsOf:PhoneFile.file,encoding:.utf8)).contains(String(cookie.dropFirst("__Host-quindeo=".count))),"a code works once and the key isn't stored")
    check(call("/api/state").status == 200 && call("/api/state",login:"other@example.com").status == 403 && call("/api/state",with:"__Host-quindeo="+String(repeating:"a",count:43)).status == 401,"the key works only for its owner")

    // Requests
    var said = [(Bool,[String:String])]()
    func ask(_ name:String,_ details:String = "npm test",_ questions:[Question] = []) {store.ask(Request(agent:.claude,folder:"/tmp/app",name:name,details:details,questions:questions,sessionID:"s1",command:details,canNote:true) {said.append(($0,$1))})}
    ask("Bash");var state = call("/api/state")
    let version = state.headers["X-Version"] as? String ?? ""
    check(state.json.rows("requests").first?.str("details") == "npm test" && !version.isEmpty && call("/api/state?v="+version).status == 204,"show what an agent asks, and only when it changed")
    let id = state.json.rows("requests")[0].str("id")
    check(call("/api/answer",["id":id,"yes":true],origin:"https://evil.test").status == 403 && call("/api/answer",["id":id,"yes":true],with:"x=1").status == 401 && call("/api/answer",["id":id]).status == 400 && said.isEmpty,"other pages can't answer")
    check(call("/api/answer",["id":id,"yes":true]).status == 200 && said.last?.0 == true && store.requests.isEmpty && call("/api/answer",["id":id,"yes":false]).status == 409 && said.count == 1,"allow once from the phone")
    ask("Bash");_ = call("/api/answer",["id":store.requests[0].id.uuidString,"yes":false,"note":"Use pnpm"])
    check(said.last?.0 == false && said.last?.1["__denial"] == "Use pnpm","deny with a note")
    ask("Question","",[Question(id:"q",text:"Which?",options:["A","B"])]);let question = store.requests[0].id.uuidString
    check(call("/api/answer",["id":question,"yes":true]).status == 400 && call("/api/answer",["id":question,"yes":true,"values":["q":"B","extra":"x"]]).status == 200 && said.last?.1 == ["q":"B"],"answer a question")
    ask("Write",String(repeating:"x",count:Phone.longest+1));let long = store.requests[0].id.uuidString
    state = call("/api/state")
    check(state.json.rows("requests")[0]["whole"] as? Bool == false && call("/api/answer",["id":long,"yes":true]).status == 403 && call("/api/answer",["id":long,"yes":false]).status == 200,"what can't be read in full can't be allowed")

    // Replies
    let cli = base+"/claude"
    try Data("#!/bin/sh\nread line; echo \"$line\" >> '\(base)/prompts'\nprintf '{\"type\":\"result\",\"session_id\":\"s1\",\"result\":\"ok\"}\\n'\n".utf8).write(to:URL(fileURLWithPath:cli))
    try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:cli)
    for agent in Agent.allCases {Agent.standIns[agent] = "/usr/bin/true"};Agent.standIns[.claude] = cli;store.refreshProviders()
    _ = waitUntil {store.installed.contains(.claude)}
    var chat = Session(id:"s1",agent:.claude,folder:base);chat.title = "Fix it";chat.last = "Done";chat.phase = .finished
    store.local.chats = [chat];store.merge();store.screen = .settings
    check(call("/api/state").json.rows("sessions").first?["reply"] as? Bool == true && call("/api/reply",["session":"s1","text":" "]).status == 400 && call("/api/reply",["session":"none","text":"hi"]).status == 409,"offer a reply")
    check(call("/api/reply",["session":"s1","text":"Now the docs"]).status == 200 && waitUntil {read("prompts").contains("Now the docs") && store.runs.isEmpty} && store.screen == .settings,"reply without changing what the Mac shows")

    // Alerts
    var sent = [URLRequest](), answer = 201
    WebPush.deliver = { request,done in sent.append(request);done(answer) }
    let phonePrivate = P256.KeyAgreement.PrivateKey(), auth = Phone.random(16)
    let subscription: JSON = ["endpoint":"https://web.push.apple.com/abc","key":phonePrivate.publicKey.x963Representation.web64,"auth":auth.web64]
    check(call("/api/alerts",["endpoint":"https://evil.test/a","key":phoneKey,"auth":auth.web64]).status == 400 && call("/api/alerts",subscription).status == 200 && sent.count == 1,"turn alerts on")
    let parts = (sent[0].value(forHTTPHeaderField:"Authorization") ?? "").replacingOccurrences(of:"vapid t=",with:"").components(separatedBy:", k="), token = parts[0].components(separatedBy:".")
    let claims = try JSONSerialization.jsonObject(with:Data(web64:token[1])!) as! JSON
    let signature = try P256.Signing.ECDSASignature(rawRepresentation:Data(web64:token[2])!), signer = try P256.Signing.PublicKey(x963Representation:Data(web64:parts[1])!)
    check(signer.isValidSignature(signature,for:Data((token[0]+"."+token[1]).utf8)) && claims.str("aud") == "https://web.push.apple.com" && parts[1] == call("/api/state").json.str("key"),"sign alerts")
    phone.idle = {5};ask("Bash","secret-command")
    check(sent.count == 1,"stay quiet while the Mac is in use")
    store.remove(store.requests[0].id);phone.idle = {300};ask("Bash","secret-command")
    let body = sent.last!.httpBody!, theirs = body[21..<86]
    let shared = try phonePrivate.sharedSecretFromKeyAgreement(with:P256.KeyAgreement.PublicKey(x963Representation:theirs))
    let secret = shared.hkdfDerivedSymmetricKey(using:SHA256.self,salt:auth,sharedInfo:Data("WebPush: info\0".utf8)+phonePrivate.publicKey.x963Representation+theirs,outputByteCount:32)
    func derive(_ name:String,_ count:Int) -> Data {HKDF<SHA256>.deriveKey(inputKeyMaterial:secret,salt:body[0..<16],info:Data("Content-Encoding: \(name)\0".utf8),outputByteCount:count).withUnsafeBytes{Data($0)}}
    let plain = String(decoding:try AES.GCM.open(AES.GCM.SealedBox(combined:derive("nonce",12)+body[86...]),using:SymmetricKey(data:derive("aes128gcm",16))),as:UTF8.self)
    check(sent.count == 2 && plain.contains("needs you") && !plain.contains("secret-command"),"alert once the user is away, without the command")
    answer = 410;ask("Bash")
    check(waitUntil {phone.file.devices.first?.push == nil},"stop when the phone turned alerts off")
    phone.forget(phone.file.devices[0])
    check(call("/api/state").status == 401,"a removed phone is out at once")
    phone.turn(on:false)
    check(waitUntil {read("calls").contains("serve --https=8443 off")} && call("/").status == 0 && !PhoneFile.load().enabled,"turning it off closes the page")
    for request in store.requests {store.remove(request.id)}

    // What the phone shows must be what it allows
    let long2 = "retries = 3"+String(repeating:" ",count:420)+"; run('late')", change: JSON = ["file_path":"/tmp/app/a.py","old_string":"retries = 2","new_string":long2]
    func edit(_ input: JSON) -> Request { Request(agent:.claude,folder:"/tmp/app",name:"Edit",details:pretty(input),edits:Diff.edits(tool:"Edit",input:input)) { _,_ in } }
    check(!Phone.whole(edit(change)) && Phone.whole(edit(["file_path":"/a","old_string":"b","new_string":"c"])),"an edit with a shortened line can't be allowed from the phone")
    let joined = String(repeating:"a",count:399)+"\u{600}\t; run('late')"
    check(!Phone.whole(edit(["file_path":"/a","old_string":"b","new_string":joined])),"a shortened line counts as shortened whatever it ends with")

    // The route in Tailscale
    func served() -> String { read("served") }
    let mine = #"{"Web":{"mac.tail1234.ts.net:8443":{"Handlers":{"/":{"Proxy":"http://127.0.0.1:3000"}}}}}"#
    check(waitUntil {!files.fileExists(atPath:base+"/served") && phone.file.routes == nil},"nothing stays served after turning it off")
    try Data().write(to:URL(fileURLWithPath:base+"/slow"));try Data().write(to:URL(fileURLWithPath:base+"/calls"))
    phone.turn(on:true);_ = waitUntil {read("calls").contains("--bg")};phone.turn(on:false)
    check(waitUntil {phone.file.routes == nil} && !files.fileExists(atPath:base+"/served") && phone.state == .off,"turning it off while Tailscale is still starting leaves nothing behind")
    try files.removeItem(atPath:base+"/slow")
    try mine.write(toFile:base+"/served",atomically:true,encoding:.utf8)
    phone.turn(on:true);_ = waitUntil {problem().contains("something else")};phone.turn(on:false)
    check(waitUntil {phone.file.routes == nil} && served() == mine,"turning it off leaves the user's own page alone")
    try files.removeItem(atPath:base+"/served")
    phone.turn(on:true);_ = waitUntil {if case .on = phone.state {return true};return false}
    let left = served(), old = phone.file.port
    phone.turn(on:false);_ = waitUntil {phone.file.routes == nil}
    // As if Quindeo had crashed and another program took its port.
    var file = phone.file;file.enabled = true;file.routes = [old];file.devices = [.init(name:"Mine",key:"x",added:Date())];file.save()
    try left.write(toFile:base+"/served",atomically:true,encoding:.utf8)
    let other = PhoneServer();var took: Int?;other.answer = { _ in .error(200,"") };other.start(old) {took = $0}
    _ = waitUntil {took != nil}
    let next = Phone();next.resume(store)
    check(waitUntil {if case .on = next.state {return true};return false} && next.file.port != old && served().contains(":\(next.file.port)") && !served().contains(":\(old)\""),"after a crash the page never leads to the program that took the port")
    check(next.file.devices.isEmpty && store.local.cards.first?.title == "Pair your phone again","phones pair again when another program had the port of a page left behind, and the user hears of it")
    other.stop()
    next.quit()
    check(!files.fileExists(atPath:base+"/served") && PhoneFile.load().routes == nil,"quitting takes the page back")
    file = PhoneFile.load();file.devices = [.init(name:"Mine",key:"x",added:Date())];file.save()
    let calmed = Phone();calmed.resume(store);_ = waitUntil {if case .on = calmed.state {return true};return false}
    calmed.quit()
    let calm = PhoneServer();took = nil;calm.answer = { _ in .error(200,"") };calm.start(calmed.file.port) {took = $0}
    _ = waitUntil {took != nil}
    let later = Phone();later.resume(store)
    check(waitUntil {if case .on = later.state {return true};return false} && later.file.devices.count == 1,"phones stay paired after a normal quit, even on another port")
    calm.stop();later.quit()
    // Tailscale refuses every change for a while.
    file = PhoneFile.load();file.enabled = true;file.routes = [4321];file.save()
    try left.replacingOccurrences(of:String(old),with:"4321").write(toFile:base+"/served",atomically:true,encoding:.utf8)
    try Data().write(to:URL(fileURLWithPath:base+"/stuck"))
    let stuck = Phone();stuck.resume(store)
    check(waitUntil {if case .problem = stuck.state {return true};return false} && stuck.file.routes?.contains(4321) == true && served().contains(":4321"),"remember a page that could not be taken back")
    try files.removeItem(atPath:base+"/stuck")
    stuck.turn(on:true)
    check(waitUntil {if case .on = stuck.state {return true};return false} && stuck.file.routes == [stuck.file.port] && !served().contains(":4321"),"take it back once Tailscale answers again")
    stuck.turn(on:false);_ = waitUntil {stuck.file.routes == nil}
    file = PhoneFile.load();file.enabled = false;file.routes = [4321];file.save()
    try left.replacingOccurrences(of:String(old),with:"4321").write(toFile:base+"/served",atomically:true,encoding:.utf8)
    let last = Phone();last.resume(store)
    check(waitUntil {last.file.routes == nil} && !files.fileExists(atPath:base+"/served"),"a page left by an earlier run goes, even with the phone off")
    let key = Phone.random(32).web64
    file = PhoneFile();file.devices = [.init(name:"Old",key:Phone.hash(key),added:Date(timeIntervalSinceNow:-91*86400))];file.save()
    let aged = Phone();aged.turn(on:true);_ = waitUntil {if case .on = aged.state {return true};return false}
    let call: PhoneServer.Call = {if case .call(let call) = PhoneServer.parse(Data("GET /api/state HTTP/1.1\r\nTailscale-User-Login: me@example.com\r\nCookie: __Host-quindeo=\(key)\r\n\r\n".utf8)) {return call};fatalError()}()
    check(aged.answer(call).status == 401,"a phone has to pair again after 90 days")
    aged.quit()
}

/// Another computer can write anything into its logs and answers.
func testHostile() throws {
    try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    try FileManager.default.createDirectory(atPath:Bridge.directory,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
    let files = FileManager.default, base = work.path, log = ".claude/projects/a/b.jsonl"
    func standIn(_ body:String) throws {
        try Data(("#!/bin/sh\n"+body).utf8).write(to:URL(fileURLWithPath:base+"/ssh"))
        try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:base+"/ssh")
        Remote.ssh = base+"/ssh";Remote.store = base+"/Remote"
    }
    func answer(_ text:String,clock:String = "$(date +%s)",time:String = "$(date +%s)",size:String? = nil) throws {
        try Data(text.utf8).write(to:URL(fileURLWithPath:base+"/log"))
        try standIn("cat >/dev/null; echo \"quindeo-logs \(clock)\"; "+(text.isEmpty ? "":"echo \"+ \(text.utf8.count) \(size ?? String(text.utf8.count)) \(time) \(log)\"; cat '\(base)/log'; echo"))
    }
    func read() -> [Session]? { try? Remote.Mirror(Machine(host:"box")).read().get() }
    func user(_ id:String,_ folder:String = "/a") -> String { #"{"type":"user","cwd":"\#(folder)","sessionId":"\#(id)","message":{"role":"user","content":"hi"}}"#+"\n" }

    try answer(user("good-1"));check(read()?.first?.handoff.contains("good-1") == true,"read a normal session")
    for (id,folder) in [(#"x\u0003touch ran\r"#,"/a"),("a b","/a"),("--resume","/a"),(#"x\n"#,"/a"),(String(repeating:"a",count:200),"/a"),("x",#"/a\u0003b"#),("x",#"/a\rb"#),("x",#"/a\u2028b"#),("x","relative")] {
        try answer(user(id,folder));check(read()?.isEmpty == true,"leave out a session with an unsafe name")
    }
    check(Session(id:"x\u{3}ls\r",agent:.claude,folder:"/a").handoff.isEmpty && Session(id:"x",agent:.claude,folder:"box:/a\rb").handoff.isEmpty && Session(id:"x y",agent:.claude,folder:"box:/a").handoff.isEmpty && !Session(id:"x y",agent:.claude,folder:"/a b").handoff.isEmpty,"never copy a command that holds a key press")
    check(!Remote.valid(host:"box\n") && !Remote.validID("x\n") && Remote.validID("0199aaaa-bbbb-cccc-dddd-eeeeeeeeeeee"),"a line end isn't part of a name")

    // Numbers
    for clock in ["-9223372036854775808","9223372036854775807","-100"] {try answer(user("x"),clock:clock);check(read() == nil,"refuse an impossible clock")}
    try answer(user("x"),time:"9223372036854775807");check(read() == nil,"refuse an impossible time")
    try answer(user("x"),size:"-5");check(read() == nil,"refuse an impossible size")
    let most = "9223372036854775807"
    let usage = #"{"type":"assistant","cwd":"/a","sessionId":"x","message":{"id":"ID","usage":{"input_tokens":N,"cache_creation_input_tokens":N,"cache_read_input_tokens":N,"output_tokens":N}}}"#.replacingOccurrences(of:"N}",with:most+"}").replacingOccurrences(of:"N,",with:most+",")+"\n"
    try answer((0..<50).map { usage.replacingOccurrences(of:"\"ID\"",with:"\"m\($0)\"") }.joined())
    check((read()?.first?.tokens ?? 0) > 0,"survive impossible token counts")
    let info: JSON = ["type":"event_msg","payload":["type":"token_count","info":["total_token_usage":["input_tokens":Int.max,"inputTokens":Int.max,"total_tokens":Int.max,"output_tokens":Int.max],"last_token_usage":["input_tokens":Int.max],"model_context_window":1],
                              "rate_limits":["primary":["used_percent":1e300,"window_minutes":Int.max,"resets_at":Int.max],"secondary":["used_percent":-1e300,"window_minutes":300,"resets_at":1_800_000_000]]] as JSON]
    var codex = Transcript(session:Session(agent:.codex));codex.consume(info);codex.consume(info)
    check(codex.session.contextText != nil && codex.session.limits.count == 1 && codex.session.limits[0].used == 0,"survive impossible Codex counts and limits")
    check(Diff.hunk("@@ -1,1 +9223372036854775807,2 @@") == nil && Diff.hunk("@@ -1,2 +3,4 @@") != nil,"refuse impossible line numbers")

    // A live answer
    for agent in Agent.allCases {Agent.standIns[agent] = "/usr/bin/true"}
    let store = Store();store.local = LocalStateFile();store.alerts = false;store.refreshProviders()
    store.local.machines = [Machine(host:"box")];store.trust("box:/a")
    func live(_ id:String,_ more:String = "") throws -> Session? {
        try standIn("read line; echo '{\"type\":\"result\",\"session_id\":\"\(id)\",\"result\":\"ok\"\(more)}'; sleep 1")
        store.launch(.claude,"box:/a","hi",nil,nil,foreground:false);_ = waitUntil {store.runs.isEmpty}
        return store.local.chats.first
    }
    check(try live("live-1",#","usage":{"input_tokens":\#(most),"output_tokens":\#(most)}"#)?.id == "live-1","survive impossible counts in a live answer")
    var here = Session(id:"local-1",agent:.claude,folder:base);here.title = "Local work";here.phase = .finished;here.time = Date(timeIntervalSinceNow:-60)
    store.local.chats = [here];store.merge()
    var there = here;there.folder = "box:/a";there.time = Date()
    store.remoteSessions["box"] = [there];store.merge()
    check(store.sessions.filter{ $0.id == "local-1" }.map(\.folder) == [base],"a session elsewhere never replaces one on this Mac")
    let clash = try live("local-1")
    check(clash?.phase == .failed && clash?.id != "local-1" && store.local.chats.contains{ $0.id == "local-1" && $0.folder == base } && store.sessions.first{ $0.id == "local-1" }?.folder == base,"another computer can't take over a local session's ID")
    check(try live(#"x\u0003y"#)?.phase == .failed,"end a chat whose ID isn't safe")
    var event = Session(id:"s",agent:.claude,folder:base);event.time = Date()
    var chat = event;chat.account = base+"/.claude-work";chat.time = Date(timeIntervalSinceNow:-60);chat.title = "t"
    store.local.chats = [chat];store.external["s"] = event;store.merge()
    check(store.sessions.first{ $0.id == "s" }?.account == chat.account,"a terminal event keeps the session's account")

    // Copies
    try answer(user("old-one"));_ = read()
    check(files.fileExists(atPath:base+"/Remote/box/"+log),"keep a copy while the log is recent")
    try answer("");check(read()?.isEmpty == true && !files.fileExists(atPath:base+"/Remote/box/"+log),"a copy goes when the log went while Quindeo was closed")
    try answer(user("old-one"));_ = read()
    try files.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-4*86400)],ofItemAtPath:base+"/Remote/box/"+log)
    try standIn("exit 255");_ = read()
    check(!files.fileExists(atPath:base+"/Remote/box/"+log),"an old copy goes even when the computer can't be reached")
    store.removeMachine(Machine(host:"box"))
    check(waitUntil {!files.fileExists(atPath:base+"/Remote/box")},"removing a computer removes copies from earlier launches")
    try files.createDirectory(atPath:base+"/.codex-work",withIntermediateDirectories:true,attributes:[.posixPermissions:0o755])
    let made = try Account.make(.codex,"Work",home:base).get()
    check((try files.attributesOfItem(atPath:made.folder)[.posixPermissions] as? Int) == 0o700,"an account folder that already existed becomes private")
}
