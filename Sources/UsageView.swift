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
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                let agents = store.planAgents
                if agents.isEmpty {
                    Text("Install Claude Code, Codex, Antigravity or Grok Build to see plan limits and resets here.")
                        .font(.callout).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                } else {
                    VStack(spacing:0) {
                        ForEach(agents) { agent in
                            PlanCard(store:store,agent:agent)
                            if agent != agents.last {Rectangle().fill(hairline).frame(height:0.5)}
                        }
                    }.surface(13)
                    Text("Read from each CLI with its own sign-in. A check sends no prompt and uses none of your plan.")
                        .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }
                HStack(spacing:8) {
                    Caption("Tokens on this Mac")
                    Spacer()
                    Caption("Sessions").frame(width:62,alignment:.trailing)
                    Caption("Tokens").frame(width:96,alignment:.trailing)
                }.padding(.leading,9).padding(.trailing,27).padding(.top,4)
                VStack(spacing:0) {
                    ForEach(Agent.allCases) { a in
                        UsageRow(agent:a,summary:UsageSummary(agent:a,sessions:store.sessions),height:32) {
                            store.choose(a)
                        }
                    }
                }.surface(11)
                Text("A dash means no token count was reported. Select a row for details.").font(.caption).foregroundStyle(muted)
            }.padding(.trailing,4)
        }
    }
}

private struct PlanCard:View {
    let store:Store
    let agent:Agent
    @LocalState private var confirming = false
    var body:some View {
        let report = store.plan(agent)
        let model = store.sessions.first { $0.agent == agent && !$0.model.isEmpty }?.model
        VStack(alignment:.leading,spacing:9) {
            HStack(alignment:.top,spacing:9) {
                AgentIcon(agent:agent,size:20,tile:false)
                VStack(alignment:.leading,spacing:2) {
                    HStack(spacing:7) {
                        Text(agent.short).font(.system(size:14,weight:.semibold))
                        if let plan = report?.plan,!plan.isEmpty {
                            Text(plan).font(.system(size:10.5,weight:.semibold)).foregroundStyle(mint)
                                .padding(.horizontal,6).padding(.vertical,2).background(mint.opacity(0.12),in:RoundedRectangle(cornerRadius:5))
                        }
                    }
                    Text(agent.source+(model.map { " · last used "+$0 } ?? "")).font(.caption).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength:4)
                if store.checkingPlans.contains(agent) {
                    Text("Checking…").font(.caption).foregroundStyle(muted)
                } else if let report {
                    ActivityAge(date:report.updated).font(.caption).foregroundStyle(muted)
                }
            }
            if let report {
                ForEach(report.windows.indices,id:\.self) { index in PlanBar(window:report.windows[index]) }
                ForEach(report.notes,id:\.self) { note in
                    Text(note).font(.system(size:11.5)).foregroundStyle(muted)
                }
            }
            if agent == .codex {
                if let resets = report?.resets,resets > 0 {
                    if confirming {
                        Text("Use one free reset now? This can’t be undone. Codex decides which limits it resets.").font(.system(size:12)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button("Cancel") {confirming = false}.buttonStyle(Press())
                            Button("Use one reset") {confirming = false;store.redeemReset()}.buttonStyle(Press(primary:true))
                        }
                    } else {
                        Button(store.redeeming ? "Asking Codex…":"Use a free reset…") {confirming = true}.buttonStyle(Press()).disabled(store.redeeming)
                    }
                }
                if !store.redeemMessage.isEmpty {Text(store.redeemMessage).font(.caption).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)}
            }
            if let error = store.planErrors[agent] {
                Text((report == nil ? "":"Showing the last answer. ")+error).font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            } else if report == nil && !store.checkingPlans.contains(agent) {
                Text("Not checked yet.").font(.caption).foregroundStyle(muted)
            }
        }.padding(.horizontal,13).padding(.vertical,11).accessibilityElement(children:agent == .codex ? .contain:.combine)
    }
}

private struct PlanBar:View {
    let window:PlanWindow
    var body:some View {
        let over = window.reset.map { $0 < .now } ?? false
        let used = over ? nil:window.used
        let tint = (used ?? 0) >= 95 ? danger:(used ?? 0) >= NextSteps.nearLimit ? amber:mint
        HStack(spacing:12) {
            VStack(alignment:.leading,spacing:1) {
                Text(window.label).font(.system(size:12.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.85)
                if let reset = window.reset {
                    Text((over ? "Reset ":"Resets ")+PlanReader.moment(reset)).font(.system(size:11)).foregroundStyle(muted).lineLimit(1)
                }
            }.frame(width:150,alignment:.leading)
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.11))
                    .overlay(alignment:.leading) {
                        let share = min(100,max(0,used ?? 0))/100
                        Capsule().fill(tint).frame(width:share == 0 ? 0:max(5,geo.size.width*share))
                    }
            }.frame(height:5)
            Text(used.map { "\(Int($0))%" } ?? "—").font(.system(size:13,weight:.semibold)).monospacedDigit()
                .foregroundStyle(used == nil ? secondaryInk:tint == mint ? .white:tint).frame(width:44,alignment:.trailing)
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
