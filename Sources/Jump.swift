import AppKit
import Darwin

/// A running process, read with libproc. Only processes this user owns answer.
struct RunningProcess {
    let pid: pid_t
    let parent: pid_t
    let tty: String?
    let path: String

    init?(_ pid: pid_t) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0,proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size) == size else {return nil}
        self.pid = pid
        parent = pid_t(info.pbi_ppid)
        let device = dev_t(bitPattern:info.e_tdev)
        tty = device == -1 || device == 0 ? nil:devname(device,S_IFCHR).map { "/dev/"+String(cString:$0) }
        var buffer = [CChar](repeating:0,count:Int(MAXPATHLEN)*4)
        path = proc_pidpath(pid,&buffer,UInt32(buffer.count)) > 0 ? String(cString:buffer):""
    }

    /// Also answers for processes of other users. Terminal starts each shell through login, which runs as root.
    static func parent(_ pid: pid_t) -> pid_t? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        return pid > 0 && proc_pidinfo(pid,PROC_PIDT_SHORTBSDINFO,0,&info,size) == size ? pid_t(info.pbsi_ppid):nil
    }

    static func all() -> [pid_t] {
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY),getuid(),nil,0)
        guard bytes > 0 else {return []}
        var pids = [pid_t](repeating:0,count:Int(bytes)/MemoryLayout<pid_t>.size+64)
        let filled = proc_listpids(UInt32(PROC_UID_ONLY),getuid(),&pids,Int32(pids.count*MemoryLayout<pid_t>.size))
        return pids.prefix(max(0,Int(filled))/MemoryLayout<pid_t>.size).filter { $0 > 0 }
    }

    static func folder(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid,PROC_PIDVNODEPATHINFO,0,&info,size) == size else {return nil}
        return withUnsafeBytes(of:&info.pvi_cdir.vip_path) { String(cString:$0.bindMemory(to:CChar.self).baseAddress!) }
    }

    /// The program name and first arguments. CLIs written in JavaScript run as
    /// "node /path/to/gemini", so the executable alone does not name them.
    static func names(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN,KERN_PROCARGS2,pid], size = 0
        guard sysctl(&mib,3,nil,&size,nil,0) == 0,size > 4 else {return []}
        var data = [UInt8](repeating:0,count:size)
        guard sysctl(&mib,3,&data,&size,nil,0) == 0,size > 4 else {return []}
        let count = Int(data[0]) | Int(data[1])<<8
        let parts = data[4..<size].split(separator:0,omittingEmptySubsequences:true).prefix(1+min(3,count))
        return parts.map { URL(fileURLWithPath:String(decoding:$0,as:UTF8.self)).lastPathComponent }
    }

    /// Files a process holds open. Codex keeps the log of each live thread open.
    static func openFiles(_ pid: pid_t) -> [String] {
        let bytes = proc_pidinfo(pid,PROC_PIDLISTFDS,0,nil,0)
        guard bytes > 0 else {return []}
        var list = [proc_fdinfo](repeating:proc_fdinfo(),count:Int(bytes)/MemoryLayout<proc_fdinfo>.size+16)
        let filled = proc_pidinfo(pid,PROC_PIDLISTFDS,0,&list,Int32(list.count*MemoryLayout<proc_fdinfo>.size))
        return list.prefix(max(0,Int(filled))/MemoryLayout<proc_fdinfo>.size).compactMap { file in
            guard file.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) else {return nil}
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid,file.proc_fd,PROC_PIDFDVNODEPATHINFO,&info,size) == size else {return nil}
            return withUnsafeBytes(of:&info.pvip.vip_path) { String(cString:$0.bindMemory(to:CChar.self).baseAddress!) }
        }
    }
}

/// Where a session is running, and the most exact way to bring it forward.
enum AgentWindow {
    enum Target: Equatable {
        /// The app documents a link to this conversation.
        case link(URL)
        /// A terminal that can select a tab by its device.
        case terminal(bundle: String,app: URL,tty: String)
        /// An editor that focuses the window of an open folder.
        case editor(app: URL,folder: String)
        case app(URL)
        /// A tmux pane, and the terminal that shows its session. Nil when none does.
        indirect case tmux(Tmux.Place,shown: Target?)

        /// The app to open when the exact window isn't clear.
        var app: URL? {
            switch self {
            case .link: return nil
            case .terminal(_,let app,_),.editor(let app,_),.app(let app): return app
            case .tmux(_,let shown): return shown?.app
            }
        }
    }
    struct Host: Equatable {
        let bundle: String
        let url: URL
    }

    static let terminals: Set<String> = ["com.apple.Terminal","com.googlecode.iterm2"]
    static let editors: Set<String> = ["com.microsoft.VSCode","com.microsoft.VSCodeInsiders","com.vscodium","com.todesktop.230313mzl4w4u92",
                                       "com.google.antigravity","com.exafunction.windsurf","dev.zed.Zed"]

    static func target(for session: Session,host: Host,tty: String?) -> Target {
        if session.agent == .codex,host.bundle == "com.openai.codex",let link = codexLink(session.id) {return .link(link)}
        if terminals.contains(host.bundle),let tty {return .terminal(bundle:host.bundle,app:host.url,tty:tty)}
        if editors.contains(host.bundle),session.folder.hasPrefix("/") {return .editor(app:host.url,folder:session.folder)}
        return .app(host.url)
    }

    /// Documented at developers.openai.com/codex/app/commands.
    static func codexLink(_ id: String) -> URL? {
        UUID(uuidString:id).flatMap { _ in URL(string:"codex://threads/"+id.lowercased()) }
    }

    /// Reads process and session records only. It never reads what a session says.
    static func find(_ session: Session,base: String = home) -> Target? {
        var found = [Target]()
        for pid in processes(session,base:base) {
            guard let process = RunningProcess(pid),
                  let target = host(of:process).map({ target(for:session,host:$0,tty:process.tty) }) ?? Tmux.target(session,process) else {continue}
            if !found.contains(target) {found.append(target)}
        }
        if found.count == 1 {return found[0]}
        if found.count > 1 {
            // Several agents share this folder. Go as far as they agree.
            let apps = Set(found.map(\.app))
            if apps.count == 1,let app = apps.first ?? nil {return .app(app)}
            return nil
        }
        // The Codex app can open any local thread, even one that is not running.
        if session.agent == .codex,let link = codexLink(session.id),NSWorkspace.shared.urlForApplication(toOpen:link) != nil {return .link(link)}
        return nil
    }

    static func processes(_ session: Session,base: String = home) -> [pid_t] {
        if session.agent == .claude,let pid = claudeProcess(session.id,base:base) {return [pid]}
        let pids = RunningProcess.all()
        if session.agent == .codex {
            if let shown = pids.first(where:{ codexResumes(RunningProcess.names($0),session.id) }) {return [shown]}
            let owner = pids.first { pid in
                guard let path = RunningProcess(pid)?.path else {return false}
                return path.hasSuffix("/codex") && !codexDaemon(path) &&
                    RunningProcess.openFiles(pid).contains { $0.hasSuffix(session.id+".jsonl") }
            }
            if let owner {return [owner]}
        }
        guard session.folder.hasPrefix("/"),session.folder != "/" else {return []}
        // libproc reports real paths, such as /private/tmp for /tmp.
        guard let real = realpath(session.folder,nil) else {return []}
        defer {free(real)}
        let folder = String(cString:real)
        return pids.filter { pid in
            RunningProcess.folder(pid) == folder && RunningProcess.names(pid).contains(session.agent.cli) && RunningProcess(pid).map { codexDaemon($0.path) } != true
        }
    }

    /// Codex started to continue one chat, as "codex resume" with its ID.
    static func codexResumes(_ names: [String],_ id: String) -> Bool { !id.isEmpty && names.contains("codex") && names.contains("resume") && names.contains(id) }
    /// Codex's own background service. It holds the logs of chats that a terminal shows, and has no window.
    static func codexDaemon(_ path: String) -> Bool { path.contains("/app-server-daemon/") }

    /// Claude Code writes one small status file per live process.
    static func claudeProcess(_ id: String,base: String = home) -> pid_t? {
        let folder = URL(fileURLWithPath:base+"/.claude/sessions")
        let files = (try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.fileSizeKey])) ?? []
        for file in files where file.pathExtension == "json" {
            guard ((try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? .max) < 200_000,
                  let data = try? Data(contentsOf:file),let record = json(data),record.str("sessionId") == id else {continue}
            guard let pid = pid_t(exactly:record.num("pid")) else {continue}
            // A crash can leave the file behind and macOS reuses process numbers.
            guard let process = RunningProcess(pid),process.path.lowercased().contains("claude") || RunningProcess.names(pid).contains("claude") else {continue}
            return pid
        }
        return nil
    }

    static func host(of process: RunningProcess) -> Host? {
        var pid = process.pid
        for _ in 0..<24 {
            if let app = NSRunningApplication(processIdentifier:pid),app.activationPolicy == .regular,
               let bundle = app.bundleIdentifier,let url = app.bundleURL {return Host(bundle:bundle,url:url)}
            guard let parent = RunningProcess.parent(pid),parent > 1 else {return nil}
            pid = parent
        }
        return nil
    }

    static func script(_ bundle: String) -> String {
        bundle == "com.apple.Terminal" ? """
        on run argv
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is (item 1 of argv) then
                            set selected of t to true
                            set index of w to 1
                            activate
                            return "found"
                        end if
                    end repeat
                end repeat
            end tell
            return "missing"
        end run
        """ : """
        on run argv
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is (item 1 of argv) then
                                select w
                                select t
                                select s
                                activate
                                return "found"
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            return "missing"
        end run
        """
    }

    /// Call off the main thread. macOS may ask once to let Quindeo control the terminal.
    static func selectTab(_ bundle: String,_ tty: String) -> Bool {
        let result = Command.run("/usr/bin/osascript",["-e",script(bundle),tty],seconds:60,limit:10_000)
        return result?.status == 0 && String(decoding:result?.output ?? Data(),as:UTF8.self).contains("found")
    }
}

/// Runs a short local command with a time and size limit.
enum Command {
    struct Output {
        let output: Data
        let status: Int32
        let truncated: Bool
    }
    /// `input` is what the program reads. `errors` adds what it writes to its error output.
    static func run(_ path: String,_ arguments: [String],environment: [String:String] = [:],input: Data? = nil,errors: Bool = false,
                    folder: String? = nil,seconds: Double,limit: Int) -> Output? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:path)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = errors ? pipe:FileHandle.nullDevice
        if let folder {process.currentDirectoryURL = URL(fileURLWithPath:folder)}
        if let input {
            // A file rather than a pipe, so a program that answers while it reads can't stall.
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-"+UUID().uuidString)
            guard FileManager.default.createFile(atPath:url.path,contents:input,attributes:[.posixPermissions:0o600]),
                  let file = try? FileHandle(forReadingFrom:url) else {return nil}
            try? FileManager.default.removeItem(at:url)
            process.standardInput = file
        }
        let ended = DispatchSemaphore(value:0)
        process.terminationHandler = { _ in ended.signal() }
        do {try process.run()} catch {return nil}
        let deadline = Date(timeIntervalSinceNow:seconds), fd = pipe.fileHandleForReading.fileDescriptor
        var data = Data(), buffer = [UInt8](repeating:0,count:65536), truncated = false, finished = false
        while !finished {
            let left = deadline.timeIntervalSinceNow
            guard left > 0,data.count < limit else {truncated = true;break}
            var event = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
            let ready = poll(&event,1,Int32(left*1000)+1)
            if ready < 0 && errno == EINTR {continue}
            guard ready > 0 else {continue}
            let count = Darwin.read(fd,&buffer,buffer.count)
            if count < 0 && errno == EINTR {continue}
            if count <= 0 {finished = true} else {data.append(contentsOf:buffer.prefix(count))}
        }
        if truncated && process.isRunning {
            process.terminate()
            DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+2) {
                if process.isRunning {kill(process.processIdentifier,SIGKILL)}
            }
        }
        // On the main thread, waitUntilExit notices the end about 70 ms late.
        ended.wait()
        return Output(output:data.count > limit ? Data(data.prefix(limit)):data,status:process.terminationStatus,truncated:truncated)
    }
}

extension Store {
    /// Bring the window that runs this session forward.
    func jump(_ session: Session) {
        guard !jumping else {return}
        if runs.values.contains(where:{ $0.session.id == session.id }) {notice = "This chat runs inside Quindeo";return}
        jumping = true
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let target = AgentWindow.find(session)
            DispatchQueue.main.async {
                guard let self else {return}
                self.jumping = false
                guard let target else {
                    if session.resumable && session.agent.canReply && !session.handoff.isEmpty {
                        // An agent that still works somewhere must not be started twice.
                        if !self.resumeTerminal.isEmpty,session.phase != .working {return self.resumeInTerminal(session)}
                        self.copy(session.handoff)
                        self.notice = "No open window found. Copied the resume command."
                    } else {self.notice = "No open window found for this session"}
                    return
                }
                self.focus(target)
            }
        }
    }

    private func focus(_ target: AgentWindow.Target) {
        if case .tmux(let place,nil) = target {
            DispatchQueue.global(qos:.userInitiated).async {Tmux.select(place)}
            copy(place.attach)
            notice = "No terminal shows its tmux session “\(place.pane.name.shortened(30))”. Copied the command to attach."
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        if !pinned {hide()}
        switch target {
        case .link(let url): NSWorkspace.shared.open(url)
        case .editor(let app,let folder):
            NSWorkspace.shared.open([URL(fileURLWithPath:folder)],withApplicationAt:app,configuration:configuration)
        case .app(let app): NSWorkspace.shared.openApplication(at:app,configuration:configuration)
        case .tmux(let place,let shown):
            DispatchQueue.global(qos:.userInitiated).async { [weak self] in
                Tmux.select(place)
                DispatchQueue.main.async {if let shown {self?.focus(shown)}}
            }
        case .terminal(let bundle,let app,let tty):
            DispatchQueue.global(qos:.userInitiated).async {
                if !AgentWindow.selectTab(bundle,tty) {
                    DispatchQueue.main.async {NSWorkspace.shared.openApplication(at:app,configuration:configuration)}
                }
            }
        }
    }
}
