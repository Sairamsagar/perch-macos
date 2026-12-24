import SwiftUI

/// One thing the user could do now. The order of the kinds is the order in
/// which they block work: an agent that waits comes before one that finished.
struct NextStep: Identifiable, Equatable {
    enum Kind: Int { case review, failed, stopped, paused, reply, limit, setup }
    enum Target: Equatable {
        case request(UUID), session(String), resume(String), turn(UUID), usage, providers
    }
    let kind: Kind
    let target: Target
    let agent: Agent?
    let title: String
    let detail: String
    let action: String
    var time: Date?

    var id: String { "\(kind.rawValue)-\(target)-\(agent?.cli ?? "")" }
    /// Finished and failed sessions can be cleared without opening them.
    var clearable: Bool { kind == .reply || kind == .failed || kind == .stopped }
}

struct NextSteps {
    static let window: TimeInterval = 12*3600
    static let nearLimit = 85.0
    private(set) var steps = [NextStep]()
    private(set) var working = [Session]()
    private(set) var scheduled = [Turn]()
    private(set) var finishedToday = 0
    /// The plan window closest to running out, across reporting agents.
    private(set) var tightest: (agent: Agent, limit: Limit)?

    /// Work that stays stuck until the user acts.
    var waiting: [NextStep] { steps.filter { $0.kind.rawValue < NextStep.Kind.reply.rawValue } }

    init(store: Store, now: Date = .now) {
        let blocked = Set(store.requests.map(\.sessionID))
        for request in store.requests {
            steps.append(NextStep(kind:.review,target:.request(request.id),agent:request.agent,
                title:request.questions.isEmpty ? "Review a request":"Answer a question",
                detail:Self.line(Self.project(request.folder),request.name),action:"Review"))
        }
        let held = store.local.queue.filter(\.held)
        for turn in held {
            // Name the chat. Several can share a project, and Quindeo's own message says the same in each.
            let name = store.chatName(turn.session)
            steps.append(NextStep(kind:.paused,target:.turn(turn.id),agent:turn.session.agent,
                title:turn.automatic ? "Continue "+(name.isEmpty ? turn.session.project:"“\(name)”"):"Send or drop your paused message",
                detail:turn.automatic ? Self.line(turn.session.project,"Stopped at a plan limit",turn.at.map { $0 > now ? "resets "+PlanReader.moment($0,now:now):"it has reset" } ?? ""):Self.line(turn.session.project,"“"+turn.text+"”",name.isEmpty ? "":"for “\(name)”"),action:"Review"))
        }
        let paused = Set(held.map(\.session.id))
        let day = Calendar.current.startOfDay(for:now), archived = store.archivedIDs(at:now)
        for session in store.sessions {
            // A subagent reports to its parent, which is still working.
            guard session.parent.isEmpty else {continue}
            if session.status == .working {
                if !blocked.contains(session.id) {working.append(session)}
                continue
            }
            // A finished test or throwaway stays in Sessions. Anything that failed still shows here.
            let throwaway = Cleanup.temporary(session.folder)
            if session.phase == .finished && !throwaway && session.time >= day {finishedToday += 1}
            let reminded = store.notes(session).reminder
            guard reminded || now.timeIntervalSince(session.time) < Self.window, !archived.contains(session.id), !paused.contains(session.id),
                  !blocked.contains(session.id), !store.reviewed(session) else {continue}
            if store.stoppedAtLimit(session,now:now) {
                let opens = store.opens(session,now:now)
                steps.append(NextStep(kind:.stopped,target:.resume(session.id),agent:session.agent,title:"Continue \(session.project)",
                    detail:opens.map { "Stopped at a plan limit · resets "+PlanReader.moment($0,now:now) } ?? "Stopped at a plan limit that has reset",
                    action:opens == nil ? "Continue now":"Continue at reset",time:session.time))
            } else if store.checkRuns[session.id]?.state == .running {
                continue
            } else if session.phase == .finished,let run = store.checkRuns[session.id],run.state == .failed {
                steps.append(NextStep(kind:.failed,target:.session(session.id),agent:session.agent,
                    title:"Look at a failed check in \(session.project)",detail:Self.line(run.command,session.summary),action:"Open",time:session.time))
            } else if session.phase == .failed {
                steps.append(NextStep(kind:.failed,target:.session(session.id),agent:session.agent,
                    title:"Check a failed run",detail:Self.line(session.project,session.summary),action:"Open",time:session.time))
            } else if session.phase == .finished && (!throwaway || reminded) {
                steps.append(NextStep(kind:.reply,target:.session(session.id),agent:session.agent,
                    title:"Read the reply in \(session.project)",detail:Self.line(session.summary),action:"Open",time:session.time))
            }
        }
        // Session logs report limits too, so the CLI need not be installed.
        let sources = Account.agents.flatMap { agent in [PlanSource(agent:agent)]+store.accounts(agent).map { PlanSource(agent:agent,account:$0) } }
        for source in sources {
            let agent = source.agent
            guard let report = store.liveLimits(agent,source.account),let limit = report.limits.filter({ $0.reset > now }).max(by:{ $0.used < $1.used }) else {continue}
            if tightest.map({ limit.used > $0.limit.used }) ?? true {tightest = (agent,limit)}
            guard limit.used >= Self.nearLimit else {continue}
            steps.append(NextStep(kind:.limit,target:.usage,agent:agent,
                title:"\(source.account == nil ? agent.rawValue:source.fullTitle) is at \(Int(limit.used))% of its \(limit.label.lowercased()) limit",
                detail:"Resets "+limit.reset.formatted(date:.abbreviated,time:.shortened),action:"Usage"))
        }
        if store.installed.isEmpty {
            steps.append(NextStep(kind:.setup,target:.providers,agent:nil,title:"Set up a provider",
                detail:"Install a coding agent to start a chat or follow its sessions.",action:"Choose"))
        }
        scheduled = store.local.queue.filter { !$0.held && $0.at != nil }.sorted { $0.at! < $1.at! }
        steps.sort {
            if $0.kind != $1.kind {return $0.kind.rawValue < $1.kind.rawValue}
            return ($0.time ?? .distantPast) > ($1.time ?? .distantPast)
        }
    }

    private static func project(_ folder: String) -> String {
        folder.isEmpty ? "":URL(fileURLWithPath:folder).lastPathComponent
    }
    private static func line(_ parts: String...) -> String {
        parts.map { $0.split(whereSeparator:\.isNewline).joined(separator:" ").trimmingCharacters(in:.whitespaces) }
            .filter { !$0.isEmpty }.joined(separator:" · ")
    }
}

extension Store {
    /// A later reply in the same session makes it unread again.
    func reviewed(_ session: Session) -> Bool {
        guard let date = local.reviewed?[session.id] else {return false}
        return session.time.timeIntervalSince(date) < 1
    }

    func markReviewed(_ sessions: [Session]) {
        guard !sessions.isEmpty else {return}
        let cutoff = Date(timeIntervalSinceNow:-2*NextSteps.window)
        // Older entries can no longer appear in Next.
        var seen = (local.reviewed ?? [:]).filter { $0.value > cutoff }
        for session in sessions {seen[session.id] = max(session.time,seen[session.id] ?? .distantPast)}
        var cleared = false
        for session in sessions where notes(session).reminder {
            var entry = notes(session)
            entry.reminder = false
            local.sessionNotes?[session.id] = entry.empty ? nil:entry
            cleared = true
        }
        guard cleared || seen != local.reviewed else {return}
        local.reviewed = seen
        local.save()
    }

    func clear(_ steps: [NextStep]) {
        let ids = Set(steps.compactMap { step -> String? in
            guard step.clearable else {return nil}
            switch step.target {
            case .session(let id),.resume(let id): return id
            default: return nil
            }
        })
        markReviewed(sessions.filter { ids.contains($0.id) })
    }

    func open(_ step: NextStep) {
        switch step.target {
        case .request(let id):
            guard let index = requests.firstIndex(where:{ $0.id == id }) else {return}
            // The review shows the first request, so bring the chosen one forward.
            requests.insert(requests.remove(at:index),at:0)
            screen = .approval
        case .session(let id):
            selected = id
            screen = .detail
            notice = ""
        case .resume(let id):
            if let session = sessions.first(where:{ $0.id == id }) {continueAfterReset(session)}
        case .turn(let id):
            guard let turn = local.queue.first(where:{ $0.id == id }) else {return}
            review(turn)
        case .usage: navigate(.usage)
        case .providers: navigate(.providers)
        }
    }

    /// Return a paused message to the editor. Sending stays the user's step.
    func review(_ turn: Turn) {
        // One whose project moved may not take messages any more.
        if sessions.contains(where:{ $0.id == turn.session.id && ($0.resumable || movedFrom[$0.id] == nil) }) {
            selected = turn.session.id
            screen = .detail
        } else {
            // The session can't take it. Keep the text in a new chat for that project.
            startNew(turn.session.agent)
            if let remote = Remote.split(turn.session.folder) {
                if machines.contains(where:{ $0.host == remote.host }) {choose(machine:remote.host);agent = turn.session.agent;remoteFolder = remote.path}
            } else {folder = turn.session.folder}
        }
        // The session may already hold a draft. Two images can't share one message, so leave the paused one in place.
        if let image = turn.image,let attachment,image != attachment {
            notice = "Send or clear the draft here first. The paused message is still in Inbox.";return
        }
        if draft != turn.text {insert(turn.text)}
        attachment = turn.image ?? attachment
        local.queue.removeAll { $0.id == turn.id }
        local.save()
    }
}

struct NextView: View {
    let store: Store
    @Environment(\.activityClock) private var clock
    private static let shown = 8

    var body: some View {
        let next = NextSteps(store:store,now:max(.now,clock?.ageReference ?? .distantPast))
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                glance(next)
                if let first = next.steps.first {
                    LeadStep(store:store,step:first)
                    let rest = next.steps.dropFirst()
                    if !rest.isEmpty {
                        HStack {
                            Caption("Then")
                            Spacer()
                            if next.steps.contains(where:\.clearable) {
                                Button("Clear replies") {store.clear(next.steps)}
                                    .buttonStyle(.plain).font(.system(size:11.5,weight:.medium)).foregroundStyle(muted)
                                    .help("Mark every finished session as read")
                            }
                        }
                        VStack(spacing:6) {
                            ForEach(rest.prefix(Self.shown)) { StepRow(store:store,step:$0) }
                        }
                        if rest.count > Self.shown {
                            Button("\(rest.count-Self.shown) more in Sessions") {store.navigate(.sessions)}
                                .buttonStyle(.plain).font(.caption).foregroundStyle(muted)
                        }
                    }
                } else {
                    clear(next)
                }
                if !next.working.isEmpty {
                    Caption("Working now")
                    VStack(spacing:6) {
                        ForEach(next.working.prefix(4)) { WorkingRow(store:store,session:$0) }
                    }
                }
                if !next.scheduled.isEmpty {
                    Caption("Scheduled")
                    ForEach(next.scheduled) { turn in
                        HStack(spacing:8) {
                            Image(systemName:"clock").foregroundStyle(muted)
                            Text(turn.session.project).fontWeight(.medium).lineLimit(1)
                            Spacer()
                            Text((turn.at ?? .now).formatted(date:.abbreviated,time:.shortened)).foregroundStyle(muted)
                        }.font(.system(size:12)).padding(.horizontal,4)
                    }
                }
            }.padding(.trailing,4)
        }
    }

    private func glance(_ next: NextSteps) -> some View {
        HStack(spacing:7) {
            Stat(value:"\(next.waiting.count)",label:"Need you",tint:next.waiting.isEmpty ? .white:amber) {
                if let step = next.waiting.first {store.open(step)}
            }
            Stat(value:"\(next.working.count)",label:"Working",tint:next.working.isEmpty ? .white:mint) {store.navigate(.sessions)}
            Stat(value:"\(next.finishedToday)",label:"Done today",tint:.white) {store.navigate(.sessions)}
            Stat(value:"Recap",label:"Your day",tint:.white) {store.screen = .recap}
            if let tight = next.tightest {
                Stat(value:"\(max(0,100-Int(tight.limit.used)))%",label:"\(tight.agent.short) left",
                     tint:tight.limit.used >= NextSteps.nearLimit ? amber:.white) {store.navigate(.usage)}
            }
        }
    }

    private func clear(_ next: NextSteps) -> some View {
        VStack(alignment:.leading,spacing:10) {
            Text(store.reading ? "Reading your sessions…":next.working.isEmpty ? "You’re caught up":"Nothing needs you yet").font(.system(size:16,weight:.semibold))
            Text(next.working.isEmpty ? "Start a chat, or run an agent in your terminal and it will show up here." :
                    "Your agents are still working. A finished reply or a request will appear here.")
                .font(.system(size:12.5)).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            Button("New chat") {store.startNew()}.buttonStyle(Press(primary:next.working.isEmpty))
        }.frame(maxWidth:.infinity,alignment:.leading).padding(14).surface()
    }
}

private struct Stat: View {
    let value: String
    let label: String
    let tint: Color
    let action: ()->Void
    @LocalState private var hover = false
    var body: some View {
        Button(action:action) {
            VStack(alignment:.leading,spacing:1) {
                Text(value).font(.system(size:17,weight:.semibold)).monospacedDigit().foregroundStyle(tint)
                Text(label).font(.system(size:11)).foregroundStyle(muted)
            }.lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.vertical,8)
                .surface(11,hover:hover).contentShape(Rectangle())
        }.buttonStyle(TilePress()).onHover { hover = $0 }
            .accessibilityLabel("\(label), \(value)")
    }
}

/// The single most useful step gets the only primary button on the page.
private struct LeadStep: View {
    let store: Store
    let step: NextStep
    var body: some View {
        let accent = step.kind == .reply || step.kind == .setup ? mint:amber
        HStack(spacing:12) {
            StepIcon(step:step,size:38)
            VStack(alignment:.leading,spacing:4) {
                Text("Next").font(.system(size:11,weight:.semibold)).foregroundStyle(accent)
                Text(step.title).font(.system(size:15,weight:.semibold)).tracking(-0.2).lineLimit(2)
                if !step.detail.isEmpty {
                    Text(step.detail).font(.system(size:12)).foregroundStyle(Color(white:0.75)).lineLimit(2)
                }
            }
            Spacer(minLength:4)
            VStack(alignment:.trailing,spacing:6) {
                Button(step.action) {store.open(step)}.buttonStyle(Press(primary:true))
                if step.clearable {
                    Button("Mark read") {store.clear([step])}.buttonStyle(.plain)
                        .font(.system(size:11.5,weight:.medium)).foregroundStyle(muted)
                }
            }
        }.padding(14)
            .background(accent.opacity(0.075),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(accent.opacity(0.22),lineWidth:0.8))
            .accessibilityElement(children:.contain)
    }
}

private struct StepIcon: View {
    let step: NextStep
    var size: CGFloat = 28
    var body: some View {
        if let agent = step.agent {AgentIcon(agent:agent,size:size)}
        else {Image(systemName:"square.grid.2x2").foregroundStyle(mint).frame(width:size,height:size)}
    }
}

private struct StepRow: View {
    let store: Store
    let step: NextStep
    @LocalState private var hover = false
    var body: some View {
        HStack(spacing:4) {
            Button {store.open(step)} label: {
                HStack(spacing:10) {
                    StepIcon(step:step)
                    VStack(alignment:.leading,spacing:2) {
                        Text(step.title).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                        if !step.detail.isEmpty {Text(step.detail).font(.system(size:11.5)).foregroundStyle(muted).lineLimit(1)}
                    }
                    Spacer(minLength:4)
                    if let time = step.time {ActivityAge(date:time).font(.caption).foregroundStyle(muted).lineLimit(1)}
                    else if step.kind.rawValue < NextStep.Kind.reply.rawValue {Dot(color:amber)}
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if step.clearable {Glyph("checkmark","Mark read") {store.clear([step])}}
        }.padding(.horizontal,9).padding(.vertical,7).surface(11,hover:hover).onHover { hover = $0 }
    }
}

private struct WorkingRow: View {
    let store: Store
    let session: Session
    @LocalState private var hover = false
    var body: some View {
        HStack(spacing:4) {
        Button {store.selected = session.id;store.screen = .detail;store.notice = ""} label: {
            HStack(spacing:10) {
                AgentIcon(agent:session.agent,size:28)
                Text(session.project).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                Text(session.activity).font(.system(size:11.5)).foregroundStyle(muted).lineLimit(1)
                Spacer(minLength:4)
                Dot()
                Text(session.duration).font(.caption).monospacedDigit().foregroundStyle(muted)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        Glyph("macwindow","Go to the window running this session") {store.jump(session)}
        }.padding(.leading,9).padding(.trailing,5).padding(.vertical,7).surface(11,hover:hover).onHover { hover = $0 }
    }
}
