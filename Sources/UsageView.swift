import SwiftUI

struct UsageSummary {
    let sessions:[Session]
    let tokens:Int?
    var tokenText:String { tokens?.formatted() ?? "—" }
    init(agent:Agent,sessions:[Session]){
        self.sessions = sessions.filter{$0.agent == agent}
        let samples = self.sessions.map(\.tokens).filter{$0>0}
        tokens = samples.isEmpty ? nil:samples.reduce(0,+)
    }
}

struct PromptUsageView: View {
    let usage: PromptUsage
    var coverage: String? = nil

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Caption("Prompt cache")
                Spacer()
                if let hitRate = usage.hitRate {
                    Text(hitRate.formatted(.percent.precision(.fractionLength(0)))+" of input reused")
                        .font(.caption.weight(.semibold)).foregroundStyle(mint)
                }
            }
            Text("\(usage.input.formatted()) input · \(usage.cached.formatted()) cached · \(usage.output.formatted()) output")
                .font(.caption).monospacedDigit().foregroundStyle(muted)
                .fixedSize(horizontal:false,vertical:true)
            if let coverage {
                Text(coverage).font(.caption2).foregroundStyle(muted)
            }
        }.padding(10).surface(10)
    }
}

struct UsageView:View {
    let store:Store
    var body:some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                Caption("Provider")
                Spacer()
                Caption("Sessions").frame(width:62,alignment:.trailing)
                Caption("Tokens").frame(width:96,alignment:.trailing)
            }.padding(.leading,9).padding(.trailing,27)
            GeometryReader {geo in
                let height = geo.size.height/CGFloat(Agent.allCases.count)
                VStack(spacing:0) {
                    ForEach(Agent.allCases) { a in
                        UsageRow(agent:a,summary:UsageSummary(agent:a,sessions:store.sessions),height:height) {
                            store.choose(a)
                        }
                    }
                }.surface(11)
            }
            Text("A dash means no token count was reported. Select a row for details.").font(.caption).foregroundStyle(muted)
        }
    }
}

private struct UsageRow:View {
    let agent:Agent
    let summary:UsageSummary
    let height:CGFloat
    let action:()->Void
    @LocalState private var hover = false
    var body:some View {
        Button(action:action) {
            HStack(spacing:8) {
                AgentIcon(agent:agent,size:min(18,height-6),tile:false)
                Text(agent.rawValue).fontWeight(.medium).lineLimit(1)
                if agent == .codex || agent == .claude {
                    Text("Limits").font(.system(size:10.5,weight:.medium)).foregroundStyle(mint)
                        .padding(.horizontal,5).padding(.vertical,1).background(mint.opacity(0.11),in:RoundedRectangle(cornerRadius:5))
                }
                Spacer(minLength:0)
                Text(String(summary.sessions.count)).foregroundStyle(muted).frame(width:62,alignment:.trailing)
                Text(summary.tokenText).foregroundStyle(summary.tokens == nil ? secondaryInk:.white).lineLimit(1).minimumScaleFactor(0.78).frame(width:96,alignment:.trailing)
                Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold)).foregroundStyle(secondaryInk).frame(width:9)
            }.font(.system(size:12)).monospacedDigit().padding(.horizontal,10).frame(height:height)
                .background(hover ? Color.white.opacity(0.075):Color.clear,in:RoundedRectangle(cornerRadius:7))
                .overlay(alignment:.bottom) {
                    if agent != Agent.allCases.last {Rectangle().fill(hairline).frame(height:0.5).padding(.horizontal,10)}
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).onHover {hover = $0}
    }
}
