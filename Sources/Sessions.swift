import SwiftUI
struct SessionRow:View {
    let s:Session
    var name:String? = nil
    var pinned = false
    var notes = SessionNotes()
    var color: ProjectColor?
    var archived = false
    @LocalState private var hover = false
    @LocalState private var fact: FolderFact?
    var body:some View {
        HStack(spacing:11) {
            AgentIcon(agent:s.agent)
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:6) {
                    if notes.reminder {Circle().fill(mint).frame(width:6,height:6).accessibilityLabel("Marked unread")}
                    if pinned {Image(systemName:"pin.fill").font(.system(size:9)).foregroundStyle(mint).accessibilityLabel("Pinned")}
                    Text(verbatim:name ?? s.project).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    if archived {Text("Archived").font(.caption2.weight(.medium)).foregroundStyle(muted).padding(.horizontal,5).padding(.vertical,1).background(Color.white.opacity(0.08),in:Capsule()).fixedSize()}
                    Text((name == nil ? "":s.project+" · ")+s.agent.rawValue+(s.host.map { " on "+Machine(host:$0).title } ?? "")).font(.caption).foregroundStyle(muted).lineLimit(1)
                    Spacer()
                    if s.status == .working { Dot();Text("Working").foregroundStyle(mint).font(.caption) }
                    else { ActivityAge(date:s.time).font(.caption).foregroundStyle(muted).lineLimit(1) }
                }
                HStack(spacing:6) {
                    Text(s.duration+" · "+s.tokenText+(s.costText.map{" · "+$0} ?? "")).foregroundStyle(muted)
                    if !notes.tags.isEmpty {Text(verbatim:notes.tags.map { "#"+$0 }.joined(separator:" ")).foregroundStyle(mint)}
                    if !notes.bookmarks.isEmpty {Label("\(notes.bookmarks.count)",systemImage:"bookmark.fill").foregroundStyle(mint)}
                    // The last answer fills the row at once when it scrolls back in.
                    BranchLabel(fact:fact ?? FolderFacts.known(s.folder))
                }.font(.caption2).lineLimit(1)
                Text(s.summary).foregroundStyle(Color(white:0.75)).lineLimit(1).font(.system(size:12))
            }
            Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(11).surface(14,hover:hover)
            .overlay(alignment:.leading) {ColorBar(color:color).padding(.vertical,12).padding(.leading,4)}
            .contentShape(Rectangle()).onHover { hover = $0 }
            .reading(s.folder,after:s.time,into:$fact)
    }
}

struct SessionList:View {
    @Bindable var store:Store
    @Environment(\.activityClock) private var clock
    @LocalState private var hits = [String:String]()
    @LocalState private var searched = ""
    @LocalState private var searching = false
    @FocusState private var listFocused: Bool
    @LocalState private var highlighted: String?
    private var active: Bool {
        store.page == .sessions && store.screen == .home && store.trustAsk == nil && !store.choosing
    }

    private func open(_ session: Session) {
        highlighted = session.id
        store.selected = session.id
        store.screen = .detail
        store.notice = ""
    }

    private func key(_ press: KeyPress,_ filtered: [Session],_ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard active,listFocused,!(NSApp?.keyWindow?.firstResponder is NSTextView),
              let action = SessionKey(press.key,press.modifiers) else {return .ignored}
        if action == .open {
            guard press.phase == .down,let session = filtered.first(where:{ $0.id == highlighted }) else {return .ignored}
            open(session)
        } else if let row = action.destination(highlighted,in:filtered) {
            highlighted = row.id
            proxy.scrollTo(row.id)
        }
        return .handled
    }

    private var tagMenu: some View {
        Menu {
            Button("All tags") {store.tagFilter = nil}
            Divider()
            ForEach(store.sessionTags,id:\.self) { tag in
                Button((store.tagFilter == tag ? "✓ ":"")+tag) {store.tagFilter = tag}
            }
        } label: {Image(systemName:store.tagFilter == nil ? "tag":"tag.fill").foregroundStyle(store.tagFilter == nil ? muted:mint).frame(width:26,height:26)}
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Filter by tag").help("Filter by tag")
    }

    private func searchInside() {
        let words = store.query
        guard words.trimmingCharacters(in:.whitespaces).count > 1,!searching else {return}
        searching = true
        Task {
            let accounts = store.accounts
            let found = await Task.detached(priority:.userInitiated) {SessionSearch.find(words,accounts:accounts)}.value
            hits = found;searched = words;searching = false
        }
    }
    var body:some View {
        let now = store.activityRange == .all ? Date.now : (clock?.ageReference ?? .now)
        let archived = store.archivedIDs(at:now)
        // A search also finds what is in the archive.
        let listed = store.query.isEmpty || store.showArchived ? store.listed(at:now,archived):store.recentSessions(at:now)
        let filtered = store.pinnedFirst(listed.filter { s in
            store.shows(s) &&
            (store.providerFilter == nil || s.agent == store.providerFilter) &&
            (store.query.isEmpty || (searched == store.query && hits[s.id] != nil) || (s.folder+" "+s.agent.rawValue+" "+s.summary+" "+(store.name(s) ?? "")).localizedCaseInsensitiveContains(store.query))
        })
        HStack(spacing:7) {
            Image(systemName:"magnifyingglass").foregroundStyle(muted)
            TextField("Search sessions",text:$store.query).textFieldStyle(.plain).onSubmit(searchInside)
            if !store.query.isEmpty {Glyph("xmark.circle.fill","Clear"){store.query = ""}}
            Menu {
                // Buttons stay available when the panel is not the key window.
                Button("All providers") {store.providerFilter = nil}
                Divider()
                ForEach(Agent.allCases){a in Button(a.rawValue) {store.providerFilter = a}}
            } label: {
                HStack(spacing:6) {
                    Text(store.providerFilter?.rawValue ?? "All providers").lineLimit(1)
                    Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                }.contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Provider")
            if !store.sessionTags.isEmpty {tagMenu}
            Glyph("trash","Clean up old sessions") {store.cleaning = true}
        }.padding(.horizontal,10).frame(height:36).surface(10)
            // Subagents have logs of their own, and their cost belongs to the session.
            .onAppear {store.loadUsage(olderThan:300)}
        ArchiveLine(store:store)
        if let tag = store.tagFilter {
            HStack {
                Label(tag,systemImage:"tag.fill").font(.caption).foregroundStyle(mint).lineLimit(1)
                Glyph("xmark","Show all tags") {store.tagFilter = nil}
                Spacer()
            }
        }
        if !store.query.isEmpty {
            HStack(spacing:8) {
                if searching {ProgressView().controlSize(.mini)}
                Text(searching ? "Reading past conversations…":searched == store.query ? "\(filtered.filter { hits[$0.id] != nil }.count) conversations contain this":"Matches project, agent and latest message.").font(.caption).foregroundStyle(muted)
                Spacer(minLength:4)
                if searched != store.query && !searching {Button("Search inside conversations") {searchInside()}.buttonStyle(Press()).help("Codex and Claude Code logs on this Mac")}
            }
        }
        if filtered.isEmpty {
            VStack(spacing:10) {
                Image(systemName:"rectangle.stack").font(.title).foregroundStyle(muted)
                Text(store.reading ? "Reading sessions…":store.showArchived && archived.isEmpty ? "The archive is empty":"No matching sessions").font(.headline)
                if store.activityRange != .all && !store.reading {
                    Button("Show all time") {store.activityRange = .all}.buttonStyle(Press())
                } else if store.showArchived {
                    Button("Hide archived sessions") {store.showArchived = false}.buttonStyle(Press())
                } else {
                    Text("Start a chat or change the filters.").foregroundStyle(muted)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            let pins = Set(filtered.lazy.filter { store.isPinned($0) }.map(\.id))
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing:7) {
                    ForEach(filtered) { s in
                        sessionButton(s,archived:archived.contains(s.id),pins:pins)
                        #if QUINDEO_MOTION
                        .onAppear {MotionProbe.probe?.visibleRows.insert(s.id)}
                        #endif
                    }
                }
            }
            .focusable(active)
            .focused($listFocused)
            .focusEffectDisabled()
            .onChange(of:active,initial:true) { _,enabled in
                if enabled,!(NSApp?.keyWindow?.firstResponder is NSTextView) {listFocused = true}
            }
            .onKeyPress(phases:[.down,.repeat]) { key($0,filtered,proxy) }
            #if QUINDEO_MOTION
            .onReceive(NotificationCenter.default.publisher(for:Notification.Name("QuindeoScrollProbe"))) { message in
                if let idx = message.object as? Int, filtered.indices.contains(idx) {
                    withAnimation(.linear(duration:0.46)) {proxy.scrollTo(filtered[idx].id,anchor:.top)}
                }
            }
            #endif
            }
        }
    }
    private func sessionButton(_ s: Session,archived: Bool,pins: Set<String>) -> some View {
        let selected = highlighted == s.id && listFocused && active
        return Button {open(s)} label:{
            VStack(alignment:.leading,spacing:4) {
                SessionRow(s:s,name:store.name(s),pinned:store.isPinned(s),notes:store.notes(s),color:store.projectColor(s.folder),archived:archived)
                if searched == store.query,let text = hits[s.id] {Text(verbatim:text).font(.system(size:11.5)).foregroundStyle(mint).lineLimit(2).padding(.horizontal,11)}
            }
        }.buttonStyle(.plain)
            .overlay {if selected {RoundedRectangle(cornerRadius:14).strokeBorder(mint,lineWidth:1.5).allowsHitTesting(false)}}
            .accessibilityAddTraits(selected ? .isSelected:[])
            .contextMenu {
                PinButtons(store:store,session:s,shown:pins)
                ReminderButton(store:store,session:s)
                ArchiveButton(store:store,session:s,archived:archived)
                Divider()
                ProjectColorMenu(store:store,folder:s.folder)
            }
    }
}

enum SessionKey {
    case previous, next, open
    init?(_ key: KeyEquivalent,_ modifiers: EventModifiers) {
        let flags = modifiers.intersection([.control,.option,.command,.shift])
        if flags.isEmpty {
            switch key {
            case .upArrow: self = .previous
            case .downArrow: self = .next
            case .return: self = .open
            default: return nil
            }
        } else if flags == .control && key == "n" {self = .next}
        else if flags == .control && key == "p" {self = .previous}
        else {return nil}
    }

    func destination(_ id: String?,in rows: [Session]) -> Session? {
        guard !rows.isEmpty,self != .open else {return nil}
        guard let i = rows.firstIndex(where:{ $0.id == id }) else {return self == .next ? rows.first:rows.last}
        return rows[min(rows.count-1,max(0,i+(self == .next ? 1:-1)))]
    }
}
