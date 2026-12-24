import SwiftUI

/// A saved session the user may no longer want.
struct OldSession: Identifiable, Equatable {
    enum Reason: String {case test = "Test or empty", gone = "Folder is gone", old = "Not used for a while"}
    var id: String
    var agent: Agent
    var account: String?
    var file: URL
    var title: String
    var folder: String
    var time: Date
    var bytes: Int64
    var reason: Reason
}

enum Cleanup {
    static let ages = [30,90,180]

    /// Claude Code keeps helper logs and long outputs in a folder named like the session.
    static func extras(_ file: URL) -> URL { file.deletingPathExtension() }
    static func size(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey,.isRegularFileKey]
        func one(_ url: URL) -> Int64 {
            guard let values = try? url.resourceValues(forKeys:keys),values.isRegularFile == true else {return 0}
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        guard let walker = FileManager.default.enumerator(at:url,includingPropertiesForKeys:Array(keys)) else {return one(url)}
        return walker.reduce(one(url)) { $0+one($1 as! URL) }
    }
    /// Folders macOS empties by itself. Work there is a test or a throwaway.
    static func temporary(_ folder: String) -> Bool { ["/tmp/","/private/tmp/","/var/folders/","/private/var/folders/"].contains { (folder+"/").hasPrefix($0) } }
    static func reason(_ session: Session,days: Int,now: Date = .now) -> OldSession.Reason? {
        // Anything from the last day may still be in use.
        guard now.timeIntervalSince(session.time) > 86400,session.phase != .working || now.timeIntervalSince(session.time) > 7*86400 else {return nil}
        if temporary(session.folder) || session.last.isEmpty && session.title.count < 12 {return .test}
        if !FileManager.default.fileExists(atPath:session.folder) {
            // A drive that isn't connected is not a deleted project.
            if session.folder.hasPrefix("/Volumes/"),!FileManager.default.fileExists(atPath:"/Volumes/"+(session.folder.split(separator:"/").dropFirst().first ?? "")) {return nil}
            return .gone
        }
        return now.timeIntervalSince(session.time) > Double(days)*86400 ? .old:nil
    }

    /// Puts one session away in a way that can be undone. Nil when it worked.
    static func remove(_ session: OldSession,discard: (URL) throws->Void = Workspaces.discard) -> String? {
        if session.agent == .codex {
            // Codex keeps an index of its sessions, so it has to do this itself.
            guard let binary = Agent.codex.binary,UUID(uuidString:session.id) != nil else {return "Codex isn’t installed."}
            let result = Command.run(binary,["archive",session.id],environment:Account.environment(.codex,session.account),errors:true,seconds:30,limit:20_000)
            return result?.status == 0 ? nil:Git.reason(result,"Codex did not archive it.").message
        }
        // The same file as when the list was made.
        guard let time = (try? FileManager.default.attributesOfItem(atPath:session.file.path))?[.modificationDate] as? Date,abs(time.timeIntervalSince(session.time)) < 2 else {return "It changed since the list was made."}
        do {
            try discard(session.file)
            if FileManager.default.fileExists(atPath:extras(session.file).path) {try discard(extras(session.file))}
            return nil
        } catch {return error.localizedDescription}
    }
}

extension Store {
    /// Sessions that something in Quindeo still needs.
    var keptSessions: Set<String> {
        var kept = neededSessions
        if let draftOwner,!draft.isEmpty || attachment != nil {kept.insert(draftOwner.id)}
        return kept
    }
    /// The same without the message being typed, which is saved a moment later. Lists use this one, so they don't follow every key.
    var neededSessions: Set<String> {
        var kept = Set(local.queue.map(\.session.id)+(local.tasks ?? []).map(\.session)+owned.values.map(\.id)+requests.map(\.sessionID)+(local.pulls ?? []).map(\.session)+(local.pins ?? [])+(local.contests ?? []).flatMap(\.entries))
        for session in sessions where session.status == .working || stoppedAtLimit(session) {kept.insert(session.id)}
        if let notes = local.sessionNotes {kept.formUnion(notes.keys)}
        if let drafts = local.replyDrafts {kept.formUnion(drafts.map { $0.key.id })}
        return kept
    }
    func findOld(days: Int,_ done: @escaping ([OldSession])->Void) {
        #if QUINDEO_PREVIEW
        return done([(Agent.claude,"Split the import job into smaller steps","/Projects/Harbor",OldSession.Reason.old,412.0,96.0),(.codex,"Find the flaky snapshot test","/Projects/Tide",.old,131,120),(.claude,"Try the new prompt","/private/tmp/try",.test,3.1,12),(.claude,"","/Projects/Orchard-copy",.gone,0.4,40)].enumerated().map { index,row in
            OldSession(id:"\(index)",agent:row.0,file:URL(fileURLWithPath:"/"),title:row.1,folder:row.2,time:Date(timeIntervalSinceNow:-row.5*86400),bytes:Int64(row.4*1_000_000),reason:row.3)
        })
        #else
        let kept = keptSessions
        queue.async { [history] in
            let found = history.files().compactMap { session,file -> OldSession? in
                guard !kept.contains(session.id),let reason = Cleanup.reason(session,days:days) else {return nil}
                let bytes = Cleanup.size(file)+(session.agent == .claude ? Cleanup.size(Cleanup.extras(file)):0)
                return OldSession(id:session.id,agent:session.agent,account:session.account,file:file,title:session.title,folder:session.folder,time:session.time,bytes:bytes,reason:reason)
            }.sorted { $0.bytes > $1.bytes }
            DispatchQueue.main.async {done(found)}
        }
        #endif
    }
    func clean(_ chosen: [OldSession],_ done: @escaping (Int,[String])->Void) {
        // One could have started again while the list was open.
        let kept = keptSessions
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var problems = [String](), count = 0
            for session in chosen where !kept.contains(session.id) {
                if session.agent == .claude,AgentWindow.claudeProcess(session.id) != nil {problems.append("One is open in Claude Code.");continue}
                if let problem = Cleanup.remove(session) {problems.append(problem)} else {count += 1}
            }
            DispatchQueue.main.async {
                self?.refreshAll()
                done(count,problems)
            }
        }
    }
}

struct CleanupView: View {
    let store: Store
    @LocalState private var days = 90
    @LocalState private var found: [OldSession]?
    @LocalState private var chosen = Set<String>()
    @LocalState private var asking = false
    @LocalState private var busy = false
    @LocalState private var result = ""
    private func size(_ list: [OldSession]) -> String { list.reduce(0) { $0+$1.bytes }.formatted(.byteCount(style:.file)) }
    var body: some View {
        let list = found ?? [], picked = list.filter { chosen.contains($0.id) }
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:6) {
                Button {store.cleaning = false} label:{HStack(spacing:4) {Image(systemName:"chevron.left");Text("Back")}.fixedSize()}.buttonStyle(Press())
                Spacer()
                Text("Unused for").foregroundStyle(muted)
                ForEach(Cleanup.ages,id:\.self) { age in Button("\(age) days") {days = age;load()}.buttonStyle(Press(primary:days == age)) }
            }
            Text("Old, test and empty sessions of Claude Code and Codex. Sessions that Quindeo still needs aren’t listed.").font(.caption).foregroundStyle(muted)
            if !result.isEmpty {Text(verbatim:result).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)}
            if found == nil || busy {ProgressView().controlSize(.small).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else if list.isEmpty {Text("Nothing to clean up.").foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)}
            else {
                HStack {
                    Button(chosen.count == list.count ? "Choose none":"Choose all \(list.count)") {chosen = chosen.count == list.count ? []:Set(list.map(\.id));asking = false}.buttonStyle(Press())
                    Spacer()
                    Text("\(size(list)) in total").foregroundStyle(muted)
                }
                ScrollView {
                    LazyVStack(spacing:4) {
                        ForEach(list) { item in
                            Button {if chosen.remove(item.id) == nil {chosen.insert(item.id)};asking = false} label:{
                                HStack(spacing:9) {
                                    Image(systemName:chosen.contains(item.id) ? "checkmark.circle.fill":"circle").foregroundStyle(chosen.contains(item.id) ? mint:muted)
                                    AgentIcon(agent:item.agent,size:16,tile:false)
                                    VStack(alignment:.leading,spacing:2) {
                                        Text(verbatim:item.title.isEmpty ? "No message":item.title.split(whereSeparator:\.isNewline).first.map(String.init) ?? "").lineLimit(1)
                                        Text(verbatim:item.reason.rawValue+"  ·  "+URL(fileURLWithPath:item.folder).lastPathComponent+"  ·  "+item.time.formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(muted).lineLimit(1)
                                    }
                                    Spacer(minLength:4)
                                    Text(item.bytes.formatted(.byteCount(style:.file))).monospacedDigit().foregroundStyle(muted)
                                }.padding(.horizontal,9).padding(.vertical,6).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(chosen.contains(item.id) ? .isSelected:[])
                        }
                    }
                }.surface(11)
                if !picked.isEmpty {
                    let codex = picked.contains { $0.agent == .codex }, claude = picked.contains { $0.agent == .claude }
                    HStack(alignment:.center) {
                        Text((claude ? "Claude Code sessions go to the Trash, with their helper logs.":"")+(claude && codex ? " ":"")+(codex ? "Codex archives its own, so they leave its list but keep their space.":""))
                            .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                        Spacer(minLength:8)
                        if asking {
                            Button("Cancel") {asking = false}.buttonStyle(Press())
                            Button("Yes, put \(picked.count) away") {go(picked)}.buttonStyle(Press(primary:true))
                        } else {Button("Put \(picked.count) away… (\(size(picked)))") {asking = true}.buttonStyle(Press(primary:true))}
                    }
                }
            }
        }.font(.system(size:12)).onAppear {if found == nil {load()}}
    }
    private func load() {
        found = nil;chosen = [];asking = false
        store.findOld(days:days) {found = $0}
    }
    private func go(_ picked: [OldSession]) {
        busy = true;asking = false
        store.clean(picked) { count,problems in
            busy = false
            result = "Put \(count) session"+(count == 1 ? "":"s")+" away."+(problems.isEmpty ? "":" \(problems.count) stayed: "+Set(problems).sorted().prefix(2).joined(separator:" "))
            load()
        }
    }
}
