import SwiftUI

struct ProviderGrid:View {
    let store:Store
    var body:some View {
        let featured = store.installed.contains(store.agent) ? store.agent : (Agent.allCases.first(where:store.installed.contains) ?? store.agent)
        let rest = Agent.allCases.filter{$0 != featured}
        let rows = (rest.count+2)/3
        GeometryReader { geo in
            let pad:CGFloat = geo.size.height > 410 ? 10:8
            let row = (geo.size.height-pad*CGFloat(rows))/(CGFloat(rows)+1.25)
            VStack(spacing:pad) {
                FeaturedProvider(store:store,agent:featured)
                    .frame(height:row*1.25)
                ForEach(0..<rows,id:\.self) { r in
                    HStack(spacing:pad) {
                        ForEach(Array(rest.dropFirst(3*r).prefix(3))) { a in
                            ProviderTile(agent:a,installed:store.installed.contains(a),compact:row < 61) {store.choose(a)}
                        }
                    }.frame(height:row)
                }
            }
        }
    }
}

private struct FeaturedProvider:View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let store:Store
    let agent:Agent
    @LocalState var hover = false
    var body:some View {
        let installed = store.installed.contains(agent)
        let count = store.sessions.filter{$0.agent == agent}.count
        HStack(spacing:10) {
            Button {store.choose(agent)} label:{
                HStack(spacing:12) {
                    AgentIcon(agent:agent,size:45)
                        .scaleEffect(hover && !reduced ? 1.06:1)
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:7) {
                            Text(agent.rawValue).font(.system(size:16,weight:.semibold)).tracking(-0.3)
                            Image(systemName:"chevron.right").font(.system(size:10,weight:.bold)).foregroundStyle(muted)
                        }
                        Text(installed ? (count > 0 ? "\(count) local session"+(count == 1 ? "":"s") : "Installed on this Mac"):"Set up this provider").foregroundStyle(muted).font(.system(size:12))
                    }
                    Spacer(minLength:0)
                }.frame(maxHeight:.infinity).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover {hover = $0}.accessibilityLabel(agent.rawValue)
            Button {if installed {store.startNew(agent)} else {store.choose(agent)}} label:{
                HStack(spacing:5) { Image(systemName:installed ? "plus":"arrow.up.right");Text(installed ? "New chat":"Set up") }
            }.buttonStyle(Press(primary:true))
        }.padding(.horizontal,15)
            .background(LinearGradient(colors:[Color(red:0.085,green:0.19,blue:0.18),Color(red:0.062,green:0.105,blue:0.112)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(mint.opacity(hover ? 0.46:0.21),lineWidth:0.8))
            .animation(reduced ? nil:.smooth(duration:0.2),value:hover)
    }
}

struct ProviderTile:View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let agent:Agent
    let installed:Bool
    let compact:Bool
    let choose:()->Void
    @LocalState var hover = false
    var body:some View {
        Button(action:choose) {
            VStack(spacing:compact ? 3:6) {
                AgentIcon(agent:agent,size:compact ? 21:26,tile:false)
                    .scaleEffect(hover && !reduced ? 1.09:1)
                    .offset(y:hover && !reduced ? -1.5:0)
                Text(agent.rawValue).font(.system(size:12.5,weight:.medium)).lineLimit(1).minimumScaleFactor(0.85)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .overlay(alignment:.topTrailing) {
                    if !installed || hover {
                        Image(systemName:installed ? "arrow.up.right":"arrow.down.circle")
                            .font(.system(size:11,weight:.medium)).foregroundStyle(installed ? mint:amber).padding(8)
                            .transition(.opacity.combined(with:.offset(x:-2,y:2)))
                    }
                }.surface(13)
                .overlay {
                    let shape = RoundedRectangle(cornerRadius:13)
                    shape.fill(RadialGradient(colors:[mint.opacity(0.135),.clear],center:.top,startRadius:0,endRadius:85))
                        .overlay(shape.strokeBorder(mint.opacity(0.42),lineWidth:0.75)).opacity(hover ? 1:0)
                        .allowsHitTesting(false)
                }.contentShape(Rectangle())
        }.buttonStyle(TilePress()).onHover {hover = $0}
            .animation(reduced ? nil:.spring(duration:0.245,bounce:0.16),value:hover)
            .accessibilityLabel(agent.rawValue).accessibilityValue(installed ? "Installed":"Needs setup")
            .help(agent.rawValue+(installed ? " · Installed":" · Set up"))
    }
}

struct ProviderDetails:View {
    let store:Store
    let agent:Agent
    var body:some View {
        let path = store.providerPaths[agent]
        let summary = UsageSummary(agent:agent,sessions:store.sessions)
        ScrollView {
            LazyVStack(alignment:.leading,spacing:13) {
                HStack(spacing:12) {
                    AgentIcon(agent:agent,size:48)
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:6) {Dot(color:path == nil ? amber:mint);Text(path == nil ? "CLI missing":"CLI installed").fontWeight(.semibold)}
                        Text(agent.transport).font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    Button(path == nil ? "Setup guide":"New chat"){
                        if path != nil {store.startNew(agent)} else {NSWorkspace.shared.open(agent.website)}
                    }.buttonStyle(Press(primary:true))
                }.padding(14).surface()
                Button {store.navigate(.sessions);store.providerFilter = agent} label:{
                    HStack {
                        VStack(alignment:.leading,spacing:4){
                            Caption("Local sessions")
                            Text(summary.sessions.count.formatted()).font(.title3.weight(.medium)).monospacedDigit()
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        VStack(alignment:.leading,spacing:4){
                            Caption("Reported tokens")
                            Text(summary.tokenText).font(.title3.weight(.medium)).monospacedDigit()
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        let priced = summary.sessions.filter { $0.cost != nil }
                        if !priced.isEmpty {
                            VStack(alignment:.leading,spacing:4){
                                Caption("Cost")
                                Text(money(priced.compactMap(\.cost).reduce(0,+),exact:priced.allSatisfy(\.costExact))).font(.title3.weight(.medium)).monospacedDigit()
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                        Image(systemName:"chevron.right").font(.caption).foregroundStyle(muted)
                    }.padding(14).surface()
                }.buttonStyle(.plain).help("View sessions")
                if store.page == .usage {
                    let reported = summary.sessions.compactMap(\.promptUsage)
                    if !reported.isEmpty {
                        PromptUsageView(usage:reported.reduce(.zero,+),
                                        coverage:"Reported by \(reported.count) of \(summary.sessions.count) sessions")
                    }
                    Plans(store:store,agent:agent)
                    if !summary.sessions.isEmpty {
                        Caption("Session totals")
                        ForEach(summary.sessions){s in
                            Button {store.selected = s.id;store.screen = .detail} label:{SessionRow(s:s)}.buttonStyle(.plain)
                        }
                    }
                    Text("Totals include cached tokens when reported. Costs with ≈ are estimates at API prices of \(Price.checked). The others come from the CLI. Neither is a charge to your plan.").font(.caption).foregroundStyle(muted)
                }
                if path != nil,Account.agents.contains(agent) {AccountsView(store:store,agent:agent)}
                Caption("Connection")
                if let path {
                    Text("Run the CLI in Terminal to sign in if needed. Quindeo uses its current account unless you choose another for a project.").font(.callout).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                    HStack {
                        Text(path.replacingOccurrences(of:home,with:"~")).font(.system(size:11.5,design:.monospaced)).lineLimit(1).truncationMode(.middle).help(path)
                        Spacer()
                        Glyph("doc.on.doc","Copy launch command"){store.copy(quoteShell(path))}
                    }.padding(.horizontal,11).frame(height:40).surface(10)
                } else {
                    Text("Install the CLI using the provider’s guide, then check again.").foregroundStyle(muted)
                }
                HStack {
                    Button("Provider guide"){NSWorkspace.shared.open(agent.website)}.buttonStyle(Press())
                    Button("Check again"){store.refreshProviders();store.notice = agent.binary == nil ? "CLI missing":"CLI found"}.buttonStyle(Press())
                    Spacer()
                    if !agent.events.isEmpty {
                        Button("Terminal hooks"){store.screen = .settings;store.notice = ""}.buttonStyle(Press())
                    }
                }
                if !agent.canReply {Text("This version supports new chats only.").font(.caption).foregroundStyle(muted)}
            }.padding(.trailing,3)
        }
    }
}

extension Panel {
    @ViewBuilder var composer:some View {
        if store.pickingIssue {IssuePicker(store:store)} else {newChat}
    }
    private var newChat:some View {
        ScrollView {newChatOptions}.scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
    }
    private var newChatOptions:some View {
        VStack(alignment:.leading,spacing:11) {
            LinkedNote(store:store)
            if let fork = store.fork {ForkCard(store:store,fork:fork)} else {
            HStack(spacing:7) {
                Caption("Provider")
                Spacer()
                Text(store.rivals.count > 1 ? "\(store.rivals.count) agents":store.agent.rawValue).fontWeight(.semibold)
                Dot(color:store.machine != nil || store.installed.contains(store.agent) ? mint:amber)
            }
            let installed = store.installed
            HStack(spacing:2) {
                ForEach(store.machine == nil ? Agent.allCases:Remote.agents){ a in
                    let selected = store.rivals.isEmpty ? a == store.agent:store.rivals.contains(a)
                    Button {
                        if !store.rivals.isEmpty {if installed.contains(a) {store.toggleRival(a)};return}
                        store.agent = a
                        if !a.images {store.attachment = nil}
                        store.notice = ""
                    } label:{
                        AgentIcon(agent:a,size:19,tile:false)
                            .frame(maxWidth:.infinity,minHeight:33)
                            .background(selected ? mint.opacity(0.14):Color.clear,in:RoundedRectangle(cornerRadius:8))
                            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(selected ? mint:.clear))
                            .opacity(store.machine != nil || installed.contains(a) ? 1:0.48).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(a.rawValue).accessibilityAddTraits(selected ? .isSelected:[]).help(a.rawValue)
                }
            }.padding(4).surface(11)
            MachineMenu(store:store)
            Caption(store.machine == nil ? "Project":"Project folder on \(store.machine!)")
            if store.machine != nil {
                TextField("~/project",text:$store.remoteFolder).textFieldStyle(.plain).font(.system(size:12.5,design:.monospaced)).padding(12).surface(11).accessibilityLabel("Project folder")
            } else {
            Button { if let url = store.pick(true) { store.folder = url.path } } label:{
                HStack { Image(systemName:"folder").foregroundStyle(mint); Text(store.folder.isEmpty ? "Choose project folder":store.folder).lineLimit(1).truncationMode(.middle); Spacer(); Image(systemName:"chevron.down").foregroundStyle(muted) }.padding(12).surface(11)
            }.buttonStyle(.plain)
            if store.continuing == nil {AlsoFolders(store:store)}
            AccountMenu(store:store,agent:store.agent,folder:store.folder)
            }
            }
            if let from = store.continuing {
                Text((from == store.agent ? "A fresh chat in the same folder. ":"Takes over from \(from.rawValue) in the same folder. ")+" Edit the summary below before you send it.").font(.callout).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)
            } else if store.machine == nil && store.fork == nil && store.rivals.isEmpty {
                HStack(spacing:8) {
                    VStack(alignment:.leading,spacing:2) {
                        Text("Work in a separate copy").fontWeight(.medium)
                        Text(store.separate ? "Uses its own Git branch.":"The agent works in the project folder itself.").font(.caption).foregroundStyle(muted)
                    }
                    Spacer(minLength:4)
                    if store.separate && store.jobDraft == nil {
                        TextField("Name (optional)",text:$store.workspaceName).textFieldStyle(.plain).font(.system(size:12)).padding(.horizontal,9).frame(width:150,height:28).surface(8)
                    }
                    Toggle("Work in a separate copy",isOn:$store.separate).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
                if store.separate && store.jobDraft == nil && !store.folder.isEmpty {
                    CopyBranchMenu(store:store).id(store.folder)
                }
            }
            if store.machine == nil && store.fork == nil && store.continuing == nil && (store.separate || store.rivals.count > 1) {SetupCommandField(store:store).id(store.folder)}
            RivalToggle(store:store)
            if let issue = store.chosenIssue {
                HStack(spacing:7) {
                    Text(issue.label).font(.system(size:11.5,design:.monospaced)).foregroundStyle(mint)
                    Text(verbatim:issue.title).lineLimit(1)
                    Spacer(minLength:4)
                    Glyph("xmark","Remove this issue") {store.dropIssue()}
                }.font(.system(size:12)).padding(.leading,10).padding(.trailing,4).frame(height:32).surface(9)
            }
            if store.machine == nil && store.fork == nil && store.rivals.isEmpty {JobEditor(store:store)}
            if store.machine == nil && store.fork == nil && store.rivals.isEmpty && store.jobDraft == nil && store.chosenIssue == nil && store.continuing == nil {
                HStack(spacing:8) {
                    Button("Start from an issue…") {store.pickingIssue = true}.buttonStyle(Press())
                    Button("Repeat on a schedule…") {store.jobDraft = Job(agent:store.agent,folder:store.folder,text:"")}.buttonStyle(Press())
                }
            }
            if store.machine != nil {Text("The agent runs there with that account’s permissions, and its requests come to Quindeo. Changes, undo, tests and pull requests work only for projects on this Mac.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)}
            else if !store.installed.contains(store.agent) {
                Button("Set up "+store.agent.rawValue){store.choose(store.agent)}.buttonStyle(Press())
            } else {
                if !store.trusts(store.folder) {Text("Choose a trusted folder. The CLI can run tools there and sends your message and attachments to its provider.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)}
            }
            Spacer(minLength:1)
        }
    }
}
