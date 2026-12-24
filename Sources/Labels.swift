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
        local.pins = (local.pins ?? []).filter { $0 != session.id }+(on ? [session.id]:[])
        local.save()
    }
    /// Agents that could take this over.
    func successors(_ session: Session) -> [Agent] {
        let there = session.host.flatMap { machineStates[$0]?.agents } ?? []
        return Agent.allCases.filter { $0 != session.agent && (session.host == nil ? installed.contains($0):there.contains($0)) }
    }
    /// Pinned sessions first. The rest keep their order.
    func pinnedFirst(_ list: [Session]) -> [Session] {
        guard let pins = local.pins,!pins.isEmpty else {return list}
        let chosen = Set(pins)
        return list.filter { chosen.contains($0.id) }+list.filter { !chosen.contains($0.id) }
    }
    /// A chat starts under an ID of Quindeo's own until its CLI names it. What belongs to it moves along.
    func move(_ old: String,to new: Session) {
        moveDraft(old,to:new)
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
    var body: some View {
        Menu {
            Button("Rename or tag…") {naming = true}
            ReminderButton(store:store,session:session)
            Button(store.isPinned(session) ? "Unpin":"Pin to the top of Sessions") {store.pin(session)}
            Divider()
            if store.canFork(session) {Button("Fork this chat") {store.fork(session)}}
            if session.phase != .working {
                Button("Start fresh with a summary") {store.handOff(session,to:session.agent)}
                ForEach(store.successors(session)) { agent in Button("Hand off to "+agent.rawValue) {store.handOff(session,to:agent)} }
            }
            Divider()
            Button("Save the conversation…") {store.export(session,steps:false)}
            if store.hasTimeline(session) {Button("Save it with every step…") {store.export(session,steps:true)}}
        } label:{Image(systemName:"ellipsis.circle").font(.system(size:13,weight:.medium)).foregroundStyle(muted).frame(width:26,height:26).contentShape(Rectangle())}
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Rename, pin, fork, hand off or save").accessibilityLabel("More")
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
