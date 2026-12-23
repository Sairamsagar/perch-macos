import SwiftUI

/// What one session used in one hour.
struct HourUse: Equatable {
    var hour: Date
    var session: String
    var folder: String
    var model: String
    var helper: Bool
    var cost: Cost
}

/// One session's part of a plan limit. Providers don't publish how tokens become
/// percentages, so the parts follow what the tokens would cost through the API.
struct LimitCause: Identifiable, Equatable {
    var id: String
    var folder: String
    var models = [String]()
    var tokens = 0
    /// Part of everything found, from 0 to 1.
    var share = 0.0
    /// The part of this session that its helper agents used, from 0 to 1.
    var helpers = 0.0

    static func from(_ rows: [HourUse]) -> [LimitCause] {
        let priced = rows.reduce(0) { $0+$1.cost.estimate } > 0
        func weight(_ row: HourUse) -> Double { priced ? row.cost.estimate:Double(row.cost.usage.fresh) }
        let all = rows.reduce(0) { $0+weight($1) }
        guard all > 0 else {return []}
        return Dictionary(grouping:rows,by:\.session).map { id,rows in
            let own = rows.reduce(0) { $0+weight($1) }
            let models = Dictionary(grouping:rows,by:\.model).mapValues { $0.reduce(0) { $0+weight($1) } }.filter { !$0.key.isEmpty }
            return LimitCause(id:id,folder:rows.first { !$0.helper }?.folder ?? rows[0].folder,
                models:models.sorted { ($0.value,$1.key) > ($1.value,$0.key) }.map(\.key),tokens:rows.reduce(0) { $0+$1.cost.usage.fresh },
                share:own/all,helpers:own > 0 ? rows.filter(\.helper).reduce(0) { $0+weight($1) }/own:0)
        }.filter { $0.share > 0 }.sorted { ($0.share,$1.id) > ($1.share,$0.id) }
    }
}

/// A limit that rose quickly between two answers.
struct LimitJump: Equatable {
    var label: String
    var points: Int
    var since: Date

    /// A short window moves faster than a week, so it has to rise more to stand out.
    static func find(_ report: PlanReport,_ samples: [PlanSample],now: Date = .now) -> LimitJump? {
        report.windows.compactMap { window -> LimitJump? in
            guard let used = window.used,window.minutes > 0,let last = samples.last(where:{ $0.agent == report.agent.cli && $0.label == window.label }),
                  now.timeIntervalSince(last.time) < 2400,now.timeIntervalSince(last.time) > 0,
                  abs((window.reset ?? now).timeIntervalSince(last.reset ?? now)) < 3600 else {return nil}
            let rise = used-last.used
            return rise >= (window.minutes >= 1440 ? 8:15) ? LimitJump(label:window.label,points:Int(rise.rounded()),since:last.time):nil
        }.max { $0.points < $1.points }
    }
}

extension History {
    /// Use by hour since a time, for one account. Call after `poll`, on the same queue.
    func hours(since: Date,agent: Agent,account: String?) -> [HourUse] {
        _ = usage(since:min(since,.now.addingTimeInterval(-86400)))
        var utc = Calendar(identifier:.gregorian);utc.timeZone = TimeZone(identifier:"UTC")!
        var known = [String:Date?](), seen = Set<String>(), rows = [HourUse]()
        func time(_ hour: String) -> Date? {
            if let time = known[hour] {return time}
            let parts = hour.split(whereSeparator:{ "-T".contains($0) }).compactMap { Int($0) }
            let time = parts.count == 4 ? utc.date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2],hour:parts[3])):nil
            known[hour] = time
            return time
        }
        func add(_ hour: String,_ model: String,_ cost: Cost,_ session: Session,_ helper: Bool) {
            // An hour that had begun already counts in full, because logs are kept by the hour.
            guard let time = time(hour),time.addingTimeInterval(3600) > since else {return}
            rows.append(HourUse(hour:time,session:session.id,folder:session.folder,model:model,helper:helper,cost:cost))
        }
        for (transcript,helper) in logs(agent,account) {
            for (hour,models) in transcript.hours { for (model,cost) in models {add(hour,model,cost,transcript.session,helper)} }
            for (id,message) in transcript.usage where seen.insert(id).inserted {add(message.hour,message.model,message.cost,transcript.session,helper)}
        }
        return rows
    }
}

/// A limit whose causes are shown.
struct CauseQuestion: Equatable {
    var source: PlanSource
    var window: PlanWindow
    var start: Date { (window.reset ?? .now).addingTimeInterval(-Double(window.minutes)*60) }
}

extension Store {
    /// The limits that a session log can explain, tightest first.
    var causeQuestions: [CauseQuestion] {
        planSources.filter { Account.agents.contains($0.agent) }.flatMap { source in
            (plan(source.agent,source.account)?.windows ?? []).filter { $0.minutes > 0 && ($0.used ?? 0) > 0 && ($0.reset ?? .distantPast) > .now }.map { CauseQuestion(source:source,window:$0) }
        }.sorted { ($0.window.used ?? 0) > ($1.window.used ?? 0) }
    }
    func findCauses(_ agent: Agent,_ account: Account?,since: Date,_ done: @escaping ([LimitCause])->Void) {
        #if QUINDEO_PREVIEW
        return done([LimitCause(id:sessions[1].id,folder:sessions[1].folder,models:["claude-opus-5-6","claude-haiku-5-5"],tokens:2_100_000,share:0.62,helpers:0.4),
                     LimitCause(id:sessions[0].id,folder:sessions[0].folder,models:["gpt-6.2-sol"],tokens:800_000,share:0.3),LimitCause(id:"x",folder:"/Projects/Harbor",share:0.08)])
        #else
        guard watch else {return done([])}
        queue.async { [self] in
            let rows = history.hours(since:since,agent:agent,account:account?.folder)
            DispatchQueue.main.async {done(LimitCause.from(rows))}
        }
        #endif
    }
    func title(_ cause: LimitCause) -> String {
        let session = sessions.first { $0.id == cause.id }
        let title = session?.title.split(whereSeparator:\.isNewline).first.map(String.init) ?? ""
        return title.isEmpty ? URL(fileURLWithPath:cause.folder).lastPathComponent:title
    }
    /// Warns once when a limit rises much faster than usual, and names what ran.
    func checkJump(_ report: PlanReport,now: Date = .now) {
        guard limitAlerts,let jump = LimitJump.find(report,planSamples,now:now) else {return}
        let name = report.agent.short, minutes = max(1,Int(now.timeIntervalSince(jump.since)/60))
        findCauses(report.agent,nil,since:jump.since) { [weak self] causes in
            guard let self,!self.quitting else {return}
            let title = "\(name) \(jump.label.lowercased()) limit rose \(jump.points)% in \(minutes) min"
            let detail = causes.first.map { "Mostly “"+self.title($0).prefix(80)+"”"+($0.helpers >= 0.3 ? ", much of it helper agents.":".") } ?? "Nothing on this Mac explains it. It may be another device or the web."
            self.card(title,detail,id:causes.first?.id ?? "",expand:false)
            self.banner = Banner(agent:report.agent,title:title,detail:detail,until:Date(timeIntervalSinceNow:8))
            self.play(.limit)
            self.flash()
        }
    }

    /// What `quindeo usage` prints in Terminal.
    func usageReport(_ done: @escaping (String)->Void) {
        var lines = [String]()
        for source in planSources {
            for window in plan(source.agent,source.account)?.windows ?? [] {
                guard let used = window.used else {continue}
                lines.append("\(source.fullTitle), \(window.label.lowercased()): \(Int(used))% used"+(window.reset.map { ", resets "+PlanReader.moment($0) } ?? ""))
            }
        }
        if lines.isEmpty {lines = ["No plan limits are known yet. Open Usage in Quindeo and check once."]}
        guard let first = causeQuestions.first else {return done(lines.joined(separator:"\n"))}
        findCauses(first.source.agent,first.source.account,since:first.start) { [weak self] causes in
            guard let self,!causes.isEmpty else {return done(lines.joined(separator:"\n"))}
            lines += ["","Used the most of \(first.source.fullTitle), \(first.window.label.lowercased()) (estimate):"]
            lines += causes.prefix(8).map { cause in
                String(format:"%4d%%  ",Int((cause.share*100).rounded()))+self.title(cause).prefix(60)+"  ("+URL(fileURLWithPath:cause.folder).lastPathComponent+(cause.models.first.map { ", "+$0 } ?? "")+")"
            }
            done(lines.joined(separator:"\n"))
        }
    }
}

struct LimitCausesView: View {
    let store: Store
    @LocalState private var chosen = ""
    @LocalState private var causes: [LimitCause]?
    @LocalState private var asked = ""
    private func key(_ question: CauseQuestion) -> String { question.source.key+"|"+question.window.label }
    private func name(_ question: CauseQuestion) -> String { "\(question.source.fullTitle), \(question.window.label.lowercased())" }
    var body: some View {
        let questions = store.causeQuestions
        if let question = questions.first(where:{ key($0) == chosen }) ?? questions.first {
            let used = question.window.used ?? 0
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Text("What used it").font(.system(size:13,weight:.semibold))
                    Spacer()
                    Menu {
                        ForEach(questions.indices,id:\.self) { index in Button(name(questions[index])+" · \(Int(questions[index].window.used ?? 0))%") {chosen = key(questions[index])} }
                    } label:{
                        HStack(spacing:5) {Text(name(question).shortened(34)+" · \(Int(used))%").lineLimit(1);Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)}.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Limit")
                }
                if let causes {
                    ForEach(causes.prefix(6)) { cause in
                        Button {
                            if store.sessions.contains(where:{ $0.id == cause.id }) {store.selected = cause.id;store.screen = .detail;store.notice = ""}
                        } label:{
                            VStack(alignment:.leading,spacing:4) {
                                HStack(spacing:8) {
                                    Text(verbatim:store.title(cause)).fontWeight(.medium).lineLimit(1)
                                    Spacer(minLength:4)
                                    Text("about \((cause.share*used).formatted(.number.precision(.fractionLength(cause.share*used < 1 ? 1:0))))%").monospacedDigit()
                                }
                                GeometryReader { geo in
                                    Capsule().fill(.white.opacity(0.1)).overlay(alignment:.leading) {Capsule().fill(mint).frame(width:max(4,geo.size.width*cause.share))}
                                }.frame(height:4)
                                Text(verbatim:([URL(fileURLWithPath:cause.folder).lastPathComponent]+cause.models.prefix(2)+(cause.helpers >= 0.05 ? ["\(Int((cause.helpers*100).rounded()))% by helper agents"]:[])).joined(separator:"  ·  "))
                                    .font(.caption).foregroundStyle(muted).lineLimit(1)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Open this session")
                    }
                    if causes.isEmpty {Text("No session on this Mac used this limit since it began. It may be another device or the web.").foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)}
                    if causes.count > 6 {Text("and \(causes.count-6) more").font(.caption).foregroundStyle(muted)}
                    Text("An estimate from what the tokens would cost, because providers don’t publish how tokens become percentages. Use on other devices and the web counts too and isn’t listed.")
                        .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                } else {ProgressView().controlSize(.small)}
            }.font(.system(size:12)).padding(12).surface(13)
                .task(id:key(question)+"\(Int(used))") {
                    let want = key(question)
                    if asked != want {causes = nil;asked = want}
                    store.findCauses(question.source.agent,question.source.account,since:question.start) { found in if asked == want {causes = found} }
                }
        }
    }
}
