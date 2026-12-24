import SwiftUI

/// Another computer the user can already reach with SSH.
struct Machine: Codable, Equatable, Identifiable {
    /// What the user types after `ssh`: a name from their SSH settings, or user@host.
    var host: String
    var id: String { host }
    var title: String { String(host.split(separator:"@").last ?? "") }
}

/// Runs Codex and Claude Code on another computer over the Mac's own `ssh`, with the
/// user's keys and settings. A folder there is written "host:/path", which no local
/// file operation accepts, so a feature for local files can't touch the wrong project.
enum Remote {
    #if QUINDEO_TEST
    static var ssh = "/usr/bin/ssh"
    static var store = Bridge.directory+"/Remote"
    #else
    static let ssh = "/usr/bin/ssh"
    static let store = Bridge.directory+"/Remote"
    #endif
    static let agents: [Agent] = [.claude,.codex]

    /// A leading dash would be read as an option.
    static func valid(host: String) -> Bool {
        host.count <= 120 && host.range(of:#"^[A-Za-z0-9_][A-Za-z0-9_.-]*(@[A-Za-z0-9_][A-Za-z0-9_.-]*)?\z"#,options:.regularExpression) != nil
    }
    /// Session IDs from another computer. Codex and Claude Code use letters, digits and dashes.
    static func validID(_ id: String) -> Bool {
        id.range(of:#"^[A-Za-z0-9_][A-Za-z0-9_-]{0,127}\z"#,options:.regularExpression) != nil
    }
    static func control(_ character: Unicode.Scalar) -> Bool { character.properties.generalCategory == .control || ["\u{2028}","\u{2029}"].contains(character) }
    static func split(_ folder: String) -> (host: String,path: String)? {
        guard !folder.hasPrefix("/"),let colon = folder.firstIndex(of:":") else {return nil}
        let host = String(folder[..<colon]), path = String(folder[folder.index(after:colon)...])
        return valid(host:host) && !path.unicodeScalars.contains(where:control) && (path.hasPrefix("/") || path == "~" || path.hasPrefix("~/")) ? (host,path):nil
    }
    /// The path as the agent sees it.
    static func path(_ folder: String) -> String { split(folder)?.path ?? folder }

    /// BatchMode never asks for a password, and no key or screen of this Mac is forwarded.
    static let safety = ["-T","-o","BatchMode=yes","-o","ConnectTimeout=12","-o","ServerAliveInterval=20","-o","ServerAliveCountMax=3",
                         "-o","ForwardAgent=no","-o","ForwardX11=no"]
    static func arguments(_ host: String,_ script: String) -> [String] {
        safety+["-o","ClearAllForwardings=yes","--",host,"exec /bin/sh -c "+quoteShell(script)]
    }
    private static func place(_ path: String) -> String {
        path == "~" ? "\"$HOME\"":path.hasPrefix("~/") ? "\"$HOME\"/"+quoteShell(String(path.dropFirst(2))):quoteShell(path)
    }
    /// A command over SSH skips the login files, so the usual install folders are added.
    private static let paths = """
    for d in "$HOME"/.nvm/versions/node/*/bin "$HOME/.bun/bin" "$HOME/.npm-global/bin" "$HOME/.volta/bin" "$HOME/.local/bin" /opt/homebrew/bin /usr/local/bin; do [ -d "$d" ] && PATH="$d:$PATH"; done; export PATH

    """
    /// The agent ends with the connection, so Stop or a lost network leaves nothing running.
    static func launch(_ path: String,_ command: [String]) -> String {
        paths+"""
        cd \(place(path)) || { echo "The folder is not there." >&2; exit 1; }
        command -v \(quoteShell(command[0])) >/dev/null || { echo "\(command[0]) is not installed on that computer." >&2; exit 1; }
        up() { [ -d "/proc/$1" ] || ps -p "$1" >/dev/null 2>&1; }
        p=$PPID; if up "$p"; then (while up "$p" && up $$; do sleep 1; done; kill $$) </dev/null >/dev/null 2>&1 & fi
        QUINDEO_MANAGED_RUN=1 exec \(command.map(quoteShell).joined(separator:" "))
        """
    }
    /// Continues a session in the user's own Terminal.
    static func handoff(_ host: String,_ path: String,_ command: [String]) -> String {
        "ssh -t "+quoteShell(host)+" "+quoteShell("cd "+place(path)+" && exec \"$SHELL\" -lic "+quoteShell(command.map(quoteShell).joined(separator:" ")))
    }

    /// The real path of a folder, and whether the agent is there.
    static func check(_ host: String,_ path: String,_ agent: Agent) -> Result<String,ChangeFailure> {
        let script = paths+"""
        cd \(place(path)) 2>/dev/null || { echo "quindeo: The folder is not there."; exit 0; }
        command -v \(agent.cli) >/dev/null || { echo "quindeo: \(agent.rawValue) is not installed there."; exit 0; }
        echo "quindeo-folder:$(pwd -P)"
        """
        return ask(host,script,seconds:25).flatMap { text in
            for line in text.components(separatedBy:"\n") {
                if line.hasPrefix("quindeo: ") {return .failure(ChangeFailure(message:String(line.dropFirst("quindeo: ".count))))}
                if line.hasPrefix("quindeo-folder:/") {return .success(String(line.dropFirst("quindeo-folder:".count)))}
            }
            return .failure(ChangeFailure(message:"The other computer gave no answer Quindeo can read."))
        }
    }
    /// The agents installed there.
    static func probe(_ host: String) -> Result<[Agent],ChangeFailure> {
        ask(host,paths+"echo quindeo-ready; for a in claude codex; do command -v $a >/dev/null && echo \"quindeo-has:$a\"; done; exit 0",seconds:25).flatMap { text in
            let lines = text.components(separatedBy:"\n")
            guard lines.contains("quindeo-ready") else {return .failure(ChangeFailure(message:"The other computer gave no answer Quindeo can read."))}
            return .success(agents.filter { lines.contains("quindeo-has:"+$0.cli) })
        }
    }
    private static func ask(_ host: String,_ script: String,seconds: Double) -> Result<String,ChangeFailure> {
        guard valid(host:host) else {return .failure(ChangeFailure(message:"Use a name from your SSH settings, or user@host."))}
        let result = Command.run(ssh,arguments(host,script),errors:true,seconds:seconds,limit:200_000)
        guard let result,!result.truncated else {return .failure(ChangeFailure(message:"\(host) took too long to answer."))}
        let text = String(decoding:result.output,as:UTF8.self)
        return result.status == 0 ? .success(text):.failure(ChangeFailure(message:reason(text,host)))
    }
    static func reason(_ text: String,_ host: String) -> String {
        let said = text.lowercased()
        if said.contains("host key verification failed") || said.contains("no matching host key") {return "This Mac doesn’t know \(host) yet, or its key changed. Run ssh \(host) in Terminal once and check its answer."}
        if said.contains("permission denied") {return "\(host) refused the sign-in. Quindeo needs an SSH key that works without typing a password."}
        if said.contains("could not resolve") {return "No computer named \(host) was found."}
        if ["timed out","refused","unreachable","no route","closed by"].contains(where:said.contains) {return "\(host) can’t be reached right now."}
        let last = text.components(separatedBy:"\n").last { !$0.trimmingCharacters(in:.whitespaces).isEmpty } ?? ""
        return last.isEmpty ? "\(host) can’t be reached right now.":String(last.prefix(200))
    }

    // MARK: Sessions on the other computer

    static let mostFiles = 40, mostBytes = 64_000_000
    /// Sends back only the logs that changed. A long one arrives as its start and its end.
    private static let list = """
    cd "$HOME" || exit 1
    known="$(cat)"
    echo "quindeo-logs $(date +%s)"
    files="$(find .codex/sessions .claude/projects -type f -name '*.jsonl' ! -path '*/subagents/*' -mtime -3 2>/dev/null)"
    [ -n "$files" ] || exit 0
    printf '%s\\n' "$files" | tr '\\n' '\\0' | xargs -0 ls -t 2>/dev/null | head -n \(mostFiles) | while IFS= read -r f; do
      s=$(wc -c <"$f" | tr -d ' '); m=$(stat -c %Y "$f" 2>/dev/null || stat -f %m "$f")
      case "$known" in *"|$s $m $f|"*) echo "= $s $m $f"; continue;; esac
      if [ "$s" -gt 700000 ]; then
        echo "+ 600001 $s $m $f"; head -c 100000 "$f"; echo; tail -c 500000 "$f"
      else echo "+ $s $s $m $f"; head -c "$s" "$f"; fi
      echo
    done
    """
    struct Log: Equatable { let path: String;let size: Int;let time: Int;let content: Data? }

    /// Reads the answer. The other computer is not trusted to name files outside its log folders.
    static func logs(_ data: Data) -> (clock: Int,logs: [Log])? {
        guard let start = data.range(of:Data("quindeo-logs ".utf8)) else {return nil}
        var place = start.upperBound, logs = [Log]()
        func line() -> String? {
            guard place < data.endIndex,let end = data[place...].firstIndex(of:10) else {return nil}
            defer {place = data.index(after:end)}
            return String(decoding:data[place..<end],as:UTF8.self)
        }
        // Sane sizes and times, so adding to them can't overflow.
        let times = 0...100_000_000_000, sizes = 0...1_000_000_000_000_000
        guard let clock = line().flatMap({ Int($0) }),times.contains(clock) else {return nil}
        while let row = line() {
            if row.isEmpty {continue}
            let same = row.hasPrefix("= "), parts = row.split(separator:" ",maxSplits:same ? 3:4).map(String.init)
            guard same ? parts.count == 4:parts.count == 5 && parts[0] == "+",let size = Int(parts[parts.count-3]),let time = Int(parts[parts.count-2]),
                  sizes.contains(size),times.contains(time) else {return nil}
            let path = parts[parts.count-1]
            guard safe(path),logs.count < mostFiles else {return nil}
            if same {logs.append(Log(path:path,size:size,time:time,content:nil));continue}
            guard let count = Int(parts[1]),count >= 0,data.distance(from:place,to:data.endIndex) >= count else {return nil}
            let end = data.index(place,offsetBy:count)
            logs.append(Log(path:path,size:size,time:time,content:Data(data[place..<end])))
            place = end
        }
        return (clock,logs)
    }
    static func safe(_ path: String) -> Bool {
        (path.hasPrefix(".codex/sessions/") || path.hasPrefix(".claude/projects/")) && path.hasSuffix(".jsonl") && path.count < 900 &&
            !path.split(separator:"/",omittingEmptySubsequences:false).contains { $0 == ".." || $0.isEmpty || $0 == "." } && !path.contains("\0") && !path.contains("|")
    }

    /// Keeps private copies of recent logs, then reads them like local ones.
    final class Mirror {
        let machine: Machine
        let folder: URL
        private let history: History
        private var known = [String:Log]()
        private var first = true
        init(_ machine: Machine) {
            self.machine = machine
            folder = URL(fileURLWithPath:Remote.store+"/"+machine.host)
            try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            history = History(base:folder.path)
        }
        /// Removes copies the list no longer has, or that are older than it goes back. Quindeo may have been closed since.
        private func prune(_ keep: ([String:Log])? = nil) {
            let files = FileManager.default, oldest = Date(timeIntervalSinceNow:-3*86400)
            for name in files.enumerator(atPath:folder.path)?.allObjects as? [String] ?? [] where name.hasSuffix(".jsonl") {
                let path = folder.appendingPathComponent(name).path
                let time = (try? files.attributesOfItem(atPath:path))?[.modificationDate] as? Date ?? .distantPast
                guard keep.map({ $0[name] == nil }) ?? (time < oldest) else {continue}
                try? files.removeItem(atPath:path)
                known[name] = nil
            }
        }
        func read() -> Result<[Session],ChangeFailure> {
            prune()
            let stamps = "|"+known.values.map { "\($0.size) \($0.time) \($0.path)|" }.joined(separator:"\n|")
            guard let result = Command.run(ssh,arguments(machine.host,list),input:Data(stamps.utf8),errors:true,seconds:60,limit:mostBytes),!result.truncated else {
                return .failure(ChangeFailure(message:"\(machine.host) took too long to answer."))
            }
            guard result.status == 0 else {return .failure(ChangeFailure(message:reason(String(decoding:result.output.suffix(4000),as:UTF8.self),machine.host)))}
            guard let answer = logs(result.output) else {return .failure(ChangeFailure(message:"\(machine.host) gave no answer Quindeo can read."))}
            // Clocks differ. Whether an agent is working depends on how old its log is.
            let drift = Int(Date().timeIntervalSince1970)-answer.clock
            let files = FileManager.default
            var kept = [String:Log]()
            for log in answer.logs {
                kept[log.path] = Log(path:log.path,size:log.size,time:log.time,content:nil)
                guard let content = log.content else {continue}
                let url = folder.appendingPathComponent(log.path)
                try? files.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                guard (try? content.write(to:url,options:.atomic)) != nil else {continue}
                try? files.setAttributes([.posixPermissions:0o600,.modificationDate:Date(timeIntervalSince1970:Double(log.time+drift))],ofItemAtPath:url.path)
            }
            for path in known.keys where kept[path] == nil {try? files.removeItem(at:folder.appendingPathComponent(path))}
            known = kept
            if first {prune(kept);first = false}
            return .success(history.poll().filter { files.fileExists(atPath:folder.path) && Remote.validID($0.id) && ($0.parent.isEmpty || Remote.validID($0.parent)) && Remote.split(machine.host+":"+$0.folder) != nil }.map { session in
                var session = session
                session.folder = machine.host+":"+session.folder
                // That computer may use another account.
                session.limits = []
                return session
            })
        }
        /// Deletes only the copies Quindeo made.
        func forget() {try? FileManager.default.removeItem(at:folder)}
    }
}

extension Session {
    /// The other computer's SSH name. Nil on this Mac.
    var host: String? { Remote.split(folder)?.host }
}

struct MachineState: Equatable {
    var checking = false
    var message = ""
    var agents: [Agent]?
    var checked: Date?
}

extension Store {
    var machines: [Machine] { local.machines ?? [] }

    /// Returns what went wrong.
    func addMachine(_ typed: String) -> String? {
        var host = typed.trimmingCharacters(in:.whitespacesAndNewlines)
        if host.hasPrefix("ssh ") {host = host.dropFirst(4).trimmingCharacters(in:.whitespaces)}
        guard Remote.valid(host:host) else {return "Use a name from your SSH settings, or user@host."}
        guard !machines.contains(where:{ $0.host == host }) else {return "This computer is already in the list."}
        local.machines = machines+[Machine(host:host)]
        local.save()
        checkMachine(Machine(host:host))
        return nil
    }
    func removeMachine(_ machine: Machine) {
        dropForwards(machine.host)
        local.machines = machines.filter { $0 != machine }
        local.save()
        machineStates[machine.host] = nil;remoteSessions[machine.host] = nil
        if self.machine == machine.host {self.machine = nil}
        // Copies from an earlier launch go too.
        let mirror = mirrors.removeValue(forKey:machine.host) ?? Remote.Mirror(machine)
        remoteQueue.async {mirror.forget()}
        merge();scheduleRemote()
    }
    func checkMachine(_ machine: Machine) {
        guard machineStates[machine.host]?.checking != true else {return}
        machineStates[machine.host,default:MachineState()].checking = true
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Remote.probe(machine.host)
            DispatchQueue.main.async {
                guard let self,self.machines.contains(machine) else {return}
                var state = MachineState();state.checked = .now
                switch result {
                case .success(let found): state.agents = found
                case .failure(let failure): state.message = failure.message
                }
                self.machineStates[machine.host] = state
                if state.agents != nil {self.refreshRemote(machine)}
            }
        }
    }

    /// Reads recent sessions of every computer that answers.
    func refreshRemotes(olderThan age: TimeInterval = 0) {
        for machine in machines where Date().timeIntervalSince(remoteReads[machine.host] ?? .distantPast) > age {refreshRemote(machine)}
    }
    func refreshRemote(_ machine: Machine) {
        guard watch,!quitting,!readingRemote.contains(machine.host) else {return}
        readingRemote.insert(machine.host);remoteReads[machine.host] = .now
        let mirror = mirrors[machine.host] ?? Remote.Mirror(machine)
        mirrors[machine.host] = mirror
        remoteQueue.async { [weak self] in
            let result = mirror.read()
            DispatchQueue.main.async {
                guard let self else {return}
                self.readingRemote.remove(machine.host)
                guard self.machines.contains(machine),self.watch else {return}
                switch result {
                case .failure(let failure):
                    self.machineStates[machine.host,default:MachineState()].message = failure.message
                    // Try again later instead of every round.
                    self.remoteReads[machine.host] = Date(timeIntervalSinceNow:480)
                case .success(let sessions):
                    self.machineStates[machine.host,default:MachineState()].message = ""
                    let old = self.remoteSessions[machine.host] ?? []
                    if old != sessions {
                        let working = Set(old.filter { $0.status == .working }.map(\.id)), mine = Set(self.runs.values.map(\.session.id))
                        self.remoteSessions[machine.host] = sessions
                        self.merge()
                        for session in sessions where (session.phase == .finished || session.limited == true) && working.contains(session.id) && !mine.contains(session.id) &&
                            self.sessions.contains(where:{ $0.id == session.id && $0.host == machine.host }) {self.finished(session)}
                        self.drain()
                    }
                }
                self.scheduleRemote()
            }
        }
    }
    /// Every two minutes, or 30 seconds while an agent there is working.
    func scheduleRemote() {
        remoteTimer?.invalidate();remoteTimer = nil
        guard watch,!quitting,!machines.isEmpty else {return}
        let busy = remoteSessions.values.contains { $0.contains { $0.status == .working } }
        let timer = Timer(timeInterval:busy ? 30:120,repeats:false) { [weak self] _ in
            self?.refreshRemotes();self?.scheduleRemote()
        }
        timer.tolerance = 10
        RunLoop.main.add(timer,forMode:.common)
        remoteTimer = timer
    }

    /// Checks the folder on the other computer, then starts the chat there.
    func startRemote(_ kind: Agent,_ host: String,_ path: String,_ text: String) {
        guard !preparing else {return}
        let path = path.trimmingCharacters(in:.whitespacesAndNewlines)
        guard Remote.split(host+":"+path) != nil else {notice = "Type a full path, such as ~/project.";return}
        preparing = true;notice = "Connecting to \(host)…"
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Remote.check(host,path,kind)
            DispatchQueue.main.async {
                guard let self,!self.quitting else {return}
                self.preparing = false
                switch result {
                case .failure(let failure): self.notice = failure.message
                case .success(let real):
                    UserDefaults.standard.set(path,forKey:"remoteFolder."+host)
                    self.notice = ""
                    self.trusting(host+":"+real) { [weak self] in
                        guard let self else {return}
                        self.launch(kind,host+":"+real,text,nil,nil,foreground:self.screen == .composer,options:self.composed)
                    }
                }
            }
        }
    }
    func choose(machine host: String?) {
        machine = host
        guard let host else {return}
        remoteFolder = UserDefaults.standard.string(forKey:"remoteFolder."+host) ?? "~/"
        if !Remote.agents.contains(agent) {agent = .claude}
        separate = false;attachment = nil;jobDraft = nil
        if let chosen = chosenIssue,chosen.source != .linear {dropIssue()}
    }
}

/// Where a new chat runs. Hidden until another computer is added.
struct MachineMenu: View {
    @Bindable var store: Store
    var body: some View {
        if !store.machines.isEmpty {
            HStack(spacing:7) {
                Caption("Computer")
                Spacer()
                Menu {
                    Button("This Mac") {store.choose(machine:nil)}
                    ForEach(store.machines) { machine in Button(machine.host) {store.choose(machine:machine.host)} }
                } label: {
                    HStack(spacing:6) {
                        Text((store.machine ?? "This Mac").shortened(32)).fontWeight(.semibold).lineLimit(1)
                        Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                    }.contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Computer")
            }
        }
    }
}

/// The list in Settings.
struct MachinesView: View {
    let store: Store
    @LocalState private var adding = false
    @LocalState private var host = ""
    @LocalState private var problem = ""
    @LocalState private var removing = ""
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                VStack(alignment:.leading,spacing:2) {
                    Text("Other computers").font(.headline)
                    Text("Start and follow Claude Code and Codex on a server or another Mac over SSH").font(.caption).foregroundStyle(muted)
                }
                Spacer(minLength:4)
                if !adding {Button("Add…") {adding = true;problem = ""}.buttonStyle(Press())}
            }
            ForEach(store.machines) { row($0) }
            if adding {
                HStack(spacing:8) {
                    TextField("devbox or user@host",text:$host).textFieldStyle(.plain).padding(.horizontal,10).frame(height:30)
                        .background(Color.black.opacity(0.25),in:RoundedRectangle(cornerRadius:8)).onSubmit(add)
                    Button("Cancel") {adding = false;host = ""}.buttonStyle(Press())
                    Button("Add",action:add).buttonStyle(Press(primary:true)).disabled(host.trimmingCharacters(in:.whitespaces).isEmpty)
                }
                Text(problem.isEmpty ? "Quindeo uses your Mac’s SSH keys and settings, never a password. The agents must be installed and signed in there. Quindeo keeps private copies of session logs from the last 3 days on this Mac.":problem)
                    .font(.caption).foregroundStyle(problem.isEmpty ? muted:amber).fixedSize(horizontal:false,vertical:true)
            }
        }.onAppear {for machine in store.machines where store.machineStates[machine.host]?.agents == nil {store.checkMachine(machine)}}
    }
    private func add() {
        if let message = store.addMachine(host) {problem = message} else {adding = false;host = "";problem = ""}
    }
    @ViewBuilder private func row(_ machine: Machine) -> some View {
        let state = store.machineStates[machine.host] ?? MachineState()
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:8) {
                Image(systemName:"server.rack").foregroundStyle(state.message.isEmpty && state.agents != nil ? mint:muted).frame(width:18)
                VStack(alignment:.leading,spacing:2) {
                    Text(machine.host).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Text(describe(state)).font(.caption).foregroundStyle(state.message.isEmpty || state.checking ? muted:amber).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:4)
                Glyph("arrow.clockwise","Check this computer") {store.checkMachine(machine)}.disabled(state.checking)
                Glyph("xmark","Remove this computer") {removing = removing == machine.id ? "":machine.id}
            }
            if removing == machine.id {
                HStack(spacing:8) {
                    Text("Quindeo forgets this computer and deletes its copies of the logs from this Mac. Nothing changes over there.").font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    Button("Remove") {store.removeMachine(machine);removing = ""}.buttonStyle(Press())
                }
            }
        }
    }
    private func describe(_ state: MachineState) -> String {
        if state.checking {return "Checking…"}
        if !state.message.isEmpty {return state.message}
        guard let agents = state.agents else {return "Not checked yet"}
        return agents.isEmpty ? "Connected, but neither Claude Code nor Codex is installed there":"Connected. "+agents.map(\.rawValue).joined(separator:" and ")+" found"
    }
}
