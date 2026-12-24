import SwiftUI

/// Work the user lines up. Quindeo starts tasks in order, a few at a time.
struct BoardTask: Identifiable, Codable, Equatable {
    var id = UUID()
    var agent: Agent
    var folder: String
    var text: String
    var image: URL?
    var separate = false
    var issue: Issue?
    var created = Date()
    var started: Date?
    /// The chat doing the work.
    var session = ""
    /// Why it hasn't started, or why it couldn't.
    var note = ""
    var options: ChatOptions?
    var copyBranch: CopyBranch?

    var title: String { issue?.title ?? text.split(whereSeparator:\.isNewline).first.map(String.init) ?? "Task" }
}

enum TaskState: String {
    case waiting = "Up next", needsYou = "Needs you", running = "Running", done = "Finished", failed = "Failed", stopped = "Stopped"
    var active: Bool { self == .running || self == .needsYou }
}

enum TasksTab: String, CaseIterable { case board = "Board", recurring = "Recurring", chats = "Chats" }

extension Store {
    static let taskSlots = 1...8

    /// Read from the chat, so a follow-up or a correction shows here too.
    func state(_ task: BoardTask) -> TaskState {
        guard task.started != nil else {return .waiting}
        if startingTasks.contains(task.id) {return .running}
        let id = task.session
        guard !id.isEmpty else {return .stopped}
        if requests.contains(where:{ $0.sessionID == id }) {return .needsYou}
        if checkProcesses[id] != nil || runs.values.contains(where:{ $0.session.id == id }) {return .running}
        guard let session = sessions.first(where:{ $0.id == id }) else {return .stopped}
        switch session.status {
        case .working: return .running
        case .failed: return .failed
        case .stopped: return .stopped
        // A turn that was cut off never finished.
        case .idle: return session.phase == .working ? .stopped:.done
        case .finished: return .done
        }
    }

    func addTask() {
        let text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty,!folder.isEmpty else {return}
        if let place = ([folder]+(composed.also ?? [])).first(where:{ !trusts($0) }) {trusting(place) { [weak self] in self?.addTask() };return}
        var task = BoardTask(agent:agent,folder:folder,text:text,image:attachment,separate:separate && continuing == nil,issue:chosenIssue)
        task.options = composed
        task.copyBranch = task.separate ? copyBranch:nil
        var all = local.tasks ?? []
        if let editingTask,let index = all.firstIndex(where:{ $0.id == editingTask && $0.started == nil }) {
            task.id = editingTask;task.created = all[index].created
            all[index] = task
        } else {all.append(task)}
        local.tasks = all;local.save()
        goHome();page = .chats;tasksTab = .board
        startTasks()
    }
    func edit(_ task: BoardTask) {
        startNew(task.agent)
        folder = task.folder;draft = task.text;attachment = task.image;separate = task.separate
        copyBranch = task.copyBranch
        chosenIssue = task.issue;editingTask = task.id;load(task.options)
    }
    func removeTask(_ task: BoardTask) {
        local.tasks?.removeAll { $0.id == task.id };local.save()
        startTasks()
    }
    func clearTasks() {
        local.tasks?.removeAll { $0.started != nil && !state($0).active };local.save()
    }
    /// Moves a waiting task one place among the waiting ones.
    func move(_ task: BoardTask,by step: Int) {
        guard var all = local.tasks else {return}
        let waiting = all.indices.filter { all[$0].started == nil }
        guard let place = waiting.firstIndex(where:{ all[$0].id == task.id }),waiting.indices.contains(place+step) else {return}
        all.swapAt(waiting[place],waiting[place+step])
        local.tasks = all;local.save()
    }

    /// `only` starts one task now, whatever else is running.
    func startTasks(only chosen: UUID? = nil,now: Date = .now) {
        taskTimer?.invalidate();taskTimer = nil
        guard !quitting,let tasks = local.tasks,tasks.contains(where:{ $0.started == nil }) else {return}
        if chosen == nil && (tasksPaused || countingBudgets) {return}
        if let task = tasks.first(where:{ $0.id == chosen }),!trusts(task.folder),FileManager.default.fileExists(atPath:task.folder) {
            trusting(task.folder) { [weak self] in self?.startTasks(only:chosen) }
            return
        }
        var free = taskLimit-tasks.filter { state($0).active }.count
        var busy = [String](), wait: Date?
        for task in tasks where task.started == nil && (chosen == nil || task.id == chosen) {
            guard chosen != nil || free > 0 else {break}
            guard let index = local.tasks?.firstIndex(where:{ $0.id == task.id }) else {continue}
            var note = ""
            if !installed.contains(task.agent) {note = "\(task.agent.rawValue) isn’t installed."}
            else if !FileManager.default.fileExists(atPath:task.folder) {note = "Its folder is gone."}
            else if !trusts(task.folder) {note = "Waiting for you to trust its folder. Press Start now to choose."}
            else if let open = blocked(task.agent,account(task.agent,in:task.folder),now:now) {
                note = "Waiting for \(task.agent.short)’s plan limit, which resets "+PlanReader.moment(open,now:now)+"."
                wait = min(wait ?? open,open)
            } else if let over = overBudget(task.agent,task.folder,now:now) {note = over}
            // Two agents in one folder would edit over each other.
            else if chosen == nil && !task.separate && (busy.contains(task.folder) || working(in:task.folder) != nil) {note = "Waiting for the other agent in this folder."}
            guard note.isEmpty else {
                if local.tasks?[index].note != note {local.tasks?[index].note = note;local.save()}
                continue
            }
            local.tasks?[index].note = "";local.tasks?[index].started = now;local.save()
            free -= 1
            if !task.separate {busy.append(task.folder)}
            begin(task)
        }
        if let wait {
            let timer = Timer(timeInterval:max(1,wait.timeIntervalSince(now)+60),repeats:false) { [weak self] _ in self?.startTasks() }
            timer.tolerance = 10
            RunLoop.main.add(timer,forMode:.common)
            taskTimer = timer
        }
    }

    private func begin(_ task: BoardTask) {
        startingTasks.insert(task.id)
        let started: (Result<Run?,ChangeFailure>)->Void = { [weak self] result in
            guard let self else {return}
            self.startingTasks.remove(task.id)
            guard let index = self.local.tasks?.firstIndex(where:{ $0.id == task.id }) else {return}
            switch result {
            case .success(let run):
                self.local.tasks?[index].session = run?.session.id ?? ""
                if let run,let issue = task.issue {self.link(issue,to:run.session.id)}
            case .failure(let failure): self.local.tasks?[index].note = failure.message
            }
            self.local.save()
        }
        if task.separate {startSeparate(task.agent,task.folder,task.text,task.image,name:task.title,from:task.copyBranch,options:task.options,started:started)}
        else {started(.success(launch(task.agent,task.folder,task.text,task.image,nil,foreground:false,options:task.options)))}
    }
}

struct TasksView: View {
    @Bindable var store: Store
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:6) {
                ForEach(TasksTab.allCases,id:\.self) { tab in
                    Button(tab.rawValue) {store.tasksTab = tab}.buttonStyle(Press(primary:store.tasksTab == tab))
                }
                Spacer(minLength:4)
                if store.tasksTab == .board {
                    Glyph("minus","Run fewer at once") {store.taskLimit -= 1}.disabled(store.taskLimit == Store.taskSlots.lowerBound)
                    Text("\(store.taskLimit) at once").font(.system(size:12,weight:.medium)).monospacedDigit()
                    Glyph("plus","Run more at once") {store.taskLimit += 1;store.startTasks()}.disabled(store.taskLimit == Store.taskSlots.upperBound)
                    Glyph(store.tasksPaused ? "play.fill":"pause.fill",store.tasksPaused ? "Resume the board":"Start no new tasks",store.tasksPaused ? amber:muted) {
                        store.tasksPaused.toggle();store.startTasks()
                    }
                }
            }
            switch store.tasksTab {
            case .board: BoardView(store:store)
            case .recurring: JobList(store:store)
            case .chats: ChatList(store:store)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

private struct BoardView: View {
    let store: Store
    var body: some View {
        let tasks = store.local.tasks ?? []
        let states = Dictionary(tasks.map { ($0.id,store.state($0)) }) { a, _ in a }
        let active = tasks.filter { states[$0.id]?.active == true }.sorted { states[$0.id] == .needsYou && states[$1.id] != .needsYou }
        let waiting = tasks.filter { $0.started == nil }
        let ended = tasks.filter { $0.started != nil && states[$0.id]?.active != true }.sorted { ($0.started ?? .distantPast) > ($1.started ?? .distantPast) }
        if tasks.isEmpty {
            VStack(alignment:.leading,spacing:6) {
                Text("Line up work here").font(.system(size:16,weight:.semibold))
                Text("In New chat, write a task and choose Add to tasks. Quindeo starts them in order, \(store.taskLimit) at a time, and waits when a folder is busy or a plan limit is reached.")
                    .font(.system(size:12.5)).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(14).surface()
        }
        ScrollView {
            LazyVStack(alignment:.leading,spacing:7) {
                if store.tasksPaused && !waiting.isEmpty {Text("Paused. Running tasks go on, and no new ones start.").font(.caption).foregroundStyle(amber)}
                section("Running",active,states)
                section("Up next",waiting,states)
                if !ended.isEmpty {
                    HStack {
                        Caption("Ended")
                        Spacer()
                        Button("Clear") {store.clearTasks()}.buttonStyle(.plain).font(.system(size:11.5,weight:.medium)).foregroundStyle(muted).help("Remove these from the board. Their chats stay.")
                    }.padding(.top,4)
                    ForEach(ended) { TaskRow(store:store,task:$0,state:states[$0.id] ?? .done) }
                }
            }.padding(.trailing,4)
        }
    }
    @ViewBuilder private func section(_ title: String,_ tasks: [BoardTask],_ states: [UUID:TaskState]) -> some View {
        if !tasks.isEmpty {
            Caption(title).padding(.top,2)
            ForEach(tasks) { task in
                TaskRow(store:store,task:task,state:states[task.id] ?? .waiting,first:task.id == tasks.first?.id,last:task.id == tasks.last?.id)
            }
        }
    }
}

private struct TaskRow: View {
    let store: Store
    let task: BoardTask
    let state: TaskState
    var first = true
    var last = true
    @LocalState private var hover = false
    var body: some View {
        let session = store.sessions.first { $0.id == task.session && !task.session.isEmpty }
        HStack(spacing:4) {
            Button {
                if state == .needsYou,let request = store.requests.firstIndex(where:{ $0.sessionID == task.session }) {
                    // The review shows the first request.
                    store.requests.insert(store.requests.remove(at:request),at:0);store.screen = .approval
                }
                else if let session {store.selected = session.id;store.screen = .detail;store.notice = ""}
                else if state == .waiting {store.edit(task)}
            } label:{
                HStack(spacing:9) {
                    AgentIcon(agent:task.agent,size:27)
                    VStack(alignment:.leading,spacing:2) {
                        Text(verbatim:(task.issue.map { $0.label+" " } ?? "")+task.title).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                        Text(verbatim:detail(session)).font(.system(size:11.5)).foregroundStyle(task.note.isEmpty ? muted:amber).lineLimit(1).help(detail(session))
                    }
                    Spacer(minLength:4)
                    if state != .waiting {
                        Text(state.rawValue).font(.caption).foregroundStyle(state == .running || state == .done ? mint:amber)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if state == .waiting {
                Glyph("arrow.up","Move up") {store.move(task,by:-1)}.disabled(first).opacity(first ? 0.3:1)
                Glyph("arrow.down","Move down") {store.move(task,by:1)}.disabled(last).opacity(last ? 0.3:1)
                Glyph("play","Start now") {store.startTasks(only:task.id)}
            }
            if !state.active {Glyph("xmark","Remove from the board") {store.removeTask(task)}}
        }.padding(.leading,9).padding(.trailing,5).padding(.vertical,7).surface(11,hover:hover).onHover { hover = $0 }
    }
    private func detail(_ session: Session?) -> String {
        if !task.note.isEmpty {return task.note}
        let place = URL(fileURLWithPath:task.folder).lastPathComponent+(task.separate ? ", separate copy":"")
        guard let session else {return place}
        if state == .running {return place+" · "+(session.activity.isEmpty ? session.duration:session.activity)}
        return place+(session.last.isEmpty ? "":" · "+session.last.replacingOccurrences(of:"\n",with:" "))
    }
}
