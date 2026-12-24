import SwiftUI
struct SessionRow:View {
    let s:Session
    var name:String? = nil
    var pinned = false
    @LocalState private var hover = false
    var body:some View {
        HStack(spacing:11) {
            AgentIcon(agent:s.agent)
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:6) {
                    if pinned {Image(systemName:"pin.fill").font(.system(size:9)).foregroundStyle(mint).accessibilityLabel("Pinned")}
                    Text(verbatim:name ?? s.project).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                    Text((name == nil ? "":s.project+" · ")+s.agent.rawValue+(s.host.map { " on "+Machine(host:$0).title } ?? "")).font(.caption).foregroundStyle(muted).lineLimit(1)
                    Spacer()
                    if s.status == .working { Dot();Text("Working").foregroundStyle(mint).font(.caption) }
                    else { ActivityAge(date:s.time).font(.caption).foregroundStyle(muted).lineLimit(1) }
                }
                Text(s.duration+" · "+s.tokenText+(s.costText.map{" · "+$0} ?? "")).font(.caption2).foregroundStyle(muted)
                Text(s.summary).foregroundStyle(Color(white:0.75)).lineLimit(1).font(.system(size:12))
            }
            Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(11).surface(14,hover:hover)
            .contentShape(Rectangle()).onHover { hover = $0 }
    }
}

struct SessionList:View {
    @Bindable var store:Store
    @Environment(\.activityClock) private var clock
    @LocalState private var hits = [String:String]()
    @LocalState private var searched = ""
    @LocalState private var searching = false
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
        let filtered = store.pinnedFirst(store.recentSessions(at:now).filter { s in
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
            Glyph("archivebox","Clean up old sessions") {store.cleaning = true}
        }.padding(.horizontal,10).frame(height:36).surface(10)
            // Subagents have logs of their own, and their cost belongs to the session.
            .onAppear {store.loadUsage(olderThan:300)}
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
                Text(store.reading ? "Reading sessions…":"No matching sessions").font(.headline)
                if store.activityRange != .all && !store.reading {
                    Button("Show all time") {store.activityRange = .all}.buttonStyle(Press())
                } else {
                    Text("Start a chat or change the filters.").foregroundStyle(muted)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing:7) {
                    ForEach(filtered) { s in
                        Button {store.selected = s.id;store.screen = .detail;store.notice = ""} label:{
                            VStack(alignment:.leading,spacing:4) {
                                SessionRow(s:s,name:store.name(s),pinned:store.isPinned(s))
                                if searched == store.query,let text = hits[s.id] {Text(verbatim:text).font(.system(size:11.5)).foregroundStyle(mint).lineLimit(2).padding(.horizontal,11)}
                            }
                        }.buttonStyle(.plain).contextMenu {Button(store.isPinned(s) ? "Unpin":"Pin to the top") {store.pin(s)}}
                        #if QUINDEO_MOTION
                        .onAppear {MotionProbe.probe?.visibleRows.insert(s.id)}
                        #endif
                    }
                }
            }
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
}
