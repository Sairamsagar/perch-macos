import SwiftUI

@Observable final class TrayPlayback {
    var visible: Bool
    private(set) var ageReference = Date.now
    @ObservationIgnored private var ageTimer: Timer?

    init(visible: Bool = false) { self.visible = visible }

    func setAgeUpdates(_ enabled: Bool) {
        if !enabled {
            ageTimer?.invalidate()
            ageTimer = nil
            return
        }
        guard ageTimer == nil else { return }
        ageReference = .now
        let timer = Timer(timeInterval:30,repeats:true) { [weak self] _ in
            self?.ageReference = .now
        }
        timer.tolerance = 5
        RunLoop.main.add(timer,forMode:.common)
        ageTimer = timer
    }

    deinit { ageTimer?.invalidate() }
}

/// The panel owns presentation state. Data and running sessions stay in Store
/// while the AppKit window switches displays or collapses to the camera strip.
struct Panel:View {
    @Bindable var store:Store
    let layout:NotchLayout
    var playback = TrayPlayback(visible:true)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @LocalState var split:CGFloat = 0.5
    @LocalState var difference = false
    @LocalState var naming = false
    @FocusState var writing: Bool
    var body:some View {
        let reviewing = store.screen == .approval
        let dashboard = store.screen == .home || reviewing
        let visible = layout.expanded && playback.visible
        let timestampPage = [.next,.sessions,.inbox,.chats,.usage].contains(store.page)
        let detailShowsAges = store.screen == .detail || (store.screen == .provider && store.page == .usage)
        let updateAges = visible && ((store.screen == .home && timestampPage) || detailShowsAges)
        let read = visible && store.screen == .detail ? store.current.flatMap { $0.status == .working ? nil:$0 }:nil
        return VStack(spacing:0) {
            Crown(store:store,layout:layout,playback:playback)
            if layout.expanded {
                HStack(spacing:0) {
                    Sidebar(store:store,layout:layout)
                    VStack(alignment:.leading,spacing:12) {
                        if store.screen != .approval && !store.requests.isEmpty {
                            Button {store.screen = .approval} label:{
                                HStack {Image(systemName:"bell.fill");Text("\(store.requests.count) awaiting your decision");Spacer();Image(systemName:"chevron.right")}
                                    .padding(8).background(amber.opacity(0.12),in:RoundedRectangle(cornerRadius:10)).foregroundStyle(amber)
                            }.buttonStyle(.plain)
                        }
                        bar(review:false)
                        ZStack(alignment:.topLeading) {
                            workspace(showing:visible && store.screen == .home)
                                .opacity(dashboard ? 1:0)
                                .allowsHitTesting(dashboard)
                                .accessibilityElement(children:.contain)
                                .accessibilityHidden(!dashboard)
                            SettingsView(store:store,playback:playback)
                                .modifier(PageVisibility(visible:store.screen == .settings,name:"Settings"))
                            conversation
                                .environment(\.activityClock,visible && store.screen == .detail ? playback:nil)
                                .modifier(PageVisibility(visible:store.screen == .composer || store.screen == .detail,name:"Conversation"))
                            if store.screen == .changes {
                                if let session = store.current {SessionChanges(store:store,session:session).fitted("Changes")}
                                else {empty("clock","Session unavailable","Return to Sessions to choose another one.")}
                            }
                            if store.screen == .setup {SetupView(store:store).fitted("Agent setup")}
                            if store.screen == .recap {RecapView(store:store).fitted("Recap")}
                            if store.screen == .contest {
                                if let contest = store.contest {ContestView(store:store,contest:contest).fitted("Compare agents")} else {empty("clock","Comparison unavailable","Return to Sessions to choose a chat.")}
                            }
                            if store.screen == .provider,let a = store.focusedAgent {
                                ProviderDetails(store:store,agent:a).fitted("Provider").id(a)
                                    .environment(\.activityClock,visible && store.page == .usage ? playback:nil)
                                    .transaction { $0.animation = nil }
                                    .transition(.asymmetric(insertion:.opacity.combined(with:.offset(y:5)),removal:.opacity))
                            }
                        }
                        .animation(reduceMotion || !store.requests.isEmpty ? nil:.easeOut(duration:0.15),value:store.screen == .provider)
                        .animation(reduceMotion || !store.requests.isEmpty ? nil:.easeOut(duration:0.15),value:dashboard)
                    }
                    .fitted("Page")
                    .padding(.horizontal,16).padding(.top,13).padding(.bottom,17)
                }
                .frame(height:layout.bodyHeight)
                .allowsHitTesting(!reviewing && store.trustAsk == nil)
                .accessibilityElement(children:.contain)
                .accessibilityHidden(reviewing || store.trustAsk != nil)
                .overlay {
                    if let ask = store.trustAsk {
                        TrustView(store:store,ask:ask)
                            .fitted("Trust")
                            .padding(.horizontal,16).padding(.top,17).padding(.bottom,17)
                            .background(canvas)
                    }
                }
                .overlay {
                    if store.screen == .approval,let request = store.requests.first {
                        VStack(alignment:.leading,spacing:12) {
                            bar(review:true)
                            ApprovalView(store:store,request:request).id(request.id)
                        }
                        .fitted("Review")
                        .padding(.horizontal,16).padding(.top,13).padding(.bottom,17)
                        .background(canvas)
                    }
                }
                .background(canvas).overlay(alignment:.top){Rectangle().fill(hairline).frame(height:0.5)}
            }
        }
        .frame(width:layout.frame.width-2*layout.shoulder,height:layout.frame.height,alignment:.top)
        .frame(width:layout.frame.width).background(.black)
        .clipShape(IslandShape(shoulder:layout.shoulder,radius:layout.corner))
        .foregroundStyle(.white).preferredColorScheme(.dark).tint(mint)
        .onChange(of:updateAges,initial:true) { _, enabled in playback.setAgeUpdates(enabled) }
        .onChange(of:read.map { ReadMark(id:$0.id,time:$0.time) }) { _, mark in
            if mark != nil,let read {store.markReviewed([read])}
        }
        .onChange(of:store.selected) {naming = false}
        .onDisappear { if layout.expanded { playback.setAgeUpdates(false) } }
    }
    private func bar(review:Bool)->some View {
        HStack(spacing:7){
            if store.screen == .home || (!review && store.screen == .approval) {
                Heading(title:store.page.rawValue,count:count)
                switch store.page {
                case .providers:
                    Button("Agent setup") {store.screen = .setup}.buttonStyle(Press()).help("Share instructions, skills and connectors between agents")
                    Dot(color:store.installed.isEmpty ? amber:mint)
                    Text("\(store.installed.count) installed").font(.system(size:12,weight:.medium)).foregroundStyle(muted)
                    Glyph("arrow.clockwise","Check installed providers"){store.refreshProviders()}
                case .next,.sessions,.chats:
                    Button {store.startNew(store.providerFilter ?? store.agent)} label:{
                        HStack(spacing:5) { Image(systemName:"plus");Text("New chat") }
                    }.buttonStyle(Press(primary:store.page != .next))
                case .usage:
                    if !store.usageDetails {DesignMenu(store:store)}
                    Glyph("arrow.clockwise","Check plan usage now"){store.refreshPlans();store.loadUsage(olderThan:2)}
                default: EmptyView()
                }
            } else {
                if store.screen != .settings {
                    if store.screen == .changes {
                        Glyph("chevron.left","Back to the session"){store.screen = .detail;store.notice = ""}
                    } else {
                        Glyph("chevron.left","Back to "+store.page.rawValue){store.goHome()}
                    }
                }
                Heading(title:title)
                if !store.notice.isEmpty {Text(store.notice).lineLimit(2).foregroundStyle(mint).font(.caption).help(store.notice)}
                if store.screen == .detail,let session = store.current {
                    Glyph("macwindow.on.rectangle","Follow this session in its own window") {PopOuts.shared.open(session,store)}
                }
                if store.screen == .settings {
                    Button("Quit Quindeo"){NSApp.terminate(nil)}.buttonStyle(Press())
                }
            }
        }.fitted("Heading").frame(height:30)
    }
    private var count:Int? {
        switch store.page {
        case .providers:return Agent.allCases.count
        case .chats:return store.local.tasks?.count
        case .sessions:return store.sessions.count
        case .inbox:return store.local.queue.count+store.local.cards.count
        default:return nil
        }
    }
    private var title:String {
        switch store.screen {
        case .composer:return "New chat"
        case .settings:return "Settings"
        case .setup:return "Agent setup"
        case .provider:return store.focusedAgent?.rawValue ?? "Provider"
        case .detail:return store.current?.agent.rawValue ?? "Session"
        case .approval:return "Review request"
        case .recap:return "Recap"
        case .contest:return "Compare agents"
        case .changes:return "Changes · "+(store.current?.project ?? "")
        case .home:return store.page.rawValue
        }
    }
    // Keep the dashboard mounted across drill-downs, including session
    // scroll position. Only start the simulator while it is actually visible.
    private func workspace(showing: Bool) -> some View {
        ZStack(alignment:.topLeading) {
            // Next reads every session, so it is mounted only while selected.
            if store.page == .next {
                NextView(store:store).environment(\.activityClock,showing ? playback:nil).fitted("Next")
            }
            ProviderGrid(store:store).onPage(.providers,store.page)
            VStack(spacing:12) {if store.cleaning {CleanupView(store:store)} else {
                SpaceBar(store:store)
                if store.sessionsTab == .projects {ProjectList(store:store)} else {SessionList(store:store)}
            }}
                .environment(\.activityClock,showing && store.page == .sessions ? playback:nil)
                .onPage(.sessions,store.page)
            UsageView(store:store)
                .environment(\.activityClock,showing && store.page == .usage ? playback:nil)
                .onPage(.usage,store.page)
            ActivityView(store:store)
                .environment(\.activityClock,showing && store.page == .inbox ? playback:nil)
                .onPage(.inbox,store.page)
            TasksView(store:store)
                .environment(\.activityClock,showing && store.page == .chats ? playback:nil)
                .onPage(.chats,store.page)
            compare.onPage(.compare,store.page)
            if store.screen == .home {
                switch store.page {
                case .simulator where showing: SimulatorView(sim:store.sim).fitted("Simulator")
                case .ports: ports.fitted("Servers")
                default: EmptyView()
                }
            }
        }.transaction { $0.animation = nil }
    }
    // Reuse the editor for drafts and follow-ups. A hidden editor is
    // disabled, including its Send shortcut, and never holds keyboard focus.
    private var conversation:some View {
        let newChat = store.screen == .composer
        let session = store.screen == .detail ? store.current:nil
        let canReply = session.map { $0.agent.canReply && $0.resumable } ?? false
        let editing = newChat || canReply
        let available = newChat ? store.machine != nil && Remote.agents.contains(store.agent) || store.machine == nil && !store.folder.isEmpty && store.installed.contains(store.agent) :
            (session.map {store.reachable($0.agent,$0.host)} ?? false)
        return VStack(alignment:.leading,spacing:12) {
            if store.screen == .detail {detail}
            else if newChat {composer}
            else {Spacer(minLength:0)}
            let editing = editing && !(newChat && store.pickingIssue)
            input(disabled:!editing || !available)
                .disabled(!editing)
                .opacity(editing ? 1:0)
                .frame(height:!editing && (store.screen == .detail || newChat) ? 0:nil)
                .accessibilityHidden(!editing)
        }
    }
}

private struct ReadMark:Equatable {
    let id:String
    let time:Date
}

private extension View {
    func onPage(_ page:Page,_ selected:Page)->some View {
        self.modifier(PageVisibility(visible:page == selected,name:page.rawValue))
    }
}
private struct PageVisibility:ViewModifier {
    @Environment(\.accessibilityReduceMotion) var reduced
    let visible:Bool
    let name:String
    func body(content:Content)->some View {
        content.fitted(name)
            .transaction { $0.animation = nil }
            .opacity(visible ? 1:0)
            .allowsHitTesting(visible)
            .accessibilityElement(children:.contain)
            .accessibilityHidden(!visible)
            .animation(reduced ? nil:.easeOut(duration:0.14),value:visible)
    }
}
