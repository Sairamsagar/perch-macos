import SwiftUI

/// Where a second chat branches off from an earlier one.
struct Fork: Equatable {
    var session: Session
    /// The reply it goes on from, as the CLI's own log names it. Nil means the latest one.
    var mark: String?
    var label = ""
}

extension Store {
    /// The options for a new chat, with the folders and the plan switch of the composer.
    var composed: ChatOptions {
        var made = usualOptions(agent) ?? ChatOptions()
        if ChatOptions.agents.contains(agent) {
            if machine == nil && !also.isEmpty {made.also = also}
            made.plan = planFirst ? true:nil
        }
        return made
    }
    /// Puts saved options back in the composer.
    func load(_ saved: ChatOptions?) {
        also = saved?.also ?? [];planFirst = saved?.plan == true
        options = ChatOptions(model:saved?.model,effort:saved?.effort)
    }
    /// Asks about each folder the user hasn't trusted yet, one after another.
    func trusting(all folders: [String],_ then: @escaping ()->Void) {
        guard let next = folders.first(where:{ !trusts($0) }) else {return then()}
        trusting(next) { [weak self] in self?.trusting(all:folders,then) }
    }
    func addFolder() {
        guard let url = pick(true) else {return}
        let path = url.path, inside = also.contains { path == $0 || path.hasPrefix($0+"/") }
        guard path != folder,!path.hasPrefix(folder+"/"),!inside else {notice = "The agent already works in that folder.";return}
        guard also.count < 6 else {notice = "Six more folders are the most one chat can take.";return}
        also.append(path)
    }
    /// Every folder a session may change. The first is its own.
    func folders(of session: Session) -> [String] { [session.folder]+(session.host == nil ? options(for:session.id).also ?? []:[]) }

    // Forks

    func canFork(_ session: Session) -> Bool { ChatOptions.agents.contains(session.agent) && session.resumable && !session.id.isEmpty && reachable(session.agent,session.host) }
    func fork(_ session: Session,at step: TimelineStep? = nil) {
        guard canFork(session) else {return}
        let kept = options(for:session.id)
        startNew(session.agent)
        folder = session.folder;also = kept.also ?? []
        fork = Fork(session:session,mark:step.map(\.mark).flatMap(ChatOptions.valid),label:step?.title ?? "")
    }

    // Messages to a working agent

    func steering(_ session: Session?) -> Run? { runs.values.first { $0.session.id == session?.id && $0.steerable } }
    func canSteer(_ session: Session?) -> Bool {
        #if QUINDEO_PREVIEW
        if session?.phase == .working {return true}
        #endif
        return steering(session) != nil
    }
    /// Gives the agent a message during its turn. One it can't take any more waits for the next turn.
    func steer() {
        let text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty,let run = steering(current) else {return}
        guard run.steer(text,attachment) else {notice = "Choose a readable image under 5 MB.";return}
        local.messages[run.session.id,default:[]] += [text,"Sent while it was working."]
        local.save()
        draft = "";attachment = nil;notice = "Sent"
    }

    // Plans

    /// Whether the latest turn only planned.
    func planned(_ session: Session) -> Bool { local.planned?.contains(session.id) == true && session.phase == .finished }
    func carryOut(_ session: Session) {
        guard planned(session) else {return}
        launch(session.agent,session.folder,"Go ahead and carry out the plan.",nil,session,foreground:true)
    }
}

/// Where a forked chat goes on from.
struct ForkCard: View {
    let store: Store
    let fork: Fork
    var body: some View {
        HStack(alignment:.top,spacing:9) {
            Image(systemName:"arrow.triangle.branch").foregroundStyle(mint).padding(.top,2)
            VStack(alignment:.leading,spacing:3) {
                Text(fork.mark == nil ? "Goes on from the whole conversation":"Goes on from this reply").fontWeight(.medium)
                Text(verbatim:fork.label.isEmpty ? fork.session.title:fork.label).font(.system(size:12)).foregroundStyle(Color(white:0.78)).lineLimit(2)
                Text("The first chat stays as it is. Both work in the same folder, so files changed since then stay changed.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:2)
            Glyph("xmark","Start without it") {store.fork = nil}
        }.padding(10).surface(11)
    }
}

/// More folders one agent may change in the same chat.
struct AlsoFolders: View {
    let store: Store
    var body: some View {
        if ChatOptions.agents.contains(store.agent) {
            VStack(alignment:.leading,spacing:6) {
                ForEach(store.also,id:\.self) { folder in
                    HStack {
                        Image(systemName:"folder.badge.plus").foregroundStyle(mint)
                        Text(verbatim:folder.replacingOccurrences(of:home,with:"~")).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength:4)
                        Glyph("xmark","Leave this folder out") {store.also.removeAll { $0 == folder }}
                    }.font(.system(size:12)).padding(.leading,12).padding(.trailing,5).frame(height:32).surface(9)
                }
                if !store.folder.isEmpty {
                    Button(store.also.isEmpty ? "Also change another folder…":"Add another folder…") {store.addFolder()}.buttonStyle(Press()).help("One agent works in all of them, such as an app and its server")
                }
            }
        }
    }
}

struct PlanToggle: View {
    @Bindable var store: Store
    let agent: Agent
    var body: some View {
        if ChatOptions.agents.contains(agent) {
            Button {store.planFirst.toggle()} label:{
                Text("Plan first").font(.system(size:11.5,weight:store.planFirst ? .semibold:.medium)).foregroundStyle(store.planFirst ? mint:.white).lineLimit(1).fixedSize()
                    .padding(.horizontal,8).frame(height:26).background(store.planFirst ? mint.opacity(0.15):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
            }.buttonStyle(.plain).help("The agent reads and proposes a plan. It changes nothing until you agree").accessibilityAddTraits(store.planFirst ? .isSelected:[])
        }
    }
}

/// The changes of a session in each folder it works in.
struct SessionChanges: View {
    let store: Store
    let session: Session
    var body: some View {
        let all = store.folders(of:session), chosen = store.changesFolder.flatMap { all.contains($0) ? $0:nil } ?? session.folder
        VStack(alignment:.leading,spacing:10) {
            if all.count > 1 {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:5) {
                        ForEach(all,id:\.self) { folder in
                            Button {store.changesFolder = folder} label:{
                                HStack(spacing:5) {Image(systemName:"folder").font(.system(size:10));Text(verbatim:URL(fileURLWithPath:store.settingsFolder(folder)).lastPathComponent).lineLimit(1)}
                            }.buttonStyle(Press(primary:folder == chosen)).help(folder)
                        }
                    }
                }
            }
            ChangesView(store:store,session:placed(chosen)).id(session.id+chosen)
        }
    }
    private func placed(_ folder: String) -> Session {
        var copy = session
        copy.folder = folder
        return copy
    }
}
