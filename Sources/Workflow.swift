import SwiftUI

struct Card:Identifiable,Codable {
    var id = UUID()
    var title:String
    var message:String
    var time = Date()
    var session = ""
    var paths = [String]()
}
struct Turn:Identifiable,Codable {
    var id = UUID()
    var session:Session
    var text:String
    var image:URL?
    var at:Date?
    var held = false
    /// Waits for a plan limit to open again. Optional, so older queues decode.
    var resume: Bool?
    static let goOn = "Continue where you left off."
    /// Quindeo wrote this one, to go on after a limit. Words the user changed are theirs.
    var automatic: Bool { (resume == true || at != nil) && text == Self.goOn && image == nil }
    var editable: Bool { !held && at == nil && resume != true }
    func belongs(to other: Session) -> Bool {
        session.id == other.id && session.agent == other.agent && session.folder == other.folder
    }
    enum Action {case wait,hold,deliver}
    func action(_ s:Session,at now:Date) -> Action {
        if held || s.agent != session.agent || s.id != session.id || s.folder != session.folder {return .wait}
        if let target = at {
            if s.time > session.time || s.phase == .working || now.timeIntervalSince(target) > 1800 {return .hold}
            return now >= target ? .deliver:.wait
        }
        if s.phase == .stopped || s.phase == .failed {return .hold}
        return s.phase == .finished ? .deliver:.wait
    }
}
struct Rule:Identifiable,Codable {
    var id = UUID()
    var agent:Agent
    var folder:String
    var pattern:String
    static func suggested(_ r:Request) -> String? {
        guard [.codex,.claude].contains(r.agent),r.folder.hasPrefix("/"),r.folder != "/",
              !r.command.isEmpty,r.command.count < 240, simple(r.command) else { return nil }
        return r.command
    }
    static func simple(_ value:String)->Bool {
        value.range(of:"^[a-zA-Z0-9_./-]+(?: [a-zA-Z0-9_./:@=-]+)*$",options:.regularExpression) != nil && !value.contains("\n")
    }
    func matches(_ r:Request)->Bool {
        guard r.agent == agent,r.folder == folder,let command = Self.suggested(r) else {return false}
        if !pattern.hasSuffix(":*") { return pattern == command }
        let prefix = String(pattern.dropLast(2))
        return Self.simple(prefix) && prefix.contains(" ") && (command == prefix || command.hasPrefix(prefix+" "))
    }
}
struct LocalStateFile:Codable {
    var cards = [Card]()
    var queue = [Turn]()
    var rules = [Rule]()
    var chats = [Session]()
    var messages = [String:[String]]()
    var claudeUsage:Session?
    var keepImages = false
    /// Optional, so state files written before 2.0 still decode.
    var reviewed: [String:Date]?
    var plans: [String:PlanReport]?
    var limitMarks: [String:LimitMark]?
    var continued: [String:Date]?
    var workspaces: [Workspace]?
    /// Keyed by project folder.
    var checks: [String:ProjectCheck]?
    var pulls: [PullWatch]?
    /// The issue each session works on.
    var issues: [String:Issue]?
    var jobs: [Job]?
    var tasks: [BoardTask]?
    var budgets: [Budget]?
    var accounts: [Account]?
    /// The account folder for "agent|project". A missing one means the main account.
    var projectAccounts: [String:String]?
    var machines: [Machine]?
    /// The latest days each agent was used, to pick the ones in the strip.
    var agentDays: [String:[Int]]?
    /// Folders the user said an agent may start in.
    var trusted: [String]?
    var spaces: [Space]?
    /// Model and effort for each session, and the ones used last with each agent.
    var options: [String:ChatOptions]?
    var defaults: [String:ChatOptions]?
    /// The command that prepares a new copy of each project.
    var setups: [String:String]?
    var names: [String:String]?
    var pins: [String]?
    var sessionNotes: [String:SessionNotes]?
    var replyDrafts: [ReplyDraft]?
    var prompts: [SavedPrompt]?
    var contests: [Contest]?
    /// Sessions whose latest turn only planned.
    var planned: [String]?
    /// Sessions the user put away, or that went quiet. The value is when, so newer work brings one back.
    var archived: [String:Date]?
    /// Color names by project folder.
    var projectColors: [String:String]?
    /// Old project folder to new one, after the user moved it.
    var movedFolders: [String:String]?
    /// The same moves with what went along, to undo them.
    var folderMoves: [FolderMove]?
    /// What a reviewer should look for, by project folder.
    var reviewGuides: [String:String]?
    /// A command that prints the diff to show, by project folder.
    var diffCommands: [String:String]?
    var presets: [ModelPreset]?
    var forwards: [PortForward]?
    #if QUINDEO_TEST
    static var file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #else
    static var file:URL {URL(fileURLWithPath:Bridge.directory+"/activity.json")}
    #endif
    static func read() -> Self {
        guard let data = try? Data(contentsOf:file),var state = try? JSONDecoder().decode(Self.self,from:data) else {return Self()}
        // A relaunch may have missed a completion or a CLI-side continuation.
        for index in state.queue.indices { state.queue[index].held = true }
        return state
    }
    func save() {
        guard let bytes = try? JSONEncoder().encode(self) else {return}
        try? bytes.write(to:Self.file,options:.atomic)
        try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:Self.file.path)
    }
}
extension Store {
    var claudeLimits:Session? { liveLimits(.claude) }
    func card(_ title:String,_ message:String,id:String = "",paths:[String] = [],expand:Bool = true) {
        local.cards.insert(Card(title:title,message:message,session:id,paths:paths),at:0)
        local.save()
        if expand {reveal(id)}
    }
    private func reveal(_ id: String) {
        guard alerts else {return}
        if screen == .home && !pinned && !(page == .inbox && !queueDrafts.isEmpty) {page = id.isEmpty ? .inbox:.next}
        show(false)
    }
    /// A sound and the open panel, unless the user is already looking at that session.
    func announce(_ session: Session,_ kind: AlertKind?) {
        looking(session) { [weak self] seen in
            guard let self,!seen,!self.quitting else {return}
            if let kind {self.play(kind)}
            self.reveal(session.id)
        }
    }
    func finished(_ s:Session) {
        // The parent session is still working and reports the result itself.
        guard s.parent.isEmpty else {return}
        phone.finished(s)
        if s.limited == true {
            let opens = opens(s).map { "It can continue "+PlanReader.moment($0)+"." } ?? "It can continue now."
            card(s.project+" · Stopped at a plan limit",opens,id:s.id,expand:false)
            announce(s,.limit)
            return
        }
        if local.cards.first(where:{$0.session == s.id}).map({abs($0.time.timeIntervalSince(s.time))<5 && $0.message == s.last}) != true {
            card(s.project+" · "+s.phase.rawValue,s.last,id:s.id,expand:false)
            announce(s,s.phase == .failed ? .failed:s.phase == .finished ? .finished:nil)
        }
    }
    func keep(_ session:Session,log:Bool = true) {
        local.chats.removeAll{$0.id == session.id}
        local.chats.insert(session,at:0)
        if log { local.messages[session.id,default:[]] += [session.title,session.last] }
        local.save()
    }
    // Both the terminal hook and the background sender must wait. Otherwise
    // the next follow-up could overtake a message being corrected.
    func editingQueue(for session: Session) -> Bool {
        !queueDrafts.isEmpty && local.queue.contains { queueDrafts[$0.id] != nil && $0.belongs(to:session) }
    }
    func editQueued(_ id: UUID) {
        guard let turn = local.queue.first(where:{ $0.id == id }),turn.editable,!editingQueue(for:turn.session) else {return}
        queueDrafts[id] = turn.text
    }
    func finishQueuedEdit(_ id: UUID,save: Bool) {
        guard let draft = queueDrafts[id] else {return}
        if save {
            let text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !text.isEmpty,let i = local.queue.firstIndex(where:{ $0.id == id && $0.editable }) else {return}
            local.queue[i].text = text
            local.save()
        }
        queueDrafts[id] = nil
        scheduleQueueCheck()
    }
    func cancelQueued(_ id: UUID) {
        queueDrafts[id] = nil
        local.queue.removeAll { $0.id == id }
        local.save()
        scheduleQueueCheck()
    }
    func moveQueued(_ id: UUID,earlier: Bool) {
        guard let i = local.queue.firstIndex(where:{ $0.id == id && $0.editable }) else {return}
        let session = local.queue[i].session
        guard !editingQueue(for:session) else {return}
        let matches: (Turn)->Bool = { $0.editable && $0.belongs(to:session) }
        let other = earlier ? local.queue[..<i].lastIndex(where:matches):local.queue[(i+1)...].firstIndex(where:matches)
        guard let other else {return}
        local.queue.swapAt(i,other)
        local.save()
    }
    func receive(_ msg:JSON)->JSON {
        let kind = msg.str("kind"), ok:JSON = ["ok":true]
        if kind == "usage" {
            var s = Session(agent:.claude);s.setLimits(msg.obj("limits"))
            if !s.limits.isEmpty { local.claudeUsage = s;local.save() }
            return ok
        }
        if kind == "screenshot" {
            guard local.keepImages,msg.str("path").hasPrefix("/") else {return ok}
            let source = URL(fileURLWithPath:msg.str("path"))
            guard let meta = try? source.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                  meta.isRegularFile == true,meta.isSymbolicLink != true,(meta.fileSize ?? Int.max) < 16_000_000,
                  ["jpg","jpeg","png","webp"].contains(source.pathExtension.lowercased()),NSImage(contentsOf:source) != nil else{return [:]}
            let copy = URL(fileURLWithPath:Bridge.directory+"/Viewed-"+UUID().uuidString+"."+source.pathExtension)
            do {try FileManager.default.copyItem(at:source,to:copy)} catch {return [:]}
            card("Agent screenshot",source.lastPathComponent,id:msg.str("session"),paths:[copy.path],expand:false)
            return ok
        }
        if kind == "notify" {card("Finished",msg.str("text"));return ok}
        if kind == "proof" || kind == "photos" {
            guard let paths = msg["paths"] as? [String], !paths.isEmpty,paths.count <= 32,
                  paths.allSatisfy({$0.hasPrefix("/") && FileManager.default.isReadableFile(atPath:$0)}) else {return [:]}
            if kind == "proof" {
                guard paths.count == 2,let a = NSImage(contentsOfFile:paths[0]),let b = NSImage(contentsOfFile:paths[1]) else {return [:]}
                before = a;after = b
            }
            card(kind == "proof" ? "Before and after":"Photos",msg.str("folder"),paths:paths)
            if kind == "proof" && screen == .home {page = .compare}
            return ok
        }
        guard ["start","finish"].contains(kind),let agent = Agent.resolve(msg.str("agent")) else {return [:]}
        let id = msg.str("session"),folder = msg.str("folder")
        guard !id.isEmpty,folder.hasPrefix("/") else { if kind == "finish" {card(agent.rawValue,msg.str("text"))};return ok }
        var s = sessions.first{$0.id == id && $0.agent == agent && $0.folder == folder} ?? Session(id:id,agent:agent,folder:folder)
        s.time = Date()
        if kind == "start" {s.title = msg.str("text");s.phase = .working;s.last = ""}
        else {
            s.phase = .finished
            if !msg.str("text").isEmpty {s.last = msg.str("text")}
            if agent != .gemini,!editingQueue(for:s),
               let i = local.queue.firstIndex(where:{!$0.held && $0.belongs(to:s) && $0.at == nil}),local.queue[i].image == nil {
                let turn = local.queue.remove(at:i);s.title = turn.text;s.phase = .working
                external[id] = s;merge();local.save();scheduleQueueCheck()
                return ["ok":true,"reply":turn.text]
            }
            if agent != .claude && agent != .codex {keep(s)}
            finished(s)
        }
        external[id] = s;merge()
        if kind == "finish" {
            complete(s,from:livePoints.removeValue(forKey:id),direct:false)
        } else {
            checkProcesses.removeValue(forKey:id)?.stop()
            checkRuns[id] = nil
            if let point = msg["point"] as? String {livePoints[id] = RestorePoint(tree:point)}
        }
        drain()
        return ok
    }
    func keepScreenshots(_ on:Bool) {
        local.keepImages = on
        if !on {
            let dir = URL(fileURLWithPath:Bridge.directory)
            for item in (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)) ?? [] {
                if item.lastPathComponent.hasPrefix("Viewed-"),UUID(uuidString:String(item.deletingPathExtension().lastPathComponent.dropFirst(7))) != nil {try? FileManager.default.removeItem(at:item)}
            }
            local.cards.removeAll{$0.title == "Agent screenshot"}
        }
        local.save()
    }
    func pasteImage()->Bool {
        guard screen == .detail || screen == .composer,let image = NSImage(pasteboard:.general),
              let data = image.tiffRepresentation,let png = NSBitmapImageRep(data:data)?.representation(using:.png,properties:[:]) else {return false}
        let url = URL(fileURLWithPath:Bridge.directory+"/Paste-\(UUID().uuidString).png")
        do {try png.write(to:url,options:.atomic);attachment = url;return true} catch {notice = "Paste failed";return false}
    }
    func schedule(_ s:Session,limit:Limit) {
        guard s.resumable,limit.reset > Date(),s.phase != .working else {return}
        local.queue.removeAll{$0.session.id == s.id && $0.at != nil}
        local.queue.append(Turn(session:s,text:Turn.goOn,at:limit.reset.addingTimeInterval(60)))
        local.save();notice = "Autopilot armed";scheduleQueueCheck()
    }
    /// A chat that went on by itself, or that the user continued elsewhere, needs no push from Quindeo.
    func dropContinued() {
        let before = local.queue.count
        local.queue.removeAll { turn in
            guard turn.automatic,let now = sessions.first(where:{ $0.id == turn.session.id && $0.agent == turn.session.agent }) else {return false}
            return now.phase == .working || now.time.timeIntervalSince(turn.session.time) > 1
        }
        if local.queue.count != before {local.save()}
    }
    func drain() {
        guard !quitting else {return}
        dropContinued()
        startTasks()
        defer { scheduleQueueCheck() }
        for t in local.queue where !t.held && !editingQueue(for:t.session) {
            guard let i = local.queue.firstIndex(where:{$0.id == t.id}),let s = sessions.first(where:{$0.id == t.session.id && $0.agent == t.session.agent && $0.folder == t.session.folder}) else { continue }
            switch t.action(s,at:Date()) {
            case .hold: local.queue[i].held = true;local.save();continue
            case .wait: continue
            case .deliver: break
            }
            // Another limit, such as the weekly one, may still be used up.
            if t.at != nil,let open = blocked(s.agent,account(s.account)) {
                local.queue[i].at = open.addingTimeInterval(60);local.save();continue
            }
            if let image = t.image,!FileManager.default.isReadableFile(atPath:image.path) {local.queue[i].held = true;local.save();continue}
            // The check may send the agent back to work.
            if checkProcesses[s.id] != nil {continue}
            // Its project moved, and the user hasn't trusted the new folder.
            if untrusted(s) != nil {local.queue[i].held = true;local.save();continue}
            guard s.phase != .working, !runs.values.contains(where:{$0.session.id == s.id}),
                  !requests.contains(where:{$0.sessionID == s.id}) else {continue}
            local.queue.remove(at:i);local.save()
            launch(s.agent,s.folder,t.text,t.image,s,foreground:false)
            break
        }
    }
}
