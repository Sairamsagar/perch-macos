import Foundation

/// The chart and the saved report share the same date and agent filters.
struct UsageSelection {
    let days: ClosedRange<Date>
    let agent: Agent?
    let rows: [UsageRow]

    init(_ rows: [UsageRow], days: ClosedRange<Date>, agent: Agent?) {
        self.days = days
        self.agent = agent
        self.rows = rows.filter { days.contains($0.day) && (agent == nil || $0.agent == agent) }
    }
}

/// Only the fields listed here leave the app. Project numbers are local to one report.
struct UsageExport: Encodable {
    struct Row: Encodable {
        let day, agent, project: String
        let projectNumber: Int
        let model: String
        let inputTokens, cacheReadTokens, cacheWriteTokens, outputTokens, newTokens: Int
        let estimatedAPIUSD: Double?
        let unpricedTokens: Int
    }

    let fromDay, throughDay, timeZone, agentFilter: String
    let pricesChecked = Price.checked
    let notes = "Local logs only. Input includes cache reads and writes. New tokens exclude cache reads. API estimates exclude unpriced tokens and do not represent plan charges."
    let rows: [Row]

    private struct Key: Hashable {
        let day: Date
        let agent, folder, model: String
    }

    init(_ selection: UsageSelection, folder: (String) -> String, zone: TimeZone = .current) {
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.calendar = Calendar(identifier:.gregorian)
        format.timeZone = zone
        format.dateFormat = "yyyy-MM-dd"
        fromDay = format.string(from:selection.days.lowerBound)
        throughDay = format.string(from:selection.days.upperBound)
        timeZone = zone.identifier
        agentFilter = selection.agent?.rawValue ?? "All agents"

        var totals = [Key:Cost]()
        for row in selection.rows {
            // A local model can be reported as a path.
            let model = row.model.split(whereSeparator:{ $0 == "/" || $0 == "\\" }).last.map(String.init) ?? "Unknown model"
            let key = Key(day:row.day,agent:row.agent.rawValue,folder:folder(row.folder),model:model)
            totals[key,default:Cost()] += row.cost
        }
        let projects = Set(totals.keys.map(\.folder)).sorted()
        let numbers = Dictionary(uniqueKeysWithValues:projects.enumerated().map { ($0.element,$0.offset+1) })
        let ordered = totals.keys.sorted { ($0.day,$0.agent,$0.folder,$0.model) < ($1.day,$1.agent,$1.folder,$1.model) }
        rows = ordered.map { key in
            let cost = totals[key]!, usage = cost.usage
            let project = key.folder.split(whereSeparator:{ $0 == "/" || $0 == "\\" }).last.map(String.init) ?? "Unknown project"
            return Row(day:format.string(from:key.day),agent:key.agent,project:project,projectNumber:numbers[key.folder]!,
                       model:key.model,inputTokens:usage.input,cacheReadTokens:usage.cached,cacheWriteTokens:usage.written ?? 0,
                       outputTokens:usage.output,newTokens:usage.fresh,estimatedAPIUSD:cost.total,unpricedTokens:cost.unpriced)
        }
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
        return try encoder.encode(self)
    }
}
