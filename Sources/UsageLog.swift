import SwiftUI
import UniformTypeIdentifiers

/// Tokens one session used on one day.
struct UsageRow: Equatable {
    var day: Date
    var agent: Agent
    var folder: String
    var session: String
    var model: String
    var usage: PromptUsage
    var cost = Cost()
    mutating func add(_ more: Cost) {cost += more;usage = cost.usage}
}

extension PromptUsage {
    /// Without input the provider had cached, which is most of it and costs far less.
    var fresh: Int { max(0,input-cached)+output }
}

/// One answer about a plan limit, kept to work out how fast it is used.
struct PlanSample: Codable, Equatable {
    var time: Date
    var agent: String
    var label: String
    var used: Double
    var reset: Date?
}

enum PlanLog {
    static let days = 60.0
    #if QUINDEO_TEST
    static var file = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-plan-"+UUID().uuidString)
    #else
    static var file: URL { URL(fileURLWithPath:Bridge.directory+"/plan-history.json") }
    #endif

    static func read(now: Date = .now) -> [PlanSample] {
        guard let data = try? Data(contentsOf:file),let all = try? JSONDecoder().decode([PlanSample].self,from:data) else {return []}
        return all.filter { now.timeIntervalSince($0.time) < days*86400 }
    }
    static func write(_ samples: [PlanSample]) {
        guard let data = try? JSONEncoder().encode(samples) else {return}
        try? data.write(to:file,options:.atomic)
        try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
    }
    /// Adds an answer when it says something new, or once an hour.
    static func adding(_ report: PlanReport,to samples: [PlanSample],now: Date = .now) -> [PlanSample] {
        var samples = samples
        for window in report.windows {
            guard let used = window.used else {continue}
            if let last = samples.last(where:{ $0.agent == report.agent.cli && $0.label == window.label }),
               last.used == used,now.timeIntervalSince(last.time) < 3600 {continue}
            samples.append(PlanSample(time:now,agent:report.agent.cli,label:window.label,used:used,reset:window.reset))
        }
        return samples.filter { now.timeIntervalSince($0.time) < days*86400 }
    }
    /// Percentage points of a limit used since midnight.
    static func today(_ agent: Agent,_ window: PlanWindow,_ samples: [PlanSample],now: Date = .now,calendar: Calendar = .current) -> Double? {
        guard let used = window.used else {return nil}
        let start = calendar.startOfDay(for:now)
        // A reset time can drift a little between answers.
        let same = samples.filter { sample in
            sample.agent == agent.cli && sample.label == window.label && (window.reset == nil || abs((sample.reset ?? .distantPast).timeIntervalSince(window.reset!)) < 3600)
        }
        if let before = same.last(where:{ $0.time < start }) {return max(0,used-before.used)}
        // The window opened today, so everything in it was used today.
        if window.minutes > 0,let reset = window.reset,reset.addingTimeInterval(-Double(window.minutes)*60) >= start {return used}
        return same.first.map { max(0,used-$0.used) }
    }
}

/// A line the user draws. Quindeo warns when it is crossed and can hold back work it would start itself.
struct Budget: Identifiable, Codable, Equatable {
    var id = UUID()
    /// Set for a share of a weekly plan limit in one day.
    var agent: Agent?
    /// Set for a project's tokens in one week.
    var folder = ""
    /// Percentage points, or tokens.
    var limit: Double
    var holds = false
    /// The day or week already warned about.
    var warned: Date?

    var name: String { agent.map { $0.short+", each day" } ?? URL(fileURLWithPath:folder).lastPathComponent+", each week" }
    var amount: String { agent == nil ? Int(limit).formatted(.number.notation(.compactName))+" tokens":"\(Int(limit))% of the weekly limit" }
    func start(_ now: Date,calendar: Calendar = .current) -> Date {
        agent != nil ? calendar.startOfDay(for:now):calendar.dateInterval(of:.weekOfYear,for:now)?.start ?? calendar.startOfDay(for:now)
    }
}

extension Store {
    func weekly(_ agent: Agent,now: Date = .now) -> PlanWindow? {
        plan(agent)?.windows.first { $0.label == "Week" || $0.minutes == 10080 }.flatMap { ($0.reset ?? .distantFuture) > now ? $0:nil }
    }
    /// What counts against a budget so far, or nil when nothing is known.
    func spent(_ budget: Budget,now: Date = .now) -> Double? {
        if let agent = budget.agent {return weekly(agent,now:now).flatMap { PlanLog.today(agent,$0,planSamples,now:now) }}
        guard usageLoaded != nil else {return nil}
        let start = budget.start(now)
        return Double(usageRows.lazy.filter { $0.day >= start && self.settingsFolder($0.folder) == budget.folder }.reduce(0) { $0+$1.usage.fresh })
    }
    /// After a launch, a project's budget means nothing until its tokens are counted.
    var countingBudgets: Bool {
        watch && usageLoaded == nil && (local.budgets ?? []).contains { $0.holds && $0.agent == nil }
    }
    /// Why work that Quindeo would start by itself has to wait.
    func overBudget(_ agent: Agent,_ folder: String,now: Date = .now) -> String? {
        let place = settingsFolder(folder)
        for budget in local.budgets ?? [] where budget.holds && ((budget.agent == agent && account(agent,in:folder) == nil) || (budget.agent == nil && budget.folder == place)) {
            if let spent = spent(budget,now:now),spent >= budget.limit {return "Your budget for \(budget.name) is used up."}
        }
        return nil
    }
    func checkBudgets(now: Date = .now) {
        for budget in local.budgets ?? [] {
            let start = budget.start(now)
            guard budget.warned != start,let spent = spent(budget,now:now),spent >= budget.limit,
                  let index = local.budgets?.firstIndex(where:{ $0.id == budget.id }) else {continue}
            local.budgets?[index].warned = start
            let title = "Budget reached: "+budget.name
            card(title,"You set \(budget.amount)."+(budget.holds ? " Tasks and recurring jobs wait until the next "+(budget.agent == nil ? "week.":"day."):""),expand:false)
            banner = Banner(agent:budget.agent ?? .claude,title:title,detail:budget.amount,until:now.addingTimeInterval(8))
            flash()
        }
    }
    func saveBudget(_ budget: Budget) {
        var all = local.budgets ?? []
        all.removeAll { $0.id == budget.id || (budget.agent != nil ? $0.agent == budget.agent:$0.agent == nil && $0.folder == budget.folder) }
        all.append(budget)
        local.budgets = all;local.save()
        checkBudgets()
    }
    func removeBudget(_ budget: Budget) {
        local.budgets?.removeAll { $0.id == budget.id };local.save()
        startTasks()
    }
    func record(_ report: PlanReport,now: Date = .now) {
        // Budgets and their history follow the main account.
        guard report.account == nil else {return}
        checkJump(report,now:now)
        let next = PlanLog.adding(report,to:planSamples,now:now)
        guard next != planSamples else {return}
        planSamples = next
        PlanLog.write(next)
    }
}

extension Sequence where Element == UsageRow {
    func total(_ value: (PromptUsage)->Int) -> Int { reduce(0) { $0+value($1.usage) } }
    var cost: Cost { reduce(into:Cost()) { $0 += $1.cost } }
}

/// Tokens by day, project and model, with budgets.
struct UsageHistoryView: View {
    let store: Store
    @LocalState private var agent: Agent?
    @LocalState private var length = 14
    @LocalState private var hovered: Date?
    @LocalState private var byModel = false
    /// The project or model the cost is shown for.
    @LocalState private var chosen: String?
    private func group(_ row: UsageRow) -> String { byModel ? (row.model.isEmpty ? "Unknown model":row.model):store.settingsFolder(row.folder) }
    var body: some View {
        let today = Calendar.current.startOfDay(for:.now)
        let days = (0..<length).reversed().compactMap { Calendar.current.date(byAdding:.day,value:-$0,to:today) }
        let selection = UsageSelection(store.usageRows,days:days[0]...today,agent:agent)
        let rows = selection.rows
        let totals = Dictionary(grouping:rows,by:\.day).mapValues { $0.total(\.fresh) }
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:6) {
                    Button {store.usageDetails = false} label:{HStack(spacing:4) {Image(systemName:"chevron.left");Text("Limits")}}.buttonStyle(Press())
                    Spacer()
                    ForEach([7,14,30],id:\.self) { count in
                        Button("\(count) days") {length = count;hovered = nil}.buttonStyle(Press(primary:length == count))
                    }
                    Menu {
                        Button("All agents") {agent = nil}
                        Button("Codex") {agent = .codex}
                        Button("Claude Code") {agent = .claude}
                    } label:{
                        HStack(spacing:5) {Text(agent?.short ?? "All agents");Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)}.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Agent")
                }
                VStack(alignment:.leading,spacing:8) {
                    let shown = hovered.map { totals[$0] ?? 0 } ?? totals.values.reduce(0,+)
                    HStack(alignment:.firstTextBaseline,spacing:6) {
                        Text(shown.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))).font(.system(size:24,weight:.semibold)).monospacedDigit()
                        Text("new tokens "+(hovered.map { "on "+$0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? "in \(length) days")).foregroundStyle(muted)
                        Spacer()
                        if store.loadingUsage {ProgressView().controlSize(.mini)}
                        Glyph("square.and.arrow.up","Export usage for these days and agents as JSON") {save(selection)}
                            .disabled(rows.isEmpty || store.loadingUsage)
                    }
                    DayBars(days:days,totals:totals,hovered:$hovered)
                    let reused = rows.total(\.cached), input = rows.total(\.input)
                    Text("New tokens are output plus input that was not cached."+(input > 0 ? " Another \(reused.formatted(.number.notation(.compactName))) input tokens came from the cache, \((Double(reused)/Double(input)).formatted(.percent.precision(.fractionLength(0)))) of all input.":""))
                        .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }.padding(12).surface(13)
                LimitCausesView(store:store)
                costs(hovered.map { day in rows.filter { $0.day == day } } ?? rows)
                breakdown(rows)
                BudgetSection(store:store)
                Text("Read from Codex and Claude Code logs on this Mac, with subagents. Claude Code can log fewer tokens than it used, so treat these as estimates. Work in the cloud isn’t here.")
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                HStack {Caption("All sessions, every agent");Spacer();Caption("Sessions").frame(width:62,alignment:.trailing);Caption("Tokens").frame(width:96,alignment:.trailing)}.padding(.leading,9).padding(.trailing,27).padding(.top,4)
                VStack(spacing:0) {
                    ForEach(Agent.allCases) { a in
                        AgentTokensRow(agent:a,summary:UsageSummary(agent:a,sessions:store.sessions),height:32) {store.choose(a)}
                    }
                }.surface(11)
            }.padding(.trailing,4)
        }.onAppear {store.loadUsage()}
    }

    private func save(_ selection: UsageSelection) {
        store.choosing = true
        defer {store.choosing = false;store.show(true)}
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Quindeo usage.json"
        panel.message = "Save the last \(length) days of usage for \(selection.agent?.rawValue ?? "all agents"). Includes all project and model names, token counts and estimated API costs."
        NSApp.activate(ignoringOtherApps:true)
        guard panel.runModal() == .OK,let url = panel.url else {return}
        do {
            let report = UsageExport(selection,folder:store.settingsFolder)
            try report.json().write(to:url,options:.atomic)
            store.notice = "Usage saved"
        } catch {store.notice = "Couldn’t save usage there."}
    }

    private func note(_ cost: Cost) -> String {
        let note = "What these tokens cost through the API at prices of \(Price.checked). It isn’t a charge to your plan."
        guard cost.unpriced > 0 else {return note}
        return note+" \(cost.unpriced.formatted(.number.notation(.compactName))) tokens from models without a published price aren’t in it."
    }
    @ViewBuilder private func costs(_ rows: [UsageRow]) -> some View {
        let cost = rows.filter { chosen == nil || group($0) == chosen }.cost
        if !rows.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text("Estimated cost").fontWeight(.semibold)
                    if let chosen {
                        Text(byModel ? chosen:URL(fileURLWithPath:chosen).lastPathComponent).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                        Glyph("xmark.circle.fill","Show every project and model") {self.chosen = nil}
                    }
                    Spacer()
                    Text(cost.total.map { money($0,exact:false) } ?? "Unknown").font(.system(size:18,weight:.semibold)).monospacedDigit()
                }
                CostTable(cost:cost)
                Text(note(cost))
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }.padding(12).surface(13)
        }
    }

    @ViewBuilder private func breakdown(_ rows: [UsageRow]) -> some View {
        let groups = Dictionary(grouping:rows,by:group)
            .map { (name:$0.key,total:$0.value.total(\.fresh),cost:$0.value.cost.total) }.filter { $0.total > 0 }.sorted { $0.total > $1.total }
        let all = max(1,groups.reduce(0) { $0+$1.total })
        if !groups.isEmpty {
            VStack(alignment:.leading,spacing:7) {
                HStack(spacing:6) {
                    Button("Projects") {byModel = false;chosen = nil}.buttonStyle(Press(primary:!byModel))
                    Button("Models") {byModel = true;chosen = nil}.buttonStyle(Press(primary:byModel))
                    Spacer()
                    Caption("New tokens").frame(width:80,alignment:.trailing)
                    Caption("Cost").frame(width:78,alignment:.trailing)
                }
                ForEach(groups.prefix(8),id:\.name) { group in
                    Button {chosen = chosen == group.name ? nil:group.name} label:{HStack(spacing:10) {
                        Text(byModel ? group.name:URL(fileURLWithPath:group.name).lastPathComponent).lineLimit(1).truncationMode(.middle).frame(width:150,alignment:.leading).help(group.name)
                        GeometryReader { geo in
                            Capsule().fill(.white.opacity(0.1)).overlay(alignment:.leading) {Capsule().fill(mint).frame(width:max(4,geo.size.width*Double(group.total)/Double(all)))}
                        }.frame(height:5)
                        Text(group.total.formatted(.number.notation(.compactName))).monospacedDigit().frame(width:52,alignment:.trailing)
                        Text("\(Int((Double(group.total)/Double(all)*100).rounded()))%").monospacedDigit().foregroundStyle(muted).frame(width:36,alignment:.trailing)
                        Text(group.cost.map { money($0,exact:false) } ?? "—").monospacedDigit().frame(width:68,alignment:.trailing)
                    }.font(.system(size:12)).opacity(chosen == nil || chosen == group.name ? 1:0.5).contentShape(Rectangle())}
                        .buttonStyle(.plain).accessibilityElement(children:.combine).accessibilityAddTraits(chosen == group.name ? [.isButton,.isSelected]:.isButton)
                        .help("Show what \(byModel ? group.name:URL(fileURLWithPath:group.name).lastPathComponent) costs")
                }
                if groups.count > 8 {Text("and \(groups.count-8) more").font(.caption).foregroundStyle(muted)}
            }.padding(12).surface(13)
        }
    }
}

private struct DayBars: View {
    let days: [Date]
    let totals: [Date:Int]
    @Binding var hovered: Date?
    var body: some View {
        let most = max(1,totals.values.max() ?? 1)
        VStack(spacing:4) {
            HStack(alignment:.bottom,spacing:2) {
                ForEach(days,id:\.self) { day in
                    let value = totals[day] ?? 0
                    // The whole column answers the pointer, not only the bar.
                    ZStack(alignment:.bottom) {
                        Color.clear
                        UnevenRoundedRectangle(topLeadingRadius:4,topTrailingRadius:4).fill(mint.opacity(hovered == nil || hovered == day ? 1:0.45))
                            .frame(maxWidth:24).frame(height:value == 0 ? 0:max(2,84*Double(value)/Double(most)))
                    }.frame(maxWidth:.infinity).contentShape(Rectangle())
                        .onHover { inside in if inside {hovered = day} else if hovered == day {hovered = nil} }
                        .accessibilityElement().accessibilityLabel(day.formatted(date:.abbreviated,time:.omitted)).accessibilityValue("\(value) tokens")
                }
            }.frame(height:88).overlay(alignment:.bottom) {Rectangle().fill(.white.opacity(0.16)).frame(height:1)}
            HStack {
                Text((days.first ?? .now).formatted(.dateTime.month(.abbreviated).day()))
                Spacer()
                Text("Today")
            }.font(.system(size:10.5)).foregroundStyle(muted)
        }
    }
}

private struct BudgetSection: View {
    let store: Store
    @LocalState private var adding = false
    @LocalState private var agent: Agent? = .claude
    @LocalState private var folder = ""
    @LocalState private var amount = "20"
    @LocalState private var holds = true
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("Budgets").font(.system(size:13,weight:.semibold))
                Spacer()
                if !adding {Button("Add budget…") {adding = true}.buttonStyle(Press())}
            }
            if (store.local.budgets ?? []).isEmpty && !adding {
                Text("Set how much of a weekly limit to use in a day, or how many tokens a project may use in a week.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            ForEach(store.local.budgets ?? []) { budget in
                let spent = store.spent(budget)
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text(budget.name).font(.system(size:12.5,weight:.medium)).lineLimit(1)
                        Text(budget.amount+(budget.holds ? ", then holds tasks and jobs":"")).font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    Text(spent.map { budget.agent == nil ? Int($0).formatted(.number.notation(.compactName)):"\(Int($0.rounded()))%" } ?? "Not known yet").monospacedDigit()
                        .foregroundStyle((spent ?? 0) >= budget.limit ? amber:.white)
                    Glyph("trash","Remove this budget") {store.removeBudget(budget)}
                }
            }
            if adding {
                HStack(spacing:7) {
                    Menu {
                        ForEach([Agent.claude,.codex]) { a in Button(a.short+", each day") {agent = a;amount = "20"} }
                        Button("A project, each week…") {if let url = store.pick(true) {folder = store.settingsFolder(url.path);agent = nil;amount = "2000000"}}
                    } label:{
                        HStack(spacing:5) {Text(agent.map { $0.short+", each day" } ?? URL(fileURLWithPath:folder).lastPathComponent.shortened(20)+", each week").lineLimit(1);Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)}.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    TextField("Amount",text:$amount).textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit().padding(.horizontal,8).frame(width:88,height:28).surface(8)
                    Text(agent == nil ? "tokens":"% of the week").foregroundStyle(muted)
                }
                Toggle("Hold tasks and recurring jobs when it is used up",isOn:$holds).toggleStyle(.checkbox)
                HStack {
                    Button("Cancel") {adding = false}.buttonStyle(Press())
                    Button("Save budget") {
                        if let limit {store.saveBudget(Budget(agent:agent,folder:folder,limit:limit,holds:holds));adding = false}
                    }.buttonStyle(Press(primary:true)).disabled(limit == nil)
                }
            }
        }.font(.system(size:12)).padding(12).surface(13)
    }
    private var limit: Double? {
        guard let value = Double(amount.filter { $0.isNumber || $0 == "." }),value > 0,agent == nil || value <= 100 else {return nil}
        return value
    }
}
