import Foundation

struct Question: Identifiable {
    let id: String
    let text: String
    let options: [String]
}
struct Request: Identifiable {
    let id = UUID()
    var agent: Agent
    var folder: String
    var name: String
    var details: String
    var questions: [Question] = []
    var sessionID = ""
    var command = ""
    var canNote = false
    var edits = [ChangedFile]()
    /// When the agent stops waiting for Perch and asks in its own window.
    var expires: Date?
    static let lastCall = 30.0
    var decide: (Bool,[String:String])->Void
}

func questions(_ input: JSON) -> [Question] {
    input.rows("questions").map { row in
        let text = row.str("question")
        return Question(id:row.str("id").isEmpty ? text : row.str("id"),text:text,options:row.rows("options").map { $0.str("label") })
    }
}

// A private stdio connection per turn keeps approval IDs scoped to their originating process.
final class Run {
    var session: Session
    let key = UUID()
    var changed: ()->Void = {}
    /// Whether a session somewhere else already has this ID.
    var taken: (String)->Bool = { _ in false }
    var ask: (Request)->Void = { _ in }
    var resolved: (UUID)->Void = { _ in }
    var done: ()->Void = {}
    var send: (JSON)->Void = { _ in }
    /// The files before this turn, to undo it or see whether it changed any.
    var point: RestorePoint?
    private var pending = [String:UUID]()
    private let prompt: String
    private let image: URL?
    private let resume: String?
    /// A reviewer. It can read the project and change nothing.
    private let reading: Bool
    let options: ChatOptions
    private var process: Process?
    private var errors = Data()
    private var diffs = [String:[JSON]]()
    private var ended = false
    private var refreshScheduled = false
    init(agent:Agent, folder:String, prompt:String, image: URL? = nil, resume:String? = nil, reading:Bool = false, options:ChatOptions = ChatOptions(), account:String? = nil) {
        self.options = options
        self.reading = reading
        self.prompt = prompt; self.image = image; self.resume = resume
        session = Session(id:resume ?? UUID().uuidString, agent:agent, account:account, folder:folder, title:prompt, phase:.working)
    }
    func finish(_ phase:Phase, _ text:String = "") {
        guard !ended else { return }
        ended = true
        if !text.isEmpty { session.last = text }
        session.phase = phase; session.time = Date()
        if phase == .failed {session.last = Self.readable(session.last)}
        if phase == .failed && LimitStop.matches(session.last) {session.stopAtLimit(session.last)}
        for id in pending.values { resolved(id) }
        pending.removeAll()
        if let p = process {
            (p.standardInput as? Pipe)?.fileHandleForWriting.closeFile()
            if p.isRunning { p.terminate() }
        }
        done()
    }
    /// Codex passes on its service's answer as JSON. Show the sentence inside it.
    static func readable(_ text: String) -> String {
        guard text.hasPrefix("{"),let error = json(Data(text.utf8))?.obj("error"),!error.str("message").isEmpty else {return text}
        return error.str("message")+(error.str("code") == "model_not_found" ? " Update the CLI, or choose another model in its settings.":"")
    }
    func start() {
        guard !ended else { return }
        let remote = Remote.split(session.folder)
        guard let binary = remote == nil ? session.agent.binary:Remote.ssh else { finish(.failed,"Install the \(session.agent.rawValue) CLI first."); return }
        if remote != nil && !Remote.agents.contains(session.agent) {finish(.failed,"Only Claude Code and Codex can run on another computer.");return}
        let p = Process(), input = Pipe(), output = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath:binary)
        p.currentDirectoryURL = URL(fileURLWithPath:remote == nil ? session.folder:home)
        p.standardInput = input; p.standardOutput = output; p.standardError = err
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ([Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS").path]+searchPaths).joined(separator:":") + ":" + (env["PATH"] ?? "")
        env["PERCH_MANAGED_RUN"] = "1"
        if session.agent == .droid {env["DROID_DISABLE_AUTO_UPDATE"] = "true";env["FACTORY_DROID_AUTO_UPDATE_ENABLED"] = "false"}
        env.merge(Account.environment(session.agent,session.account)) { _, new in new }
        p.environment = env
        switch session.agent {
        case .codex:
            p.arguments = ["app-server","--listen","stdio://"]
        case .claude:
            var args = ["--print","--verbose","--input-format","stream-json","--output-format","stream-json","--permission-mode","default","--permission-prompt-tool","stdio"]
            if let resume {args += ["--resume",resume]}
            if let model = ChatOptions.valid(options.model) {args += ["--model",model]}
            if let effort = ChatOptions.valid(options.effort) {args += ["--effort",effort]}
            // A reviewer only reads, so the project's own hooks stay out of it too.
            if reading {args += ["--tools","Read,Grep,Glob","--strict-mcp-config","--no-session-persistence","--setting-sources","user"]}
            p.arguments = args
        case .amp:
            p.arguments = (resume.map(session.agent.resumeArgs) ?? [])+["--stream-json","--execute",prompt]
        default:
            guard let acp = session.agent.acp else {finish(.failed,"This CLI has no configured transport.");return}
            p.arguments = acp
        }
        if let resume,resume.hasPrefix("-") || resume.isEmpty {finish(.failed,"Invalid session identifier.");return}
        if let remote {p.arguments = Remote.arguments(remote.host,Remote.launch(remote.path,[session.agent.cli]+(p.arguments ?? [])))}
        let writer = DispatchQueue(label:"perch.input")
        send = { [weak self] message in
            guard let bytes = try? JSONSerialization.data(withJSONObject:message,options:[.withoutEscapingSlashes]) else { return }
            writer.async {
                do { try input.fileHandleForWriting.write(contentsOf:bytes+Data([10])) }
                catch { DispatchQueue.main.async { self?.finish(.failed,"Agent disconnected.") } }
            }
        }
        do { try p.run(); process = p } catch { finish(.failed,error.localizedDescription); return }
        DispatchQueue.global(qos:.utility).async { [weak self] in
            while true {
                let chunk = err.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                DispatchQueue.main.async { self?.errors = Data(((self?.errors ?? Data()) + chunk).suffix(2048)) }
            }
        }
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer = Data()
            while true {
                let chunk = output.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let index = buffer.firstIndex(of:10) {
                    if let msg = json(buffer[..<index]) { DispatchQueue.main.async { self?.handle(msg) } }
                    buffer.removeSubrange(...index)
                }
            }
            DispatchQueue.main.async {
                guard let self, !self.ended else { return }
                let msg = String(decoding:self.errors,as:UTF8.self)
                if let remote,!msg.isEmpty {self.finish(.failed,Remote.reason(msg,remote.host));return}
                self.finish(.failed, msg.isEmpty ? "The agent closed the connection. Check its login in Terminal." : msg)
            }
        }
        if session.agent == .amp {try? input.fileHandleForWriting.close()} else {begin()}
    }
    func begin() {
        if session.agent.acp != nil {
            send(["jsonrpc":"2.0","id":1,"method":"initialize","params":["protocolVersion":1,"clientCapabilities":JSON(),"clientInfo":["name":"perch","version":appVersion]] as JSON])
            return
        }
        if session.agent == .codex {
            send(["id":1,"method":"initialize","params":["clientInfo":["name":"perch","title":"Perch","version":appVersion],"capabilities":["experimentalApi":true]] as JSON])
        } else {
            var content: [JSON] = [["type":"text","text":prompt]]
            if let url = image {
                guard let bytes = try? Data(contentsOf:url), bytes.count <= 5_000_000 else { finish(.failed,"Choose a readable image under 5 MB."); return }
                let mime = ["png":"image/png","webp":"image/webp"][url.pathExtension.lowercased()] ?? "image/jpeg"
                content.append(["type":"image","source":["type":"base64","media_type":mime,"data":bytes.base64EncodedString()]])
            }
            send(["type":"user","message":["role":"user","content":content] as JSON,"parent_tool_use_id":NSNull(),"session_id":resume ?? ""])
        }
    }
    func handle(_ msg:JSON) {
        guard !ended else { return }
        let originalID = session.id
        session.time = Date()
        if session.agent.acp != nil { acp(msg) }
        else if session.agent == .codex { codex(msg) }
        else {claude(msg)}
        // Publish IDs immediately. Batch streaming deltas to one list sort
        // per 33 ms. Approvals and completion are dispatched synchronously.
        guard !ended else {return}
        if originalID != session.id {changed();return}
        guard !refreshScheduled else {return}
        refreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.033) { [weak self] in
            guard let self,!self.ended else {return}
            self.refreshScheduled = false
            self.changed()
        }
    }
    private func enqueue(_ id:String, _ name:String, _ details:String, _ qs:[Question] = [], command:String = "", edits:[ChangedFile] = [], answer:@escaping (Bool,[String:String])->JSON) {
        let request = Request(agent:session.agent,folder:session.folder,name:name,details:details,questions:qs,sessionID:session.id,command:command,canNote:session.agent == .claude,edits:edits) { [weak self] yes, values in
            guard let self, !self.ended, self.pending.removeValue(forKey:id) != nil else { return }
            self.send(answer(yes,values))
        }
        pending[id] = request.id
        ask(request)
    }
    private func acp(_ m: JSON) {
        let params = m.obj("params"), method = m.str("method")
        if let id = m["id"], !method.isEmpty {
            guard method == "session/request_permission" else {
                send(["jsonrpc":"2.0","id":id,"error":["code":-32601,"message":"Not supported"] as JSON]); return
            }
            let options = params.rows("options")
            let tool = params.obj("toolCall")
            guard options.contains(where:{$0.str("kind") == "allow_once"}) else {
                send(["jsonrpc":"2.0","id":id,"result":["outcome":["outcome":"cancelled"]]])
                return
            }
            enqueue(String(describing:id),tool.str("title").isEmpty ? "Allow tool?" : tool.str("title"),pretty(tool)) { yes, _ in
                var outcome:JSON = ["outcome":"cancelled"]
                let choice = options.first { $0.str("kind") == (yes ? "allow_once":"reject_once") }
                if let choice { outcome = ["outcome":"selected","optionId":choice.str("optionId")] }
                return ["jsonrpc":"2.0","id":id,"result":["outcome":outcome]]
            }
            return
        }
        if method == "session/update" {
            let update = params.obj("update")
            switch update.str("sessionUpdate") {
            case "agent_message_chunk" where sentPrompt:session.last += update.obj("content").str("text")
            case "tool_call":session.activity = update.str("title")
            case "usage_update":
                session.tokens = update.num("used")
                if update.obj("cost").str("currency") == "USD" { session.cost = update.obj("cost")["amount"] as? Double }
            default:break
            }
            return
        }
        guard let n = m["id"] as? Int else { return }
        if let error = m["error"] as? JSON { finish(.failed,error.str("message")+" "+error.obj("data").str("message"));return }
        let result = m.obj("result")
        switch n {
        case 1:
            let capabilities = result.obj("agentCapabilities")
            if image != nil && capabilities.obj("promptCapabilities")["image"] as? Bool != true { finish(.failed,"This agent does not accept images."); return }
            session.resumable = capabilities["loadSession"] as? Bool == true && session.agent.canReply
            var config:JSON = ["cwd":Remote.path(session.folder),"mcpServers":[JSON]()]
            if let resume {
                guard session.resumable else { finish(.failed,"This CLI does not support session/load.");return }
                config["sessionId"] = resume
            }
            send(["jsonrpc":"2.0","id":2,"method":resume == nil ? "session/new":"session/load","params":config])
        case 2:
            session.id = resume ?? result.str("sessionId")
            guard !session.id.isEmpty else { finish(.failed,"Agent returned no session ID.");return }
            var blocks:[JSON] = [["type":"text","text":prompt]]
            if let image {
                guard let bytes = imageBlock(image) else { finish(.failed,"Use an image smaller than 5 MB."); return }
                blocks.append(["type":"image","data":bytes.str("data"),"mimeType":bytes.str("media_type")])
            }
            sentPrompt = true
            send(["jsonrpc":"2.0","id":3,"method":"session/prompt","params":["sessionId":session.id,"prompt":blocks] as JSON])
        case 3:
            let usage = result.obj("usage")
            if usage.num("totalTokens") > 0 { session.tokens = usage.num("totalTokens") }
            finish(result.str("stopReason") == "cancelled" ? .stopped:.finished)
        default:break
        }
    }
    private func imageBlock(_ url:URL)->JSON? {
        guard let bytes = try? Data(contentsOf:url),bytes.count <= 5_000_000 else { return nil }
        let mime = ["png":"image/png","webp":"image/webp"][url.pathExtension.lowercased()] ?? "image/jpeg"
        return ["type":"base64","media_type":mime,"data":bytes.base64EncodedString()]
    }
    private var sentPrompt = false
    private func codex(_ msg:JSON) {
        let method = msg.str("method"), params = msg.obj("params"), result = msg.obj("result")
        if let id = msg["id"], !method.isEmpty {
            let label = String(describing:id)
            switch method {
            case "item/commandExecution/requestApproval","item/fileChange/requestApproval","item/permissions/requestApproval":
                let permissions = method.contains("permissions/")
                let title = permissions ? "Grant permissions?" : method.contains("fileChange") ? "Allow file changes?" : "Run this command?"
                let changes = diffs[params.str("itemId")] ?? []
                let preview = changes.isEmpty ? "":pretty(changes)
                let command = params.str("command")
                let details = [command,preview,pretty(params)].filter{ !$0.isEmpty }.joined(separator:"\n\n")
                enqueue(label,title,details,command:permissions || params["networkApprovalContext"] is JSON ? "":command,edits:Diff.edits(codex:changes)) { allow,_ in
                    let output: JSON = permissions ? ["permissions":allow ? params.obj("permissions") : JSON(),"scope":"turn"] : ["decision":allow ? "accept":"decline"]
                    return ["id":id,"result":output]
                }
            case "item/tool/requestUserInput":
                let qs = questions(params)
                enqueue(label,"Codex has a question",pretty(params.rows("questions")),qs) { yes, values in
                    let answers: JSON = yes ? values.mapValues { ["answers":[$0]] } : [:]
                    return ["id":id,"result":["answers":answers]]
                }
            case "mcpServer/elicitation/request": send(["id":id,"result":["action":"decline"]])
            default: send(["id":id,"error":["code":-32601,"message":"Unsupported request"] as JSON])
            }
            return
        }
        if let id = msg["id"] as? Int {
            if let error = msg["error"] as? JSON { finish(.failed,error.str("message")); return }
            switch id {
            case 1:
                send(["method":"initialized"])
                var config:JSON = ["cwd":Remote.path(session.folder),"approvalPolicy":"on-request","sandbox":"workspace-write"]
                if reading { config["approvalPolicy"] = "never"; config["sandbox"] = "read-only"; config["ephemeral"] = true }
                if let model = options.model { config["model"] = model }
                if let resume { config["threadId"] = resume; config["excludeTurns"] = true }
                send(["id":2,"method":resume == nil ? "thread/start" : "thread/resume","params":config])
            case 2:
                let thread = result.obj("thread").str("id")
                guard !thread.isEmpty else { finish(.failed,"No thread ID returned."); return }
                guard named(thread) else {return}
                session.model = result.str("model")
                var parts: [JSON] = [["type":"text","text":prompt]]
                if let image { parts.append(["type":"localImage","path":image.path]) }
                var turn:JSON = ["threadId":thread,"input":parts]
                if let effort = options.effort { turn["effort"] = effort }
                send(["id":3,"method":"turn/start","params":turn])
            default: break
            }
            return
        }
        switch method {
        case "serverRequest/resolved":
            if let id = params["requestId"], let key = pending.removeValue(forKey:String(describing:id)) { resolved(key) }
        case "item/started","item/completed":
            let item = params.obj("item")
            if item.str("type") == "agentMessage" { session.last = item.str("text") }
            if item.str("type") == "fileChange" { diffs[item.str("id")] = item.rows("changes") }
        case "item/agentMessage/delta": session.last += params.str("delta")
        case "account/rateLimits/updated": session.setLimits(params.obj("rateLimits"))
        case "thread/tokenUsage/updated": session.recordCodexUsage(params.obj("tokenUsage").obj("total"),last:params.obj("tokenUsage").obj("last"));session.recordContext(params.obj("tokenUsage").obj("last"),params.obj("tokenUsage").num("modelContextWindow"))
        case "turn/completed":
            let turn = params.obj("turn")
            switch turn.str("status") {
            case "failed": finish(.failed,turn.obj("error").str("message"))
            case "interrupted": finish(.stopped)
            default: finish(.finished)
            }
        default: break
        }
    }
    /// Another computer picks its own ID. It ends up in commands and tells sessions apart, so an odd or used one ends the chat.
    private func named(_ id:String) -> Bool {
        guard session.host != nil,id != session.id else {session.id = id;return true}
        guard Remote.validID(id),!taken(id) else {
            session.resumable = false
            finish(.failed,"The other computer answered with a session ID Perch can’t use.")
            return false
        }
        session.id = id
        return true
    }
    private func claude(_ msg:JSON) {
        if !msg.str("session_id").isEmpty,!named(msg.str("session_id")) {return}
        switch msg.str("type") {
        case "rate_limit_event":
            let info = msg.obj("rate_limit_info")
            let minutes = info.str("rateLimitType").lowercased().contains("seven") ? 10080:300
            if let used = info["utilization"] as? Double, let limit = Limit(["used_percent":used*100,"window_minutes":minutes,"resets_at":info.num("resetsAt")]) {
                session.limits.removeAll { $0.minutes == minutes };session.limits.append(limit);session.limitsDate = Date()
            }
        case "control_cancel_request":
            if let key = pending.removeValue(forKey:msg.str("request_id")) { resolved(key) }
        case "control_request":
            let r = msg.obj("request"), id = msg.str("request_id")
            guard r.str("subtype") == "can_use_tool" else {
                send(["type":"control_response","response":["subtype":"error","request_id":id,"error":"Unsupported request"]]); return
            }
            let input = r.obj("input"), name = r.str("tool_name")
            let qs = name == "AskUserQuestion" ? questions(input) : []
            enqueue(id,qs.isEmpty ? "Allow \(name)?" : "Claude has a question",pretty(input),qs,command:name == "Bash" ? input.str("command"):"",edits:Diff.edits(tool:name,input:input)) { allow, values in
                var updated = input
                if !qs.isEmpty { updated["answers"] = values }
                let verdict: JSON = allow ? ["behavior":"allow","updatedInput":updated] : ["behavior":"deny","message":values["__denial"] ?? "Declined in Perch"]
                return ["type":"control_response","response":["subtype":"success","request_id":id,"response":verdict] as JSON]
            }
        case "system": if !msg.str("model").isEmpty { session.model = msg.str("model") }
        case "assistant":
            let blocks = msg.obj("message").rows("content").filter { $0.str("type") == "text" }
            if !blocks.isEmpty { session.last = blocks.map { $0.str("text") }.joined(separator:"\n") }
        case "result":
            let u = msg.obj("usage")
            if let usage = PromptUsage.claude(u) {
                session.promptUsage = usage
                session.tokens = usage.input+usage.output
            }
            // Without earlier turns this is the whole session. Otherwise the log has more than this run.
            if resume == nil,let total = msg["total_cost_usd"] as? Double {
                var costs = Cost()
                for (model,value) in msg.obj("modelUsage") {
                    guard let used = value as? JSON else {continue}
                    let written = used.count("cacheCreationInputTokens"), reused = used.count("cacheReadInputTokens")
                    let usage = PromptUsage(input:used.count("inputTokens")+written+reused,cached:reused,output:used.count("outputTokens"),
                                            written:written > 0 ? written:nil,longWritten:used.count("cacheCreationEphemeral1hInputTokens"))
                    costs += Cost(usage,model:model,request:0)
                }
                costs.reported = total
                session.setCosts(costs)
            }
            let sizes = msg.obj("modelUsage").values.compactMap { ($0 as? JSON)?.num("contextWindow") }
            if let size = sizes.max(),size > 0 {session.contextWindow = size}
            let error = msg["is_error"] as? Bool == true
            finish(error ? .failed : .finished,msg.str("result").isEmpty ? (msg["errors"] as? [String] ?? []).joined(separator:"\n") : msg.str("result"))
        default: break
        }
    }
}
