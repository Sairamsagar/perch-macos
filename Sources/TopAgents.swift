import SwiftUI

/// The agents used most lately. A day counts half as much every three days, so a
/// new habit takes over within days and one busy afternoon doesn't.
struct AgentUse {
    /// The days each agent was used, counted from 1970 in the user's time zone.
    var days = [Agent:Set<Int>]()
    static let window = 14

    static func day(_ date: Date,_ calendar: Calendar = .current) -> Int {
        Int((date.timeIntervalSince1970+Double(calendar.timeZone.secondsFromGMT(for:date)))/86400)
    }
    mutating func add(_ agent: Agent,_ date: Date) {
        guard date.timeIntervalSince1970 > 0 else {return}
        days[agent,default:[]].insert(Self.day(date))
    }
    /// Recent use first. Installed agents without any fill the places that are left.
    func top(_ count: Int = 4,installed: Set<Agent>,now: Date = .now) -> [Agent] {
        let today = Self.day(now)
        let rated = Agent.allCases.enumerated().compactMap { index, agent -> (agent: Agent,score: Double,last: Int,index: Int)? in
            let used = days[agent] ?? []
            let score = used.reduce(0.0) { sum, day in
                let age = max(0,today-day)
                return age < Self.window ? sum+pow(0.5,Double(age)/3):sum
            }
            guard score > 0 || installed.contains(agent) else {return nil}
            return (agent,score,used.max() ?? 0,index)
        }
        return rated.sorted {
            if abs($0.score-$1.score) > 0.001 {return $0.score > $1.score}
            return $0.last == $1.last ? $0.index < $1.index:$0.last > $1.last
        }.prefix(count).map(\.agent)
    }

    /// Folders where agents that Quindeo reads no history from keep one file or folder per
    /// session. Only names and dates are read. The depth skips files that a usage check changes.
    static let traces: [(agent: Agent,path: String,depth: Int)] = [
        (.grok,".grok/sessions",2),(.agy,".gemini/antigravity-cli/conversations",1),(.gemini,".gemini/tmp",2)]
    static func traced(_ home: String) -> [(Agent,Date)] {
        traces.flatMap { trace -> [(Agent,Date)] in
            let root = URL(fileURLWithPath:home+"/"+trace.path)
            guard let walker = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.contentModificationDateKey],options:.skipsHiddenFiles) else {return []}
            var found = [(Agent,Date)](), seen = 0
            for case let url as URL in walker {
                seen += 1
                if seen > 5000 {break}
                if walker.level >= trace.depth {walker.skipDescendants()}
                guard walker.level == trace.depth,let date = (try? url.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate else {continue}
                found.append((trace.agent,date))
            }
            return found
        }
    }
}

extension Store {
    /// Updates the agents in the strip. Runs after sessions change and once an hour.
    func rankAgents() {
        var use = AgentUse()
        for (name,days) in local.agentDays ?? [:] {if let agent = Agent(rawValue:name) {use.days[agent] = Set(days)}}
        for session in sessions where session.parent.isEmpty {
            use.add(session.agent,session.time)
            use.add(session.agent,session.started)
        }
        for (agent,date) in tracedUse {use.add(agent,date)}
        // The last days of each agent, so a quiet one keeps its place among the quiet ones.
        let kept = Dictionary(uniqueKeysWithValues:use.days.map { ($0.key.rawValue,Array($0.value.sorted().suffix(AgentUse.window))) })
        if local.agentDays != kept {local.agentDays = kept;local.save()}
        let found = use.top(installed:Set(installed))
        guard found != topAgents else {return}
        let width = stripRow
        topAgents = found
        if stripRow != width {displaysChanged()}
    }
    func traceUse() {
        guard watch,Date().timeIntervalSince(tracedAt) > 3600 else {return}
        tracedAt = .now
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let found = AgentUse.traced(home)
            DispatchQueue.main.async {
                guard let self else {return}
                self.tracedUse = found
                self.rankAgents()
            }
        }
    }
    var stripRow: StripRow {
        guard showTopAgents,topAgents.count > 1,stripUsage == "auto" || stripUsage == "off" else {return .none}
        return StripRow(count:topAgents.count,cell:stripUsage == "off" ? AgentRow.small:AgentRow.cell)
    }
}

/// The room a row of agents needs in the strip.
struct StripRow: Equatable {
    static let none = StripRow(count:0,cell:0)
    var count: Int
    var cell: CGFloat
    /// Beside a camera the first half of the row sits on the left and the rest on the right.
    var left: Int { (count+1)/2 }
    var side: CGFloat { CGFloat(left)*cell }
    /// How much wider the strip gets on a display without a camera.
    func added(wide: Bool) -> CGFloat { count == 0 ? 0:CGFloat(count)*cell+10-(wide ? 60:46) }
}

/// The agents in the strip, each with its tightest limit. One that reports no limit shows its icon.
struct AgentRow: View {
    static let cell: CGFloat = 54, small: CGFloat = 24
    let store: Store
    let agents: ArraySlice<Agent>
    var body: some View {
        HStack(spacing:0) {
            ForEach(agents) { agent in
                HStack(spacing:3) {
                    if store.stripUsage == "off" {icon(agent)}
                    else if let limit = store.stripLimit(for:agent) {StripUsage(store:store,source:limit.source,window:limit.window)}
                    else {icon(agent)}
                }.frame(width:store.stripUsage == "off" ? Self.small:Self.cell)
            }
        }
    }
    private func icon(_ agent: Agent) -> some View {
        AgentIcon(agent:agent,size:15,tile:false).accessibilityElement(children:.ignore).accessibilityLabel(agent.rawValue)
    }
}
