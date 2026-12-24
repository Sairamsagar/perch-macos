import SwiftUI

/// What a conversation holds, by the length of its text. The agents don't report this split.
struct ContextShare: Equatable, Identifiable {
    enum Part: String, CaseIterable {
        case messages = "Your messages", replies = "Replies", commands = "Commands and output", reads = "File reads", edits = "Edits", other = "Other"
        init(_ kind: TimelineStep.Kind) {
            switch kind {
            case .message: self = .messages
            case .reply: self = .replies
            case .command: self = .commands
            case .read: self = .reads
            case .edit: self = .edits
            case .search,.web,.helper,.tool: self = .other
            }
        }
    }
    let part: Part
    let percent: Int
    var id: String { part.rawValue }

    /// Whole percentages that add up to 100, or nothing without text. Helpers work in contexts of their own.
    static func split(_ steps: [TimelineStep]) -> [ContextShare] {
        var sizes = [Part:Int]()
        for step in steps where step.helper.isEmpty {
            sizes[Part(step.kind),default:0] += (step.detail.isEmpty ? step.title:step.detail).utf8.count+max(0,step.unseen)
        }
        let total = sizes.values.reduce(0,+)
        guard total > 0 else {return []}
        let found = Part.allCases.filter { sizes[$0,default:0] > 0 }
        let exact = found.map { Double(sizes[$0]!)*100/Double(total) }
        var whole = exact.map { Int($0) }
        // What rounding down lost goes to the parts that lost the most.
        let order = found.indices.sorted { let a = exact[$0]-Double(whole[$0]), b = exact[$1]-Double(whole[$1]);return a == b ? $0 < $1:a > b }
        for index in order.prefix(max(0,100-whole.reduce(0,+))) {whole[index] += 1}
        return found.indices.map { ContextShare(part:found[$0],percent:whole[$0]) }
    }
}

struct ContextSplitView: View {
    let store: Store
    let session: Session
    @LocalState private var shares: [ContextShare]?
    @LocalState private var loaded = ""
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Caption("Rough split of this conversation")
            if let shares,loaded == session.id {
                if shares.isEmpty {Text("Nothing recorded yet.").font(.caption).foregroundStyle(muted)}
                ForEach(shares) { share in
                    HStack(spacing:8) {
                        Text(share.part.rawValue).frame(width:130,alignment:.leading)
                        Capsule().fill(Color.white.opacity(0.07)).frame(height:5).overlay(alignment:.leading) {
                            GeometryReader { geo in Capsule().fill(mint).frame(width:max(3,geo.size.width*CGFloat(share.percent)/100)) }
                        }
                        Text(share.percent == 0 ? "<1%":"\(share.percent)%").monospacedDigit().foregroundStyle(muted).frame(width:36,alignment:.trailing)
                    }.font(.caption).accessibilityElement(children:.combine)
                }
            } else {Text("Reading the log…").font(.caption).foregroundStyle(muted)}
            Text("An estimate by text length in the log, not numbers from \(session.agent.short). It leaves out built-in instructions, tools and images, and may include parts the agent has since summarized.")
                .font(.caption2).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading).surface(10)
            .task(id:session.id+"\(session.time.timeIntervalSince1970)") {
                #if QUINDEO_PREVIEW
                if let sample = store.sampleSteps {shares = ContextShare.split(sample);loaded = session.id;return}
                #endif
                let steps = await store.timeline(session)?.steps ?? []
                guard !Task.isCancelled else {return}
                shares = ContextShare.split(steps);loaded = session.id
            }
    }
}
