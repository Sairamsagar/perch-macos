import SwiftUI

/// One thing an agent did, read from its own log.
struct TimelineStep: Identifiable, Equatable {
    enum Kind: String, CaseIterable {
        case message, reply, command, edit, read, search, web, helper, tool
        var symbol: String {
            switch self {
            case .message: "person.fill"
            case .reply: "text.alignleft"
            case .command: "terminal"
            case .edit: "pencil"
            case .read: "doc.text"
            case .search: "magnifyingglass"
            case .web: "globe"
            case .helper: "person.2"
            case .tool: "wrench.and.screwdriver"
            }
        }
    }
    enum Filter: String, CaseIterable {
        case all = "All", edits = "Edits", commands = "Commands", failed = "Failed"
        func shows(_ step: TimelineStep) -> Bool {
            switch self {
            case .all: true
            case .edits: step.kind == .edit
            case .commands: step.kind == .command
            case .failed: step.failed
            }
        }
    }
    var id = 0
    let kind: Kind
    var time: Date?
    let title: String
    var detail = ""
    /// The helper agent that did it. Empty for the main one.
    var helper = ""
    var failed = false
    var seconds: Double?
    /// The file it touched.
    var path = ""
    var added = 0
    var removed = 0
    /// How the CLI names this point, to go on from it.
    var mark = ""
    /// Bytes of text the agent also read or wrote here, which aren't in the detail: output, a file, an edit.
    var unseen = 0
}

/// Which steps in Activity are open. Steps get new numbers when earlier ones are left out or a helper's arrive, so each is known by what it is.
enum StepFolds {
    static func keys(_ steps: [TimelineStep]) -> [String] {
        var counts = [String:Int]()
        return steps.map { step in
            let key = [step.kind.rawValue,step.helper,step.time.map { String($0.timeIntervalSince1970) } ?? "",step.path,step.title].joined(separator:"\0")
            counts[key,default:0] += 1
            return key+"\0"+String(counts[key]!)
        }
    }
    /// `toggled` holds the steps the user opened or closed against the setting.
    static func open(_ key: String,all: Bool,toggled: Set<String>) -> Bool { all != toggled.contains(key) }
}

struct Timeline: Equatable {
    static let mostSteps = 3000, mostBytes: UInt64 = 80_000_000, longest = 6000, longestMessage = 60_000
    var steps = [TimelineStep]()
    /// Earlier steps were left out.
    var cut = false

    /// Reads one log and those of its helpers.
    static func read(_ agent: Agent,_ log: URL,helpers: [(URL,String)] = []) -> Timeline {
        var all = [TimelineStep](), cut = false
        for (url,name) in [(log,"")]+helpers {
            var reader = TimelineReader(agent:agent,helper:name)
            cut = lines(url) { reader.consume($0) } || cut
            all += reader.finished
        }
        // Steps without a time stay behind the one before them.
        var last = Date.distantPast
        let dated = all.enumerated().map { index,step -> (Date,Int,TimelineStep) in
            last = step.time ?? last
            return (last,index,step)
        }
        var steps = helpers.isEmpty ? all:dated.sorted { $0.0 == $1.0 ? $0.1 < $1.1:$0.0 < $1.0 }.map(\.2)
        if steps.count > mostSteps {steps.removeFirst(steps.count-mostSteps);cut = true}
        for index in steps.indices {steps[index].id = index}
        return Timeline(steps:steps,cut:cut)
    }

    /// Each JSON line. True when a very large log was read from its middle.
    static func lines(_ url: URL,_ each: (JSON)->Void) -> Bool {
        guard let file = try? FileHandle(forReadingFrom:url) else {return false}
        defer {try? file.close()}
        let size = (try? file.seekToEnd()) ?? 0, start = size > mostBytes ? size-mostBytes:0
        try? file.seek(toOffset:start)
        var tail = Data(), skip = start > 0, left = size-start
        while left > 0,let data = try? file.read(upToCount:Int(min(1_048_576,left))),!data.isEmpty {
            left -= UInt64(data.count)
            tail.append(data)
            var from = tail.startIndex
            while let end = tail[from...].firstIndex(of:10) {
                if skip {skip = false}
                else if end-from < 8_000_000 {autoreleasepool {if let event = json(tail[from..<end]) {each(event)}}}
                from = end+1
            }
            tail = Data(tail[from...])
            if tail.count > 10_000_000 {tail.removeAll();skip = true}
        }
        return start > 0
    }
}

struct TimelineReader {
    let agent: Agent
    let helper: String
    private var steps = [TimelineStep]()
    /// Older Codex logs only have the calls. Newer ones also list what each one did.
    private var calls = [TimelineStep]()
    private var itemized = false
    private var open = [String:Int]()
    private var turn = ""
    private let precise = ISO8601DateFormatter(), plain = ISO8601DateFormatter()

    init(agent: Agent,helper: String = "") {
        self.agent = agent;self.helper = helper
        precise.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    }
    var finished: [TimelineStep] {
        guard agent == .codex,!itemized else {return steps}
        return (steps+calls).enumerated().sorted { a,b in
            let first = a.element.time ?? .distantPast, second = b.element.time ?? .distantPast
            return first == second ? a.offset < b.offset:first < second
        }.map(\.element)
    }
    private func date(_ e: JSON) -> Date? {
        let text = e.str("timestamp")
        return text.isEmpty ? nil:precise.date(from:text) ?? plain.date(from:text)
    }
    private func short(_ text: String,_ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit))+"…":text
    }
    private static func first(_ text: String) -> String {
        String((text.split(whereSeparator:\.isNewline).first { !$0.trimmingCharacters(in:.whitespaces).isEmpty } ?? "").prefix(300))
    }
    private func step(_ kind: TimelineStep.Kind,_ title: String,_ detail: String,_ time: Date?) -> TimelineStep {
        var made = TimelineStep(kind:kind,time:time,title:title.isEmpty ? "Step":Self.first(title),detail:short(detail,[.message,.reply].contains(kind) ? Timeline.longestMessage:Timeline.longest),helper:helper)
        made.unseen = max(0,detail.utf8.count-made.detail.utf8.count)
        return made
    }
    /// The length of the text in a tool's result, whichever way it is wrapped.
    static func size(_ value: Any?) -> Int {
        if let text = value as? String {return text.utf8.count}
        if let parts = value as? [JSON] {return parts.reduce(0) { $0+$1.str("text").utf8.count }}
        guard let result = value as? JSON else {return 0}
        return size(result["content"])+size(result["output"])
    }

    mutating func consume(_ e: JSON) {
        if agent == .codex {codex(e)} else {claude(e)}
    }

    private mutating func claude(_ e: JSON) {
        let message = e.obj("message"), time = date(e)
        let side = e["isSidechain"] as? Bool == true && helper.isEmpty
        func add(_ step: TimelineStep) {
            var step = step
            if side {step.helper = "Helper"}
            steps.append(step)
        }
        switch e.str("type") {
        case "user":
            guard e["isMeta"] as? Bool != true else {return}
            let text = message.str("content")
            if !text.isEmpty {
                if !text.hasPrefix("<") {add(step(.message,text,text,time))}
                return
            }
            for block in message.rows("content") {
                switch block.str("type") {
                case "text" where !block.str("text").hasPrefix("<") && !block.str("text").isEmpty: add(step(.message,block.str("text"),block.str("text"),time))
                case "tool_result":
                    guard let index = open.removeValue(forKey:block.str("tool_use_id")) else {continue}
                    steps[index].failed = block["is_error"] as? Bool == true
                    steps[index].unseen += Self.size(block["content"])
                    if let from = steps[index].time,let time {steps[index].seconds = max(0,time.timeIntervalSince(from))}
                default: break
                }
            }
        case "assistant":
            for block in message.rows("content") {
                switch block.str("type") {
                case "text" where !block.str("text").isEmpty: var reply = step(.reply,block.str("text"),block.str("text"),time)
                    if !side && helper.isEmpty {reply.mark = e.str("uuid")}
                    add(reply)
                case "tool_use":
                    add(tool(block.str("name"),block.obj("input"),time))
                    if !block.str("id").isEmpty {open[block.str("id")] = steps.count-1}
                default: break
                }
            }
        default: break
        }
    }

    private func tool(_ name: String,_ input: JSON,_ time: Date?) -> TimelineStep {
        let path = input.str("file_path").isEmpty ? input.str("notebook_path"):input.str("file_path")
        switch name {
        case "Bash": return step(.command,input.str("description").isEmpty ? input.str("command"):input.str("description"),input.str("command"),time)
        case "Read","NotebookRead":
            var item = step(.read,path,"",time);item.path = path;return item
        case "Edit","MultiEdit","Write","NotebookEdit":
            var item = step(.edit,path,"",time);item.path = path
            for file in Diff.edits(tool:name,input:input) {item.added += file.added;item.removed += file.removed}
            item.unseen += ([input]+input.rows("edits")).reduce(0) { sum,part in ["old_string","new_string","content","new_source"].reduce(sum) { $0+part.str($1).utf8.count } }
            return item
        case "Grep","Glob": return step(.search,input.str("pattern"),input.str("path"),time)
        case "WebSearch": return step(.web,input.str("query"),"",time)
        case "WebFetch": return step(.web,input.str("url"),input.str("prompt"),time)
        case "Task","Agent": return step(.helper,input.str("description"),input.str("prompt"),time)
        default:
            let parts = name.components(separatedBy:"__")
            let title = parts.count > 2 && parts[0] == "mcp" ? parts[1].replacingOccurrences(of:"_",with:" ")+": "+parts[2...].joined(separator:" ").replacingOccurrences(of:"_",with:" "):name
            return step(.tool,title,input.isEmpty ? "":pretty(input),time)
        }
    }

    private mutating func codex(_ e: JSON) {
        let p = e.obj("payload"), time = date(e), kind = p.str("type")
        if !p.str("turn_id").isEmpty {turn = p.str("turn_id")}
        switch e.str("type") {
        case "event_msg" where kind == "user_message": if !itemized {say(.message,p.str("message"),time)}
        case "event_msg" where kind == "agent_message": if !itemized {say(.reply,p.str("message"),time)}
        case "event_msg" where kind == "item_completed": item(p.obj("item"),p,time)
        case "response_item" where kind == "message":
            // Written before the same text appears as an event or an item, so a repeat is dropped there.
            let text = p.rows("content").map { $0.str("text") }.joined(separator:"\n")
            if p.str("role") == "assistant" {say(.reply,text,time)}
            else if p.str("role") == "user",!text.hasPrefix("<"),!text.hasPrefix("# AGENTS.md") {say(.message,text,time)}
        case "response_item" where ["function_call","custom_tool_call","local_shell_call","web_search_call"].contains(kind): call(p,time)
        case "response_item" where kind.hasSuffix("call_output"):
            guard let index = open.removeValue(forKey:p.str("call_id")) else {return}
            if let from = calls[index].time,let time {calls[index].seconds = max(0,time.timeIntervalSince(from))}
            calls[index].unseen += Self.size(p["output"])
            if let code = json(Data(p.str("output").utf8))?.obj("metadata")["exit_code"] as? Int {calls[index].failed = code != 0}
        default: break
        }
    }
    private mutating func say(_ kind: TimelineStep.Kind,_ text: String,_ time: Date?) {
        guard !text.isEmpty else {return}
        var next = step(kind,text,text,time)
        if kind == .reply && helper.isEmpty {next.mark = turn}
        if steps.suffix(6).contains(where:{ $0.kind == kind && $0.detail == next.detail && abs(($0.time ?? .distantPast).timeIntervalSince(time ?? .distantPast)) < 5 }) {return}
        steps.append(next)
    }
    private mutating func item(_ item: JSON,_ p: JSON,_ time: Date?) {
        let from = p.num("started_at_ms") > 0 ? Date(timeIntervalSince1970:Double(p.num("started_at_ms"))/1000):time
        let length = item.obj("duration"), seconds = item["duration"] is JSON ? Double(length.num("secs"))+Double(length.num("nanos"))/1e9:nil
        var next: TimelineStep
        switch item.str("type") {
        case "UserMessage","AgentMessage":
            let text = item.rows("content").map { $0.str("text") }.joined(separator:"\n")
            if item.str("type") == "AgentMessage" || !text.hasPrefix("<") {say(item.str("type") == "AgentMessage" ? .reply:.message,text,time)}
            return
        case "CommandExecution":
            let words = item["command"] as? [String] ?? []
            // The shell an agent wraps around its command says nothing.
            let command = words.count == 3 && ["-lc","-c"].contains(words[1]) ? words[2]:words.map(quoteShell).joined(separator:" ")
            next = step(.command,command,command,from)
            next.failed = item.num("exit_code") != 0 || item.str("status") == "failed"
            // The same output is listed in several forms. The first is what the agent read.
            next.unseen += [item.str("formatted_output"),item.str("aggregated_output"),item.str("stdout")+item.str("stderr")].first { !$0.isEmpty }?.utf8.count ?? 0
        case "FileChange":
            for (path,value) in item.obj("changes").sorted(by:{ $0.key < $1.key }) {
                let change = value as? JSON ?? [:]
                var file = step(.edit,path,"",from)
                file.path = path;file.failed = item.str("status") == "failed"
                let diff = change.str("unified_diff").isEmpty ? change.str("diff"):change.str("unified_diff"), whole = change.str("content")
                let text = diff.isEmpty ? whole:diff
                file.unseen += text.utf8.count
                let kind = ["add","delete"].contains(change.str("type")) ? change.str("type"):"update"
                if let read = Diff.edits(codex:[["path":path,"diff":text,"kind":["type":kind]]]).first {file.added = read.added;file.removed = read.removed}
                steps.append(file)
            }
            itemized = true
            return
        case "McpToolCall":
            next = step(.tool,item.str("server")+": "+item.str("tool").replacingOccurrences(of:"_",with:" "),pretty(item.obj("arguments")),from)
            next.failed = item.obj("result")["isError"] as? Bool == true || item.str("status") == "failed"
            next.unseen += Self.size(item["result"])
        case "ImageView": next = step(.read,item.str("path"),"",from);next.path = item.str("path")
        case "Extension","WebSearch":
            let queries = item.obj("action")["queries"] as? [String] ?? []
            next = step(.web,item.str("query").isEmpty ? queries.first ?? "Web search":item.str("query"),queries.joined(separator:"\n"),from)
        case "CollabAgentToolCall","SubAgentActivity": next = step(.helper,item.str("tool"),item.str("prompt"),from)
        default: return
        }
        next.seconds = seconds
        itemized = true
        steps.append(next)
    }
    private mutating func call(_ p: JSON,_ time: Date?) {
        let name = p.str("name"), args = json(Data(p.str("arguments").utf8)) ?? [:]
        var next: [TimelineStep]
        if p.str("type") == "web_search_call" {next = [step(.web,p.obj("action").str("query"),"",time)]}
        else if name == "apply_patch" || p.str("input").hasPrefix("*** Begin Patch") {next = Self.patch(p.str("input").isEmpty ? args.str("input"):p.str("input")).map { var file = step(.edit,$0.path,"",time);file.path = $0.path;file.added = $0.added;file.removed = $0.removed;return file }
            // The patch as a whole is known, not each file's part of it.
            if !next.isEmpty {next[0].unseen += (p.str("input").isEmpty ? args.str("input"):p.str("input")).utf8.count}
        }
        else if ["spawn_agent","spawn_agents_on_csv"].contains(name) {next = [step(.helper,args.str("task_name").isEmpty ? args.str("message"):args.str("task_name"),args.str("message"),time)]}
        else {
            let words = args["command"] as? [String] ?? p.obj("action")["command"] as? [String] ?? []
            let command = !args.str("cmd").isEmpty ? args.str("cmd"):words.count == 3 && ["-lc","-c"].contains(words[1]) ? words[2]:!words.isEmpty ? words.map(quoteShell).joined(separator:" "):args.str("command")
            if !command.isEmpty {next = [step(.command,command,command,time)]}
            else if name == "exec",!p.str("input").isEmpty {next = [step(.command,p.str("input"),p.str("input"),time)]}
            else {next = [step(.tool,name.replacingOccurrences(of:"_",with:" "),args.isEmpty ? "":pretty(args),time)]}
        }
        calls += next
        if next.count == 1,!p.str("call_id").isEmpty {open[p.str("call_id")] = calls.count-1}
    }
    /// The files in Codex's own patch format.
    static func patch(_ text: String) -> [(path: String,added: Int,removed: Int)] {
        var files = [(path:String,added:Int,removed:Int)]()
        for line in text.split(separator:"\n",omittingEmptySubsequences:false) {
            if let mark = ["*** Update File: ","*** Add File: ","*** Delete File: "].first(where:line.hasPrefix) {files.append((String(line.dropFirst(mark.count)),0,0))}
            else if !files.isEmpty,line.hasPrefix("+") {files[files.count-1].added += 1}
            else if !files.isEmpty,line.hasPrefix("-") {files[files.count-1].removed += 1}
        }
        return files
    }
}

extension History {
    /// A session's log and its helpers' logs, each with what the helper was asked to do. Call on the same queue as `poll`.
    func trail(_ id: String,_ agent: Agent) -> (URL,[(URL,String)])? {
        let all = files()
        guard let own = all.filter({ $0.0.id == id && $0.0.agent == agent }).max(by:{ $0.0.time < $1.0.time })?.1 else {return nil}
        if agent == .codex {
            return (own,all.filter { $0.0.parent == id && !id.isEmpty }.map { ($0.1,String($0.0.summary.split(whereSeparator:\.isNewline).first ?? "Helper").prefix(60).description) })
        }
        let folder = own.deletingPathExtension().appendingPathComponent("subagents")
        let inside = FileManager.default.enumerator(at:folder,includingPropertiesForKeys:nil)?.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" && $0.lastPathComponent.hasPrefix("agent-") } ?? []
        return (own,inside.sorted { $0.path < $1.path }.suffix(60).map { url in
            let meta = (try? Data(contentsOf:url.deletingPathExtension().appendingPathExtension("meta.json"))).flatMap(json) ?? [:]
            let name = [meta.str("description"),meta.str("agentType")].first { !$0.isEmpty } ?? "Helper"
            return (url,String(name.prefix(60)))
        })
    }
}

extension Store {
    func hasTimeline(_ session: Session) -> Bool { session.host == nil && [.codex,.claude].contains(session.agent) && watch }
    func timeline(_ session: Session) async -> Timeline? {
        let found = await withCheckedContinuation { done in queue.async { [history] in done.resume(returning:history.trail(session.id,session.agent)) } }
        guard let found else {return nil}
        return await Task.detached(priority:.userInitiated) {Timeline.read(session.agent,found.0,helpers:found.1)}.value
    }
}

struct StepsView: View {
    let store: Store
    let session: Session
    @LocalState private var timeline: Timeline?
    @LocalState private var missing = false
    @LocalState private var filter = TimelineStep.Filter.all
    @LocalState private var query = ""
    @LocalState private var toggled = Set<String>()
    @LocalState private var keys = [String]()
    @LocalState private var loadedSession = ""
    @LocalState private var place = ScrollPlace()
    private func key(_ step: TimelineStep) -> String { keys.indices.contains(step.id) ? keys[step.id]:"" }
    private func show(_ made: Timeline) {
        let next = StepFolds.keys(made.steps)
        if !store.followReplies,loadedSession == session.id,timeline != nil {
            let known = Set(keys), words = query.trimmingCharacters(in:.whitespaces).lowercased()
            if made.steps.indices.contains(where:{ !known.contains(next[$0]) && matches(made.steps[$0],words) }) {place.arrived()}
        }
        keys = next;timeline = made;loadedSession = session.id;missing = false
    }
    private func matches(_ step: TimelineStep,_ words: String) -> Bool {
        filter.shows(step) && (words.isEmpty || (step.title+"\n"+step.detail+"\n"+step.helper).lowercased().contains(words))
    }

    private func label(_ step: TimelineStep) -> String {
        guard !step.path.isEmpty else {return step.title}
        return step.path.hasPrefix(session.folder+"/") ? String(step.path.dropFirst(session.folder.count+1)):step.path
    }
    static func length(_ seconds: Double) -> String {
        seconds < 1 ? "":seconds < 60 ? "\(Int(seconds))s":seconds < 3600 ? "\(Int(seconds)/60)m \(Int(seconds)%60)s":"\(Int(seconds)/3600)h \(Int(seconds)/60%60)m"
    }
    var body: some View {
        let all = timeline?.steps ?? []
        let words = query.trimmingCharacters(in:.whitespaces).lowercased()
        let steps = all.filter { matches($0,words) }
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:5) {
                ForEach(TimelineStep.Filter.allCases,id:\.self) { item in
                    let count = item == .all ? 0:all.lazy.filter(item.shows).count
                    if item == .all || count > 0 {Button(item.rawValue+(count > 0 ? " \(count)":"")) {filter = item}.fixedSize().buttonStyle(Press(primary:filter == item))}
                }
                Spacer(minLength:4)
                TextField("Search steps",text:$query).textFieldStyle(.plain).padding(.horizontal,9).frame(minWidth:70,maxWidth:150).frame(height:28).background(card,in:RoundedRectangle(cornerRadius:9))
            }
            if timeline == nil {
                Text(missing ? "This session’s log is no longer on this Mac.":"Reading the log…").foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if steps.isEmpty {
                Text(all.isEmpty ? "Nothing recorded yet.":"No matching steps.").foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:1) {
                            if timeline?.cut == true {Text("Only the latest steps are shown.").font(.caption).foregroundStyle(muted).padding(.bottom,4)}
                            ForEach(steps) {row($0)}
                        }.padding(.trailing,4).reports(to:place)
                    }.starts(at:.bottom,place)
                        .overlay(alignment:.bottom) {NewBelow(place:place) {if let last = steps.last {proxy.scrollTo(last.id,anchor:.bottom)}}}
                }
            }
        }.font(.system(size:12)).frame(maxHeight:.infinity,alignment:.top)
        .onChange(of:store.expandSteps) {toggled = []}
        .task(id:session.id+"\(session.time.timeIntervalSince1970)") {
            if loadedSession != session.id {timeline = nil;missing = false;keys = [];toggled = [];place.reset()}
            #if QUINDEO_PREVIEW
            if let sample = store.sampleSteps {var made = Timeline();made.steps = sample;show(made);return}
            #endif
            let read = await store.timeline(session)
            guard !Task.isCancelled else {return}
            if let read {if read != timeline {show(read)}} else {missing = true}
        }
    }
    private func row(_ step: TimelineStep) -> some View {
        let key = key(step), more = !step.detail.isEmpty && step.detail != step.title, open = more && StepFolds.open(key,all:store.expandSteps,toggled:toggled)
        let code = step.kind == .command || step.kind == .tool
        return VStack(alignment:.leading,spacing:5) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text(step.time?.formatted(date:.omitted,time:.shortened) ?? "").font(.system(size:10)).monospacedDigit().foregroundStyle(secondaryInk).frame(width:54,alignment:.trailing)
                Image(systemName:step.kind.symbol).font(.system(size:10)).foregroundStyle(step.failed ? danger:step.kind == .message ? amber:mint).frame(width:15)
                Text(verbatim:label(step)).fontWeight(step.kind == .message ? .semibold:.regular).foregroundStyle(step.kind == .reply ? Color(white:0.75):.white)
                    .lineLimit(1).truncationMode(step.path.isEmpty ? .tail:.head)
                if !step.helper.isEmpty {Text(verbatim:step.helper).font(.caption).foregroundStyle(muted).lineLimit(1).padding(.horizontal,6).padding(.vertical,1).background(Color.white.opacity(0.07),in:Capsule()).layoutPriority(-1)}
                Spacer(minLength:4)
                if step.added > 0 {Text("+\(step.added)").foregroundStyle(mint).monospacedDigit()}
                if step.removed > 0 {Text("−\(step.removed)").foregroundStyle(danger).monospacedDigit()}
                if step.failed {Text("Failed").font(.caption).foregroundStyle(danger)}
                if let seconds = step.seconds {Text(Self.length(seconds)).font(.caption).foregroundStyle(muted).monospacedDigit()}
            }
            if open {
                Group {if code {Text(verbatim:step.detail)} else {SidedText(text:step.detail)}}.font(.system(size:store.readingSize-1.5,design:code ? .monospaced:.default)).textSelection(.enabled)
                    .fixedSize(horizontal:false,vertical:true).padding(8).frame(maxWidth:.infinity,alignment:.leading).background(canvas,in:RoundedRectangle(cornerRadius:8)).padding(.leading,85)
            }
        }.padding(.vertical,4).padding(.top,step.kind == .message ? 8:0).contentShape(Rectangle())
            .contextMenu {
                if step.kind == .reply,!step.mark.isEmpty,store.canFork(session) {Button("Fork from this reply…") {store.fork(session,at:step)}}
                if !step.detail.isEmpty {Button("Copy") {store.copy(step.detail)}}
                if !step.path.isEmpty {Button("Copy path") {store.copy(step.path)}}
            }
            .onTapGesture {if more {if toggled.remove(key) == nil {toggled.insert(key)}}}
            .accessibilityElement(children:.combine).accessibilityAddTraits(more ? .isButton:[]).accessibilityValue(more ? open ? "Open":"Closed":"")
    }
}
