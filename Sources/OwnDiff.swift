import SwiftUI

/// Shows what a command of the user's own prints as a diff. The command is typed in Quindeo and
/// never read from the repository, and it runs only when the user picks it.
enum OwnDiff {
    static let seconds = 60.0
    static let longestCommand = 2000

    struct Outcome: Equatable {
        var files = [ChangedFile]()
        /// What the user should know: how it failed, or why there is nothing to see.
        var message = ""
        var failed = false
        var truncated = false
    }

    /// Turns what the command printed into files, or into the reason there are none.
    static func outcome(_ ran: DiffCommand.Output,seconds: Double = seconds) -> Outcome {
        let text = Tool.plain(String(decoding:ran.output,as:UTF8.self))
        var result = Outcome(files:Diff.parse(normal(text)),truncated:ran.end == .full)
        if result.files.count > GitReader.maximumFiles {result.files = Array(result.files.prefix(GitReader.maximumFiles));result.truncated = true}
        let errors = Checks.tail(String(decoding:ran.errors,as:UTF8.self),1500)
        func fail(_ text: String,_ more: String) {result.failed = true;result.message = text+(more.isEmpty ? "":"\n"+more)}
        switch ran.end {
        case .stopped: fail("You stopped the command.","")
        case .late: fail("Quindeo stopped the command after \(Int(seconds)) seconds.",errors)
        case .unstarted: fail("The command could not start.",errors)
        case .full: break
        case .exited(let status):
            // diff itself ends with 1 when it finds differences.
            if status != 0 && !(status == 1 && !result.files.isEmpty && errors.isEmpty) {
                fail("The command ended with status \(status).",errors.isEmpty && result.files.isEmpty ? Checks.tail(text,1500):errors)
            } else if result.files.isEmpty {
                let printed = text.trimmingCharacters(in:.whitespacesAndNewlines)
                if printed.isEmpty {result.message = "The command printed no differences."+(errors.isEmpty ? "":"\n"+errors)}
                else {fail("The command’s output is not a unified diff.",String(printed.prefix(600)))}
            }
        }
        return result
    }

    /// Diffs from other tools lack Git's "diff --git" line or its a/ and b/ names. This adds them.
    static func normal(_ text: String) -> String {
        let lines = text.split(separator:"\n",omittingEmptySubsequences:false)
        var out = [String](), index = 0, old = 0, new = 0, git = false
        while index < lines.count {
            let line = lines[index]
            index += 1
            if old > 0 || new > 0 {
                switch line.first {
                case "+": new -= 1
                case "-": old -= 1
                case "\\": break
                default: old -= 1;new -= 1
                }
            } else if line.hasPrefix("diff --git ") {git = true}
            else if let hunk = Diff.hunk(line) {(old,new) = (hunk.0,hunk.1)}
            else if line.hasPrefix("--- "),index < lines.count,lines[index].hasPrefix("+++ ") {
                let (from,to) = names(line.dropFirst(4),lines[index].dropFirst(4))
                index += 1
                if !git {
                    out.append("diff --git a/x b/x")
                    if from == nil {out.append("new file mode 100644")}
                    if to == nil {out.append("deleted file mode 100644")}
                }
                git = false
                out.append("--- "+(from.map { "a/"+$0 } ?? "/dev/null"));out.append("+++ "+(to.map { "b/"+$0 } ?? "/dev/null"))
                continue
            }
            out.append(String(line))
        }
        return out.joined(separator:"\n")
    }
    /// The two names without a date or a one-letter prefix. Nil stands for a file that isn't there.
    private static func names(_ from: Substring,_ to: Substring) -> (String?,String?) {
        func clean(_ value: Substring) -> String {
            var name = String(value.prefix { $0 != "\t" })
            if name.count > 1,name.first == "\"",name.last == "\"" {name = name.dropFirst().dropLast().replacingOccurrences(of:"\\\"",with:"\"").replacingOccurrences(of:"\\\\",with:"\\")}
            return name
        }
        func marked(_ name: String) -> Bool { name.count > 2 && name.dropFirst().first == "/" && "abciow".contains(name.first!) }
        func bare(_ name: String) -> String { String(name.dropFirst(2)) }
        let a = clean(from), b = clean(to), none = "/dev/null"
        if a == none {return (nil,b == none ? nil:marked(b) ? bare(b):b)}
        if b == none {return (marked(a) ? bare(a):a,nil)}
        // Git uses two different letters. The same one twice is a folder with a short name.
        return marked(a) && marked(b) && a.first != b.first ? (bare(a),bare(b)):(a,b)
    }
}

/// One run of a command that prints a diff, with a limit on its time and output.
final class DiffCommand: @unchecked Sendable {
    enum End: Equatable {case exited(Int32), late, full, stopped, unstarted}
    struct Output: Equatable {
        var output = Data()
        var errors = Data()
        var end: End
    }
    private let lock = NSLock()
    private var cancelled = false
    private var isCancelled: Bool { lock.lock();defer {lock.unlock()};return cancelled }
    func stop() {lock.lock();cancelled = true;lock.unlock()}

    /// Waits for the command, so never call it on the main thread.
    func run(_ command: String,in folder: String,extra: [String:String] = [:],seconds: Double = OwnDiff.seconds,limit: Int = GitReader.maximumOutput) -> Output {
        guard !isCancelled else {return Output(end:.stopped)}
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath:folder,isDirectory:&isFolder),isFolder.boolValue else {return Output(errors:Data("This folder is missing.".utf8),end:.unstarted)}
        let process = Process(), out = Pipe(), err = Pipe()
        process.executableURL = URL(fileURLWithPath:"/bin/zsh")
        process.arguments = ["-lc",command]
        process.currentDirectoryURL = URL(fileURLWithPath:folder)
        process.environment = ProcessInfo.processInfo.environment.merging(Tool.environment) { $1 }.merging(extra) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        do {try process.run()} catch {return Output(errors:Data(error.localizedDescription.utf8),end:.unstarted)}
        let deadline = Date(timeIntervalSinceNow:seconds)
        var result = Output(end:.exited(0)), end: End?
        var files = [out,err].map { pollfd(fd:$0.fileHandleForReading.fileDescriptor,events:Int16(POLLIN),revents:0) }
        var buffer = [UInt8](repeating:0,count:65536)
        while end == nil {
            if isCancelled {end = .stopped;break}
            if deadline.timeIntervalSinceNow <= 0 {end = .late;break}
            if files.allSatisfy({ $0.fd < 0 }) {
                guard process.isRunning else {break}
                usleep(20_000);continue
            }
            // Ask before waiting: whatever it printed until its end is then already in the pipe.
            let over = !process.isRunning
            let ready = poll(&files,2,over ? 50:100)
            // It ended, and a program it left behind holds the pipe open.
            if ready == 0 && over {break}
            guard ready > 0 else {continue}
            for index in files.indices where files[index].fd >= 0 && files[index].revents != 0 {
                let count = Darwin.read(files[index].fd,&buffer,buffer.count)
                if count < 0 && errno == EINTR {continue}
                if count <= 0 {files[index].fd = -1;continue}
                if index == 0 {
                    result.output.append(contentsOf:buffer.prefix(count))
                    if result.output.count > limit {result.output = Data(result.output.prefix(limit));end = .full}
                } else {
                    result.errors.append(contentsOf:buffer.prefix(count))
                    if result.errors.count > 40_000 {result.errors = Data(result.errors.suffix(20_000))}
                }
            }
        }
        if end != nil {Self.end(process)}
        process.waitUntilExit()
        result.end = end ?? .exited(process.terminationStatus+(process.terminationReason == .uncaughtSignal ? 128:0))
        return result
    }
    /// Stops the command with everything it started.
    private static func end(_ process: Process) {
        guard process.isRunning else {return}
        let pid = process.processIdentifier, group = pid > 1 && getpgid(pid) == pid
        if group {kill(-pid,SIGTERM)} else {process.terminate()}
        let deadline = Date(timeIntervalSinceNow:2)
        while process.isRunning,Date() < deadline {usleep(20_000)}
        if process.isRunning {kill(group ? -pid:pid,SIGKILL)}
    }
}

extension Store {
    func diffCommand(for folder: String) -> String? { local.diffCommands?[settingsFolder(folder)].flatMap { $0.isEmpty ? nil:$0 } }
    func setDiffCommand(_ command: String,for folder: String) {
        let command = String(command.trimmingCharacters(in:.whitespacesAndNewlines).prefix(OwnDiff.longestCommand))
        var all = local.diffCommands ?? [:]
        all[settingsFolder(folder)] = command.isEmpty ? nil:command
        local.diffCommands = all.isEmpty ? nil:all
        local.save()
    }
}

/// The choice "Your command" in Changes. It starts the command once when it appears, because the user just picked it.
struct OwnDiffView: View {
    let store: Store
    let session: Session
    /// Rises when the user asks to read the changes again.
    let revision: Int
    let close: ()->Void
    @LocalState private var command = ""
    @LocalState private var editing = false
    @LocalState private var running: DiffCommand?
    @LocalState private var outcome: OwnDiff.Outcome?
    @LocalState private var opened = Set<Int>()
    @LocalState private var begun = false

    var body: some View {
        let saved = store.diffCommand(for:session.folder), trusted = store.trusts(session.folder)
        VStack(alignment:.leading,spacing:10) {
            if editing || saved == nil {editor(saved)}
            else {
                HStack(spacing:8) {
                    Text(verbatim:saved ?? "").font(.system(size:11.5,design:.monospaced)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle).help(saved ?? "")
                    Spacer(minLength:4)
                    if running != nil {ProgressView().controlSize(.mini);Button("Stop") {running?.stop()}.buttonStyle(Press())}
                    else {Glyph("pencil","Edit your command") {command = saved ?? "";editing = true}}
                }.padding(.leading,10).padding(.trailing,5).frame(height:34).surface(10)
            }
            if saved != nil && !trusted {
                VStack(alignment:.leading,spacing:8) {
                    Text("Quindeo runs your command only in a folder you trust.").foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                    Button("Review this folder…") {store.trusting(session.folder) {}}.buttonStyle(Press())
                }.padding(10).frame(maxWidth:.infinity,alignment:.leading).surface(12)
            }
            if saved != nil && trusted && !editing && running == nil && outcome == nil {Button("Run it") {run()}.buttonStyle(Press(primary:true))}
            if let outcome {
                if !outcome.message.isEmpty {
                    Text(verbatim:outcome.message).font(.system(size:12)).foregroundStyle(outcome.failed ? amber:muted).textSelection(.enabled).lineLimit(14).fixedSize(horizontal:false,vertical:true)
                }
                if !outcome.files.isEmpty {
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:8) {
                            Text(summary(outcome)).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                            // A command may print the same file twice.
                            ForEach(outcome.files.indices,id:\.self) {file($0,outcome.files[$0])}
                        }.padding(.trailing,4)
                    }
                }
            }
            Spacer(minLength:0)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .onAppear {if !begun {begun = true;run()}}
        .onChange(of:revision) {run()}
        .onDisappear {running?.stop()}
    }

    private func editor(_ saved: String?) -> some View {
        let text = command.trimmingCharacters(in:.whitespacesAndNewlines)
        return VStack(alignment:.leading,spacing:8) {
            Text("Command that prints a diff").font(.system(size:12.5,weight:.semibold))
            TextField("Such as git diff --staged",text:$command,axis:.vertical).textFieldStyle(.plain).font(.system(size:12.5,design:.monospaced)).lineLimit(1...4)
                .padding(9).background(canvas,in:RoundedRectangle(cornerRadius:9)).accessibilityLabel("Command that prints a diff")
            Text("It runs in \(URL(fileURLWithPath:session.folder).lastPathComponent) with your full permissions, each time you pick it or refresh. It must print a unified diff within \(Int(OwnDiff.seconds)) seconds. Quindeo keeps it for this project.")
                .font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:8) {
                Button("Cancel") {if saved == nil {close()} else {editing = false}}.buttonStyle(Press())
                if saved != nil {Button("Remove") {running?.stop();store.setDiffCommand("",for:session.folder);close()}.buttonStyle(Press())}
                Spacer(minLength:4)
                Button("Save and run") {store.setDiffCommand(text,for:session.folder);editing = false;run()}.buttonStyle(Press(primary:true)).disabled(text.isEmpty || text.count > OwnDiff.longestCommand)
            }
        }.padding(10).surface(12)
    }

    private func summary(_ outcome: OwnDiff.Outcome) -> String {
        let count = outcome.files.count, added = outcome.files.reduce(0) { $0+$1.added }, removed = outcome.files.reduce(0) { $0+$1.removed }
        return "\(count) file"+(count == 1 ? "":"s")+", \(added) line\(added == 1 ? "":"s") added, \(removed) removed. Read-only preview of your command’s output."+(outcome.truncated ? " The list is cut short because it is very large.":"")
    }

    private func file(_ index: Int,_ file: ChangedFile) -> some View {
        let open = opened.contains(index)
        return VStack(alignment:.leading,spacing:0) {
            Button {if open {opened.remove(index)} else {opened.insert(index)}} label:{ChangedFileRow(file:file,open:open)}
                .buttonStyle(.plain).accessibilityLabel(file.path+(open ? ", expanded":", collapsed")).padding(.horizontal,9).frame(height:34)
            if open {
                if !file.note.isEmpty {Text(file.note).font(.caption).foregroundStyle(muted).padding(.horizontal,12).padding(.bottom,8)}
                DiffLines(lines:file.lines,limit:500).padding(.bottom,file.lines.isEmpty ? 0:6)
            }
        }.padding(.bottom,open ? 4:0).surface(11)
    }

    private func run() {
        guard !editing,let command = store.diffCommand(for:session.folder),store.trusts(session.folder) else {return}
        running?.stop()
        let runner = DiffCommand(), folder = session.folder, extra = CopySetup.environment(store.workspace(for:folder)), all = store.expandDiffs
        running = runner;outcome = nil
        Task {
            // Its own thread: waiting up to a minute must not hold up other work.
            let result = await withCheckedContinuation { done in
                DispatchQueue.global(qos:.userInitiated).async {done.resume(returning:OwnDiff.outcome(runner.run(command,in:folder,extra:extra)))}
            }
            guard running === runner else {return}
            running = nil
            opened = OpenFiles.start(result.files,all:all);outcome = result
        }
    }
}

/// The review instructions of a project.
extension Store {
    func reviewGuide(for folder: String) -> String { local.reviewGuides?[settingsFolder(folder)] ?? "" }
    func setReviewGuide(_ text: String,for folder: String) {
        let text = Reviewer.guide(text)
        var all = local.reviewGuides ?? [:]
        all[settingsFolder(folder)] = text.isEmpty ? nil:text
        local.reviewGuides = all.isEmpty ? nil:all
        local.save()
    }
}

/// What a reviewer should look for in this project.
struct ReviewGuideEditor: View {
    let store: Store
    let folder: String
    let close: ()->Void
    @LocalState private var text = ""
    var body: some View {
        let size = text.trimmingCharacters(in:.whitespacesAndNewlines).count, most = Reviewer.longestGuide
        VStack(alignment:.leading,spacing:8) {
            TextField("What should a reviewer look for? Such as: check that every query is limited to one customer.",text:$text,axis:.vertical)
                .textFieldStyle(.plain).font(.system(size:12)).lineLimit(2...6).padding(9).background(canvas,in:RoundedRectangle(cornerRadius:9)).accessibilityLabel("What a reviewer should look for")
            HStack(spacing:8) {
                Text(size > most-200 ? "\(size) of \(most) characters":"For every review in this project").font(.caption).foregroundStyle(size > most ? amber:muted).lineLimit(1)
                Spacer(minLength:4)
                Button("Cancel",action:close).buttonStyle(Press())
                Button("Save") {store.setReviewGuide(text,for:folder);close()}.buttonStyle(Press(primary:true)).disabled(size > most)
            }
        }.onAppear {text = store.reviewGuide(for:folder)}
    }
}
