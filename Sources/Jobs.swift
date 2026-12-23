import SwiftUI

/// A message Quindeo sends to a new chat at set times.
struct Job: Identifiable, Codable, Equatable {
    var id = UUID()
    var agent: Agent
    var folder: String
    var text: String
    /// Each run works in its own copy of the project.
    var separate = false
    var hour = 9
    var minute = 0
    /// Calendar weekdays: 1 is Sunday.
    var days = [2,3,4,5,6]
    var enabled = true
    /// Runs due before this time are settled.
    var settled = Date()
    var note = ""
    var options: ChatOptions?

    static let latest = 6*3600.0

    func next(after date: Date,calendar: Calendar = .current) -> Date? {
        days.compactMap { day in
            calendar.nextDate(after:date,matching:DateComponents(hour:hour,minute:minute,weekday:day),matchingPolicy:.nextTime)
        }.min()
    }
    enum Due: Equatable {case no, run, missed(Date)}
    /// Several missed runs count as one, so a Mac that wakes doesn't start a burst.
    func due(_ now: Date,calendar: Calendar = .current) -> Due {
        guard enabled,var time = next(after:settled,calendar:calendar),time <= now else {return .no}
        while let later = next(after:time,calendar:calendar),later <= now {time = later}
        return now.timeIntervalSince(time) <= Self.latest ? .run:.missed(time)
    }
    var title: String { text.split(whereSeparator:\.isNewline).first.map(String.init) ?? "Job" }
    func schedule(_ calendar: Calendar = .current) -> String {
        let time = calendar.date(bySettingHour:hour,minute:minute,second:0,of:Date())?.formatted(date:.omitted,time:.shortened) ?? ""
        let set = Set(days)
        let when = set.count == 7 ? "Every day":set == Set(2...6) ? "Weekdays":set == [1,7] ? "Weekends":days.sorted().map { calendar.shortWeekdaySymbols[$0-1] }.joined(separator:", ")
        return when+" at "+time
    }
}

extension Store {
    func saveJob() {
        guard var job = jobDraft else {return}
        job.agent = agent;job.folder = folder;job.separate = separate;job.options = composed
        job.text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        job.settled = Date();job.note = "";job.enabled = true
        guard !job.text.isEmpty,!job.folder.isEmpty,!job.days.isEmpty else {return}
        if let place = ([job.folder]+(composed.also ?? [])).first(where:{ !trusts($0) }) {trusting(place) { [weak self] in self?.saveJob() };return}
        var all = local.jobs ?? []
        if let index = all.firstIndex(where:{ $0.id == job.id }) {all[index] = job} else {all.insert(job,at:0)}
        local.jobs = all;local.save()
        goHome();page = .chats;tasksTab = .recurring
        scheduleJobs()
    }
    func edit(_ job: Job) {
        startNew(job.agent)
        folder = job.folder;draft = job.text;separate = job.separate;jobDraft = job;load(job.options)
    }
    func update(_ job: Job) {
        guard let index = local.jobs?.firstIndex(where:{ $0.id == job.id }) else {return}
        local.jobs?[index] = job;local.save()
        scheduleJobs()
    }
    func removeJob(_ job: Job) {
        local.jobs?.removeAll { $0.id == job.id };local.save()
        scheduleJobs()
    }

    func runDueJobs(now: Date = .now) {
        guard !quitting,!countingBudgets else {return}
        for var job in local.jobs ?? [] {
            switch job.due(now) {
            case .no: continue
            case .missed(let time):
                job.settled = now
                job.note = "Missed "+time.formatted(date:.abbreviated,time:.shortened)+" because Quindeo wasn’t running or the Mac was asleep."
                update(job)
            case .run:
                job.settled = now
                job.note = ""
                start(&job)
                update(job)
            }
        }
        scheduleJobs()
    }
    func runNow(_ job: Job) {
        if !trusts(job.folder),FileManager.default.fileExists(atPath:job.folder) {trusting(job.folder) { [weak self] in self?.runNow(job) };return}
        var job = job
        job.note = "";start(&job);update(job)
        notice = job.note
    }

    private func start(_ job: inout Job) {
        var problem = ""
        if let key = jobRuns[job.id],runs[key] != nil {problem = "Skipped because the last run is still working."}
        else if job.agent.binary == nil {problem = "Skipped because \(job.agent.rawValue) isn’t installed."}
        else if !FileManager.default.fileExists(atPath:job.folder) {problem = "Skipped because its folder is gone."}
        else if !trusts(job.folder) {problem = "Skipped because you haven’t said that you trust its folder. Press Run now to choose."}
        else if let open = blocked(job.agent,account(job.agent,in:job.folder)) {problem = "Skipped because \(job.agent.short) is at its plan limit until "+open.formatted(date:.abbreviated,time:.shortened)+"."}
        else if let over = overBudget(job.agent,job.folder) {problem = "Skipped. "+over}
        guard problem.isEmpty else {
            job.note = problem
            card("Recurring job skipped",job.title+"\n"+problem,expand:false)
            return
        }
        if job.separate {
            let id = job.id, title = job.title
            startSeparate(job.agent,job.folder,job.text,nil,name:title,options:job.options,copied:nil) { [weak self] result in
                switch result {
                case .success(let run): self?.jobRuns[id] = run?.key
                case .failure(let failure): self?.card("Recurring job skipped",title+"\n"+failure.message,expand:false)
                }
            }
        }
        else {jobRuns[job.id] = launch(job.agent,job.folder,job.text,nil,nil,foreground:false,options:job.options)?.key}
    }

    func scheduleJobs() {
        jobTimer?.invalidate();jobTimer = nil
        guard !quitting,let next = (local.jobs ?? []).filter(\.enabled).compactMap({ $0.next(after:$0.settled) }).min() else {return}
        let timer = Timer(timeInterval:max(1,next.timeIntervalSinceNow+1),repeats:false) { [weak self] _ in self?.runDueJobs() }
        timer.tolerance = 5
        RunLoop.main.add(timer,forMode:.common)
        jobTimer = timer
    }
}

struct JobEditor: View {
    @Bindable var store: Store
    var body: some View {
        if let job = store.jobDraft {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:8) {
                    Text(store.local.jobs?.contains { $0.id == job.id } == true ? "Edit recurring job":"Recurring job").fontWeight(.medium)
                    Spacer()
                    DatePicker("Time",selection:Binding(get:{
                        Calendar.current.date(bySettingHour:job.hour,minute:job.minute,second:0,of:Date()) ?? Date()
                    },set:{
                        let parts = Calendar.current.dateComponents([.hour,.minute],from:$0)
                        store.jobDraft?.hour = parts.hour ?? 9;store.jobDraft?.minute = parts.minute ?? 0
                    }),displayedComponents:.hourAndMinute).labelsHidden().datePickerStyle(.field)
                    Glyph("xmark","Don’t repeat") {store.jobDraft = nil}
                }
                HStack(spacing:5) {
                    let first = Calendar.current.firstWeekday
                    ForEach((0..<7).map { (first-1+$0)%7+1 },id:\.self) { day in
                        let on = job.days.contains(day)
                        Button {
                            if on {store.jobDraft?.days.removeAll { $0 == day }} else {store.jobDraft?.days.append(day)}
                        } label:{
                            Text(Calendar.current.shortWeekdaySymbols[day-1]).font(.system(size:11.5,weight:on ? .semibold:.medium)).foregroundStyle(on ? mint:.white)
                                .frame(maxWidth:.infinity).frame(height:26).background(on ? mint.opacity(0.15):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
                    }
                }
                Text("Runs while Quindeo is open, up to 6 hours late if the Mac was asleep.")
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }.padding(10).surface(12)
        }
    }
}

struct JobList: View {
    let store: Store
    @LocalState private var deleting: UUID?
    var body: some View {
        let jobs = store.local.jobs ?? []
        if jobs.isEmpty {
            Text("A recurring job sends the same message to a new chat on the days you choose. Start one with Repeat on a schedule in New chat.")
                .foregroundStyle(muted).fixedSize(horizontal:false,vertical:true).padding(.vertical,8)
        }
        ScrollView { LazyVStack(spacing:7) {
            ForEach(jobs) { job in
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:9) {
                        AgentIcon(agent:job.agent,size:28)
                        VStack(alignment:.leading,spacing:2) {
                            Text(verbatim:job.title).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                            Text(URL(fileURLWithPath:job.folder).lastPathComponent+" · "+(job.enabled ? job.schedule():"Paused")).font(.caption).foregroundStyle(muted).lineLimit(1)
                        }
                        Spacer(minLength:4)
                        Glyph("play","Run now") {store.runNow(job)}
                        Glyph(job.enabled ? "pause":"arrow.clockwise",job.enabled ? "Pause":"Resume") {var next = job;next.enabled.toggle();next.settled = Date();store.update(next)}
                        Glyph("pencil","Edit") {store.edit(job)}
                        Glyph("trash","Delete") {deleting = deleting == job.id ? nil:job.id}
                    }
                    if !job.note.isEmpty {Text(job.note).font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
                    if deleting == job.id {
                        HStack {
                            Text("Delete this job? Its past chats stay.").font(.caption)
                            Spacer()
                            Button("Cancel") {deleting = nil}.buttonStyle(Press())
                            Button("Delete") {deleting = nil;store.removeJob(job)}.buttonStyle(Press(primary:true))
                        }
                    }
                }.padding(9).surface(12)
            }
        }.padding(.trailing,4) }
    }
}
