import AppKit

/// A session that ended because the plan ran out, read from the CLI's own message.
enum LimitStop {
    static func matches(_ text: String) -> Bool {
        let text = text.prefix(400).lowercased()
        return text.contains("hit your") && text.contains("limit")
    }

    /// Reads "resets 2:10am (America/Los_Angeles)" and "resets Nov 20 at 9am (…)".
    static func reset(in text: String,at time: Date) -> Date? {
        let pattern = #"resets (?:([A-Z][a-z]{2}) (\d{1,2})(?: at|,) )?(\d{1,2})(?::(\d{2}))?\s?(am|pm) \(([A-Za-z_/+\-0-9]+)\)"#
        guard let regex = try? NSRegularExpression(pattern:pattern),
              let match = regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else {return nil}
        func part(_ index: Int) -> String? { Range(match.range(at:index),in:text).map { String(text[$0]) } }
        guard let clock = part(3).flatMap({ Int($0) }),(1...12).contains(clock),let zone = part(6).flatMap({ TimeZone(identifier:$0) }) else {return nil}
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = zone
        var wanted = DateComponents(hour:clock%12+(part(5) == "pm" ? 12:0),minute:part(4).flatMap { Int($0) } ?? 0)
        if let month = part(1),let day = part(2).flatMap({ Int($0) }) {
            let months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
            guard let index = months.firstIndex(of:month) else {return nil}
            wanted.month = index+1;wanted.day = day
        }
        return calendar.nextDate(after:time,matching:wanted,matchingPolicy:.nextTime)
    }
}

/// The highest alert already given for one plan window, so it is given once.
struct LimitMark: Codable, Equatable {
    var level: Double
    var reset: Date?
}
struct LimitAlert: Equatable {
    let title: String
    let detail: String
}

enum LimitWatch {
    static let defaults = [75.0,90.0]

    /// Accepts "75, 90" and "80%". Anything else is not a list of levels yet.
    static func levels(typed text: String) -> [Double]? {
        let parts = text.replacingOccurrences(of:"%",with:"").split(whereSeparator:{ ", ;".contains($0) }).map { Double($0) }
        guard !parts.isEmpty,parts.count <= 8,parts.allSatisfy({ $0.map { $0 >= 1 && $0 <= 100 } ?? false }) else {return nil}
        return Set(parts.compactMap { $0 }).sorted()
    }

    static func check(_ report: PlanReport,name title: String? = nil,levels: [Double],marks: [String:LimitMark],now: Date = .now) -> (alerts: [LimitAlert],marks: [String:LimitMark]) {
        var marks = marks, alerts = [LimitAlert]()
        for window in report.windows {
            let key = report.agent.cli+(report.account.map { "@"+$0 } ?? "")+"|"+window.label
            let name = "\(title ?? report.agent.short) "+(window.label == "Week" ? "weekly":window.label)+" limit"
            let over = window.reset.map { $0 <= now } ?? false
            if let mark = marks[key] {
                // Providers recompute the reset time, so allow it to drift a little.
                let moved = zip2(window.reset,mark.reset).map { $0.timeIntervalSince($1) > 3600 } ?? false
                if over || moved || (window.used ?? mark.level) < mark.level/2 {
                    alerts.append(LimitAlert(title:name+" has reset",detail:over || window.used == nil ? "You can use it again.":"\(Int(window.used!))% used so far."))
                    marks[key] = nil
                }
            }
            guard !over,let used = window.used,let level = levels.last(where:{ $0 <= used }),level > marks[key]?.level ?? 0 else {continue}
            marks[key] = LimitMark(level:level,reset:window.reset)
            alerts.append(LimitAlert(title:name+" is at \(Int(used))%",detail:window.reset.map { "Resets "+PlanReader.moment($0,now:now) } ?? "No reset time reported."))
        }
        return (alerts,marks)
    }
    private static func zip2(_ a: Date?,_ b: Date?) -> (Date,Date)? { a.flatMap { a in b.map { (a,$0) } } }
}

/// A short message in the hover preview. It names an agent and a limit only.
struct Banner: Equatable {
    let agent: Agent
    let title: String
    let detail: String
    let until: Date
}

extension Store {
    /// The latest time at which a used-up limit of this agent opens again.
    func blocked(_ agent: Agent,_ account: Account? = nil,now: Date = .now) -> Date? {
        plan(agent,account)?.windows.filter { $0.minutes > 0 && ($0.used ?? 0) >= 99.5 }.compactMap(\.reset).filter { $0 > now }.max()
    }

    func stoppedAtLimit(_ session: Session,now: Date = .now) -> Bool {
        session.limited == true && session.parent.isEmpty && session.phase != .working && session.resumable && session.agent.canReply &&
            now.timeIntervalSince(session.time) < 8*86400 && !local.queue.contains { $0.session.id == session.id }
    }

    /// When a stopped session can go on. Nil means now.
    func opens(_ session: Session,now: Date = .now) -> Date? {
        [session.limitReset,blocked(session.agent,account(session.account),now:now)].compactMap { $0 }.filter { $0 > now }.max()
    }

    func continueAfterReset(_ session: Session,now: Date = .now) {
        guard stoppedAtLimit(session,now:now) else {return}
        let at = opens(session,now:now).map { $0.addingTimeInterval(60) } ?? now
        local.queue.append(Turn(session:session,text:"Continue where you left off.",at:at,resume:true))
        local.save()
        notice = at > now ? "Continues "+PlanReader.moment(at,now:now):"Continuing"
        if at > now {scheduleQueueCheck()} else {drain()}
    }

    /// Schedules each stop once. Cancelling it in Perch is respected.
    func continueStopped(now: Date = .now) {
        guard autoContinue,!quitting else {return}
        for session in sessions where stoppedAtLimit(session,now:now) {
            // Only a stop that is still waiting for its reset. Older ones stay the user's choice.
            guard opens(session,now:now) != nil,local.continued?[session.id].map({ session.time.timeIntervalSince($0) > 1 }) ?? true else {continue}
            local.continued = (local.continued ?? [:]).filter { now.timeIntervalSince($0.value) < 14*86400 }.merging([session.id:session.time]) { _, new in new }
            continueAfterReset(session,now:now)
        }
    }

    func checkLimits(now: Date = .now) {
        guard limitAlerts else {return}
        var marks = local.limitMarks ?? [:], found = [(Agent,LimitAlert)]()
        for source in planSources {
            guard let report = plan(source.agent,source.account) else {continue}
            let result = LimitWatch.check(report,name:source.fullTitle,levels:alertLevels,marks:marks,now:now)
            marks = result.marks
            found += result.alerts.map { (source.agent,$0) }
        }
        if marks != local.limitMarks ?? [:] {local.limitMarks = marks;local.save()}
        for (agent,alert) in found {
            card(alert.title,alert.detail,expand:false)
            banner = Banner(agent:agent,title:alert.title,detail:alert.detail,until:now.addingTimeInterval(8))
        }
        if !found.isEmpty {
            if sounds {NSSound(named:"Glass")?.play()}
            flash()
        }
        scheduleLimitCheck(marks,now:now)
    }

    /// One timer for the next reset that the user was warned about.
    private func scheduleLimitCheck(_ marks: [String:LimitMark],now: Date) {
        limitTimer?.invalidate()
        limitTimer = nil
        guard !quitting,let next = marks.values.compactMap(\.reset).filter({ $0 > now }).min() else {return}
        let timer = Timer(timeInterval:next.timeIntervalSince(now)+15,repeats:false) { [weak self] _ in
            self?.checkLimits()
            if self?.trackPlans == true {self?.refreshPlans(olderThan:5)}
        }
        timer.tolerance = 5
        RunLoop.main.add(timer,forMode:.common)
        limitTimer = timer
    }

    /// Spends one free Codex reset. The view asks first, because it can't be undone.
    func redeemReset() {
        guard let binary = providerPaths[.codex],!redeeming else {return}
        redeeming = true
        redeemMessage = ""
        // The same key on a retry makes sure one press never spends two resets.
        let key = UserDefaults.standard.string(forKey:"resetAttempt") ?? UUID().uuidString
        UserDefaults.standard.set(key,forKey:"resetAttempt")
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = PlanReader.redeem(binary:binary,key:key)
            DispatchQueue.main.async {
                guard let self else {return}
                self.redeeming = false
                if case .success(let outcome) = result {
                    UserDefaults.standard.removeObject(forKey:"resetAttempt")
                    if outcome == .reset || outcome == .alreadyRedeemed {self.resetSpent()}
                    self.redeemMessage = outcome.message
                } else if case .failure(let failure) = result {
                    self.redeemMessage = failure.message+" Trying again won’t use a second reset."
                }
                self.refreshPlans()
            }
        }
    }

    /// Sessions waiting for this limit can go on now.
    func resetSpent(now: Date = .now) {
        local.limitMarks = local.limitMarks?.filter { !$0.key.hasPrefix(Agent.codex.cli+"|") }
        local.plans?[Agent.codex.cli] = nil
        for index in local.queue.indices where local.queue[index].resume == true && local.queue[index].session.agent == .codex && !local.queue[index].held {
            local.queue[index].at = now.addingTimeInterval(20)
        }
        local.save()
        scheduleQueueCheck()
    }
}

extension PlanReader {
    enum Redemption: String {
        case reset, nothingToReset, noCredit, alreadyRedeemed
        var message: String {
            switch self {
            case .reset: return "Codex reset your limits."
            case .nothingToReset: return "Codex says no limit can be reset right now. Your free reset was not used."
            case .noCredit: return "Codex says there is no free reset left."
            case .alreadyRedeemed: return "This reset was already used."
            }
        }
    }

    static func redeem(binary: String,key: String,seconds: Double = 30) -> Result<Redemption,PlanFailure> {
        let messages: [JSON] = [["id":1,"method":"initialize","params":["clientInfo":["name":"perch","title":"Perch","version":appVersion]] as JSON],
                                ["method":"initialized"],
                                ["id":2,"method":"account/rateLimitResetCredit/consume","params":["idempotencyKey":key]]]
        return exchange(.codex,binary:binary,messages:messages,seconds:seconds).flatMap { answer in
            if let outcome = Redemption(rawValue:answer.obj("result").str("outcome")) {return .success(outcome)}
            let reason = answer.obj("error").str("message")
            return .failure(PlanFailure(message:reason.isEmpty ? "Codex did not confirm the reset.":"Codex answered: "+String(reason.prefix(120))))
        }
    }
}
