import SwiftUI

extension Store {
    /// The user's own name for a session.
    func name(_ session: Session) -> String? { local.names?[session.id] }
    /// What the chat is about, short enough for one line. Empty when its first message isn't something a person wrote.
    func chatName(_ session: Session) -> String {
        if let name = name(session) {return name}
        let words = session.title.split(whereSeparator:\.isWhitespace).filter { !$0.hasPrefix("@") && !$0.hasPrefix("/") }
        let text = words.joined(separator:" ")
        guard !text.isEmpty,!text.contains("<"),!text.hasPrefix("{") else {return ""}
        return text.count > 48 ? text.prefix(47).trimmingCharacters(in:.whitespaces)+"…":text
    }
    func rename(_ session: Session,_ text: String) {
        let text = String(text.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120))
        local.names = (local.names ?? [:]).merging([session.id:text]) { $1 }.filter { !$0.value.isEmpty }
        local.save()
    }
    func isPinned(_ session: Session) -> Bool { local.pins?.contains(session.id) == true }
    func pin(_ session: Session) {
        let on = !isPinned(session)
        // One the user wants on top doesn't belong in the archive.
        if on && local.archived?[session.id] != nil {local.archived?[session.id] = nil}
        local.pins = (local.pins ?? []).filter { $0 != session.id }+(on ? [session.id]:[])
        local.save()
    }
    /// Agents that could take this over.
    func successors(_ session: Session) -> [Agent] {
        let there = session.host.flatMap { machineStates[$0]?.agents } ?? []
        return Agent.allCases.filter { $0 != session.agent && (session.host == nil ? installed.contains($0):there.contains($0)) }
    }
    /// Pinned sessions first, in the order the user gave them. The rest keep theirs.
    func pinnedFirst(_ list: [Session]) -> [Session] {
        guard let pins = local.pins,!pins.isEmpty else {return list}
        let places = Dictionary(pins.enumerated().map { ($1,$0) }) { a,_ in a }
        return list.filter { places[$0.id] != nil }.sorted { places[$0.id]! < places[$1.id]! }+list.filter { places[$0.id] == nil }
    }
    /// The pins with one moved past its neighbor in `shown`. Nil at either end. Pins out of sight don't count as a step.
    static func pins(_ pins: [String],moving id: String,up: Bool,among shown: Set<String>) -> [String]? {
        guard let i = pins.firstIndex(of:id),let other = up ? pins[..<i].lastIndex(where:shown.contains):pins[(i+1)...].firstIndex(where:shown.contains) else {return nil}
        var pins = pins
        pins.remove(at:i)
        pins.insert(id,at:other)
        return pins
    }
    func movePin(_ session: Session,up: Bool,among shown: Set<String>) {
        guard let next = Self.pins(local.pins ?? [],moving:session.id,up:up,among:shown) else {return}
        local.pins = next
        local.save()
    }
    /// A chat starts under an ID of Quindeo's own until its CLI names it. What belongs to it moves along.
    func move(_ old: String,to new: Session) {
        moveDraft(old,to:new)
        if let notes = replyNotes.removeValue(forKey:old) {replyNotes[new.id] = notes}
        if let notes = local.sessionNotes?.removeValue(forKey:old) {local.sessionNotes?[new.id] = notes}
        if selected == old {selected = new.id}
        if let issue = local.issues?.removeValue(forKey:old) {link(issue,to:new.id)}
        if let options = local.options?.removeValue(forKey:old) {setOptions(options,for:new.id)}
        if let name = local.names?.removeValue(forKey:old) {local.names?[new.id] = name}
        if let index = local.pins?.firstIndex(of:old) {local.pins?[index] = new.id}
        for i in (local.contests ?? []).indices {
            for j in (local.contests?[i].entries ?? []).indices where local.contests?[i].entries[j] == old {local.contests?[i].entries[j] = new.id;local.save()}
        }
        for i in (local.tasks ?? []).indices where local.tasks?[i].session == old {local.tasks?[i].session = new.id;local.save()}
        for i in local.queue.indices where local.queue[i].session.id == old {local.queue[i].session = new}
    }
}

/// Everything else one can do with a session.
struct SessionMenu: View {
    let store: Store
    let session: Session
    @Binding var naming: Bool
    @LocalState private var fact: FolderFact?
    var body: some View {
        let project = store.settingsFolder(session.folder)
        Menu {
            Button("Rename or tag…") {naming = true}
            ReminderButton(store:store,session:session)
            PinButtons(store:store,session:session,shown:store.isPinned(session) ? Set(store.sessions.map(\.id)):[])
            ArchiveButton(store:store,session:session,archived:store.archivedIDs().contains(session.id))
            ProjectColorMenu(store:store,folder:session.folder)
            MovedFolderButtons(store:store,folder:project,missing:fact?.missing == true) {store.notice = $0.text}
            Divider()
            let problem = store.asideProblem(session)
            Button("Ask on the side…"+(problem.map { " ("+$0+")" } ?? "")) {store.askAside(session)}.disabled(problem != nil)
            if store.canFork(session) {Button("Fork this chat") {store.fork(session)}}
            if session.phase != .working {
                Button("Start fresh with a summary") {store.handOff(session,to:session.agent)}
                ForEach(store.successors(session)) { agent in Button("Hand off to "+agent.rawValue) {store.handOff(session,to:agent)} }
            }
            Divider()
            Button("Save the conversation…") {store.export(session,steps:false)}
            if store.hasTimeline(session) {Button("Save it with every step…") {store.export(session,steps:true)}}
        } label:{Image(systemName:"ellipsis.circle").font(.system(size:13,weight:.medium)).foregroundStyle(muted).frame(width:26,height:26).contentShape(Rectangle())}
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Rename, pin, archive, fork, hand off or save").accessibilityLabel("More")
            .reading(project,after:session.time,into:$fact)
    }
}

struct PinButtons: View {
    let store: Store
    let session: Session
    /// The sessions in view, whose order the user sees.
    let shown: Set<String>
    var body: some View {
        Button(store.isPinned(session) ? "Unpin":"Pin to the top of Sessions") {store.pin(session)}
        if store.isPinned(session),let pins = store.local.pins {
            let up = Store.pins(pins,moving:session.id,up:true,among:shown) != nil, down = Store.pins(pins,moving:session.id,up:false,among:shown) != nil
            if up || down {
                Button("Move up") {store.movePin(session,up:true,among:shown)}.disabled(!up)
                Button("Move down") {store.movePin(session,up:false,among:shown)}.disabled(!down)
            }
        }
    }
}

struct RenameField: View {
    let store: Store
    let session: Session
    @Binding var naming: Bool
    @LocalState private var text = ""
    @LocalState private var tags = ""
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing:8) {
            VStack(alignment:.leading,spacing:6) {
                TextField("Session name",text:$text).focused($focused)
                TextField("Tags, separated by commas",text:$tags)
                    .help("Up to 12 tags of 32 characters each")
            }.textFieldStyle(.plain).onSubmit(save)
            Button("Cancel") {naming = false}.buttonStyle(Press())
            Button("Save",action:save).buttonStyle(Press(primary:true))
        }.padding(8).surface(10).onAppear {text = store.name(session) ?? "";tags = store.notes(session).tags.joined(separator:", ");focused = true}
    }
    private func save() {
        store.rename(session,text)
        store.annotate(session) { $0.tags = SessionNotes.parseTags(tags) }
        naming = false
    }
}

struct ReminderButton: View {
    let store: Store
    let session: Session
    var body: some View {
        if store.notes(session).reminder {Button("Mark read") {store.markReviewed([session])}}
        else if store.canRemind(session) {
            Button("Mark unread in Next") {store.markUnread(session)}
        }
    }
}
