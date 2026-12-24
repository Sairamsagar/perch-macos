import Foundation

/// One plan window as the provider's own CLI reported it.
struct PlanWindow: Codable, Equatable {
    var label: String
    var minutes: Int
    /// Nil when the plan has a window but the CLI reports no percentage.
    var used: Double?
    var reset: Date?
}

struct PlanReport: Codable, Equatable {
    var agent: Agent
    /// The settings folder of a second account. Nil for the main one.
    var account: String?
    var plan: String
    var windows = [PlanWindow]()
    var notes = [String]()
    var updated = Date()
    /// Free resets the user can spend. Optional, so earlier saved reports decode.
    var resets: Int?
    var resetExpires: Date?

    /// Windows covering the whole account, in the form session logs report them.
    var limits: [Limit] {
        windows.compactMap { window in
            guard let used = window.used,let reset = window.reset,window.minutes > 0 else {return nil}
            return Limit(minutes:window.minutes,used:used,reset:reset)
        }
    }
}

struct PlanFailure: Error, Equatable { let message: String }

/// Asks each installed CLI for the account's plan and limits. The CLI uses its
/// own sign-in. Quindeo reads no token, cookie or Keychain item, starts no
/// session and sends no prompt, so a check uses none of the plan.
enum PlanReader {
    static let agents: [Agent] = [.claude,.codex,.agy,.grok]
    private static let maximumOutput = 4_000_000

    static func arguments(_ agent: Agent) -> [String] {
        switch agent {
        case .claude: return ["--print","--verbose","--input-format","stream-json","--output-format","stream-json",
                              "--no-session-persistence","--strict-mcp-config","--setting-sources",""]
        case .codex: return ["app-server","--listen","stdio://"]
        case .agy: return ["--print","/usage","--output-format","json"]
        case .grok: return ["agent","stdio"]
        default: return []
        }
    }
    static func messages(_ agent: Agent) -> [JSON] {
        switch agent {
        case .claude:
            return [["type":"control_request","request_id":"2","request":["subtype":"get_usage","skip_behaviors":true] as JSON]]
        case .codex:
            return [["id":1,"method":"initialize","params":["clientInfo":["name":"quindeo","title":"Quindeo","version":appVersion]] as JSON],
                    ["method":"initialized"],["id":2,"method":"account/rateLimits/read"]]
        case .grok:
            return [["jsonrpc":"2.0","id":1,"method":"initialize","params":["protocolVersion":1,"clientCapabilities":JSON()] as JSON],
                    ["jsonrpc":"2.0","id":2,"method":"_x.ai/billing","params":JSON()]]
        default: return []
        }
    }
    /// The reply to the usage request. Everything else on the stream is skipped.
    static func answer(_ agent: Agent,_ line: JSON) -> JSON? {
        switch agent {
        case .claude: return line.str("type") == "control_response" ? line.obj("response"):nil
        case .agy: return line["command"] is JSON ? line:nil
        default: return line.num("id") == 2 ? line:nil
        }
    }

    static func parse(_ agent: Agent,_ answer: JSON,now: Date = .now) -> Result<PlanReport,PlanFailure> {
        var report = PlanReport(agent:agent,plan:"",updated:now)
        switch agent {
        case .claude:
            let info = answer.obj("response"), limits = info.obj("rate_limits")
            report.plan = title(info.str("subscription_type"))
            for (key,label,minutes) in [("five_hour","5-hour",300),("seven_day","Week",10080),
                                        ("seven_day_opus","Week · Opus",0),("seven_day_sonnet","Week · Sonnet",0)] {
                let window = limits.obj(key)
                guard let used = number(window["utilization"]) else {continue}
                report.windows.append(PlanWindow(label:label,minutes:minutes,used:used,reset:date(window["resets_at"])))
            }
            let extra = limits.obj("extra_usage")
            if extra["is_enabled"] as? Bool == true,let used = number(extra["utilization"]) {
                report.notes.append("Extra usage \(Int(used))% of its monthly limit")
            }
        case .codex:
            let result = answer.obj("result"), main = result.obj("rateLimits")
            report.plan = main.str("planType").isEmpty ? "":"ChatGPT "+title(main.str("planType"))
            let mainID = main.str("limitId")
            let others = result.obj("rateLimitsByLimitId").filter { $0.key != mainID }.sorted { $0.key < $1.key }.compactMap { $0.value as? JSON }
            for group in [main]+others {
                let name = group.str("limitId") == mainID ? "":(group.str("limitName").isEmpty ? group.str("limitId"):group.str("limitName"))
                for key in ["primary","secondary"] {
                    guard let limit = Limit(group.obj(key)) else {continue}
                    report.windows.append(PlanWindow(label:label(limit.minutes)+(name.isEmpty ? "":" · "+name),
                                                     minutes:name.isEmpty ? limit.minutes:0,used:limit.used,reset:limit.reset))
                }
            }
            let resets = result.obj("rateLimitResetCredits"), count = resets.num("availableCount")
            if count > 0 {
                report.resets = count
                let next = resets.rows("credits").filter { $0.str("status") == "available" }.compactMap { date($0["expiresAt"]) }.min()
                report.resetExpires = next
                report.notes.append("\(count) free reset"+(count == 1 ? "":"s")+(next.map { " · next expires "+day($0) } ?? ""))
            }
            let credits = main.obj("credits")
            if credits["unlimited"] as? Bool == true {report.notes.append("Unlimited credits")}
            else if credits["hasCredits"] as? Bool == true {report.notes.append(credits.str("balance")+" credits left")}
        case .agy:
            for group in answer.obj("command").obj("data").rows("groups") {
                for bucket in group.rows("buckets") {
                    let weekly = bucket.str("window") == "weekly"
                    let window = weekly ? "week":bucket.str("window").replacingOccurrences(of:"_",with:" ")
                    report.windows.append(PlanWindow(label:group.str("name")+(window.isEmpty ? "":" · "+window),minutes:0,
                        used:number(bucket["remaining_fraction"]).map { min(100,max(0,100-$0*100)) },reset:date(bucket["reset_time"])))
                }
            }
        case .grok:
            let result = answer.obj("result"), config = result.obj("config"), period = config.obj("currentPeriod")
            report.plan = title(result.str("subscription_tier"))
            let weekly = period.str("type").hasSuffix("WEEKLY")
            let used = number(config["creditUsagePercent"])
            if let end = date(period["end"]) ?? date(config["billingPeriodEnd"]) {
                report.windows.append(PlanWindow(label:weekly ? "Weekly credits":"Credits",minutes:used == nil ? 0:(weekly ? 10080:0),used:used,reset:end))
                if used == nil {report.notes.append("Grok reports no percentage for this plan")}
            }
        default: break
        }
        guard !report.windows.isEmpty else {
            let reason = answer.obj("error").str("message")
            return .failure(PlanFailure(message:reason.isEmpty ? "No plan limits reported. Check that this CLI is signed in to a plan.":"The CLI answered: "+String(reason.prefix(120))))
        }
        return .success(report)
    }

    static func read(_ agent: Agent,binary: String,account: String? = nil,seconds: Double = 30) -> Result<PlanReport,PlanFailure> {
        exchange(agent,binary:binary,account:account,messages:messages(agent),seconds:seconds).flatMap { parse(agent,$0) }
            .map { var report = $0;report.account = account;return report }
    }

    /// Starts the CLI, sends the messages and returns the matching answer.
    static func exchange(_ agent: Agent,binary: String,account: String? = nil,messages: [JSON],seconds: Double) -> Result<JSON,PlanFailure> {
        let process = Process(), input = Pipe(), output = Pipe()
        // An empty folder keeps project settings and instructions out of the check.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-usage")
        try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        process.executableURL = URL(fileURLWithPath:binary)
        process.arguments = arguments(agent)
        process.currentDirectoryURL = folder
        process.standardInput = input;process.standardOutput = output;process.standardError = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = searchPaths.joined(separator:":")+":"+(environment["PATH"] ?? "")
        environment["QUINDEO_MANAGED_RUN"] = "1"
        environment["NO_COLOR"] = "1"
        environment.merge(Account.environment(agent,account)) { _, new in new }
        process.environment = environment
        do {try process.run()} catch {return .failure(PlanFailure(message:"The CLI could not start."))}
        defer {
            try? input.fileHandleForWriting.close()
            if process.isRunning {process.terminate()}
            DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+3) {
                if process.isRunning {kill(process.processIdentifier,SIGKILL)}
            }
        }
        for message in messages {
            guard var data = try? JSONSerialization.data(withJSONObject:message,options:.withoutEscapingSlashes) else {continue}
            data.append(10)
            try? input.fileHandleForWriting.write(contentsOf:data)
        }
        if messages.isEmpty {try? input.fileHandleForWriting.close()}
        let deadline = Date(timeIntervalSinceNow:seconds)
        let fd = output.fileHandleForReading.fileDescriptor
        var pending = Data(), total = 0, buffer = [UInt8](repeating:0,count:65536)
        while total < maximumOutput {
            let left = deadline.timeIntervalSinceNow
            guard left > 0 else {return .failure(PlanFailure(message:"The CLI took too long to answer."))}
            var event = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
            let ready = poll(&event,1,Int32(left*1000)+1)
            if ready < 0 && errno == EINTR {continue}
            guard ready > 0 else {continue}
            let count = Darwin.read(fd,&buffer,buffer.count)
            if count < 0 && errno == EINTR {continue}
            guard count > 0 else {break}
            total += count
            pending.append(contentsOf:buffer.prefix(count))
            while let end = pending.firstIndex(of:10) {
                let line = Data(pending[pending.startIndex..<end])
                pending = Data(pending[pending.index(after:end)...])
                if let value = json(line),let found = answer(agent,value) {return .success(found)}
            }
        }
        // A one-shot report may span lines or end without a newline.
        if let value = json(pending),let found = answer(agent,value) {return .success(found)}
        return .failure(PlanFailure(message:"The CLI did not report plan usage. Update it, then check its sign-in."))
    }

    static func label(_ minutes: Int) -> String {
        switch minutes {
        case 10080: return "Week"
        case let value where value % 1440 == 0: return "\(value/1440)-day"
        case let value where value % 60 == 0: return "\(value/60)-hour"
        default: return "\(minutes)-minute"
        }
    }
    /// A clock time today, a weekday within a week, otherwise a date.
    static func moment(_ date: Date,now: Date = .now,calendar: Calendar = .current) -> String {
        if calendar.isDate(date,inSameDayAs:now) {return date.formatted(date:.omitted,time:.shortened)}
        if abs(date.timeIntervalSince(now)) < 6.5*86400 {return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())}
        return date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
    private static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
    private static func title(_ value: String) -> String {
        value.split(separator:"_").map { $0.prefix(1).uppercased()+$0.dropFirst() }.joined(separator:" ")
    }
    private static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
    private static func date(_ value: Any?) -> Date? {
        if let seconds = number(value) {return seconds > 0 ? Date(timeIntervalSince1970:seconds):nil}
        guard let text = value as? String else {return nil}
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from:text) {return date}
        formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return formatter.date(from:text)
    }
}

extension Store {
    var planAgents: [Agent] { PlanReader.agents.filter(installed.contains) }

    /// The CLI's last answer, brought up to date by a newer session log.
    func plan(_ agent: Agent,_ account: Account? = nil) -> PlanReport? {
        guard var report = local.plans?[PlanSource(agent:agent,account:account).key] else {return nil}
        guard let live = liveLimits(agent,account),live.limitsDate > report.updated else {return report}
        for limit in live.limits {
            guard let index = report.windows.firstIndex(where:{ $0.minutes == limit.minutes }) else {continue}
            report.windows[index].used = limit.used
            report.windows[index].reset = limit.reset
        }
        report.updated = live.limitsDate
        return report
    }

    func planSession(_ agent: Agent,_ account: Account? = nil) -> Session? {
        guard let report = local.plans?[PlanSource(agent:agent,account:account).key],!report.limits.isEmpty else {return nil}
        var session = Session(agent:agent,account:account?.folder)
        session.limits = report.limits
        session.limitsDate = report.updated
        return session
    }

    /// The newest limits any source reported for one sign-in.
    func liveLimits(_ agent: Agent,_ account: Account? = nil) -> Session? {
        guard Account.agents.contains(agent) else {return nil}
        // Claude's status line reports only the main account.
        let more = [agent == .claude && account == nil ? local.claudeUsage:nil,planSession(agent,account)].compactMap { $0 }
        return (sessions.filter { $0.agent == agent && $0.account == account?.folder && !$0.limits.isEmpty }+more).max { $0.limitsDate < $1.limitsDate }
    }

    /// Short text for the hover preview, such as "Claude 15% · Codex 99% used".
    var planLine: String? {
        let now = Date()
        let parts = planSources.compactMap { source -> String? in
            guard let window = plan(source.agent,source.account)?.windows.filter({ ($0.reset ?? .distantPast) > now && $0.used != nil }).max(by:{ $0.used! < $1.used! }) else {return nil}
            return "\(source.fullTitle) \(Int(window.used!))%"
        }
        return parts.isEmpty ? nil:parts.prefix(3).joined(separator:"  ·  ")+" used"
    }

    /// Cycle through sign-ins with a usable percentage, then return to Automatic.
    /// A removed account or a stale selection goes straight back to Automatic.
    var stripCycleSources: [PlanSource] {
        stripLimits.map(\.source).filter { source in
            planErrors[source.key] == nil && (source.account.map { signIns[$0.folder] != false } ?? true)
        }
    }
    var stripSelectionTitle: String {
        if stripUsage == "off" {return "Off"}
        return planSources.first { $0.key == stripUsage }?.fullTitle ?? "Automatic"
    }
    var canCycleStrip: Bool {
        !choosing && screen != .approval && trustAsk == nil && requests.isEmpty &&
        (!stripCycleSources.isEmpty || (stripUsage != "auto" && stripUsage != "off"))
    }
    func cycleStrip() {
        guard canCycleStrip else {return}
        let keys = stripCycleSources.map(\.key)
        if stripUsage == "off" || stripUsage == "auto" {stripUsage = keys.first ?? "auto"}
        else if let index = keys.firstIndex(of:stripUsage),index+1 < keys.count {stripUsage = keys[index+1]}
        else {stripUsage = "auto"}
    }

    /// The limit shown in the strip: the working agent's, else the one closest to running out.
    var stripLimit: (source: PlanSource,window: PlanWindow)? {
        guard stripUsage != "off" else {return nil}
        let all = stripLimits
        if stripUsage != "auto" {return all.first { $0.source.key == stripUsage }}
        return tightest(all)
    }
    func stripLimit(for agent: Agent) -> (source: PlanSource,window: PlanWindow)? { tightest(stripLimits.filter { $0.source.agent == agent }) }
    private var stripLimits: [(source: PlanSource,window: PlanWindow)] {
        let now = Date()
        return planSources.compactMap { source -> (source: PlanSource,window: PlanWindow)? in
            plan(source.agent,source.account)?.windows.filter { $0.used != nil && ($0.reset ?? .distantFuture) > now }.max(by:{ $0.used! < $1.used! }).map { (source,$0) }
        }
    }
    private func tightest(_ all: [(source: PlanSource,window: PlanWindow)]) -> (source: PlanSource,window: PlanWindow)? {
        if let live = sessions.first(where:{ $0.status == .working }),
           let match = all.first(where:{ $0.source.agent == live.agent && $0.source.account?.folder == live.account }) {return match}
        return all.max { $0.window.used! < $1.window.used! }
    }
    var stripIsWide: Bool { stripUsage != "off" && !planAgents.isEmpty }

    /// Checks run side by side. Opening Usage twice does not repeat a fresh one.
    func refreshPlans(olderThan age: TimeInterval = 0) {
        guard !quitting else {return}
        for source in planSources {
            let key = source.key
            guard let binary = providerPaths[source.agent],!checkingPlans.contains(key) else {continue}
            if age > 0,let date = planChecks[key],Date().timeIntervalSince(date) < age {continue}
            checkingPlans.insert(key)
            planChecks[key] = Date()
            DispatchQueue.global(qos:.utility).async { [weak self] in
                let result = PlanReader.read(source.agent,binary:binary,account:source.account?.folder)
                DispatchQueue.main.async {
                    guard let self else {return}
                    self.checkingPlans.remove(key)
                    // The account may have been removed while its CLI was answering.
                    guard source.account.map(self.accounts.contains) ?? true else {return}
                    switch result {
                    case .success(let report):
                        self.planErrors[key] = nil
                        self.local.plans = (self.local.plans ?? [:]).merging([key:report]) { _, new in new }
                        self.local.save()
                        self.record(report)
                        self.checkLimits()
                        self.checkBudgets()
                        self.continueStopped()
                    case .failure(let failure):
                        self.planErrors[key] = failure.message
                    }
                }
            }
        }
    }

    func configurePlanChecks() {
        planTimer?.invalidate()
        planTimer = nil
        guard trackPlans else {return}
        refreshPlans(olderThan:60)
        let timer = Timer(timeInterval:600,repeats:true) { [weak self] _ in
            if !ProcessInfo.processInfo.isLowPowerModeEnabled {self?.refreshPlans(olderThan:60)}
        }
        timer.tolerance = 60
        RunLoop.main.add(timer,forMode:.common)
        planTimer = timer
    }
}

extension Agent {
    /// The program that answers for the account.
    var source: String {
        switch self {
        case .codex: return "Codex CLI"
        case .agy: return "Google Antigravity CLI"
        default: return rawValue
        }
    }
    var short: String {
        switch self {
        case .claude: return "Claude"
        case .agy: return "Gemini"
        case .grok: return "Grok"
        default: return rawValue
        }
    }
}
