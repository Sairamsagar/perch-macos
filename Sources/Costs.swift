import SwiftUI

/// Published API prices in US dollars per million tokens, standard speed.
struct Price {
    let input, read, write, longWrite, output: Double
    /// A larger request costs more: every kind of input by one factor and output by another.
    var limit = Int.max
    var over = (input:1.0,output:1.0)

    /// The day these were read from platform.claude.com/docs/en/about-claude/pricing
    /// and developers.openai.com/api/docs/pricing.
    static let checked = "December 22, 2026"

    private static func claude(_ input: Double,_ read: Double,_ output: Double) -> Price {
        Price(input:input,read:read,write:input*1.25,longWrite:input*2,output:output)
    }
    /// Requests over 272,000 input tokens use OpenAI's long prices.
    private static func openAI(_ input: Double,_ read: Double,_ output: Double) -> Price {
        Price(input:input,read:read,write:input*1.25,longWrite:input*2.5,output:output,limit:272_000,over:(2,1.5))
    }
    /// Models without a separate price for long requests or cache writes.
    private static func flat(_ input: Double,_ read: Double,_ output: Double) -> Price {
        Price(input:input,read:read,write:input,longWrite:input,output:output)
    }
    static let all: [String:Price] = [
        "claude-fable-5-2":claude(8,0.2,40),"claude-mythos-5-2":claude(8,0.2,40),
        "claude-fable-5-1":claude(10,0.25,50),"claude-mythos-5-1":claude(10,0.25,50),
        "claude-fable-5":claude(10,1,50),"claude-mythos-5":claude(10,1,50),
        "claude-opus-5-6":claude(4,0.2,20),"claude-opus-5-5":claude(4,0.2,20),
        "claude-opus-5":claude(5,0.5,25),"claude-opus-4-8":claude(5,0.5,25),"claude-opus-4-7":claude(5,0.5,25),
        "claude-opus-4-6":claude(5,0.5,25),"claude-opus-4-5":claude(5,0.5,25),
        "claude-opus-4-1":claude(15,1.5,75),"claude-opus-4":claude(15,1.5,75),
        "claude-sonnet-5-6":claude(2,0.1,10),"claude-sonnet-5-5":claude(2,0.1,10),"claude-sonnet-5":claude(2,0.2,10),
        "claude-sonnet-4-6":claude(3,0.3,15),"claude-sonnet-4-5":claude(3,0.3,15),"claude-sonnet-4":claude(3,0.3,15),
        "claude-haiku-5-5":Price(input:0.1,read:0.01,write:0.125,longWrite:0.2,output:0.5,limit:100_000,over:(5,5)),
        "claude-haiku-4-5":claude(1,0.1,5),
        "gpt-6.3-astra":openAI(8,0.4,40),"gpt-6.2-astra":openAI(8,0.4,40),"gpt-6-astra":openAI(10,1,50),
        "gpt-6.2-sol":openAI(2,0.1,10),"gpt-6.1-sol":openAI(2,0.1,10),"gpt-6-sol":openAI(2,0.2,10),
        "gpt-6.1-terra":openAI(1,0.05,5),"gpt-6-luna":openAI(0.1,0.01,0.5),
        "gpt-5.6-sol":openAI(5,0.5,30),"gpt-5.6-terra":openAI(2,0.2,12),"gpt-5.6-luna":openAI(0.2,0.02,1.2),
        "gpt-5.5":openAI(5,0.5,30),"gpt-5.4":openAI(2.5,0.25,15),
        "gpt-5.4-mini":flat(0.75,0.075,4.5),"gpt-5.4-nano":flat(0.2,0.02,1.25),
        "gpt-5.3-codex":flat(1.75,0.175,14),"gpt-5.2":flat(1.75,0.175,14),"gpt-5.1":flat(1.25,0.125,10)]

    /// Finds a model by the name its CLI reports, which can carry a provider, a date or a context size.
    static func of(_ model: String) -> Price? {
        var name = model.lowercased()
        if let slash = name.lastIndex(of:"/") {name = String(name[name.index(after:slash)...])}
        if let provider = name.range(of:"anthropic.") {name = String(name[provider.upperBound...])}
        if let bracket = name.firstIndex(of:"[") {name = String(name[..<bracket])}
        if let date = name.range(of:#"[-@]20\d{6}.*$"#,options:.regularExpression) {name = String(name[..<date.lowerBound])}
        return all[name]
    }
}

/// Tokens, and what they would cost at API prices. The provider's own total wins when it gives one.
struct Cost: Codable, Equatable {
    var usage = PromptUsage.zero
    var input = 0.0
    var write = 0.0
    var read = 0.0
    var output = 0.0
    /// Tokens from models without a published price. They are in `usage` and in no amount.
    var unpriced = 0
    /// What the CLI itself says the session cost.
    var reported: Double?
    /// An estimate for the requests that total leaves out.
    var later = 0.0

    var estimate: Double { input+write+read+output }
    var counted: Int { usage.input+usage.output }
    var exact: Bool { reported != nil && later < 0.005 }
    var total: Double? { reported.map { $0+later } ?? (estimate > 0 ? estimate:nil) }
    /// Work in the CLI's total that its log doesn't list, such as web searches and short background requests.
    var unlisted: Double? {
        guard let reported,unpriced == 0,estimate > 0 else {return nil}
        let rest = reported+later-estimate
        return rest >= 0.005 ? rest:nil
    }

    init() {}
    /// One request. `factor` covers fast mode and US-only processing.
    init(_ usage: PromptUsage,model: String,factor: Double = 1,request: Int? = nil) {
        self.usage = usage
        guard let price = Price.of(model) else {unpriced = counted;return}
        let long = (request ?? usage.input) > price.limit
        let a = factor*(long ? price.over.input:1)/1_000_000, b = factor*(long ? price.over.output:1)/1_000_000
        let written = usage.written ?? 0, kept = usage.longWritten ?? 0
        input = Double(max(0,usage.input-usage.cached-written))*price.input*a
        write = (Double(max(0,written-kept))*price.write+Double(kept)*price.longWrite)*a
        read = Double(usage.cached)*price.read*a
        output = Double(usage.output)*price.output*b
    }
    /// Adds the tokens and their estimate. The provider's total stays as it is.
    static func += (a: inout Cost,b: Cost) {
        a.usage = a.usage+b.usage
        a.input += b.input;a.write += b.write;a.read += b.read;a.output += b.output
        a.unpriced += b.unpriced
    }
    /// Takes back an earlier count of the same request.
    static func -= (a: inout Cost,b: Cost) {
        a.usage = a.usage-b.usage
        a.input -= b.input;a.write -= b.write;a.read -= b.read;a.output -= b.output
        a.unpriced -= b.unpriced
    }
    /// The fuller of two views of one session. A run knows the CLI's total, and the log knows the split.
    static func best(_ run: Cost?,_ log: Cost?) -> Cost? {
        guard let run else {return log}
        guard var log else {return run}
        if log.reported == nil,let reported = run.reported {
            // More tokens in the log mean later turns, which that total leaves out.
            guard log.counted <= run.counted else {return log}
            log.reported = reported
            return log
        }
        return run.counted > log.counted ? run:log
    }
}

func money(_ amount: Double,exact: Bool) -> String {
    if amount > 0,amount < 0.01 {return "under "+(0.01).formatted(.currency(code:"USD"))}
    let text = amount.formatted(.currency(code:"USD").precision(.fractionLength(amount >= 1000 ? 0:2)))
    return (exact ? "":"≈")+text
}

extension Session {
    /// Only an amount the CLI gave is exact.
    var costExact: Bool { costs?.exact ?? (agent != .codex) }
    var costText: String? { cost.map { money($0,exact:costExact) } }
    mutating func setCosts(_ costs: Cost?) {
        self.costs = costs
        if let costs {cost = costs.total}
    }
}

/// Input, cache write, cache read and output, each with its tokens and amount.
struct CostTable: View {
    let cost: Cost
    private struct Line: Identifiable {let id: String;let tokens: Int?;let amount: Double?}
    private var lines: [Line] {
        let usage = cost.usage, written = usage.written ?? 0
        // Without any known price an amount of zero would be wrong.
        func amount(_ value: Double) -> Double? { cost.unpriced > 0 && cost.estimate == 0 ? nil:value }
        var lines = [Line(id:"Input",tokens:max(0,usage.input-usage.cached-written),amount:amount(cost.input)),
                     Line(id:"Cache write",tokens:written,amount:amount(cost.write)),
                     Line(id:"Cache read",tokens:usage.cached,amount:amount(cost.read)),
                     Line(id:"Output",tokens:usage.output,amount:amount(cost.output))]
        if let rest = cost.unlisted {lines.append(Line(id:"Not in the log",tokens:nil,amount:rest))}
        return lines
    }
    var body: some View {
        VStack(spacing:5) {
            ForEach(lines) { line in
                HStack(spacing:10) {
                    Text(line.id).frame(maxWidth:.infinity,alignment:.leading)
                    Text(line.tokens.map { $0.formatted() } ?? "").foregroundStyle(muted).frame(width:110,alignment:.trailing)
                    Text(line.amount.map { money($0,exact:true) } ?? "—").frame(width:86,alignment:.trailing)
                }.font(.system(size:12)).monospacedDigit().accessibilityElement(children:.combine)
            }
        }
    }
}

/// The same split on one line. Tokens stand in when no price is known.
struct CostLine: View {
    let cost: Cost
    var body: some View {
        let usage = cost.usage, written = usage.written ?? 0, priced = cost.estimate > 0
        let parts = [("Input",max(0,usage.input-usage.cached-written),cost.input),("Cache write",written,cost.write),("Cache read",usage.cached,cost.read),("Output",usage.output,cost.output)]
        HStack(spacing:0) {
            ForEach(parts,id:\.0) { name,tokens,amount in
                VStack(alignment:.leading,spacing:2) {
                    Text(name).foregroundStyle(muted)
                    Text(priced ? money(amount,exact:true):tokens.formatted(.number.notation(.compactName))).monospacedDigit()
                }.font(.system(size:11.5)).lineLimit(1).frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
            }
        }
    }
}

struct CostView: View {
    let session: Session
    let cost: Cost
    /// Codex subagents keep sessions of their own.
    var children = [Session]()
    /// Folded, the split takes one line and leaves room for the conversation.
    @AppStorage("costDetails") private var open = false

    private var source: String {
        let name = session.agent.rawValue
        if cost.exact {return "Total from \(name). The split uses API prices."}
        if cost.reported != nil {return "Total from \(name), plus an estimate for later work."}
        if cost.total == nil {return "No published price for \(session.model.isEmpty ? "this model":session.model)."}
        return "Estimated from tokens and API prices of \(Price.checked)."
    }
    private var notes: String {
        var notes = [source]
        if cost.total != nil,cost.unpriced > 0 {
            notes.append("\(cost.unpriced.formatted(.number.notation(.compactName))) tokens from models without a published price aren’t in it.")
        }
        let below = children.compactMap(\.cost).reduce(0,+)
        if below > 0 {notes.append("Its subagents cost \(money(below,exact:children.allSatisfy(\.costExact))) more, in their own sessions.")}
        notes.append("This is what the work costs through the API. It isn’t a charge to your plan.")
        return notes.joined(separator:" ")
    }
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Button {open.toggle()} label:{HStack(alignment:.firstTextBaseline) {
                Caption(cost.exact ? "Cost":"Estimated cost")
                Image(systemName:open ? "chevron.up":"chevron.down").font(.system(size:9,weight:.semibold)).foregroundStyle(muted)
                Spacer()
                if let hits = cost.usage.hitRate {
                    Text(hits.formatted(.percent.precision(.fractionLength(0)))+" of input reused").font(.caption).foregroundStyle(muted)
                }
                Text(cost.total.map { money($0,exact:cost.exact) } ?? "Unknown").font(.system(size:15,weight:.semibold)).monospacedDigit()
            }.contentShape(Rectangle())}.buttonStyle(.plain).help(open ? "Show less":"Show tokens and where the numbers come from")
            if open {
                CostTable(cost:cost)
                Text(notes).font(.caption2).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            } else {CostLine(cost:cost)}
        }.padding(10).surface(10)
    }
}
