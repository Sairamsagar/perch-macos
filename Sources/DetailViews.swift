import SwiftUI
extension Panel {
    func empty(_ symbol:String,_ title:String,_ text:String) -> some View {
        VStack(spacing:9) {
            Spacer()
            Image(systemName:symbol).font(.title).foregroundStyle(mint)
            Text(title).font(.headline)
            Text(text).foregroundStyle(muted).multilineTextAlignment(.center)
            Spacer()
        }.frame(maxWidth:.infinity).padding()
    }
    var ports:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:8) {
            ServerList(servers:store.servers){store.pick(true)}
            Divider()
            HStack { Text("Local TCP listeners").bold(); Spacer(); Glyph("arrow.clockwise","Refresh") { store.scan() } }
            if store.scanning { ProgressView().controlSize(.small) }
            else if store.listeners.isEmpty { empty("network","No listeners found","Refresh after starting your dev server.") }
            Group {
                Group {
                    ForEach(store.listeners) { l in
                        HStack {
                            Text(":\(String(l.port))").font(.system(.body,design:.monospaced)).foregroundStyle(mint).frame(width:64,alignment:.leading)
                            Text(l.name).lineLimit(1)
                            Spacer()
                            Text("PID \(l.pid)").font(.caption).foregroundStyle(muted)
                            Glyph("arrow.up.right.square","Open localhost in browser") { NSWorkspace.shared.open(URL(string:"http://localhost:\(l.port)")!) }
                        }.padding(9).background(card,in:RoundedRectangle(cornerRadius:11))
                    }
                }
            }
            Text("Open HTTP servers only. This list also includes system services.").foregroundStyle(muted).font(.caption)
            }
        }
    }
    var compare:some View {
        VStack(spacing:12) {
            HStack {
                Button("Choose before") { if let u = store.pick() { store.before = NSImage(contentsOf:u) } }.buttonStyle(Press())
                Button("Choose after") { if let u = store.pick() { store.after = NSImage(contentsOf:u) } }.buttonStyle(Press())
                Spacer()
                Toggle("Difference",isOn:$difference).toggleStyle(.switch).controlSize(.mini)
            }
            if let a = store.before,let b = store.after {
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Image(nsImage:a).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
                        Image(nsImage:b).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
                            .mask(alignment:.leading) { Rectangle().frame(width:geo.size.width*(difference ? 1:split)) }.blendMode(difference ? .difference:.normal)
                        if !difference { Rectangle().fill(mint).frame(width:2).offset(x:geo.size.width*split) }
                    }.compositingGroup().contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { split = min(1,max(0,$0.location.x/geo.size.width)) })
                }
                if !difference { Slider(value:$split,in:0...1) }
            } else { empty("rectangle.split.2x1","Compare two screenshots",store.before != nil ? "Before selected. Choose an after image." : store.after != nil ? "After selected. Choose a before image." : "Drag across two images or highlight changed pixels.") }
        }
    }
    @ViewBuilder var detail:some View {
        if let s = store.current {
            HStack {
                AgentIcon(agent:s.agent)
                VStack(alignment:.leading) {
                    HStack(spacing:5) {
                        ColorBar(color:store.projectColor(s.folder)).frame(height:13)
                        if store.isPinned(s) {Image(systemName:"pin.fill").font(.system(size:10)).foregroundStyle(mint)}
                        Text(verbatim:store.name(s) ?? s.project).font(.headline).lineLimit(1)
                    }
                    Text(s.folder).font(.caption).foregroundStyle(muted).lineLimit(1).truncationMode(.middle).help(s.folder)
                }
                Spacer()
                Text(s.status.rawValue).foregroundStyle(mint).font(.caption)
                if s.host == nil {
                    Button("Changes") {store.openChanges(s)}.buttonStyle(Press()).help("Review what changed in this folder")
                    Glyph("macwindow","Go to the window running this session") {store.jump(s)}.disabled(store.jumping)
                    Glyph("folder","Open project") { NSWorkspace.shared.open(URL(fileURLWithPath:s.folder)) }
                }
                CopyMenu(store:store,session:s)
                SessionMenu(store:store,session:s,naming:$naming)
            }
            if naming {RenameField(store:store,session:s,naming:$naming).id(s.id)}
            HStack(spacing:5) {
                ForEach(DetailTab.allCases,id:\.self) { tab in
                    if tab != .steps || store.hasTimeline(s) {Button(tab.rawValue) {store.detailTab = tab}.buttonStyle(Press(primary:store.detailTab == tab)).help(tab.hint)}
                }
                Spacer(minLength:4)
                if let contest = store.contest(of:s) {
                    Button("Compare \(contest.entries.count) agents") {store.contestID = contest.id;store.screen = .contest}.buttonStyle(Press())
                }
            }
            if let copy = store.workspace(for:s.folder) {
                HStack(spacing:8) {
                    Image(systemName:"arrow.triangle.branch").foregroundStyle(muted)
                    Text(verbatim:"Separate copy of "+URL(fileURLWithPath:copy.project).lastPathComponent+", on "+copy.branch).font(.caption).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:4)
                    Button("Merge or remove…") {store.openChanges(s);store.changesTab = .copy}.buttonStyle(Press())
                }
            }
            if let run = store.checkRuns[s.id] {CheckBanner(store:store,session:s,run:run)}
            if store.stoppedAtLimit(s) {
                HStack(spacing:8) {
                    Text(store.opens(s).map { "Stopped at a plan limit. It resets "+PlanReader.moment($0)+"." } ?? "Stopped at a plan limit that has reset.")
                        .foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    handOffMenu(s)
                    Button(store.opens(s) == nil ? "Continue now":"Continue at reset") {store.continueAfterReset(s)}.buttonStyle(Press(primary:true))
                }.padding(10).background(amber.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
            }
            SessionNotices(store:store,session:s)
            if s.contextFull && !store.planned(s) && s.phase != .working && s.agent.canReply && !store.stoppedAtLimit(s) {
                HStack(spacing:8) {
                    Text("This chat is long: \(s.contextText ?? "its context is nearly full"). A fresh one with a summary costs less and forgets less.").font(.system(size:12)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    Button("Start fresh") {store.handOff(s,to:s.agent)}.buttonStyle(Press())
                }.padding(10).background(amber.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
            }
            switch store.detailTab {
            case .steps where store.hasTimeline(s): StepsView(store:store,session:s)
            case .conversation: ConversationView(store:store,session:s)
            default: SessionBody(store:store,s:s)
            }
            if let run = store.active { Button("Stop agent") {run.finish(.stopped)}.buttonStyle(Press()) }
            if s.agent.canReply && s.resumable && s.phase == .working {
                Text(store.canSteer(s) ? "Send now reaches the agent during this turn. Queue waits for the next one.":"Queue a reply for the next available turn.").font(.caption).foregroundStyle(muted)
            }
        } else { empty("clock","Session unavailable","Return to Sessions to choose another one.") }
    }
    @ViewBuilder func handOffMenu(_ s:Session)->some View {
        let others = store.successors(s)
        if !others.isEmpty || store.canFork(s) {
            Menu {
                if store.canFork(s) {Button("Fork this chat") {store.fork(s)};Divider()}
                ForEach(others) { agent in Button("Hand off to "+agent.rawValue) {store.handOff(s,to:agent)} }
            } label:{
                Text("Go on elsewhere…").font(.system(size:12,weight:.semibold)).padding(.horizontal,11).frame(height:30)
                    .background(Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:9)).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Fork it into a second chat, or start another agent with a summary you can edit")
        }
    }
    func input(disabled:Bool)->some View {
        let job = store.screen == .composer ? store.jobDraft:nil
        // Command-Return in the queue editor must never send the main draft.
        let editingQueue = store.screen == .detail && store.current.map { store.editingQueue(for:$0) } == true
        let locked = disabled || store.missingDraftImage || editingQueue || store.preparing || store.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || PresetDesk.shared.typing
        let stopped = locked || job?.days.isEmpty == true
        let send = {if job != nil {store.saveJob()} else {store.send()}}
        return VStack(spacing:8) {
            if !disabled,store.screen == .detail,let session = store.current,!store.draft.isEmpty || store.attachment != nil {
                HStack {
                    Text(store.missingDraftImage ? "Image missing. Remove or replace it.":"Draft kept on this Mac").foregroundStyle(store.missingDraftImage ? amber:muted).lineLimit(1)
                    Spacer()
                    Button("Clear draft") {store.discardDraft(for:session)}.buttonStyle(.plain).foregroundStyle(mint)
                }.font(.caption)
            }
            if !disabled {PresetEditor(store:store);Suggestions(store:store)}
            TextField("Message your agent… Type @ for a file or / for a skill",text:$store.draft,axis:.vertical).lineLimit(2...5).textFieldStyle(.plain).focused($writing)
                .onKeyPress(.tab) {
                    guard let first = store.suggested.first else {return .ignored}
                    store.complete(first)
                    return .handled
                }
                .modifier(ComposerField(store:store,focused:writing,locked:stopped,send:send))
            // On its own line, because the buttons below fill a small panel.
            if let file = store.attachment {
                HStack(spacing:6) {
                    Image(systemName:"photo").foregroundStyle(muted)
                    Text(verbatim:file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Glyph("xmark.circle","Remove attachment") { store.attachment = nil }
                    Spacer(minLength:0)
                }.font(.caption)
            }
            HStack(spacing:6) {
                if (store.screen == .detail ? store.current?.agent ?? store.agent:store.agent).images && (store.screen == .detail ? store.current?.host:store.machine) == nil {
                    PromptMenu(store:store,images:true)
                } else {PromptMenu(store:store,images:false)}
                if Dictation.available {Glyph("mic","Dictate with the Mac’s own dictation") {writing = true;Dictation.start()}}
                ModelMenu(store:store,agent:store.screen == .detail ? store.current?.agent ?? store.agent:store.agent)
                if store.screen != .detail || store.current?.phase != .working {PlanToggle(store:store,agent:store.screen == .detail ? store.current?.agent ?? store.agent:store.agent).layoutPriority(1)}
                Spacer()
                if store.screen == .detail,store.canSteer(store.current) {
                    Button {store.steer()} label:{ViewThatFits(in:.horizontal) {Text("Send now  ⇧⌘↵").fixedSize();Text("Send now").fixedSize()}}.keyboardShortcut(.return,modifiers:[.command,.shift]).buttonStyle(Press()).disabled(locked).help("The agent reads it before its next step")
                }
                if store.screen == .composer && job == nil && store.machine == nil && store.fork == nil && store.rivals.isEmpty {
                    Button {store.addTask()} label:{ViewThatFits(in:.horizontal) {Text(store.editingTask == nil ? "Add to tasks":"Save task").fixedSize();Image(systemName:"text.badge.checkmark")}}.buttonStyle(Press()).accessibilityLabel(store.editingTask == nil ? "Add to tasks":"Save task").help("Save this for later on the Tasks page")
                        .disabled(store.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .help("Quindeo starts it when there is room on the board")
                }
                let word = job != nil ? "Save job":store.screen == .detail && store.current?.phase == .working ? "Queue":"Send"
                Button(action:send) {ViewThatFits(in:.horizontal) {Text(word+"  "+ReturnKey.hint(store.returnSends)).fixedSize();Text(word).fixedSize()}}.keyboardShortcut(.return,modifiers:.command).buttonStyle(Press(primary:true)).disabled(stopped)
            }
        }.padding(11).background(card,in:RoundedRectangle(cornerRadius:13))
            .dropDestination(for:URL.self) { files, _ in store.drop(files) }
            .background(PresetKeys(store:store))
    }
}
