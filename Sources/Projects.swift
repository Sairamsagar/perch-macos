import SwiftUI

/// Projects the user looks at together, such as the ones for work.
struct Space: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var folders = [String]()
}

/// Everything Quindeo knows about one folder, put together from its sessions.
struct Project: Identifiable, Equatable {
    let folder: String
    var sessions = [Session]()
    var working = 0
    var waiting = 0
    var tasks = 0
    /// What the last 30 days cost, or would have through the API.
    var cost = 0.0
    var id: String { folder }
    var name: String { URL(fileURLWithPath:folder).lastPathComponent }
    var latest: Date { sessions.first?.time ?? .distantPast }
    var agents: [Agent] {
        sessions.reduce(into:[Agent]()) { if !$0.contains($1.agent) {$0.append($1.agent)} }
    }
}

enum SessionsTab: String, CaseIterable { case sessions = "Sessions", projects = "Projects" }

enum ActivityRange: Int, CaseIterable {
    case all = 0, day = 1, threeDays = 3, week = 7, thirtyDays = 30
    var title: String {
        self == .all ? "All time":self == .day ? "Last 24 hours":"Last \(rawValue) days"
    }
    var short: String { self == .all ? "All time":self == .day ? "24h":"\(rawValue)d" }
}

extension Store {
    /// Apply the same rolling window before grouping or searching. Keep live work
    /// and pending follow-ups available even when the last reply is older.
    func recentSessions(at now: Date) -> [Session] {
        guard activityRange != .all else {return sessions}
        let since = now.addingTimeInterval(-Double(activityRange.rawValue)*86400)
        var pending = Set(requests.map(\.sessionID))
        pending.formUnion(local.queue.map { $0.session.id })
        pending.formUnion(runs.values.map { $0.session.id })
        pending.formUnion(checkProcesses.keys)
        return sessions.filter { $0.time >= since || $0.status == .working || pending.contains($0.id) }
    }
    /// The space being shown. Nil shows every project.
    var space: Space? { local.spaces?.first { $0.id == spaceID } }
    /// Whether the chosen space and project include a session.
    func shows(_ session: Session) -> Bool {
        let folder = settingsFolder(session.folder)
        if let projectFilter,folder != projectFilter {return false}
        if let tagFilter,!notes(session).tags.contains(tagFilter) {return false}
        return space.map { $0.folders.contains(folder) } ?? true
    }
    /// The busiest projects first, then the latest.
    func projects(now: Date = .now) -> [Project] {
        var found = [String:Project]()
        let asked = Dictionary(grouping:requests,by:\.sessionID)
        for session in listed(at:now,archivedIDs(at:now)) where !session.folder.isEmpty && session.parent.isEmpty {
            let folder = settingsFolder(session.folder)
            found[folder,default:Project(folder:folder)].sessions.append(session)
            if session.status == .working {found[folder]?.working += 1}
            if let count = asked[session.id]?.count {found[folder]?.waiting += count}
        }
        for task in local.tasks ?? [] where task.started == nil && !showArchived {found[settingsFolder(task.folder),default:Project(folder:settingsFolder(task.folder))].tasks += 1}
        let since = Calendar.current.date(byAdding:.day,value:-30,to:now) ?? .distantPast
        for row in usageRows where row.day >= since && found[settingsFolder(row.folder)] != nil {found[settingsFolder(row.folder)]?.cost += row.cost.estimate}
        // A space can also contain projects with no activity yet.
        if activityRange == .all && !showArchived {
            for folder in space?.folders ?? [] where found[folder] == nil {found[folder] = Project(folder:folder)}
        }
        return found.values.map { project in
            var project = project
            project.sessions.sort { $0.time > $1.time }
            return project
        }.filter { space?.folders.contains($0.folder) ?? true }
            .sorted { a,b in
                let first = a.waiting > 0 ? 2:a.working > 0 ? 1:0, second = b.waiting > 0 ? 2:b.working > 0 ? 1:0
                return first != second ? first > second:a.latest != b.latest ? a.latest > b.latest:a.folder < b.folder
            }
    }
    func addSpace(_ name: String,with folder: String? = nil) {
        let name = String(name.trimmingCharacters(in:.whitespacesAndNewlines).prefix(40))
        guard !name.isEmpty else {return}
        let made = Space(name:name,folders:folder.map { [$0] } ?? [])
        local.spaces = (local.spaces ?? [])+[made];local.save()
        if folder == nil {spaceID = made.id}
    }
    func toggle(_ folder: String,in space: Space) {
        guard let index = local.spaces?.firstIndex(where:{ $0.id == space.id }) else {return}
        if local.spaces?[index].folders.contains(folder) == true {local.spaces?[index].folders.removeAll { $0 == folder }}
        else {local.spaces?[index].folders.append(folder)}
        local.save()
    }
    func remove(_ space: Space) {
        local.spaces?.removeAll { $0.id == space.id };local.save()
        if spaceID == space.id {spaceID = nil}
    }
    func startNew(in folder: String,_ agent: Agent? = nil) {
        startNew(agent)
        self.folder = folder
    }
}

/// Chooses between single sessions and whole projects, and which space to show.
struct SpaceBar: View {
    @Bindable var store: Store
    @LocalState private var naming = false
    @LocalState private var name = ""
    @FocusState private var focused: Bool
    private func chip(_ title: String,_ chosen: Bool,_ action: @escaping ()->Void) -> some View {
        Button(action:action) {
            Text(verbatim:title).font(.system(size:11.5,weight:chosen ? .semibold:.medium)).foregroundStyle(chosen ? mint:.white).lineLimit(1)
                .padding(.horizontal,9).frame(height:26).background(chosen ? mint.opacity(0.15):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected:[])
    }
    var body: some View {
        HStack(spacing:5) {
            ForEach(SessionsTab.allCases,id:\.self) { tab in
                Button(tab.rawValue) {store.sessionsTab = tab;if tab == .projects {store.projectFilter = nil}}.buttonStyle(Press(primary:store.sessionsTab == tab))
            }
            Rectangle().fill(hairline).frame(width:1,height:18).padding(.horizontal,3)
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:5) {
                    if !(store.local.spaces ?? []).isEmpty {chip("All",store.space == nil) {store.spaceID = nil}}
                    ForEach(store.local.spaces ?? []) { space in
                        chip(space.name,store.spaceID == space.id) {store.spaceID = space.id}
                            .contextMenu {Button("Remove this space") {store.remove(space)}}
                    }
                    if naming {
                        TextField("Name, such as Work",text:$name).textFieldStyle(.plain).font(.system(size:12)).focused($focused).frame(width:130).padding(.horizontal,8).frame(height:26).background(card,in:RoundedRectangle(cornerRadius:8))
                            .onSubmit {store.addSpace(name);name = "";naming = false;store.sessionsTab = .projects}
                        Glyph("xmark","Cancel") {name = "";naming = false}
                    } else {Glyph("plus","Add a space, a group of projects") {naming = true;focused = true}}
                }
            }
            ArchiveToggle(store:store)
            activityMenu
            if let folder = store.projectFilter {
                HStack(spacing:3) {
                    Text(verbatim:URL(fileURLWithPath:folder).lastPathComponent).font(.system(size:11.5,weight:.semibold)).foregroundStyle(mint).lineLimit(1)
                    Glyph("xmark","Show every project") {store.projectFilter = nil}
                }.padding(.leading,9).frame(height:26).background(mint.opacity(0.13),in:RoundedRectangle(cornerRadius:8))
            }
        }
    }
    private var activityMenu: some View {
        let range = store.activityRange
        return Menu {
            Text("Last activity")
            ForEach(ActivityRange.allCases,id:\.self) { value in
                Button((value == range ? "✓ ":"")+value.title) {store.activityRange = value}
            }
        } label: {
            HStack(spacing:4) {
                Image(systemName:"clock")
                Text(range.short)
            }.font(.system(size:11.5,weight:.medium)).foregroundStyle(range == .all ? muted:mint)
                .padding(.horizontal,7).frame(height:26)
                .background(range == .all ? Color.white.opacity(0.06):mint.opacity(0.13),in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("Last activity").accessibilityValue(range.title)
            .help("Filter by last activity. Running sessions, requests and queued work stay visible.")
    }
}

struct ProjectList: View {
    let store: Store
    @Environment(\.activityClock) private var clock
    @LocalState private var note: MoveNote?
    var body: some View {
        let now = store.activityRange == .all ? Date.now : (clock?.ageReference ?? .now)
        let projects = store.projects(now:now)
        ArchiveLine(store:store)
        if let note {
            HStack(alignment:.top,spacing:8) {
                Text(verbatim:note.text).font(.system(size:12)).fixedSize(horizontal:false,vertical:true)
                Spacer(minLength:4)
                if let move = note.move,store.lastMove(to:move.new) == move {Button("Undo") {store.undoMove(move);self.note = nil}.buttonStyle(Press())}
                Glyph("xmark","Hide this note") {self.note = nil}
            }.padding(10).surface(11)
        }
        if projects.isEmpty && store.activityRange != .all && !store.reading {
            VStack(spacing:8) {
                Text("No projects with recent activity").font(.headline)
                Button("Show all time") {store.activityRange = .all}.buttonStyle(Press())
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else if projects.isEmpty {
            VStack(spacing:8) {
                Text(store.reading ? "Reading sessions…":store.showArchived ? "Nothing archived here":store.space == nil ? "No projects yet":"This space is empty").font(.headline)
                if !store.reading && !store.showArchived {Text(store.space == nil ? "A folder shows up here after its first session.":"Choose All, then use the folder button on a project to add it here.").foregroundStyle(muted).multilineTextAlignment(.center)}
                if let space = store.space,!store.showArchived {Button("Remove this space") {store.remove(space)}.buttonStyle(Press())}
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            ScrollView {
                LazyVStack(spacing:7) {ForEach(projects) {ProjectRow(store:store,project:$0,note:$note)}}.padding(.trailing,4)
            }.onAppear {store.loadUsage(olderThan:300)}
        }
    }
}

private struct ProjectRow: View {
    let store: Store
    let project: Project
    @Binding var note: MoveNote?
    @LocalState private var fact: FolderFact?
    private var missing: Bool { (fact ?? FolderFacts.known(project.folder))?.missing == true }
    private var line: String {
        var parts = ["\(project.sessions.count) session"+(project.sessions.count == 1 ? "":"s")]
        if project.tasks > 0 {parts.append("\(project.tasks) up next")}
        if project.cost >= 0.01 {parts.append(project.cost.formatted(.currency(code:"USD"))+" in 30 days")}
        return parts.joined(separator:"  ·  ")
    }
    private func find() {if let found = store.findMoved(project.folder) {note = found}}
    @ViewBuilder private var actions: some View {
        ProjectColorMenu(store:store,folder:project.folder)
        MovedFolderButtons(store:store,folder:project.folder,missing:missing) {note = $0}
    }
    var body: some View {
        HStack(spacing:10) {
            Button {store.projectFilter = project.folder;store.sessionsTab = .sessions} label:{
                HStack(spacing:10) {
                    HStack(spacing:-7) {ForEach(project.agents.prefix(3)) {AgentIcon(agent:$0,size:26).background(card,in:RoundedRectangle(cornerRadius:8))}}.frame(minWidth:26,alignment:.leading)
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:6) {
                            Text(verbatim:project.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                            if project.waiting > 0 {Text("Needs you").font(.caption.weight(.semibold)).foregroundStyle(amber)}
                            else if project.working > 0 {Dot();Text("\(project.working) working").font(.caption).foregroundStyle(mint)}
                        }
                        HStack(spacing:6) {
                            if missing {Text("Folder not found").foregroundStyle(amber).fixedSize()}
                            Text(line).foregroundStyle(muted)
                            BranchLabel(fact:fact ?? FolderFacts.known(project.folder))
                        }.font(.caption).lineLimit(1)
                        if let last = project.sessions.first {Text(verbatim:last.summary).font(.system(size:12)).foregroundStyle(Color(white:0.75)).lineLimit(1)}
                    }
                    Spacer(minLength:4)
                    if project.latest > .distantPast {ActivityAge(date:project.latest).font(.caption).foregroundStyle(muted)}
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(project.folder)
            if missing {Glyph("questionmark.folder","Find the moved folder",amber,action:find)}
            else if Remote.split(project.folder) == nil {Glyph("plus.bubble","New chat in this project") {store.startNew(in:project.folder,project.agents.first)}}
            if !(store.local.spaces ?? []).isEmpty {
                Menu {
                    ForEach(store.local.spaces ?? []) { space in
                        Button((space.folders.contains(project.folder) ? "✓ ":"")+space.name) {store.toggle(project.folder,in:space)}
                    }
                } label:{Image(systemName:"folder.badge.plus").font(.system(size:13,weight:.medium)).foregroundStyle(muted).frame(width:26,height:26).contentShape(Rectangle())}
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Choose its spaces").accessibilityLabel("Choose its spaces")
            }
            Menu {actions} label:{Image(systemName:"ellipsis.circle").font(.system(size:13,weight:.medium)).foregroundStyle(muted).frame(width:26,height:26).contentShape(Rectangle())}
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Color and folder").accessibilityLabel("More for "+project.name)
        }.padding(10).surface(13)
            .overlay(alignment:.leading) {ColorBar(color:store.projectColor(project.folder)).padding(.vertical,11).padding(.leading,3.5)}
            .contextMenu {actions}
            .reading(project.folder,after:project.latest,into:$fact)
    }
}
