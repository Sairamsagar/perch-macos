import AppKit
import SwiftUI

func testWriting() throws {
    let files = FileManager.default, base = Bridge.directory+"/w"
    try files.createDirectory(atPath:base,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
    defer {try? files.removeItem(atPath:base)}
    func save(_ path: String,_ text: String) throws {
        try Data(text.utf8).write(to:URL(fileURLWithPath:path))
        try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:path)
    }
    func wait(_ seconds: Double = 10,_ done: ()->Bool) -> Bool {
        let end = Date(timeIntervalSinceNow:seconds)
        while !done() && Date() < end {RunLoop.main.run(until:Date(timeIntervalSinceNow:0.02))}
        return done()
    }
    func mode(_ path: String) -> Int? { (try? files.attributesOfItem(atPath:path)[.posixPermissions]) as? Int }
    LocalStateFile.file = URL(fileURLWithPath:base+"/state.json")

    // Return
    func key(_ modifiers: SwiftUI.EventModifiers = [],on: Bool = true,composing: Bool = false,suggesting: Bool = false,locked: Bool = false,repeated: Bool = false) -> ReturnKey {
        ReturnKey.action(modifiers,on:on,composing:composing,suggesting:suggesting,locked:locked,repeated:repeated)
    }
    check(key() == .send && key(.shift) == .newLine && key(.command) == .pass && key([.command,.shift]) == .pass && key(.option) == .pass,"Return sends, Shift-Return starts a line and Command-Return stays with the button")
    check(key(on:false) == .pass && key(.shift,on:false) == .pass && key(on:false,suggesting:true) == .pass,"Return is untouched while the setting is off")
    check(key(composing:true) == .pass && key(.shift,composing:true) == .pass && key(composing:true,suggesting:true) == .pass,"Return confirms a composition and never sends it")
    check(key(suggesting:true) == .complete && key(suggesting:true,locked:true) == .complete && key(.shift,suggesting:true) == .newLine,"Return takes an open suggestion first")
    check(key(locked:true) == .nothing && key(repeated:true) == .nothing && key(suggesting:true,repeated:true) == .nothing && key(.shift,locked:true) == .newLine,"a locked message and a held key send nothing")
    check(key(.capsLock) == .send && key([.numericPad,.shift]) == .newLine,"Caps Lock and the number pad don't change Return")
    check(ReturnKey.hint(true) == "↵" && ReturnKey.hint(false) == "⌘↵","the button names the key that sends")

    // The text view behind the message
    _ = NSApplication.shared
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:400,height:200),styleMask:[.titled],backing:.buffered,defer:true)
    window.isReleasedWhenClosed = false
    func editor(_ y: CGFloat) -> NSTextView {
        let box = NSView(frame:NSRect(x:10,y:y,width:300,height:40)), text = NSTextView(frame:NSRect(x:0,y:0,width:300,height:40))
        box.addSubview(text);window.contentView!.addSubview(box)
        text.isContinuousSpellCheckingEnabled = false
        return text
    }
    let message = editor(20), search = editor(120), marker = NSView(frame:NSRect(x:10,y:20,width:300,height:40)), probe = EditorProbe()
    window.contentView!.addSubview(marker);probe.view = marker
    message.isAutomaticTextReplacementEnabled = true
    window.makeFirstResponder(search);probe.check(true)
    check(!search.isContinuousSpellCheckingEnabled && !message.isContinuousSpellCheckingEnabled,"a search field is never spell checked")
    window.makeFirstResponder(message);probe.check(true);probe.check(true)
    check(message.isContinuousSpellCheckingEnabled && !message.isAutomaticSpellingCorrectionEnabled && !message.isAutomaticTextReplacementEnabled,"the message is checked and never corrected")
    window.makeFirstResponder(search);probe.check(true)
    check(!message.isContinuousSpellCheckingEnabled && message.isAutomaticTextReplacementEnabled && !search.isContinuousSpellCheckingEnabled,"checking ends when the cursor moves on")
    window.makeFirstResponder(message);probe.check(true);probe.check(false)
    check(!message.isContinuousSpellCheckingEnabled,"checking ends with the setting")
    message.string = "onetwo";message.setSelectedRange(NSRange(location:3,length:0));message.isFieldEditor = true
    probe.focused?.insertNewlineIgnoringFieldEditor(nil)
    check(message.string == "one\ntwo","a new line goes in at the cursor")
    message.setMarkedText("に",selectedRange:NSRange(location:1,length:0),replacementRange:NSRange(location:NSNotFound,length:0))
    check(probe.focused?.hasMarkedText() == true,"an open composition is noticed")
    message.unmarkText();window.close()

    // Presets
    check(Presets.clean("  Quick \n fixes ") == "Quick fixes" && Presets.clean(String(repeating:"a",count:90)).count == 40,"a preset name is one short line")
    let quick = ModelPreset(name:"Quick",agent:.claude,model:"haiku",effort:nil), deep = ModelPreset(name:"Deep",agent:.codex,model:"gpt-5",effort:"high")
    check(Presets.problem(" quick ",[quick]) != nil && Presets.problem("",[]) != nil && Presets.problem("QUICK",[quick],except:quick.id) == nil,"names are unique, apart from their own")
    check(Presets.moved([quick,deep],deep.id,by:-1) == [deep,quick] && Presets.moved([quick,deep],deep.id,by:1) == [quick,deep] && Presets.moved([quick],UUID(),by:1) == [quick],"presets move within the list")
    check(Presets.usable(.codex,with:.claude,fixed:false,reachable:true) && !Presets.usable(.codex,with:.claude,fixed:true,reachable:true) && Presets.usable(.claude,with:.claude,fixed:true,reachable:false) && !Presets.usable(.gemini,with:.gemini,fixed:false,reachable:true),"a session keeps its agent")
    let mixed = Presets.options(ModelPreset(name:"x",agent:.claude,model:"; rm",effort:"high"),keeping:ChatOptions(model:"old",effort:"low",also:["/b"]))
    check(mixed == ChatOptions(model:nil,effort:"high",also:["/b"]),"a preset changes only model and effort, and never carries a command")
    Agent.standIns = [.claude:"/usr/bin/true",.codex:"/usr/bin/true"];defer {Agent.standIns = [:]}
    let store = Store();store.local = LocalStateFile()
    store.screen = .composer;store.agent = .claude;store.options = ChatOptions(model:"opus",effort:"max")
    check(store.savePreset("Big") == nil && store.presets.first?.model == "opus" && store.presets.first?.effort == "max" && store.savePreset("big") != nil,"save the current model")
    store.local.presets = store.presets+[deep]
    check(store.usePreset(2) && store.agent == .codex && store.options.model == "gpt-5" && store.options.effort == "high","a preset switches the agent of a new chat")
    check(!store.usePreset(3) && !store.usePreset(0),"a number without a preset does nothing")
    store.sessions = [Session(id:"s1",agent:.claude,folder:"/p",phase:.finished)];store.selected = "s1";store.screen = .detail
    check(!store.canUse(deep) && store.usePreset(2) && store.options(for:"s1") == ChatOptions() && !store.notice.isEmpty,"a session refuses a preset of another agent")
    check(store.usePreset(1) && store.options(for:"s1").model == "opus","a session takes a preset of its own agent")
    store.screen = .home
    check(!store.usePreset(1),"the keys rest on other pages")
    store.screen = .composer
    check(store.renamePreset(deep.id," Slow  one ") == nil && store.presets.last?.name == "Slow one" && store.renamePreset(deep.id,"Big") != nil,"rename a preset")
    while store.presets.count < Presets.most {_ = store.savePreset("P\(store.presets.count)")}
    check(store.presets.count == 9 && store.savePreset("Ten") != nil && LocalStateFile.read().presets == store.presets,"nine presets, kept on disk")
    for preset in store.presets {store.removePreset(preset.id)}
    check(store.local.presets == nil,"delete presets")

    // Terminals
    check(Terminals.runsScripts(["CFBundleDocumentTypes":[["CFBundleTypeRole":"Shell","LSItemContentTypes":["public.unix-executable"]]]]) && !Terminals.runsScripts(["CFBundleDocumentTypes":[["CFBundleTypeRole":"Editor","CFBundleTypeExtensions":["command"]]]]) && !Terminals.runsScripts([:]),"an editor of scripts is no terminal")
    check(Terminals.way("com.mitchellh.ghostty",[:]) == .script && Terminals.way("org.alacritty",[:]) == .argument && Terminals.way("com.example.other",[:]) == .copy,"each terminal gets the command its own way")
    check(Terminals.app("") == nil && Terminals.app("com.example.gone",{ _ in nil }) == nil && Terminals.app(base+"/None.app") == nil,"a missing terminal is noticed")
    let made = Terminals.installed { $0 == "net.kovidgoyal.kitty" ? URL(fileURLWithPath:base):nil }
    check(made.map(\.name) == ["kitty"] && made.first?.way == .script,"list only installed terminals")
    let project = base+"/it's a $HOME `x`", scripts = base+"/Resume"
    try files.createDirectory(atPath:project,withIntermediateDirectories:true)
    let agent = base+"/fake agent", shell = base+"/shell", record = base+"/record"
    try save(agent,"#!/bin/sh\n{ pwd; for a in \"$@\"; do echo \"$a\"; done; } > '\(record)'\n")
    // Stands in for the login shell, so no profile of this Mac runs.
    try save(shell,"#!/bin/sh\nif [ \"$1\" = -lic ]; then exec /bin/sh -c \"$2\"; fi\nexit 0\n")
    Agent.standIns = [.claude:agent]
    let session = Session(id:"abc-1",agent:.claude,folder:project)
    guard let script = Terminals.write(session,in:scripts) else {return check(false,"write a resume script")}
    check(mode(scripts) == 0o700 && mode(script.path) == 0o700 && script.pathExtension == "command","only the user can read or run the script")
    let ran = Command.run("/bin/sh",[script.path],environment:["SHELL":shell],seconds:10,limit:10_000)
    let lines = ((try? String(contentsOfFile:record,encoding:.utf8)) ?? "").split(separator:"\n").map(String.init)
    check(ran?.status == 0 && lines.first?.hasSuffix("/it's a $HOME `x`") == true && Array(lines.dropFirst()) == Agent.claude.resumeArgs("abc-1"),"the script continues the session in its folder")
    check(!files.fileExists(atPath:script.path),"the script removes itself")
    check(Terminals.write(Session(id:"a\nb",agent:.claude,folder:"/p"),in:scripts) == nil,"no script for an unsafe session")
    let old = Terminals.write(session,in:scripts), new = Terminals.write(session,in:scripts)
    try files.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-3600)],ofItemAtPath:old!.path)
    Terminals.sweep(in:scripts)
    check(!files.fileExists(atPath:old!.path) && files.fileExists(atPath:new!.path),"old scripts are removed, new ones wait")
    check(!Terminals.script("/q","/f","x").contains("cd '/q'") && !Terminals.script("/q",nil,"x").contains("cd "),"a remote session changes no local folder")

    // tmux
    let panes = Tmux.panes("/dev/ttys001 %0 @0 $0 main\n/dev/ttys002 %3 @2 $1 my work  notes\n/dev/ttys002 %3 @2 $4 \nbad line\n/dev/ttys003 3 @1 $1 x\n")
    check(panes.count == 3 && panes[1].name == "my work  notes" && panes[1].pane == "%3" && panes[2].name.isEmpty,"read panes, with spaces in names")
    let clients = Tmux.clients("/dev/ttys010 501 $1 100\n/dev/ttys011 502 $4 900\n/dev/ttys012 503 $0 999\n 504 $1 5\n/dev/ttys013 x $1 5\n")
    check(clients.count == 3,"skip clients without a terminal")
    let chosen = Tmux.choose("/dev/ttys002",panes,clients)
    check(chosen?.pane.session == "$4" && chosen?.clients.map(\.pid) == [502],"the last used terminal wins for a shared window")
    let away = Tmux.choose("/dev/ttys002",panes,[clients[2]])
    check(away?.pane.session == "$1" && away?.clients.isEmpty == true && Tmux.choose("/dev/ttys099",panes,clients) == nil,"a session nobody shows has no terminal")
    let place = Tmux.Place(binary:"/bin/tmux",socket:"/tmp/a b/it's",pane:panes[1])
    check(place.attach == "tmux -S '/tmp/a b/it'\\''s' attach-session -t '$1'" && place.selection == ["-S","/tmp/a b/it's","select-window","-t","$1:@2",";","select-pane","-t","%3"],"name the exact pane")
    check(Tmux.isServer("/opt/homebrew/Cellar/tmux/3.5/bin/tmux") && !Tmux.isServer("/Applications/tmuxer") && !Tmux.isServer(""),"recognize a tmux server")
    // A stand-in with two servers. Only the second one has the pane.
    let tmux = base+"/tmux", log = base+"/tmux log"
    try save(tmux,"""
    #!/bin/sh
    case "$*" in
      *select-window*) for a in "$@"; do echo "$a"; done > '\(log)';;
      *"/one list-panes"*) echo '/dev/ttys001 %0 @0 $0 main';;
      *"/two list-panes"*) echo '/dev/ttys007 %5 @4 $2 side project';;
      *"/two list-clients"*) echo '/dev/ttys020 77 $2 10';;
      *) echo 'no server running' >&2; exit 1;;
    esac
    """)
    let found = Tmux.find("/dev/ttys007",tmux,["/none","/one","/two"])
    check(found?.place.socket == "/two" && found?.place.pane.name == "side project" && found?.clients.first?.tty == "/dev/ttys020" && Tmux.find("/dev/ttys008",tmux,["/one","/two"]) == nil,"search every server for the pane")
    check(Tmux.select(found!.place) && (try? String(contentsOfFile:log,encoding:.utf8)) == "-S\n/two\nselect-window\n-t\n$2:@4\n;\nselect-pane\n-t\n%5\n","select the window and pane")
    check(Tmux.binary(tmux) == tmux && AgentWindow.Target.tmux(place,shown:nil).app == nil && AgentWindow.Target.tmux(place,shown:.app(URL(fileURLWithPath:"/A.app"))).app?.path == "/A.app","a pane leads to the terminal that shows it")
    // A real socket, read back through libproc.
    let sockets = "/tmp/q\(getpid())", dir = sockets+"/tmux-\(getuid())", path = dir+"/work"
    try files.createDirectory(atPath:dir,withIntermediateDirectories:true);defer {try? files.removeItem(atPath:sockets)}
    try save(dir+"/a file","")
    let listener = socket(AF_UNIX,SOCK_STREAM,0);defer {close(listener)}
    var address = sockaddr_un();address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of:&address.sun_path) { $0.copyBytes(from:Array(path.utf8)) }
    let bound = withUnsafePointer(to:&address) { $0.withMemoryRebound(to:sockaddr.self,capacity:1) { bind(listener,$0,socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    check(bound == 0 && listen(listener,1) == 0 && Tmux.sockets(getpid()).contains { $0.hasSuffix(path) } && Tmux.usual([sockets]) == [path],"find a server's socket")

    // Ports
    check(!Tmux.own(sockets+"/tmux-\(getuid())",user:getuid()+1),"leave a socket folder of another user alone")
    chmod(sockets+"/tmux-\(getuid())",0o777)
    check(Tmux.usual([sockets]).isEmpty,"leave a socket folder alone when others can write to it")
    check(LocalPort.usual(80) == 8080 && LocalPort.usual(3000) == 3000,"a system port moves up")
    check(LocalPort.free(3000,busy:{ $0 < 3002 }) == 3002 && LocalPort.free(3000,avoid:[3000],busy:{ _ in false }) == 3001 && LocalPort.free(65535,avoid:[65535],busy:{ _ in false }) == 1024 && LocalPort.free(3000,busy:{ _ in true }) == nil,"take the next free port")
    let web = socket(AF_INET,SOCK_STREAM,0)
    var local = sockaddr_in(), size = socklen_t(MemoryLayout<sockaddr_in>.size)
    local.sin_family = sa_family_t(AF_INET);local.sin_len = UInt8(size);local.sin_addr.s_addr = inet_addr("127.0.0.1")
    _ = withUnsafePointer(to:&local) { $0.withMemoryRebound(to:sockaddr.self,capacity:1) { bind(web,$0,size) } }
    _ = listen(web,4)
    _ = withUnsafeMutablePointer(to:&local) { $0.withMemoryRebound(to:sockaddr.self,capacity:1) { getsockname(web,$0,&size) } }
    let taken = Int(UInt16(bigEndian:local.sin_port))
    check(LocalPort.busy(taken),"notice a port in use")
    close(web)
    check(!LocalPort.busy(taken),"notice a port that is free again")

    let forward = PortForward(host:"me@box",remote:3000,local:3001), arguments = forward.arguments
    check(arguments.suffix(4) == ["-L","127.0.0.1:3001:127.0.0.1:3000","--","me@box"] && arguments.contains("BatchMode=yes") && arguments.contains("ExitOnForwardFailure=yes") && !arguments.contains("ClearAllForwardings=yes"),"forward one port, only for this Mac")
    check(!PortForward(host:"-oProxyCommand=x",remote:1,local:3000).valid && !PortForward(host:"box",remote:0,local:3000).valid && !PortForward(host:"box",remote:80,local:80).valid && forward.valid,"refuse unsafe hosts and ports")
    check(forward.problem("bind [127.0.0.1]:3001: Address already in use",opened:false).contains("3001") && forward.problem("quindeo-open\nchannel 2: open failed: connect failed: Connection refused\n",opened:true) == "The connection to me@box ended." && forward.problem("me@box: Permission denied (publickey).",opened:false).contains("refused the sign-in"),"say why a port closed")

    let real = Remote.ssh, ssh = base+"/ssh";defer {Remote.ssh = real;Forwarder.shared.stopAll()}
    try save(ssh,"""
    #!/bin/sh
    case "$*" in
      *" bad") echo 'bad: Permission denied (publickey).' >&2; exit 255;;
    esac
    echo quindeo-open
    echo 'channel 2: open failed: connect failed: Connection refused' >&2
    exec /bin/sleep 60
    """)
    Remote.ssh = ssh
    store.local.machines = [Machine(host:"box"),Machine(host:"bad")]
    check(store.addForward("other",remote:"3000",local:"") != nil && store.addForward("box",remote:"x",local:"") != nil && store.addForward("box",remote:"70000",local:"") != nil && store.addForward("box",remote:"3000",local:"80") != nil && store.forwards.isEmpty,"refuse a port that can't work")
    let first = PortForward(host:"box",remote:3000,local:3000), second = PortForward(host:"bad",remote:4000,local:4000), desk = Forwarder.shared
    store.local.forwards = [first,second]
    check(desk.state(first.id) == .off && desk.pids.isEmpty,"a saved port stays closed")
    store.startForward(first.id,busy:{ $0 == 3000 })
    check(store.forwards.first?.local == 3001 && desk.active(first.id),"use another port when the first is taken")
    check(wait { desk.state(first.id) == .open && desk.notes[first.id] == "Nothing answered on port 3000 over there." },"a port opens, and says when nothing answers")
    store.startForward(second.id,busy:{ _ in false })
    check(wait { desk.state(second.id) == .failed("bad refused the sign-in. Quindeo needs an SSH key that works without typing a password.") } && !desk.active(second.id),"a refused sign-in is explained")
    let pid = desk.pids.first ?? 0
    store.stopForward(first.id)
    check(desk.state(first.id) == .off && wait { kill(pid,0) != 0 },"stopping ends ssh")
    store.startForward(first.id,busy:{ _ in false })
    let again = desk.pids.first ?? 0
    check(again > 0 && wait { desk.state(first.id) == .open },"start it again")
    store.dropForwards("box")
    check(store.forwards.map(\.host) == ["bad"] && desk.pids.isEmpty && wait { kill(again,0) != 0 },"removing a computer closes its ports")
    store.local.forwards = [first];store.startForward(first.id,busy:{ _ in false })
    let last = desk.pids.first ?? 0
    store.stopForwards()
    check(last > 0 && desk.pids.isEmpty && wait { kill(last,0) != 0 },"quitting closes every port")
}
