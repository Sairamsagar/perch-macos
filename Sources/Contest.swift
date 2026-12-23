import SwiftUI

/// One task given to several agents, each in its own copy, so the user can keep the best answer.
struct Contest: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var folder: String
    var created = Date()
    /// The chats working on it.
    var entries = [String]()
    /// Agents that couldn't start, with the reason.
    var notes = [String]()
}

extension Store {
    static let mostRivals = 4
    func contest(of session: Session) -> Contest? { local.contests?.first { $0.entries.contains(session.id) } }
    var contest: Contest? { local.contests?.first { $0.id == contestID } }

    func toggleRival(_ rival: Agent) {
        if rivals.contains(rival) {rivals.removeAll { $0 == rival }}
        else if rivals.count < Self.mostRivals {rivals.append(rival)}
        else {notice = "\(Self.mostRivals) agents are the most for one task."}
        if let first = rivals.first,!rivals.contains(agent) {agent = first}
    }
    /// Git makes one copy at a time. Each agent starts as soon as its own copy is ready.
    func startContest(_ text: String) {
        guard !preparing,rivals.count > 1 else {return}
        let agents = rivals, project = folder, image = attachment, extra = also
        preparing = true;notice = "Making a copy for each agent…"
        let made = Contest(text:text,folder:project)
        local.contests = ([made]+(local.contests ?? [])).prefix(30).map { $0 };local.save()
        var left = agents.count
        func finish() {
            left -= 1
            if left == 0 {
                preparing = false
                let entries = local.contests?.first { $0.id == made.id }
                if entries?.entries.isEmpty != false {
                    local.contests?.removeAll { $0.id == made.id };local.save()
                    notice = entries?.notes.first ?? "No agent could start."
                    return
                }
                notice = ""
                UserDefaults.standard.set(project,forKey:"project")
                if screen == .composer {goHome();contestID = made.id;screen = .contest}
            }
        }
        func next(_ index: Int) {
            guard agents.indices.contains(index) else {return}
            let agent = agents[index]
            var options = usualOptions(agent) ?? ChatOptions()
            if !extra.isEmpty && ChatOptions.agents.contains(agent) {options.also = extra}
            startSeparate(agent,project,text,agent.images ? image:nil,name:agent.short+" "+text,options:options,copied:{ next(index+1) }) { [weak self] result in
                guard let self,let place = self.local.contests?.firstIndex(where:{ $0.id == made.id }) else {return}
                switch result {
                case .success(let run?): self.local.contests?[place].entries.append(run.session.id)
                case .success(nil): self.local.contests?[place].notes.append(agent.short+": "+self.notice)
                case .failure(let failure): self.local.contests?[place].notes.append(agent.short+": "+failure.message)
                }
                self.local.save()
                finish()
            }
        }
        next(0)
    }
}

/// Chooses more than one agent for the new chat.
struct RivalToggle: View {
    let store: Store
    var body: some View {
        if store.machine == nil && store.fork == nil && store.continuing == nil && store.jobDraft == nil && store.installed.count > 1 {
            let on = !store.rivals.isEmpty
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:2) {
                    Text("Give it to several agents").fontWeight(.medium)
                    Text(on ? store.rivals.count > 1 ? store.rivals.map(\.short).joined(separator:", ")+", each in its own copy. You keep the best one.":"Pick the others above.":"They work side by side on the same task.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:4)
                Toggle("Give it to several agents",isOn:Binding(get:{on},set:{store.rivals = $0 ? [store.agent]:[]})).labelsHidden().toggleStyle(.switch).controlSize(.small)
            }
        }
    }
}

struct ContestView: View {
    let store: Store
    let contest: Contest
    private struct Size: Equatable {var files = 0, added = 0, removed = 0}
    @LocalState private var sizes = [String:Size]()
    private struct Mark: Equatable {let id: String;let time: Date}
    var body: some View {
        let entries = contest.entries.compactMap { id in store.sessions.first { $0.id == id } }
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                Text(verbatim:contest.text).lineLimit(3).padding(10).frame(maxWidth:.infinity,alignment:.leading).background(card,in:RoundedRectangle(cornerRadius:10)).textSelection(.enabled)
                ForEach(contest.notes,id:\.self) {Text(verbatim:$0).font(.callout).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
                ForEach(entries) {row($0)}
                if entries.count < contest.entries.count {Text("Some of these chats are no longer on this Mac.").font(.caption).foregroundStyle(muted)}
                Text("Merge the one you like into your project. Then remove the other copies from their Changes page. Nothing is merged or removed for you.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }.padding(.trailing,4)
        }
        .task(id:entries.map { Mark(id:$0.id,time:$0.status == .working ? .distantPast:$0.time) }) {
            for entry in entries {
                let folder = entry.folder, since = store.workspace(for:entry.folder)?.time ?? entry.started
                let read = await Task.detached(priority:.utility) {try? GitReader.read(folder,since:since).get()}.value
                guard !Task.isCancelled,let read else {continue}
                sizes[entry.id] = Size(files:read.files.count,added:read.files.reduce(0) { $0+$1.added },removed:read.files.reduce(0) { $0+$1.removed })
            }
        }
    }
    private func row(_ session: Session) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:9) {
                AgentIcon(agent:session.agent,size:28)
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:6) {
                        Text(session.agent.rawValue).fontWeight(.semibold)
                        if !session.model.isEmpty {Text(verbatim:session.model).font(.caption).foregroundStyle(muted).lineLimit(1)}
                    }
                    Text(([session.duration]+(session.tokens > 0 ? [session.tokenText]:[])+(session.costText.map { [$0] } ?? [])).joined(separator:"  ·  ")).font(.caption).foregroundStyle(muted)
                }
                Spacer(minLength:4)
                if let size = sizes[session.id] {
                    Text("\(size.files) file"+(size.files == 1 ? "":"s")).font(.caption).foregroundStyle(muted)
                    Text("+\(size.added)").foregroundStyle(mint);Text("−\(size.removed)").foregroundStyle(danger)
                }
                if session.status == .working {Dot()}
                Text(session.status.rawValue).font(.caption).foregroundStyle(session.status == .failed ? danger:mint)
            }.font(.system(size:12)).monospacedDigit()
            if session.status != .working && !session.last.isEmpty {Text(verbatim:CleanText.spoken(session.last)).font(.system(size:12)).foregroundStyle(Color(white:0.78)).lineLimit(4).fixedSize(horizontal:false,vertical:true)}
            HStack(spacing:7) {
                Button("Open") {store.selected = session.id;store.screen = .detail}.buttonStyle(Press())
                Button("Changes") {store.openChanges(session)}.buttonStyle(Press())
                Spacer()
                if session.status != .working,store.workspace(for:session.folder) != nil {
                    Button("Merge this one…") {store.openChanges(session);store.changesTab = .copy}.buttonStyle(Press(primary:true))
                }
            }
        }.padding(11).surface(13)
    }
}
