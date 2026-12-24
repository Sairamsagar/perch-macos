import AppKit
import SwiftUI

/// How long an automatically opened completion stays on screen.
enum CompletionDuration: Int, CaseIterable {
    case seven = 7, fifteen = 15, thirty = 30, sixty = 60, untilDismissed = 0

    var label: String { self == .untilDismissed ? "Until dismissed":"\(rawValue) seconds" }

    /// A new completion can extend an existing countdown, but must never
    /// start one in a panel the user opened or has begun interacting with.
    func delay(manual: Bool, awaitingReply: Bool, alreadyOpen: Bool, timerPending: Bool) -> TimeInterval? {
        guard !manual,!awaitingReply,!alreadyOpen || timerPending,self != .untilDismissed else {return nil}
        return TimeInterval(rawValue)
    }
}

extension Request {
    /// A plan waits for an answer like a question does. The rest are approvals.
    var isQuestion: Bool { !questions.isEmpty || !plan.isEmpty }
}

extension Store {
    /// Whether this request may open the panel by itself.
    func expands(for request: Request) -> Bool { request.isQuestion ? expandForQuestions:expandForApprovals }
    /// A request the user chose to be quiet about must not keep an opened panel on screen.
    var requestHoldsPanel: Bool { requests.contains(where:expands) }
    /// A request that waited quietly comes first once the user opens the panel.
    func raiseRequest() {
        guard requests.contains(where:{ !expands(for:$0) }),screen != .composer,screen != .detail || draft.isEmpty else {return}
        screen = .approval
    }
}

/// Moments that can have a sound of their own.
enum AlertKind: String, CaseIterable, Identifiable {
    case needsYou, finished, failed, limit
    var id: String { rawValue }
    var title: String {
        switch self {
        case .needsYou: return "An agent needs you"
        case .finished: return "An agent finishes"
        case .failed: return "An agent fails"
        case .limit: return "A plan limit is close"
        }
    }
    static let names = ["Basso","Blow","Bottle","Frog","Funk","Glass","Hero","Morse","Ping","Pop","Purr","Sosumi","Submarine","Tink"]

    /// Earlier versions had one switch, for two of these.
    static func saved() -> [AlertKind:String] {
        if let saved = UserDefaults.standard.dictionary(forKey:"alertSounds") as? [String:String] {
            return saved.reduce(into:[:]) { if let kind = AlertKind(rawValue:$1.key),names.contains($1.value) {$0[kind] = $1.value} }
        }
        return UserDefaults.standard.bool(forKey:"attentionSound") ? [.needsYou:"Glass",.limit:"Glass"]:[:]
    }
}

extension AgentWindow {
    /// Whether the app in front shows this session. A terminal with several tabs could be
    /// showing another one, and asking it needs a permission, so that counts as no.
    static func inFront(_ session: Session,app: String?,base: String = home) -> Bool {
        guard let app else {return false}
        var tabbed = false, found = false
        for pid in processes(session,base:base) {
            guard let process = RunningProcess(pid),let host = host(of:process) else {continue}
            guard host.bundle == app else {return false}
            found = true
            if process.tty != nil {tabbed = true}
        }
        guard found,tabbed else {return found}
        var tabs = Set<String>()
        for pid in RunningProcess.all() {
            guard let process = RunningProcess(pid),let tty = process.tty,!tabs.contains(tty) else {continue}
            if host(of:process)?.bundle == app {tabs.insert(tty)}
        }
        return tabs.count == 1
    }
}

extension Store {
    func play(_ kind: AlertKind) {
        guard let name = sounds[kind] else {return}
        NSSound(named:NSSound.Name(name))?.play()
        #if QUINDEO_TEST
        played.append(kind)
        #endif
    }
    /// Answers on the main thread whether the user already has this session in front of them.
    func looking(_ session: Session,_ then: @escaping (Bool)->Void) {
        guard quietWhenLooking,!session.id.isEmpty,session.host == nil else {return then(false)}
        if runs.values.contains(where:{ $0.session.id == session.id }) || owned.values.contains(where:{ $0.id == session.id }) || local.chats.contains(where:{ $0.id == session.id }) {
            if panelOpen(),screen == .detail,selected == session.id {return then(true)}
        }
        guard !sounds.isEmpty || alerts,let app = frontApp() else {return then(false)}
        DispatchQueue.global(qos:.userInitiated).async {
            let seen = AgentWindow.inFront(session,app:app)
            DispatchQueue.main.async {then(seen)}
        }
    }
    /// A sound, and a second one shortly before a question runs out of time.
    func call(for request: Request) {
        let session = sessions.first { $0.id == request.sessionID } ?? Session(id:request.sessionID,agent:request.agent,folder:request.folder)
        looking(session) { [weak self] seen in if !seen {self?.play(.needsYou)} }
        guard let expires = request.expires else {return}
        let id = request.id
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0,expires.timeIntervalSinceNow-Request.lastCall)) { [weak self] in
            guard let self,self.requests.contains(where:{ $0.id == id }) else {return}
            self.play(.needsYou)
            if self.expands(for:request) {self.show(false)}
        }
    }
}

struct SoundSettings: View {
    @Bindable var store: Store
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Sounds").fontWeight(.medium)
            ForEach(AlertKind.allCases) { kind in
                HStack {
                    Text(kind.title)
                    Spacer()
                    Menu {
                        Button("None") {store.sounds[kind] = nil}
                        Divider()
                        ForEach(AlertKind.names,id:\.self) { name in Button(name) {store.sounds[kind] = name;store.play(kind)} }
                    } label:{
                        HStack(spacing:6) {
                            Text(store.sounds[kind] ?? "None")
                            Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                        }.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Sound when "+kind.title.lowercased())
                }
            }
            HStack {
                Text("Stay quiet when you’re already looking at that agent")
                Spacer()
                Toggle("Stay quiet when you’re already looking at that agent",isOn:$store.quietWhenLooking).labelsHidden()
            }
            Text("A question from Terminal waits two minutes. Quindeo counts down and plays its sound again for the last 30 seconds.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
        }
    }
}

/// How long the agent still waits for an answer here.
struct Countdown: View {
    let until: Date
    var body: some View {
        TimelineView(.periodic(from:.now,by:1)) { time in
            let left = max(0,Int(until.timeIntervalSince(time.date).rounded(.up)))
            Text("Answer within \(left/60):\(String(format:"%02d",left%60))").monospacedDigit().foregroundStyle(left <= Int(Request.lastCall) ? danger:amber).bold()
                .help("After that the agent asks in its own window")
        }
    }
}
