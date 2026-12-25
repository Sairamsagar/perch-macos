import Foundation

typealias JSON = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func str(_ k: String) -> String { self[k] as? String ?? "" }
    func obj(_ k: String) -> JSON { self[k] as? JSON ?? [:] }
    func rows(_ k: String) -> [JSON] { self[k] as? [JSON] ?? [] }
    /// Kept far from the largest number, so adding up what a log says can't overflow.
    func num(_ k: String) -> Int { Swift.max(-1_000_000_000_000_000,Swift.min(1_000_000_000_000_000,(self[k] as? NSNumber)?.intValue ?? 0)) }
    /// More tokens than any request has.
    func count(_ k: String) -> Int { Swift.max(0,Swift.min(100_000_000_000,num(k))) }
}
func json(_ data: Data) -> JSON? { (try? JSONSerialization.jsonObject(with: data)) as? JSON }
func pretty(_ value: Any) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]) else { return "" }
    return String(decoding: d, as: UTF8.self)
}
let home = FileManager.default.homeDirectoryForCurrentUser.path
enum Phase: String, Codable {
    case working = "Working", finished = "Finished", idle = "Recent", stopped = "Stopped", failed = "Failed"
}
struct Limit: Codable,Equatable {
    var minutes: Int
    var used: Double
    var reset: Date
    init(minutes: Int,used: Double,reset: Date) { self.minutes = minutes;self.used = used;self.reset = reset }
    init?(_ value: JSON) {
        minutes = value.num("window_minutes") + value.num("windowDurationMins")
        used = max(0,min(1000,(value["used_percent"] as? Double) ?? (value["usedPercent"] as? Double) ?? 0))
        let time = value.num("resets_at") + value.num("resetsAt")
        reset = Date(timeIntervalSince1970: Double(time))
        if minutes <= 0 || time <= 0 || time > 100_000_000_000 { return nil }
    }
    var label: String { minutes == 10080 ? "Weekly" : minutes % 60 == 0 ? "\(minutes/60) hours" : "\(minutes) minutes" }
}
struct PromptUsage: Codable, Equatable {
    var input: Int
    var cached: Int
    var output: Int
    /// Input stored in the cache, and the part of it kept for an hour or longer. Both are in `input`.
    var written: Int?
    var longWritten: Int?

    var hitRate: Double? { input > 0 ? Double(cached)/Double(input):nil }

    static func codex(_ counts: JSON) -> Self? {
        let input = counts.count("input_tokens")+counts.count("inputTokens")
        let cached = counts.count("cached_input_tokens")+counts.count("cachedInputTokens")
        let output = counts.count("output_tokens")+counts.count("outputTokens")
        let written = counts.count("cache_write_input_tokens")+counts.count("cacheWriteInputTokens")
        guard input > 0 || output > 0 else {return nil}
        let reused = max(0,min(input,cached)), stored = max(0,min(input-reused,written))
        return Self(input:input,cached:reused,output:output,written:stored > 0 ? stored:nil)
    }

    static func claude(_ counts: JSON) -> Self? {
        let fresh = counts.count("input_tokens")
        let written = counts.count("cache_creation_input_tokens")
        let cached = counts.count("cache_read_input_tokens")
        let output = counts.count("output_tokens")
        guard fresh+written+cached+output > 0 else {return nil}
        let long = min(written,counts.obj("cache_creation").count("ephemeral_1h_input_tokens"))
        return Self(input:fresh+written+cached,cached:cached,output:output,written:written > 0 ? written:nil,longWritten:long > 0 ? long:nil)
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(input:lhs.input+rhs.input,cached:lhs.cached+rhs.cached,output:lhs.output+rhs.output,
             written:sum(lhs.written,rhs.written),longWritten:sum(lhs.longWritten,rhs.longWritten))
    }

    static func - (lhs: Self, rhs: Self) -> Self {
        Self(input:lhs.input-rhs.input,cached:lhs.cached-rhs.cached,output:lhs.output-rhs.output,
             written:sum(lhs.written,rhs.written.map { -$0 }),longWritten:sum(lhs.longWritten,rhs.longWritten.map { -$0 }))
    }
    private static func sum(_ a: Int?,_ b: Int?) -> Int? {
        let total = (a ?? 0)+(b ?? 0)
        return total == 0 ? nil:total
    }

    static let zero = Self(input:0,cached:0,output:0)
}

struct Session: Identifiable, Codable,Equatable {
    var started = Date()
    var parent = ""
    var subagents = [String]()
    var activity = ""
    var resumable = true
    var duration:String {
        let seconds = max(0,Int((status == .working ? Date() : time).timeIntervalSince(started)))
        return seconds >= 3600 ? "\(seconds/3600)h \(seconds/60%60)m" : seconds >= 60 ? "\(seconds/60)m" : "\(seconds)s"
    }
    var tokenText:String { tokens > 0 ? tokens.formatted(.number.notation(.compactName))+" tok":"Usage unavailable" }
    /// Pasted into Terminal, where a control character can act as a key press. Empty when the session has one.
    var handoff:String {
        guard !(id+folder+(account ?? "")).unicodeScalars.contains(where:Remote.control) else {return ""}
        if host != nil,!Remote.validID(id) {return ""}
        if let remote = Remote.split(folder) {return Remote.handoff(remote.host,remote.path,[agent.cli]+agent.resumeArgs(id))}
        return "cd "+quoteShell(folder)+" && "+Account.prefix(agent,account)+([agent.binary ?? agent.cli]+agent.resumeArgs(id)).map(quoteShell).joined(separator:" ")
    }

    var id = UUID().uuidString
    var agent: Agent
    /// The settings folder of a second account. Nil for the main one.
    var account: String?
    var folder = ""
    var title = ""
    var last = ""
    var model = ""
    var tokens = 0
    var promptUsage: PromptUsage?
    var cost: Double?
    /// How the cost splits. Optional, so saved chats still decode.
    var costs: Cost?
    var phase = Phase.idle
    var time = Date()
    var limits = [Limit]()
    var limitsDate = Date.distantPast
    /// The plan ran out during the last turn. Optional, so saved chats still decode.
    var limited: Bool?
    var limitReset: Date?
    /// Tokens the last request sent, and how many the model accepts when known.
    var context: Int?
    var contextWindow: Int?
    var contextText: String? {
        guard let context,context > 0 else {return nil}
        let size = context.formatted(.number.notation(.compactName))
        guard let contextWindow,contextWindow > 0 else {return size+" in context"}
        return "\(min(100,context*100/contextWindow))% of context used"
    }
    var contextFull: Bool { zip2(context,contextWindow).map { $0*100 >= $1*80 } ?? false }
    private func zip2(_ a: Int?,_ b: Int?) -> (Int,Int)? { a.flatMap { a in b.map { (a,$0) } } }
    mutating func recordContext(_ last: JSON,_ window: Int) {
        let used = last.count("input_tokens")+last.count("inputTokens")
        if used > 0 {context = used}
        if window > 0 {contextWindow = window}
    }
    mutating func stopAtLimit(_ text: String) {
        limited = true
        limitReset = LimitStop.reset(in:text,at:time)
        phase = .failed
    }
    var project: String { folder.isEmpty ? agent.rawValue : URL(fileURLWithPath: folder).lastPathComponent }
    var summary: String { title.isEmpty ? (last.isEmpty ? agent.rawValue : last) : title }
    /// Adds what was used since the last total, and returns it.
    @discardableResult mutating func recordCodexUsage(_ counts: JSON,last: JSON) -> Cost? {
        let before = promptUsage, all = counts.count("total_tokens")+counts.count("totalTokens")
        if all > 0 {tokens = all}
        guard let total = PromptUsage.codex(counts),total != before else {return nil}
        promptUsage = total
        // The first total of a forked or resumed chat includes earlier work, so start from the last request.
        let request = PromptUsage.codex(last)
        let change = before.map { total-$0 }.flatMap { $0.input >= 0 && $0.output >= 0 && $0.cached >= 0 ? $0:nil }
        let step = Cost(change ?? request ?? total,model:model,request:request?.input)
        var sum = costs ?? Cost()
        sum += step
        setCosts(sum)
        return step
    }
    var status: Phase { phase == .working && time.timeIntervalSinceNow < -900 ? .idle : phase }

    mutating func setLimits(_ info: JSON) {
        var limits = ["primary","secondary"].compactMap { Limit(info.obj($0)) }
        for (name,duration) in [("five_hour",300),("seven_day",10080)] {
            var window = info.obj(name)
            window["used_percent"] = window["used_percentage"]
            window["window_minutes"] = duration
            if let l = Limit(window) { limits.append(l) }
        }
        if !limits.isEmpty { self.limits = limits; limitsDate = time }
    }
}

struct Transcript {
    var session: Session
    var offset: UInt64 = 0
    var fileIdentifier: UInt64?
    var tail = Data()
    /// Claude's messages by id. A resumed or forked chat repeats older ones.
    struct Message {
        var usage: PromptUsage;var hour: String;var model: String;var factor = 1.0
        var cost: Cost { Cost(usage,model:model,factor:factor) }
    }
    var usage = [String:Message]()
    /// Codex tokens by hour (UTC) and model.
    var hours = [String:[String:Cost]]()
    /// When Claude Code last wrote its own total, as an hour (UTC).
    var billed: String?
    var latest = ""
    var sawStart = false
    var firstDate = false

    mutating func read(_ url: URL, date: Date, size: UInt64, identifier: UInt64? = nil) {
        if size < offset || identifier != fileIdentifier || (size == offset && offset > 0 && date != session.time) {
            self = Transcript(session:Session(agent:session.agent,account:session.account))
        }
        fileIdentifier = identifier
        guard size > offset, let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        session.time = date
        try? h.seek(toOffset: offset)
        while offset < size {
            guard let data = try? h.read(upToCount: Int(min(512*1024,size-offset))), !data.isEmpty else { break }
            offset += UInt64(data.count)
            tail.append(data)
            var start = tail.startIndex
            while let end = tail[start...].firstIndex(of: 10) {
                let line = tail[start..<end]
                if line.count < 8_000_000, let event = json(line) { consume(event) }
                start = end+1
            }
            tail = Data(tail[start...])
            if tail.count > 10_000_000 { tail.removeAll() }
        }
    }

    private static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return formatter.date(from:text) ?? ISO8601DateFormatter().date(from:text)
    }

    mutating func consume(_ e: JSON) {
        let p = e.obj("payload"), type = e.str("type")
        if !e.str("timestamp").isEmpty {latest = String(e.str("timestamp").prefix(13))}
        if !firstDate, !e.str("timestamp").isEmpty {
            if let time = Self.date(e.str("timestamp")) {
                firstDate = true; session.started = time
            }
        }
        if session.agent == .codex {
            switch type {
            case "session_meta":
                if !p.str("id").isEmpty { session.id = p.str("id") }
                session.folder = p.str("cwd")
                session.parent = p.str("parent_thread_id")
            case "response_item" where p.str("type").hasSuffix("tool_call") || p.str("type") == "function_call":
                session.activity = p.str("name")
                if ["spawn_agent","spawn_agents_on_csv"].contains(p.str("name")), let args = json(Data(p.str("arguments").utf8)) {
                    session.subagents.append(String((args.str("task_name")+" "+args.str("message")).prefix(180)))
                }
            case "turn_context": session.model = p.str("model")
            case "response_item" where p.str("type") == "message":
                let msg = p.rows("content").map { $0.str("text") }.joined(separator:"\n")
                if p.str("role") == "user", !msg.hasPrefix("<"), !msg.hasPrefix("# AGENTS.md"), !msg.isEmpty {
                    session.title = String(msg.prefix(300))
                }
                if p.str("role") == "assistant", !msg.isEmpty { session.last = String(msg.suffix(32000)) }
            case "event_msg":
                switch p.str("type") {
                case "task_started": session.phase = .working; sawStart = true; session.limited = nil; session.limitReset = nil
                case "task_complete":
                    session.phase = .finished
                    if !p.str("last_agent_message").isEmpty { session.last = String(p.str("last_agent_message").suffix(32000)) }
                    let error = p.obj("error")
                    if error.str("codex_error_info") == "usage_limit_exceeded" {
                        session.stopAtLimit("")
                        if p.str("last_agent_message").isEmpty {session.last = String(error.str("message").prefix(400))}
                    }
                case "turn_aborted": session.phase = .stopped
                case "user_message": session.title = String(p.str("message").prefix(300))
                case "agent_message": session.last = String(p.str("message").suffix(32000))
                case "token_count":
                    let info = p.obj("info")
                    session.recordContext(info.obj("last_token_usage"),info.num("model_context_window"))
                    if let step = session.recordCodexUsage(info.obj("total_token_usage"),last:info.obj("last_token_usage")) {
                        hours[latest,default:[:]][session.model,default:Cost()] += step
                    }
                    session.setLimits(p.obj("rate_limits"))
                default: break
                }
            default: break
            }
        } else {
            if !e.str("sessionId").isEmpty { session.id = e.str("sessionId") }
            if !e.str("cwd").isEmpty { session.folder = e.str("cwd") }
            let message = e.obj("message")
            if type == "user" || type == "assistant" {session.limited = nil;session.limitReset = nil}
            switch type {
            case "user":
                let t = message.str("content")
                if !t.isEmpty, !t.hasPrefix("<") { session.title = String(t.prefix(300)) }
                session.phase = .working
            case "assistant":
                let u = message.obj("usage")
                let key = message.str("id")
                if let reported = PromptUsage.claude(u) {
                    let delta = reported - (key.isEmpty ? .zero:(usage[key]?.usage ?? .zero))
                    let total = (session.promptUsage ?? .zero) + delta
                    session.promptUsage = total
                    session.tokens = total.input+total.output
                    let factor = (u.str("speed") == "fast" ? 2.0:1)*(u.str("inference_geo") == "us" ? 1.1:1)
                    let sent = Message(usage:reported,hour:latest,model:message.str("model"),factor:factor)
                    var costs = session.costs ?? Cost()
                    let known = costs.estimate
                    if !key.isEmpty,let earlier = usage[key] {costs -= earlier.cost}
                    costs += sent.cost
                    if costs.reported != nil {costs.later += max(0,costs.estimate-known)}
                    session.setCosts(costs)
                    if !key.isEmpty {usage[key] = sent}
                    if e["isSidechain"] as? Bool != true {session.context = reported.input}
                }
                session.model = message.str("model")
                for block in message.rows("content") {
                    if block.str("type") == "text" {
                        session.last = String(block.str("text").suffix(32000))
                        session.phase = .finished
                    } else if block.str("type") == "tool_use" {
                        session.phase = .working; session.activity = block.str("name")
                        if ["Task","Agent"].contains(block.str("name")) {
                            let label = block.obj("input").str("description")
                            if !label.isEmpty && !session.subagents.contains(label) { session.subagents.append(label) }
                        }
                    }
                }
                if e["isApiErrorMessage"] as? Bool == true,e.str("error") == "rate_limit",LimitStop.matches(session.last) {
                    if let written = Self.date(e.str("timestamp")) {
                        session.stopAtLimit("")
                        session.limitReset = LimitStop.reset(in:session.last,at:written)
                    } else {session.stopAtLimit(session.last)}
                }
            case "cost-state":
                guard let total = e["totalCostUSD"] as? Double else {break}
                var costs = session.costs ?? Cost()
                costs.reported = total
                // Older versions kept no total, so it can leave out models used before an update.
                let models = Set(e.obj("modelUsage").keys)
                costs.later = usage.values.lazy.filter { !models.contains($0.model) }.reduce(0) { $0+$1.cost.estimate }
                session.setCosts(costs)
                billed = latest
            case "system" where e.str("subtype") == "turn_duration": session.phase = .finished
            default: break
            }
        }
    }
}

final class History {
    private var cache = [URL:Transcript]()
    /// Subagent logs, read only for usage totals.
    private var helpers = [URL:Transcript]()
    /// What each Claude session's subagents used. `usage` fills it in.
    private(set) var subagents = [String:Cost]()
    private let databases = Databases()
    private let base:String
    private var roots: [(url: URL,agent: Agent,account: String?)]
    /// Set on the queue that calls `poll`.
    var accounts = [Account]() {didSet {roots = Self.roots(base,accounts)}}

    init(base: String = home) {
        self.base = URL(fileURLWithPath:base).resolvingSymlinksInPath().path
        roots = Self.roots(self.base,[])
    }
    /// Where each CLI writes its logs, for the main accounts and any others.
    static func roots(_ base: String,_ accounts: [Account]) -> [(url: URL,agent: Agent,account: String?)] {
        [(URL(fileURLWithPath:base+"/.codex/sessions"),.codex,nil),(URL(fileURLWithPath:base+"/.claude/projects"),.claude,nil)]
            + accounts.map { account in
                (URL(fileURLWithPath:URL(fileURLWithPath:account.folder).resolvingSymlinksInPath().path+(account.agent == .codex ? "/sessions":"/projects")),account.agent,account.folder)
            }
    }

    static func affectsHistory(_ path: String, base: String = home, accounts: [Account] = []) -> Bool {
        let base = URL(fileURLWithPath:base).resolvingSymlinksInPath().path
        let transcriptRoot = roots(base,accounts).map(\.url.path)
        let url = URL(fileURLWithPath: path)
        if transcriptRoot.contains(where: { path == $0 || path.hasPrefix($0+"/") }) {
            return !url.pathComponents.contains("subagents") &&
                (url.pathExtension == "jsonl" || url.pathExtension.isEmpty)
        }
        return Databases.paths.values.contains { file in
            let db = base+"/.local/share/"+file
            return path == db || path == db+"-wal" || path == URL(fileURLWithPath:db).deletingLastPathComponent().path
        }
    }

    /// Each session with its log. Call on the same queue as `poll`.
    func files() -> [(Session,URL)] { cache.map { ($0.value.session,$0.key) } }
    /// One account's logs, oldest first, and whether each belongs to a helper agent.
    func logs(_ agent: Agent,_ account: String?) -> [(Transcript,Bool)] {
        (cache.values.map { ($0,false) }+helpers.values.map { ($0,true) }).filter { $0.0.session.agent == agent && $0.0.session.account == account }
            .sorted { $0.0.session.started < $1.0.session.started }
    }

    func clear() {
        cache.removeAll()
        helpers.removeAll()
        databases.clear()
    }

    // A missing change list requests a full index. Ordinary writes only
    // touch changed files, and each parse releases its Foundation temporaries.
    func poll(changes: Set<String>? = nil) -> [Session] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]
        let rescan = changes?.contains { path in
            roots.contains { path == $0.url.path || path.hasPrefix($0.url.path+"/") } && !path.hasSuffix(".jsonl")
        } ?? true
        if rescan {
            var found = Set<URL>(), logs = [Log]()
            for (root, agent, account) in roots {
                guard let walker = FileManager.default.enumerator(at:root, includingPropertiesForKeys:Array(keys), options:[.skipsHiddenFiles]) else {continue}
                for case let url as URL in walker {
                    if url.lastPathComponent == "subagents" { walker.skipDescendants(); continue }
                    guard url.pathExtension == "jsonl" else {continue}
                    let file = URL(fileURLWithPath:url.path)
                    if found.insert(file).inserted {logs.append((file,agent,account))}
                }
            }
            cache = refreshed(logs,keys,cache)
        } else if let changes {
            for path in changes where path.hasSuffix(".jsonl") {
                guard let (_, agent, account) = roots.first(where: { path.hasPrefix($0.url.path+"/") }) else {continue}
                autoreleasepool { update(URL(fileURLWithPath:path), agent, account, keys) }
            }
        }
        let stored = autoreleasepool { databases.poll(base) }
        return (stored + cache.values.compactMap { transcript -> Session? in
            let session = transcript.session
            return session.folder.isEmpty || session.model == "codex-auto-review" ? nil : session
        }).sorted { $0.time > $1.time }
    }

    /// Tokens by day since a date. Call after `poll`, on the same queue.
    func usage(since: Date,calendar: Calendar = .current) -> [UsageRow] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey,.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey]
        var found = Set<URL>(), logs = [Log]()
        for root in roots where root.agent == .claude {
            guard let walker = FileManager.default.enumerator(at:root.url,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles) else {continue}
            for case let url as URL in walker where url.pathExtension == "jsonl" && url.path.contains("/subagents/") {
                guard let date = (try? url.resourceValues(forKeys:keys))?.contentModificationDate,date >= since else {continue}
                let file = URL(fileURLWithPath:url.path)
                if found.insert(file).inserted {logs.append((file,.claude,root.account))}
            }
        }
        helpers = refreshed(logs,keys,helpers)
        var utc = Calendar(identifier:.gregorian);utc.timeZone = TimeZone(identifier:"UTC")!
        var known = [String:Date?](), seen = Set<String>(), rows = [String:UsageRow]()
        func day(_ hour: String) -> Date? {
            if let day = known[hour] {return day}
            let parts = hour.split(whereSeparator:{ "-T".contains($0) }).compactMap { Int($0) }
            let time = parts.count == 4 ? utc.date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2],hour:parts[3])):nil
            let day = time.map { calendar.startOfDay(for:$0) }
            known[hour] = day
            return day
        }
        func add(_ hour: String,_ model: String,_ cost: Cost,_ session: Session) {
            guard let day = day(hour),day >= since else {return}
            let key = "\(day.timeIntervalSince1970)|\(session.id)|\(session.folder)|\(model)"
            rows[key,default:UsageRow(day:day,agent:session.agent,folder:session.folder,session:session.id,model:model,usage:.zero)].add(cost)
        }
        // Oldest first, so a repeated message counts for the chat that made it.
        for transcript in (Array(cache.values)+Array(helpers.values)).sorted(by:{ $0.session.started < $1.session.started }) {
            for (hour,models) in transcript.hours { for (model,cost) in models {add(hour,model,cost,transcript.session)} }
            for (id,message) in transcript.usage where seen.insert(id).inserted {add(message.hour,message.model,message.cost,transcript.session)}
        }
        // A Claude session's own total already includes its subagents, up to when it was written.
        var billed = [String:String]()
        for transcript in cache.values {if let hour = transcript.billed {billed[transcript.session.id] = hour}}
        subagents = [:]
        for transcript in helpers.values {
            let id = transcript.session.id
            for message in transcript.usage.values {
                let cost = message.cost
                subagents[id,default:Cost()] += cost
                if let hour = billed[id],message.hour > hour {subagents[id]?.later += cost.estimate}
            }
        }
        return rows.values.sorted { ($0.day,$0.session,$0.model) < ($1.day,$1.session,$1.model) }
    }

    private typealias Log = (url: URL,agent: Agent,account: String?)
    /// Reads several logs at once, since none depends on another. Logs missing from the list are dropped.
    private func refreshed(_ logs: [Log],_ keys: Set<URLResourceKey>,_ cached: [URL:Transcript]) -> [URL:Transcript] {
        var read = [URL:Transcript](minimumCapacity:logs.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations:logs.count) { index in
            autoreleasepool {
                let log = logs[index], transcript = refreshed(log.url,log.agent,log.account,keys,cached[log.url])
                lock.withLock {read[log.url] = transcript}
            }
        }
        return read
    }
    private func update(_ url: URL, _ agent: Agent, _ account: String?, _ keys: Set<URLResourceKey>) {
        cache[url] = refreshed(url,agent,account,keys,cache.removeValue(forKey:url))
    }
    private func refreshed(_ url: URL,_ agent: Agent,_ account: String?,_ keys: Set<URLResourceKey>,_ cached: Transcript?) -> Transcript? {
        guard let values = try? url.resourceValues(forKeys:keys),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size >= 0, let date = values.contentModificationDate else {
            return nil
        }
        if let cached, cached.offset == UInt64(size), cached.session.time == date { return cached }
        var transcript = cached ?? Transcript(session:Session(agent:agent,account:account))
        let attributes = try? FileManager.default.attributesOfItem(atPath:url.path)
        let identifier = (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
        transcript.read(url,date:date,size:UInt64(size),identifier:identifier)
        return transcript
    }
}

import SQLite3
/// Only read visible session summaries and the last assistant text, never tool outputs.
final class Databases {
    var stamp = [Agent:Date]()
    var cache = [Agent:[Session]]()
    static let paths: [Agent:String] = [.opencode:"opencode/opencode.db", .kilo:"kilo/kilo.db", .devin:"devin/cli/sessions.db"]
    func clear() { stamp.removeAll(); cache.removeAll() }

    func poll(_ root:String)->[Session] {
        for (agent,file) in Self.paths {
            let path = root+"/.local/share/"+file
            guard FileManager.default.fileExists(atPath:path) else {cache[agent] = nil;stamp[agent] = nil;continue}
            let time = [path,path+"-wal"].compactMap { (try? FileManager.default.attributesOfItem(atPath:$0)[.modificationDate]) as? Date }.max()
            if time == stamp[agent] {continue}
            if let result = read(path,agent){ cache[agent] = result;stamp[agent] = time }
        }
        return cache.values.flatMap{$0}
    }
    func read(_ path:String,_ agent:Agent)->[Session]? {
        var db:OpaquePointer?,stmt:OpaquePointer?
        defer {sqlite3_finalize(stmt);sqlite3_close(db)}
        guard sqlite3_open_v2(path,&db,SQLITE_OPEN_READONLY,nil) == SQLITE_OK else{return nil}
        let devin = """
        SELECT id,working_directory,title,created_at,last_activity_at,model,NULL,0,NULL,
        (SELECT json_extract(chat_message,'$.content') FROM message_nodes
        WHERE session_id=sessions.id AND json_extract(chat_message,'$.role')='assistant' ORDER BY created_at DESC LIMIT 1),
        (SELECT json_extract(chat_message,'$.role') FROM message_nodes WHERE session_id=sessions.id ORDER BY created_at DESC LIMIT 1),0,0,0,0
        FROM sessions WHERE hidden=0 ORDER BY last_activity_at DESC
        """
        let open = """
        SELECT id,directory,title,time_created/1000,time_updated/1000,CASE WHEN json_valid(model) THEN json_extract(model,'$.modelID') ELSE model END,parent_id,
        tokens_input+tokens_output+tokens_reasoning+tokens_cache_read+tokens_cache_write,cost,
        (SELECT json_extract(p.data,'$.text') FROM message m JOIN part p ON p.message_id=m.id
        WHERE m.session_id=session.id AND json_extract(m.data,'$.role')='assistant' AND json_extract(p.data,'$.type')='text'
        ORDER BY m.time_created DESC,p.time_created DESC LIMIT 1),
        (SELECT CASE WHEN json_extract(data,'$.finish') IN ('stop','length','end_turn') THEN 'assistant' ELSE 'other' END
        FROM message WHERE session_id=session.id ORDER BY time_created DESC LIMIT 1),
        tokens_input,tokens_cache_write,tokens_cache_read,tokens_output+tokens_reasoning
        FROM session WHERE time_archived IS NULL ORDER BY time_updated DESC
        """
        guard sqlite3_prepare_v2(db,agent == .devin ? devin:open,-1,&stmt,nil) == SQLITE_OK else{return nil}
        func field(_ i:Int32)->String {sqlite3_column_text(stmt,i).map{String(cString:$0)} ?? ""}
        var output = [Session]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            let start = Date(timeIntervalSince1970:sqlite3_column_double(stmt,3))
            let end = Date(timeIntervalSince1970:sqlite3_column_double(stmt,4))
            let state:Phase = field(10) == "assistant" ? .finished:.working
            let cost:Double? = sqlite3_column_type(stmt,8) == SQLITE_NULL ? nil:sqlite3_column_double(stmt,8)
            var session = Session(started:start,parent:field(6),id:field(0),agent:agent,folder:field(1),title:field(2),last:String(field(9).suffix(64000)),model:field(5),tokens:Int(sqlite3_column_int64(stmt,7)),cost:cost,phase:state,time:end)
            let kinds = (11...14).map { Int(sqlite3_column_int64(stmt,$0)) }
            if kinds.contains(where:{ $0 > 0 }) {
                let usage = PromptUsage(input:kinds[0]+kinds[1]+kinds[2],cached:kinds[2],output:kinds[3],written:kinds[1] > 0 ? kinds[1]:nil)
                // These totals span many requests, so the higher price for a long one can't be known.
                var costs = Cost(usage,model:session.model,request:0)
                // A plan reports zero. Keep that only when there is nothing to estimate from.
                if let cost,cost > 0 || costs.estimate == 0 {costs.reported = cost}
                session.promptUsage = usage
                session.setCosts(costs)
            }
            output.append(session)
        }
        return output
    }
}
