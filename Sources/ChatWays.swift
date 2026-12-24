import SwiftUI

/// Where a second chat branches off from an earlier one.
struct Fork: Equatable {
    var session: Session
    /// The reply it goes on from, as the CLI's own log names it. Nil means the latest one.
    var mark: String?
    var label = ""
    /// A question next to the work. It only reads.
    var aside = false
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

    /// Why a session can't take a question on the side. Nil when it can, even while its agent works.
    func asideProblem(_ session: Session) -> String? {
        if canFork(session) {return nil}
        if !ChatOptions.agents.contains(session.agent) {return "only Claude Code and Codex can"}
        if movedFrom[session.id] != nil && !session.resumable {return "its project moved"}
        if !reachable(session.agent,session.host) {return session.host.map { $0+" isn’t connected" } ?? session.agent.short+" isn’t installed"}
        return "this chat can’t be continued"
    }
    /// Opens a second chat that knows this one, to ask something without disturbing it.
    func askAside(_ session: Session) {
        guard asideProblem(session) == nil else {return}
        fork(session)
        self.fork?.aside = true
        planFirst = true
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
        if let place = untrusted(session) {trusting(place) { [weak self] in self?.carryOut(session) };return}
        launch(session.agent,session.folder,"Go ahead and carry out the plan.",nil,session,foreground:true)
    }
}

/// Where a forked chat goes on from.
struct ForkCard: View {
    let store: Store
    let fork: Fork
    var body: some View {
        HStack(alignment:.top,spacing:9) {
            Image(systemName:fork.aside ? "questionmark.bubble":"arrow.triangle.branch").foregroundStyle(mint).padding(.top,2)
            VStack(alignment:.leading,spacing:3) {
                Text(fork.aside ? "Question on the side":fork.mark == nil ? "Goes on from the whole conversation":"Goes on from this reply").fontWeight(.medium)
                Text(verbatim:fork.label.isEmpty ? fork.session.title:fork.label).font(.system(size:12)).foregroundStyle(Color(white:0.78)).lineLimit(2)
                Text(fork.aside ? (store.planFirst ? "This second chat knows the conversation so far. It reads and answers, and changes no files. The first chat goes on undisturbed.":"Plan first is off, so this chat may change files. Turn it on to only ask."):"The first chat stays as it is. Both work in the same folder, so files changed since then stay changed.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:2)
            Glyph("xmark","Start without it") {if fork.aside {store.planFirst = false};store.fork = nil}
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
                ViewThatFits(in:.horizontal) {Text("Plan first").fixedSize();Text("Plan").fixedSize()}
                    .font(.system(size:11.5,weight:store.planFirst ? .semibold:.medium)).foregroundStyle(store.planFirst ? mint:.white)
                    .padding(.horizontal,8).frame(height:26).background(store.planFirst ? mint.opacity(0.15):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
            }.buttonStyle(.plain).help("The agent reads and proposes a plan. It changes nothing until you agree").accessibilityLabel("Plan first").accessibilityAddTraits(store.planFirst ? .isSelected:[])
        }
    }
}

/// The changes of a session in each folder it works in.
struct SessionChanges: View {
    let store: Store
    let session: Session
    private struct Request: Equatable {let id: String;let folders: [String];let time: Date;let count: Int}
    @LocalState private var scan: RepoScan?
    /// The session and folders the scan is about, and the folder it opened by itself.
    @LocalState private var scanned = ""
    @LocalState private var picked: String?
    @LocalState private var count = 0
    var body: some View {
        let folders = store.folders(of:session), key = ([session.id]+folders).joined(separator:"\n")
        let known = scanned == key ? scan:nil, places = known?.places ?? folders.map { RepoScan.Place(folder:$0,name:name($0)) }
        let chosen = [store.changesFolder,scanned == key ? picked:nil].compactMap { $0 }.first { folder in places.contains { $0.folder == folder } } ?? session.folder
        VStack(alignment:.leading,spacing:10) {
            if places.count > 1 {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:5) {
                        ForEach(places) { place in
                            Button {store.changesFolder = place.folder} label:{
                                HStack(spacing:5) {
                                    Image(systemName:"folder").font(.system(size:10))
                                    Text(verbatim:place.name.shortened(34)).lineLimit(1)
                                    if let changed = place.changed {Text("\(changed)").monospacedDigit().opacity(changed == 0 ? 0.5:0.8)}
                                }
                            }.buttonStyle(Press(primary:place.folder == chosen)).help(place.folder)
                                .accessibilityLabel(place.name+(place.changed.map { ", \($0) changed file"+($0 == 1 ? "":"s") } ?? "")).accessibilityAddTraits(place.folder == chosen ? .isSelected:[])
                        }
                    }
                }
            }
            // Which folder opens first depends on the counts. A single repository needs none.
            if known == nil,store.changesFolder == nil,listing,folders.count > 1 || !CheckoutLabel.covers(session.folder) {
                ProgressView("Looking for changes…").frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {ChangesView(store:store,session:placed(chosen)) {count += 1}.id(session.id+chosen)}
        }
        .task(id:Request(id:session.id,folders:folders,time:session.status == .working ? .distantPast:session.time,count:count)) {
            let names = Dictionary(folders.map { ($0,name($0)) }) { $1 }
            let found = await Task.detached(priority:.userInitiated) {RepoScan.read(folders) { names[$0] ?? $0 }}.value
            guard !Task.isCancelled else {return}
            // Only the first look chooses a folder. Later ones must not move the user.
            if scanned != key {picked = listing ? found.first:nil}
            scan = found;scanned = key
        }
    }
    private var listing: Bool { [.uncommitted,.session].contains(store.changesTab) }
    private func name(_ folder: String) -> String { URL(fileURLWithPath:store.settingsFolder(folder)).lastPathComponent }
    private func placed(_ folder: String) -> Session {
        var copy = session
        copy.folder = folder
        return copy
    }
}
