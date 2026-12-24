import SwiftUI

/// The layouts of the Usage page. The strip follows the chosen one.
enum UsageDesign: String, CaseIterable {
    case headline = "Headline", rings = "Rings", pace = "Pace", agenda = "Agenda", columns = "Columns", batteries = "Batteries", focus = "Focus", grid = "Grid"
    var about: String {
        switch self {
        case .headline: return "Which agent has the most room now"
        case .rings: return "Two rings for each agent"
        case .pace: return "Whether each limit will last until its reset"
        case .agenda: return "What resets next"
        case .columns: return "Every agent on one scale"
        case .batteries: return "How much is left"
        case .focus: return "One agent at a time"
        case .grid: return "A table with filled cells"
        }
    }
}

func tone(_ used: Double?) -> Color { (used ?? 0) >= 95 ? danger:(used ?? 0) >= NextSteps.nearLimit ? amber:mint }
/// Numbers stay white until they need attention.
func toneInk(_ used: Double?) -> Color { used == nil ? secondaryInk:tone(used) == mint ? .white:tone(used) }
func percent(_ value: Double?) -> String { value.map { "\(Int($0))%" } ?? "—" }
func span(_ seconds: Double) -> String {
    let m = max(0,Int(seconds/60))
    if m < 60 {return "\(m)m"}
    if m < 1440 {return "\(m/60)h"+(m%60 == 0 ? "":" \(m%60)m")}
    return "\(m/1440)d"+((m%1440)/60 == 0 ? "":" \((m%1440)/60)h")
}

/// One account limit, ready to draw. After its reset time the old percentage means nothing.
struct UsageLimit {
    let agent: Agent
    let window: PlanWindow
    var now = Date()
    var account: Account?
    var title: String { account?.name ?? agent.short }

    var over: Bool { window.reset.map { $0 <= now } ?? false }
    var used: Double? { over ? nil:window.used.map { min(100,max(0,$0)) } }
    var left: Double? { used.map { 100-$0.rounded(.down) } }
    var short: Bool {
        let words = window.label.lowercased()
        return window.minutes == 300 || ["5-hour","5 hour","five hour","5h"].contains(where:words.contains)
    }
    /// Length of the window in seconds, when the CLI says what it is.
    var length: Double? {
        if window.minutes > 0 {return Double(window.minutes)*60}
        let words = window.label.lowercased()
        return words.contains("week") ? 7*86400:short ? 5*3600:nil
    }
    var name: String { short ? "5-hour":length == 7*86400 ? "Week":window.label }
    /// What the limit covers when it isn't the whole plan, such as one model.
    var scope: String {
        window.label.components(separatedBy:" · ").filter { !["week","5-hour","5 hour","five hour","5h"].contains($0.lowercased()) }.joined(separator:" · ")
    }
    /// The day is enough when a reset is a week away.
    var moment: String {
        guard let reset = window.reset else {return "No reset time"}
        return abs(reset.timeIntervalSince(now)) < 6.5*86400 ? PlanReader.moment(reset,now:now):reset.formatted(.dateTime.month(.abbreviated).day())
    }
    var resets: String { window.reset == nil ? "No reset time reported":(over ? "Reset ":"Resets ")+moment }
    var countdown: String { over ? "Reset":window.reset.map { span($0.timeIntervalSince(now)) } ?? "—" }
    /// Share of the window that has passed.
    var elapsed: Double? {
        guard let length,let reset = window.reset,!over else {return nil}
        return min(1,max(0,1-reset.timeIntervalSince(now)/length))
    }
    /// When the limit is used up at the average speed so far. Nil when it lasts, or it is too early to say.
    var runsOut: Date? {
        guard let used,used > 0,used < 100,let elapsed,elapsed > 0.05,used/100 > elapsed,let length,let reset = window.reset else {return nil}
        return reset.addingTimeInterval(-length+length*elapsed/(used/100))
    }
    var forecast: String {
        guard let used else {return over ? resets+". Check again for the new amount.":"No percentage reported. "+resets}
        if used >= 100 {return "Used up. "+resets}
        if let runsOut,let reset = window.reset {return "Runs out about \(PlanReader.moment(runsOut,now:now)), \(span(reset.timeIntervalSince(runsOut))) early. "+resets}
        guard let elapsed else {return resets}
        return (elapsed > 0.05 ? "On track to last. ":"Too early to tell. ")+resets
    }
    var spoken: String {
        "\(PlanSource(agent:agent,account:account).fullTitle) \(window.label) limit, "+(used.map { "\(Int($0)) percent used" } ?? "no percentage")+", "+resets
    }
}

/// One signed-in agent with its limits split into the two that every design shows and the rest.
struct UsageAccount: Identifiable {
    let agent: Agent
    let report: PlanReport
    let model: String
    var now = Date()
    var account: Account?
    var id: String { PlanSource(agent:agent,account:account).key }
    var title: String { account?.name ?? agent.short }

    var limits: [UsageLimit] { report.windows.map { UsageLimit(agent:agent,window:$0,now:now,account:account) } }
    private var fiveIndex: Int? { limits.firstIndex(where:\.short) }
    private var longIndex: Int? { limits.firstIndex { !$0.short && $0.window.minutes > 0 } ?? limits.firstIndex { !$0.short } }
    var five: UsageLimit? { fiveIndex.map { limits[$0] } }
    var long: UsageLimit? { longIndex.map { limits[$0] } }
    var main: [UsageLimit] { [five,long].compactMap { $0 } }
    var others: [UsageLimit] { limits.indices.filter { $0 != fiveIndex && $0 != longIndex }.map { limits[$0] } }
    /// The main limit closest to running out.
    var tight: UsageLimit? { main.filter { $0.used != nil }.max { $0.used! < $1.used! } }
    var plan: String { report.plan.replacingOccurrences(of:"ChatGPT ",with:"") }
    var line: String { [plan,model].filter { !$0.isEmpty }.joined(separator:" · ") }
    /// The main account's free reset has its own line, because Quindeo can spend that one.
    var notes: [String] { report.notes.filter { account != nil || !$0.contains("free reset") } }
    var resets: Int { agent == .codex && account == nil ? report.resets ?? 0:0 }
}

extension Store {
    func usageAccounts(now: Date = .now) -> [UsageAccount] {
        planSources.compactMap { source in
            plan(source.agent,source.account).map { report in
                let last = sessions.first { $0.agent == source.agent && $0.account == source.account?.folder && !$0.model.isEmpty }
                return UsageAccount(agent:source.agent,report:report,model:last?.model ?? "",now:now,account:source.account)
            }
        }
    }
}

struct UsageView: View {
    let store: Store
    var body: some View {
        if store.usageDetails {UsageHistoryView(store:store)}
        else {
            // Countdowns and the pace line move on while the page is open.
            TimelineView(.everyMinute) { _ in page(store.usageAccounts()) }
        }
    }
    @ViewBuilder private func page(_ accounts: [UsageAccount]) -> some View {
        ScrollView {
            VStack(spacing:9) {
                if store.planAgents.isEmpty {
                    Text("Install Claude Code, Codex, Antigravity or Grok Build to see plan limits and resets here.")
                        .font(.callout).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading)
                }
                if !accounts.isEmpty {
                    switch store.usageDesign {
                    case .headline: HeadlineDesign(store:store,accounts:accounts)
                    case .rings: RingsDesign(accounts:accounts)
                    case .pace: PaceDesign(store:store,accounts:accounts)
                    case .agenda: AgendaDesign(accounts:accounts)
                    case .columns: ColumnsDesign(accounts:accounts)
                    case .batteries: BatteryDesign(accounts:accounts)
                    case .focus: FocusDesign(store:store,accounts:accounts)
                    case .grid: GridDesign(accounts:accounts)
                    }
                }
                if ![.pace,.agenda,.focus].contains(store.usageDesign) {OtherLimits(limits:accounts.flatMap(\.others))}
                FreeReset(store:store,accounts:accounts)
                TokensLine(store:store)
                UsageStatus(store:store,accounts:accounts)
            }.padding(.trailing,4)
        }.onAppear {if store.page == .usage {store.loadUsage()}}
            .onChange(of:store.page) { _, page in if page == .usage {store.loadUsage()} }
    }
}

/// Lets the user change the layout where they see it.
struct DesignMenu: View {
    @Bindable var store: Store
    var body: some View {
        Menu {
            Picker("Usage layout",selection:$store.usageDesign) {
                ForEach(UsageDesign.allCases,id:\.self) { Text($0.rawValue+": "+$0.about).tag($0) }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing:5) {
                Text(store.usageDesign.rawValue).lineLimit(1)
                Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
            }.contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Choose how Usage looks").accessibilityLabel("Usage layout")
    }
}

// MARK: Parts every design shares

private struct SmallPress: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:11,weight:.semibold)).lineLimit(1).fixedSize().padding(.horizontal,9).frame(height:24)
            .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:7)).overlay(RoundedRectangle(cornerRadius:7).strokeBorder(.white.opacity(0.1),lineWidth:0.7))
            .opacity(enabled ? (configuration.isPressed ? 0.65:1):0.43)
    }
}

private struct TokensLine: View {
    let store: Store
    @LocalState private var hover = false
    var body: some View {
        let start = Calendar.current.date(byAdding:.day,value:-6,to:Calendar.current.startOfDay(for:.now)) ?? .now
        let parts = [Agent.claude,.codex].compactMap { agent -> String? in
            let total = store.usageRows.lazy.filter { $0.agent == agent && $0.day >= start }.reduce(0) { $0+$1.usage.fresh }
            return total > 0 ? agent.short+" "+total.formatted(.number.notation(.compactName)):nil
        }
        Button {store.usageDetails = true} label:{
            HStack(spacing:8) {
                Text("Tokens and budgets").font(.system(size:12,weight:.medium)).fixedSize()
                Spacer(minLength:4)
                Text(parts.isEmpty ? (store.loadingUsage ? "Counting…":""):"7 days: "+parts.joined(separator:"  ·  ")).font(.system(size:11.5)).monospacedDigit().foregroundStyle(muted).lineLimit(1)
                Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold)).foregroundStyle(secondaryInk)
            }.padding(.horizontal,12).frame(height:33).surface(10,hover:hover).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover = $0}
    }
}

/// Codex's free reset, with the question that comes before it is spent.
private struct FreeReset: View {
    let store: Store
    let accounts: [UsageAccount]
    var body: some View {
        let account = accounts.first { $0.resets > 0 }
        if store.askingReset,account != nil {
            VStack(alignment:.leading,spacing:8) {
                Text("Use one free reset now? This can’t be undone. Codex decides which limits it resets.").font(.system(size:12)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                HStack {
                    Button("Cancel") {store.askingReset = false}.buttonStyle(Press())
                    Button("Use one reset") {store.askingReset = false;store.redeemReset()}.buttonStyle(Press(primary:true))
                }
            }.padding(12).frame(maxWidth:.infinity,alignment:.leading).surface(10)
        } else if let account {
            HStack(spacing:8) {
                Image(systemName:"arrow.counterclockwise").font(.system(size:11,weight:.semibold)).foregroundStyle(mint)
                Text("\(account.resets) free Codex reset"+(account.resets == 1 ? "":"s")).font(.system(size:12,weight:.medium)).fixedSize()
                if let date = account.report.resetExpires {
                    Text((account.resets == 1 ? "expires ":"next expires ")+date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.system(size:11.5)).foregroundStyle(muted).lineLimit(1)
                }
                Spacer(minLength:4)
                Button(store.redeeming ? "Asking Codex…":"Use…") {store.askingReset = true}.buttonStyle(SmallPress()).disabled(store.redeeming).accessibilityLabel("Use a free Codex reset")
            }.padding(.leading,12).padding(.trailing,5).frame(height:34).surface(10)
        }
        if !store.redeemMessage.isEmpty {
            Text(store.redeemMessage).font(.caption).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,3)
        }
    }
}

/// Limits beyond the two that the design draws, such as Claude's week for one model.
private struct OtherLimits: View {
    let limits: [UsageLimit]
    var body: some View {
        if !limits.isEmpty {
            VStack(spacing:6) {
                ForEach(limits.indices,id:\.self) { index in LimitLine(limit:limits[index],named:true) }
            }.padding(.horizontal,12).padding(.vertical,9).surface(10)
        }
    }
}
private struct LimitLine: View {
    let limit: UsageLimit
    let named: Bool
    var body: some View {
        HStack(spacing:8) {
            if named {AgentIcon(agent:limit.agent,size:13,tile:false)}
            let name = Text(limit.window.label).font(.system(size:12,weight:.medium))
            ViewThatFits(in:.horizontal) {
                HStack(spacing:8) {name;Text(limit.resets).font(.system(size:11)).foregroundStyle(muted)}
                name.truncationMode(.middle)
            }
            Spacer(minLength:4)
            Capsule().fill(.white.opacity(0.1)).frame(width:54,height:5).overlay(alignment:.leading) {
                if let used = limit.used {Capsule().fill(tone(used)).frame(width:used == 0 ? 0:max(5,54*used/100))}
            }
            Text(percent(limit.used)).font(.system(size:12.5,weight:.semibold)).monospacedDigit().foregroundStyle(toneInk(limit.used)).lineLimit(1).fixedSize().frame(width:38,alignment:.trailing)
        }.lineLimit(1).accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken)
    }
}

/// When each agent was asked, what went wrong, and anything else it said.
private struct UsageStatus: View {
    let store: Store
    let accounts: [UsageAccount]
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            ForEach(store.planSources) { source in
                let account = accounts.first { $0.id == source.key }
                if let error = store.planErrors[source.key] {
                    line(source,(account == nil ? "":"Showing the last answer. ")+error,amber)
                } else if account == nil {
                    line(source,store.checkingPlans.contains(source.key) ? "Checking…":"Not checked yet.",muted)
                }
                ForEach(account?.notes ?? [],id:\.self) { line(source,$0,muted) }
            }
            HStack(spacing:4) {
                if !store.checkingPlans.isEmpty {Text("Checking…")}
                else if let oldest = accounts.map(\.report.updated).min() {Text("Checked");ActivityAge(date:oldest)}
                Text("· Read with each CLI’s own sign-in. A check uses none of your plan.")
            }.foregroundStyle(secondaryInk)
        }.font(.system(size:11)).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,3)
    }
    private func line(_ source: PlanSource,_ text: String,_ color: Color) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:4) {
            Text(source.fullTitle+":").fontWeight(.medium)
            Text(text).fixedSize(horizontal:false,vertical:true)
        }.foregroundStyle(color).accessibilityElement(children:.combine)
    }
}

private struct PlanChip: View {
    let text: String
    var body: some View {
        if !text.isEmpty {
            Text(text).font(.system(size:10,weight:.semibold)).foregroundStyle(muted).lineLimit(1)
                .padding(.horizontal,5).padding(.vertical,1.5).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:4.5))
        }
    }
}
private struct Ring: View {
    let used: Double?
    let size: CGFloat
    let width: CGFloat
    var body: some View {
        ZStack {
            if let used {
                Circle().stroke(.white.opacity(0.1),lineWidth:width)
                if used > 0 {Circle().trim(from:0,to:max(0.012,used/100)).stroke(tone(used),style:StrokeStyle(lineWidth:width,lineCap:.round)).rotationEffect(.degrees(-90))}
            } else {
                Circle().stroke(.white.opacity(0.26),style:StrokeStyle(lineWidth:1.2,dash:[3,4]))
            }
        }.frame(width:size-width,height:size-width).frame(width:size,height:size)
    }
}
private struct Battery: View {
    let left: Double?
    let width: CGFloat
    let height: CGFloat
    var body: some View {
        let radius = height*0.26
        HStack(spacing:2) {
            ZStack(alignment:.leading) {
                RoundedRectangle(cornerRadius:radius).fill(.white.opacity(0.07))
                if let left,left > 0 {RoundedRectangle(cornerRadius:radius*0.66).fill(tone(100-left).opacity(0.9)).frame(width:max(4,(width-6)*left/100)).padding(3)}
                RoundedRectangle(cornerRadius:radius).strokeBorder(.white.opacity(0.3),style:StrokeStyle(lineWidth:1.1,dash:left == nil ? [3,3]:[]))
            }.frame(width:width,height:height)
            UnevenRoundedRectangle(bottomTrailingRadius:3,topTrailingRadius:3).fill(.white.opacity(0.3)).frame(width:3,height:height*0.36)
        }.accessibilityHidden(true)
    }
}
private struct Seam: View { var body: some View { Rectangle().fill(hairline).frame(height:0.5) } }

// MARK: 1. Which agent should I use now?

private struct HeadlineDesign: View {
    let store: Store
    let accounts: [UsageAccount]
    var body: some View {
        let known = accounts.filter { $0.tight != nil }
        if let best = known.min(by:{ $0.tight!.used! < $1.tight!.used! }),let limit = best.tight {
            let room = limit.used! < 100
            HStack(alignment:.center,spacing:12) {
                VStack(alignment:.leading,spacing:7) {
                    Text(room ? "Most room right now":"Every plan is used up").font(.system(size:12,weight:.medium)).foregroundStyle(room ? mint:amber)
                    HStack(spacing:9) {
                        AgentIcon(agent:best.agent,size:26,tile:false)
                        Text(best.title).font(.system(size:25,weight:.semibold)).tracking(-0.7)
                    }
                    Text("\(limit.name) limit: "+limit.resets.prefix(1).lowercased()+limit.resets.dropFirst()).font(.system(size:12)).foregroundStyle(muted).lineLimit(1)
                }
                Spacer(minLength:0)
                VStack(alignment:.trailing,spacing:5) {
                    HStack(alignment:.firstTextBaseline,spacing:4) {
                        Text(percent(limit.left)).font(.system(size:42,weight:.semibold,design:.rounded)).tracking(-1.5).monospacedDigit()
                        Text("left").font(.system(size:14,weight:.medium)).foregroundStyle(muted)
                    }
                    Button("New chat") {store.startNew(best.agent)}.buttonStyle(Press(primary:true))
                }
            }.padding(.horizontal,16).padding(.vertical,12)
                .background(LinearGradient(colors:[Color(red:0.085,green:0.19,blue:0.18),Color(red:0.062,green:0.105,blue:0.112)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(mint.opacity(0.22),lineWidth:0.8))
        }
        ForEach(known.filter { $0.tight!.used! >= NextSteps.nearLimit }) { account in
            let limit = account.tight!
            HStack(spacing:10) {
                Image(systemName:"exclamationmark.triangle.fill").font(.system(size:13)).foregroundStyle(tone(limit.used))
                VStack(alignment:.leading,spacing:2) {
                    Text(limit.used! >= 100 ? "\(account.title) has used up its \(limit.name.lowercased()) limit":"\(account.title) has \(percent(limit.left)) of its \(limit.name.lowercased()) limit left").font(.system(size:12.5,weight:.semibold))
                    Text(limit.resets).font(.system(size:11.5)).foregroundStyle(muted)
                }.lineLimit(1)
                Spacer(minLength:0)
            }.padding(.horizontal,12).padding(.vertical,8).background(amber.opacity(0.1),in:RoundedRectangle(cornerRadius:11)).accessibilityElement(children:.combine)
        }
        VStack(spacing:0) {
            HStack {
                Text("Left on each plan");Spacer()
                Text("5-hour").frame(width:70,alignment:.trailing);Text("Week").frame(width:70,alignment:.trailing)
            }.font(.system(size:11,weight:.medium)).foregroundStyle(secondaryInk).padding(.horizontal,12).frame(height:25)
            ForEach(accounts) { account in
                Seam()
                HStack(spacing:9) {
                    AgentIcon(agent:account.agent,size:17,tile:false)
                    Text(account.title).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                    Text(account.line).font(.system(size:11)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:2)
                    value(account.five);value(account.long)
                }.padding(.horizontal,12).frame(height:36)
            }
        }.surface(12)
    }
    private func value(_ limit: UsageLimit?) -> some View {
        VStack(alignment:.trailing,spacing:0) {
            Text(percent(limit?.left)).font(.system(size:13,weight:.semibold)).monospacedDigit().foregroundStyle(toneInk(limit?.used))
            if let limit {Text(limit.moment).font(.system(size:10)).foregroundStyle(muted)}
        }.lineLimit(1).minimumScaleFactor(0.8).frame(width:70,alignment:.trailing)
            .accessibilityElement(children:.ignore).accessibilityLabel(limit?.spoken ?? "No limit reported")
    }
}

// MARK: 2. Two rings for each agent

private struct RingsDesign: View {
    let accounts: [UsageAccount]
    var body: some View {
        ForEach(0..<(accounts.count+1)/2,id:\.self) { row in
            HStack(spacing:9) { ForEach(Array(accounts.dropFirst(row*2).prefix(2))) { cell($0) } }
        }
    }
    private func cell(_ account: UsageAccount) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                Text(account.title).font(.system(size:14,weight:.semibold)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                PlanChip(text:account.plan)
                Spacer(minLength:2)
                Text(account.model).font(.system(size:10.5)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing:12) {
                ZStack {
                    Ring(used:account.long?.used,size:84,width:8)
                    if account.five != nil && account.long != nil {Ring(used:account.five?.used,size:62,width:8)}
                    AgentIcon(agent:account.agent,size:22,tile:false)
                }.accessibilityHidden(true)
                VStack(alignment:.leading,spacing:8) {
                    let both = account.five != nil && account.long != nil
                    if let limit = account.five {number(limit,both ? ", inner":"")}
                    if let limit = account.long {number(limit,both ? ", outer":"")}
                }.layoutPriority(1)
                Spacer(minLength:0)
            }.frame(minHeight:98)
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).surface(14)
    }
    private func number(_ limit: UsageLimit,_ ring: String) -> some View {
        VStack(alignment:.leading,spacing:0) {
            Text(percent(limit.used)).font(.system(size:18,weight:.semibold,design:.rounded)).monospacedDigit().foregroundStyle(toneInk(limit.used))
            Text(limit.name+ring).font(.system(size:10.5)).foregroundStyle(muted)
            HStack(spacing:3) {Image(systemName:"arrow.clockwise").font(.system(size:8,weight:.semibold));Text(limit.moment)}.font(.system(size:10.5)).foregroundStyle(muted)
        }.lineLimit(1).minimumScaleFactor(0.85).accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken)
    }
}

// MARK: 3. Am I using it too fast?

private struct PaceDesign: View {
    let store: Store
    let accounts: [UsageAccount]
    var body: some View {
        HStack(spacing:6) {
            Capsule().fill(.white).frame(width:2,height:12)
            Text("Even pace. A bar past this line is on course to run out early.").font(.system(size:11.5)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.9)
            Spacer(minLength:0)
        }.padding(.horizontal,3).accessibilityHidden(true)
        VStack(spacing:0) {
            ForEach(accounts) { account in
                if account.id != accounts.first?.id {Seam()}
                VStack(spacing:5) {
                    HStack(spacing:8) {
                        AgentIcon(agent:account.agent,size:17,tile:false)
                        Text(account.title).font(.system(size:13.5,weight:.semibold)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                        Text(account.line).font(.system(size:11)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength:0)
                    }.frame(height:20)
                    let limits = account.main+account.others
                    ForEach(limits.indices,id:\.self) { row(limits[$0],main:$0 < account.main.count) }
                }.padding(.horizontal,12).padding(.top,6).padding(.bottom,5)
            }
        }.surface(13)
    }
    private func row(_ limit: UsageLimit,main: Bool) -> some View {
        let early = limit.runsOut != nil
        let color = early ? tone(max(limit.used ?? 0,NextSteps.nearLimit)):tone(limit.used)
        return HStack(alignment:.top,spacing:10) {
            Text(limit.name).font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.8).truncationMode(.middle).frame(width:52,alignment:.leading).help(limit.window.label)
            VStack(alignment:.leading,spacing:1) {
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Capsule().fill(.white.opacity(0.1)).frame(height:7)
                        if let used = limit.used,used > 0 {Capsule().fill(color).frame(width:max(7,geo.size.width*used/100),height:7)}
                        if limit.used != nil,let elapsed = limit.elapsed {Capsule().fill(.white).frame(width:2,height:13).offset(x:(geo.size.width-2)*elapsed)}
                    }.frame(height:13)
                }.frame(height:13)
                Text((main ? "":limit.scope+". ")+limit.forecast).foregroundStyle(early || (limit.used ?? 0) >= 100 ? amber:muted).font(.system(size:11)).lineLimit(1).minimumScaleFactor(0.85)
            }
            Text(percent(limit.used)).font(.system(size:13,weight:.semibold)).monospacedDigit().foregroundStyle(early ? color:toneInk(limit.used)).lineLimit(1).fixedSize().frame(width:40,alignment:.trailing)
        }.accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken+". "+(early ? limit.forecast:""))
    }
}

// MARK: 4. What comes back, and when?

private struct AgendaDesign: View {
    let accounts: [UsageAccount]
    var body: some View {
        let all = accounts.flatMap(\.limits), now = all.first?.now ?? .now
        let dated = all.filter { $0.window.reset != nil && !$0.over }.sorted { $0.window.reset! < $1.window.reset! }
        let groups = [("Resets today",dated.filter { Calendar.current.isDate($0.window.reset!,inSameDayAs:now) }),
                      ("Resets within a week",dated.filter { !Calendar.current.isDate($0.window.reset!,inSameDayAs:now) && $0.window.reset!.timeIntervalSince(now) <= 7*86400 }),
                      ("Later",dated.filter { !Calendar.current.isDate($0.window.reset!,inSameDayAs:now) && $0.window.reset!.timeIntervalSince(now) > 7*86400 }),
                      ("Already reset, or no time reported",all.filter { $0.over || $0.window.reset == nil })].filter { !$0.1.isEmpty }
        VStack(spacing:0) {
            ForEach(groups.indices,id:\.self) { index in
                HStack {
                    Text(groups[index].0).font(.system(size:11.5,weight:.semibold));Spacer()
                    if index == 0 {Text("Used").font(.system(size:11))}
                }.foregroundStyle(muted).padding(.horizontal,13).padding(.top,9).padding(.bottom,2)
                ForEach(groups[index].1.indices,id:\.self) { row(groups[index].1[$0]) }
            }
        }.padding(.bottom,5).surface(13)
    }
    private func row(_ limit: UsageLimit) -> some View {
        let line = accounts.first { $0.agent == limit.agent && $0.account == limit.account }?.line ?? ""
        return HStack(spacing:11) {
            VStack(alignment:.trailing,spacing:1) {
                Text(limit.countdown).font(.system(size:13,weight:.semibold)).monospacedDigit()
                if limit.window.reset != nil {Text(limit.moment).font(.system(size:10.5)).foregroundStyle(muted)}
            }.lineLimit(1).minimumScaleFactor(0.8).frame(width:78,alignment:.trailing)
            ZStack {
                Rectangle().fill(.white.opacity(0.13)).frame(width:1.5)
                Circle().fill(card).frame(width:27,height:27)
                Circle().strokeBorder(limit.used == nil ? .white.opacity(0.25):tone(limit.used).opacity(0.75),lineWidth:1.3).frame(width:25,height:25)
                AgentIcon(agent:limit.agent,size:13,tile:false)
            }.frame(width:27,height:41)
            VStack(alignment:.leading,spacing:1) {
                Text(limit.title+" "+limit.window.label.prefix(1).lowercased()+limit.window.label.dropFirst()).font(.system(size:12.5,weight:.medium))
                if !line.isEmpty {Text(line).font(.system(size:10.5)).foregroundStyle(muted)}
            }.lineLimit(1).truncationMode(.middle)
            Spacer(minLength:0)
            if let used = limit.used {
                Capsule().fill(.white.opacity(0.1)).frame(width:54,height:5).overlay(alignment:.leading) {Capsule().fill(tone(used)).frame(width:used == 0 ? 0:max(5,54*used/100))}
                Text(percent(used)).font(.system(size:13,weight:.semibold)).monospacedDigit().foregroundStyle(toneInk(used)).lineLimit(1).fixedSize().frame(width:40,alignment:.trailing)
            } else {Text(limit.over ? "Check again":"Not reported").font(.system(size:11)).foregroundStyle(secondaryInk).fixedSize()}
        }.padding(.horizontal,12).frame(height:41).accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken)
    }
}

// MARK: 5. Everything on one scale

private struct ColumnsDesign: View {
    let accounts: [UsageAccount]
    private let tall: CGFloat = 150
    /// Second accounts leave less room for each one.
    private var tight: Bool { accounts.count > 4 }
    var body: some View {
        VStack(spacing:8) {
            HStack {
                Text("Used so far").font(.system(size:12,weight:.semibold));Spacer()
                Text("Bright column 5-hour, dim column week").font(.system(size:11)).foregroundStyle(muted)
            }
            ZStack(alignment:.bottom) {
                VStack(spacing:0) {
                    ForEach([100,50,0],id:\.self) { mark in
                        HStack(spacing:6) {
                            Text(mark == 100 ? "Limit":"\(mark)%").font(.system(size:9.5)).foregroundStyle(secondaryInk).frame(width:26,alignment:.trailing)
                            Rectangle().fill(.white.opacity(mark == 100 ? 0.3:0.08)).frame(height:mark == 100 ? 1:0.5)
                        }.frame(height:1)
                        if mark > 0 {Spacer(minLength:0)}
                    }
                }.frame(height:tall).accessibilityHidden(true)
                HStack(alignment:.bottom,spacing:0) {
                    ForEach(accounts) { account in
                        HStack(alignment:.bottom,spacing:tight ? 2:6) { ForEach(account.main.indices,id:\.self) { column(account.main[$0]) } }.frame(maxWidth:.infinity)
                    }
                }.padding(.leading,32)
            }.padding(.top,14)
            HStack(alignment:.top,spacing:0) {
                ForEach(accounts) { account in
                    VStack(spacing:3) {
                        let parts = tight ? AnyLayout(VStackLayout(spacing:3)):AnyLayout(HStackLayout(spacing:4))
                        parts {AgentIcon(agent:account.agent,size:14,tile:false);Text(account.title).font(.system(size:tight ? 11.5:12.5,weight:.semibold))}
                        Text(account.plan.isEmpty ? " ":account.plan).font(.system(size:11)).foregroundStyle(muted)
                        VStack(spacing:1) {
                            ForEach(account.main.indices,id:\.self) { index in
                                Text(tight ? account.main[index].countdown:account.main[index].moment).foregroundStyle(tone(account.main[index].used) == mint ? muted:tone(account.main[index].used))
                            }
                        }.font(.system(size:10.5,weight:.medium)).monospacedDigit().padding(.top,3)
                    }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth:.infinity)
                }
            }.padding(.leading,32).overlay(alignment:.topLeading) {
                Text(tight ? "Left":"Resets").font(.system(size:9.5)).foregroundStyle(secondaryInk).fixedSize().offset(y:tight ? 60:43).accessibilityHidden(true)
            }
        }.padding(12).surface(13)
    }
    private func column(_ limit: UsageLimit) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius:4,topTrailingRadius:4)
        return VStack(spacing:4) {
            Text(percent(limit.used)).font(.system(size:12,weight:.semibold)).monospacedDigit().foregroundStyle(toneInk(limit.used)).fixedSize()
            if let used = limit.used {shape.fill(tone(used).opacity(limit.short ? 1:0.62)).frame(width:tight ? 20:24,height:max(2,tall*used/100))}
            else {shape.strokeBorder(.white.opacity(0.28),style:StrokeStyle(lineWidth:1.1,dash:[3,3])).frame(width:tight ? 20:24,height:tall*0.5)}
        }.frame(width:tight ? 30:34).accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken)
    }
}

// MARK: 6. What is left in the tank?

private struct BatteryDesign: View {
    let accounts: [UsageAccount]
    var body: some View {
        VStack(spacing:0) {
            ForEach(accounts) { account in
                if account.id != accounts.first?.id {Seam()}
                let tight = account.tight
                HStack(spacing:14) {
                    Battery(left:tight?.left,width:92,height:40)
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:6) {
                            AgentIcon(agent:account.agent,size:15,tile:false)
                            Text(account.title).font(.system(size:13.5,weight:.semibold)).lineLimit(1).truncationMode(.middle).layoutPriority(1)
                            Text(account.line).font(.system(size:10.5)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                        }
                        ForEach(account.main.indices,id:\.self) { index in
                            let limit = account.main[index]
                            let refill = limit.window.reset == nil ? "":(limit.over ? ", refilled ":", refills ")+limit.moment
                            Text(limit.name+" "+(limit.left.map { "\(Int($0))% left" } ?? (limit.over ? "not checked since":"not reported"))+refill)
                                .font(.system(size:11.5)).foregroundStyle(muted).lineLimit(1).accessibilityLabel(limit.spoken)
                        }
                    }
                    Spacer(minLength:0)
                    VStack(alignment:.trailing,spacing:0) {
                        Text(percent(tight?.left)).font(.system(size:23,weight:.semibold,design:.rounded)).tracking(-0.6).monospacedDigit().fixedSize().foregroundStyle(toneInk(tight?.used))
                        if let tight {Text(tight.name+" left").font(.system(size:10.5)).foregroundStyle(muted).lineLimit(1)}
                    }
                }.padding(.horizontal,13).frame(height:71)
            }
        }.surface(13)
    }
}

// MARK: 7. One agent at a time

private struct FocusDesign: View {
    let store: Store
    let accounts: [UsageAccount]
    @LocalState private var chosen: String?
    var body: some View {
        // Start with the working agent, else the one closest to running out.
        let live = store.sessions.first { $0.status == .working }
        let account = accounts.first { $0.id == chosen } ?? accounts.first { $0.agent == live?.agent && $0.account?.folder == live?.account } ?? accounts.max { ($0.tight?.used ?? -1) < ($1.tight?.used ?? -1) }
        HStack(spacing:7) {
            ForEach(accounts) { item in
                let on = item.id == account?.id
                Button {chosen = item.id} label:{
                    VStack(spacing:5) {
                        ZStack {Ring(used:item.tight?.used,size:38,width:3.5);AgentIcon(agent:item.agent,size:18,tile:false)}
                        Text(item.title).font(.system(size:12,weight:on ? .semibold:.medium)).foregroundStyle(on ? .white:muted).lineLimit(1)
                    }.frame(maxWidth:.infinity).frame(height:71).background(on ? Color.white.opacity(0.1):card,in:RoundedRectangle(cornerRadius:12))
                        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.white.opacity(on ? 0.24:0.06),lineWidth:0.8)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
            }
        }
        if let account {
            VStack(alignment:.leading,spacing:13) {
                HStack(alignment:.top,spacing:18) { ForEach(account.main.indices,id:\.self) { big(account.main[$0]) } }
                if !account.others.isEmpty {
                    Seam()
                    VStack(spacing:6) { ForEach(account.others.indices,id:\.self) { LimitLine(limit:account.others[$0],named:false) } }
                }
                Seam()
                HStack(alignment:.top) {
                    fact("Plan") {Text(account.report.plan.isEmpty ? "Not reported":account.report.plan)}
                    fact("Last model") {Text(account.model.isEmpty ? "—":account.model).truncationMode(.middle).help(account.model)}
                    fact("Checked") {ActivityAge(date:account.report.updated)}
                }
            }.padding(15).surface(14)
        }
    }
    private func big(_ limit: UsageLimit) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(limit.name+" limit").font(.system(size:12,weight:.medium)).foregroundStyle(muted).lineLimit(1)
            HStack(alignment:.firstTextBaseline,spacing:4) {
                Text(percent(limit.used)).font(.system(size:42,weight:.semibold,design:.rounded)).tracking(-1.6).monospacedDigit().foregroundStyle(toneInk(limit.used))
                if limit.used != nil {Text("used").font(.system(size:13)).foregroundStyle(muted)}
            }.lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { geo in
                if let used = limit.used {Capsule().fill(.white.opacity(0.1)).overlay(alignment:.leading) {Capsule().fill(tone(used)).frame(width:geo.size.width*used/100)}}
                else {Capsule().strokeBorder(.white.opacity(0.26),style:StrokeStyle(lineWidth:1,dash:[3,3]))}
            }.frame(height:6)
            Text(limit.over ? "Reset. Check again.":limit.window.reset == nil ? "No reset time reported":"Resets in \(limit.countdown)").font(.system(size:12,weight:.medium)).padding(.top,2)
            if limit.window.reset != nil {Text(limit.moment).font(.system(size:11.5)).foregroundStyle(muted)}
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken)
    }
    private func fact<Value: View>(_ name: String,@ViewBuilder _ value: ()->Value) -> some View {
        VStack(alignment:.leading,spacing:2) {
            Text(name).font(.system(size:11)).foregroundStyle(muted)
            value().font(.system(size:12.5,weight:.medium)).lineLimit(1)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
}

// MARK: 8. A table where the cell itself is the gauge

private struct GridDesign: View {
    let accounts: [UsageAccount]
    private let wide: CGFloat = 126
    var body: some View {
        VStack(spacing:6) {
            HStack(spacing:6) {
                Text("Used").frame(maxWidth:.infinity,alignment:.leading)
                Text("5-hour").frame(width:wide,alignment:.leading);Text("Week").frame(width:wide,alignment:.leading)
            }.font(.system(size:11.5,weight:.medium)).foregroundStyle(muted)
            ForEach(accounts) { account in
                HStack(spacing:6) {
                    HStack(spacing:9) {
                        AgentIcon(agent:account.agent,size:22,tile:false)
                        VStack(alignment:.leading,spacing:1) {
                            HStack(spacing:5) {Text(account.title).font(.system(size:13.5,weight:.semibold)).lineLimit(1).truncationMode(.middle).layoutPriority(1);PlanChip(text:account.plan)}
                            if !account.model.isEmpty {Text(account.model).font(.system(size:10.5)).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)}
                        }
                        Spacer(minLength:0)
                    }
                    cell(account.five);cell(account.long)
                }.frame(height:62)
            }
        }
    }
    private func cell(_ limit: UsageLimit?) -> some View {
        let shape = RoundedRectangle(cornerRadius:10)
        return ZStack(alignment:.leading) {
            if let used = limit?.used {
                shape.fill(card)
                Rectangle().fill(tone(used).opacity(tone(used) == mint ? 0.2:0.3)).frame(width:wide*used/100)
                VStack {Spacer();Rectangle().fill(tone(used)).frame(width:wide*used/100,height:3)}
            } else {shape.strokeBorder(.white.opacity(0.13),style:StrokeStyle(lineWidth:1,dash:[3,3]))}
            VStack(alignment:.leading,spacing:1) {
                if let limit {
                    if limit.used != nil {Text(percent(limit.used)).font(.system(size:19,weight:.semibold)).monospacedDigit().foregroundStyle(toneInk(limit.used))}
                    else {Text(limit.over ? "Reset":"Not reported").font(.system(size:12,weight:.medium)).foregroundStyle(muted)}
                    Text(limit.moment).font(.system(size:11)).foregroundStyle(limit.used == nil ? muted:Color(white:0.8))
                } else {Text("No such limit").font(.system(size:11)).foregroundStyle(secondaryInk)}
            }.lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,11)
        }.frame(width:wide).clipShape(shape).accessibilityElement(children:.ignore).accessibilityLabel(limit?.spoken ?? "No such limit")
    }
}

// MARK: The strip

/// The strip's usage slot, matched to the chosen design.
struct StripUsage: View {
    let store: Store
    let source: PlanSource
    let window: PlanWindow
    private var agent: Agent { source.agent }
    var body: some View {
        let limit = UsageLimit(agent:agent,window:window,account:source.account), color = tone(limit.used)
        HStack(spacing:3) {
            switch store.usageDesign {
            case .headline:
                AgentIcon(agent:agent,size:13,tile:false)
                VStack(alignment:.leading,spacing:-1) {
                    Text(percent(limit.left)).font(.system(size:11.5,weight:.semibold)).foregroundStyle(toneInk(limit.used))
                    Text("left").font(.system(size:9)).foregroundStyle(muted)
                }.fixedSize()
            case .rings:
                ZStack {Ring(used:limit.used,size:20,width:2.3);AgentIcon(agent:agent,size:11,tile:false)}
                number(limit).font(.system(size:10))
            case .pace where limit.elapsed != nil:
                AgentIcon(agent:agent,size:13,tile:false)
                VStack(spacing:2) {
                    Text(percent(limit.used)).font(.system(size:10,weight:.semibold)).foregroundStyle(toneInk(limit.used)).fixedSize()
                    ZStack(alignment:.leading) {
                        Capsule().fill(.white.opacity(0.2)).frame(width:28,height:3)
                        Capsule().fill(limit.runsOut == nil ? color:tone(max(limit.used ?? 0,NextSteps.nearLimit))).frame(width:28*(limit.used ?? 0)/100,height:3)
                        Rectangle().fill(.white).frame(width:1.5,height:7).offset(x:26.5*(limit.elapsed ?? 0))
                    }.frame(height:7)
                }
            case .agenda where window.reset != nil:
                AgentIcon(agent:agent,size:13,tile:false)
                Text(limit.countdown.replacingOccurrences(of:" ",with:"")).font(.system(size:10,weight:.semibold)).fixedSize().foregroundStyle(toneInk(limit.used))
            case .columns:
                AgentIcon(agent:agent,size:13,tile:false)
                let main = store.usageAccounts().first { $0.id == source.key }?.main ?? [limit]
                HStack(alignment:.bottom,spacing:2) {
                    ForEach(main.indices,id:\.self) { index in
                        RoundedRectangle(cornerRadius:1).fill(.white.opacity(0.18)).frame(width:5,height:17).overlay(alignment:.bottom) {
                            RoundedRectangle(cornerRadius:1).fill(tone(main[index].used)).frame(height:17*(main[index].used ?? 0)/100)
                        }
                    }
                }
            case .batteries:
                AgentIcon(agent:agent,size:13,tile:false);Battery(left:limit.left,width:27,height:13)
            default:
                AgentIcon(agent:agent,size:13,tile:false);number(limit)
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(limit.spoken)
    }
    private func number(_ limit: UsageLimit) -> some View {
        Text(percent(limit.used)).fontWeight(.semibold).fixedSize().foregroundStyle(toneInk(limit.used))
    }
}
