import SwiftUI
import ImageIO

struct QueueView:View {
    let store:Store
    var id:String?
    var body:some View {
        ForEach(store.local.queue.filter{id == nil || $0.session.id == id}) { turn in
            QueuedMessage(store:store,turn:turn)
        }
    }
}

private struct QueuedMessage: View {
    let store: Store
    let turn: Turn
    // The same queue may also be mounted behind this view in Inbox.
    @LocalState private var beganHere = false
    @FocusState private var focused: Bool
    var body: some View {
        let paused = store.editingQueue(for:turn.session)
        VStack(alignment:.leading,spacing:5) {
            if let draft = store.queueDrafts[turn.id] {
                Text("Queue paused for "+turn.session.project).font(.caption.bold()).foregroundStyle(amber)
                TextField("Follow-up",text:Binding(get:{store.queueDrafts[turn.id] ?? ""},set:{ value in
                    if store.queueDrafts[turn.id] != nil {store.queueDrafts[turn.id] = value}
                }),axis:.vertical).lineLimit(2...6).textFieldStyle(.plain).padding(7).surface(8)
                    .focused($focused).onAppear {if beganHere {focused = true;beganHere = false}}
                HStack {
                    Text("Both choices resume the queue.").font(.caption).foregroundStyle(muted)
                    Spacer()
                    Button("Keep original") {store.finishQueuedEdit(turn.id,save:false)}.buttonStyle(Press())
                    Button("Save") {store.finishQueuedEdit(turn.id,save:true)}.buttonStyle(Press(primary:true))
                        .disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            } else {
                HStack(spacing:4) {
                    Text(turn.held ? "Paused · Review before sending" : turn.at.map{"Autopilot · "+$0.formatted()} ?? (paused ? "Paused · ":"Queued · ")+turn.session.project)
                        .foregroundStyle(amber).font(.caption.bold()).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength:0)
                    if turn.held {
                        Button("Review"){store.review(turn)}.buttonStyle(Press())
                    } else if turn.editable && !paused {
                        let items = store.local.queue.filter { $0.editable && $0.belongs(to:turn.session) }
                        if items.count > 1 {
                            if items.first?.id != turn.id {Glyph("arrow.up","Move earlier in this chat"){store.moveQueued(turn.id,earlier:true)}}
                            if items.last?.id != turn.id {Glyph("arrow.down","Move later in this chat"){store.moveQueued(turn.id,earlier:false)}}
                        }
                        Glyph("pencil","Edit queued message"){beganHere = true;store.editQueued(turn.id)}
                    }
                    Glyph("xmark","Cancel queued message"){store.cancelQueued(turn.id)}
                }
                Text(verbatim:turn.text).lineLimit(3).textSelection(.enabled)
            }
            if turn.image != nil {Label("Image attached",systemImage:"photo").font(.caption).foregroundStyle(muted)}
        }.padding(9).background(amber.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
    }
}
struct ActivityView:View {
    let store:Store
    @LocalState private var full:UUID?
    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:10) {
                QueueView(store:store)
                ForEach(store.local.cards) { item in
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            Circle().fill(mint).frame(width:7,height:7)
                            Text(item.title).bold().lineLimit(1)
                            Spacer()
                            ActivityAge(date:item.time).foregroundStyle(muted).font(.caption)
                            Glyph("xmark","Dismiss"){store.local.cards.removeAll{$0.id == item.id};store.local.save()}
                        }
                        Text(verbatim:item.message).lineLimit(full == item.id ? nil:3).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        if !item.paths.isEmpty {
                            ScrollView(.horizontal) { HStack {
                                ForEach(item.paths.indices,id:\.self){ i in
                                    let url = URL(fileURLWithPath:item.paths[i])
                                    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label:{
                                        AttachmentThumbnail(url:url,visible:store.page == .inbox)
                                    }.buttonStyle(.plain)
                                }
                            } }
                        }
                        HStack {
                            if !item.message.isEmpty {Button(full == item.id ? "Less":"Read full"){full = full == item.id ? nil:item.id}}
                            if item.paths.count == 2 {Button("Compare"){
                                store.before = NSImage(contentsOfFile:item.paths[0]);store.after = NSImage(contentsOfFile:item.paths[1]);store.page = .compare
                            }}
                            Spacer()
                            if store.sessions.contains(where:{$0.id == item.session}) {
                                Button("Open session"){store.selected = item.session;store.screen = .detail}.buttonStyle(Press(primary:true))
                            }
                        }.buttonStyle(Press())
                    }.padding(12).background(card,in:RoundedRectangle(cornerRadius:14))
                }
                if store.local.cards.isEmpty && store.local.queue.isEmpty {
                    Text("Finished sessions, photos and queued replies appear here.").foregroundStyle(muted).padding(.top,64)
                }
            }
        }
    }
}
struct ServerList:View {
    @ObservedObject var servers:Servers
    let pick:()->URL?
    var body:some View {
        HStack {Text("Project scripts").bold();Spacer();Button("Add project"){if let dir = pick(){servers.load(dir)}}.buttonStyle(Press(primary:true))}
        if !servers.error.isEmpty {Text(servers.error).foregroundStyle(amber)}
        ForEach(servers.all){ServerRow(server:$0)}
    }
}
struct Plans:View {
    let store:Store
    let agent:Agent
    let conn = Connections()
    @LocalState var status = ""
    @LocalState var confirm = false
    var body:some View {
        if agent == .codex || agent == .claude {
            let report = agent == .codex ? store.limits:store.claudeLimits
            HStack {
                Text(agent.rawValue+" limits").bold()
                Spacer()
                if let report {Text(report.limitsDate.formatted()).foregroundStyle(muted).font(.caption)}
            }
            if let report {
                ForEach(report.limits,id:\.minutes){window in
                    let stale = window.reset < Date()
                    VStack(alignment:.leading,spacing:6) {
                        HStack{Text(window.label);Spacer();Text(stale ? "Waiting for update":"\(max(0,100-Int(window.used)))% left").foregroundStyle(window.used>85 ? amber:mint)}
                        ProgressView(value:min(100,max(0,window.used)),total:100).tint(window.used>85 ? amber:mint)
                        Text((stale ? "Last reset ":"Resets ")+window.reset.formatted()).font(.caption).foregroundStyle(muted)
                    }.padding(12).background(card,in:RoundedRectangle(cornerRadius:12))
                }
            } else {Text("Waiting for the CLI to report usage.").foregroundStyle(muted)}
        }
        if agent == .claude {
        let enabled = conn.hasLimits()
        Button(enabled ? "Disconnect Claude limits":"Connect Claude limits"){confirm.toggle()}.buttonStyle(Press())
        if confirm {
            Text("Updates Claude Code’s status line in ~/.claude/settings.json. Quindeo saves a backup and leaves custom status lines untouched. Restart Claude after changing this.").foregroundStyle(muted)
            Button("Confirm"){do {try conn.enableLimits(!enabled);status = enabled ? "Disconnected":"Connected"; if enabled {store.local.claudeUsage = nil;store.local.save()}} catch {status = "Unable to update settings. Check for an existing custom status line."};confirm = false}.buttonStyle(Press(primary:true))
        }
        if !status.isEmpty {Text(status).foregroundStyle(muted)}
        }
        if agent == .codex || agent == .claude {
        Text("Autopilot").font(.headline)
        Text("Choose a session to schedule a single follow-up one minute after a reported reset. Your Mac can sleep normally. Quindeo checks the schedule when it wakes.").font(.caption).foregroundStyle(muted)
        QueueView(store:store)
        }
    }
}
struct SessionBody:View {
    let store:Store
    var s:Session
    @LocalState private var showSchedule = false
    @LocalState private var expanded = false
    @LocalState private var splitting = false
    @LocalState private var editing: UUID?
    @LocalState private var place = ScrollPlace()
    private var facts:[String] {
        var facts = [s.duration,s.tokenText]
        if let account = store.account(s.account) {facts.insert(account.name,at:0)}
        // One can look into the context where Quindeo can read the log. Elsewhere it is only a number.
        if let context = s.contextText,!store.hasTimeline(s) {facts.append(context)}
        if let cost = s.costText {facts.append(cost)}
        return facts
    }
    var body:some View {
        ScrollViewReader { proxy in
            page.overlay(alignment:.bottom) {NewBelow(place:place) {proxy.scrollTo("reply",anchor:.bottom)}}
        }
        NoteTray(store:store,session:s,editing:$editing)
    }
    private var page:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Text(facts.joined(separator:"  ·  ")).font(.caption).foregroundStyle(muted)
                    if let context = s.contextText,store.hasTimeline(s) {
                        Button {splitting.toggle()} label:{
                            HStack(spacing:4) {Text(context);Image(systemName:splitting ? "chevron.up":"chevron.down").font(.system(size:8,weight:.semibold))}.font(.caption).foregroundStyle(muted).contentShape(Rectangle())
                        }.buttonStyle(.plain).fixedSize().help(splitting ? "Hide what fills the context":"Show roughly what fills the context").accessibilityValue(splitting ? "Open":"Closed")
                    }
                    Spacer()
                    if s.resumable && s.agent.canReply {
                        if !s.handoff.isEmpty,s.resumable || store.movedFrom[s.id] == nil {Glyph("terminal","Copy Terminal resume command"){store.copy(s.handoff)}}
                        if [.codex,.claude].contains(s.agent) && s.phase != .working {
                            Button("Autopilot"){showSchedule.toggle()}.buttonStyle(Press())
                        }
                    }
                }
                if splitting,s.contextText != nil,store.hasTimeline(s) {ContextSplitView(store:store,session:s)}
                if showSchedule {
                    let report = store.liveLimits(s.agent,store.account(s.account))
                    let future = (report?.limits ?? []).filter{$0.reset>Date()}
                    Text(future.isEmpty ? "No upcoming reset reported." : "Send “Continue where you left off.” once, one minute after reset. Choose a time only if the CLI won’t resume automatically. This uses your plan.").foregroundStyle(amber)
                    ForEach(future,id:\.minutes) { l in
                        Button("Schedule · "+l.reset.addingTimeInterval(60).formatted()) {store.schedule(s,limit:l);showSchedule = false}.buttonStyle(Press())
                    }
                }
                let children = store.sessions.filter{$0.parent == s.id}
                if let cost = s.costs { CostView(session:s,cost:cost,children:children) }
                else if let usage = s.promptUsage { PromptUsageView(usage:usage) }
                QueueView(store:store,id:s.id)
                if !children.isEmpty || !s.subagents.isEmpty {
                    DisclosureGroup("Subagents") {
                        if !children.isEmpty {HelperTreeView(store:store,root:s.id)}
                        ForEach(s.subagents.indices,id:\.self) { i in Text(verbatim:s.subagents[i]).font(.caption).foregroundStyle(muted) }
                    }
                }
                if let messages = store.local.messages[s.id],messages.count > 2 {
                    DisclosureGroup("Earlier messages",isExpanded:$expanded) {
                        ForEach(0..<max(0,messages.count-(s.phase == .working ? 0:2)),id:\.self) { i in
                            SidedText(text:messages[i]).font(.system(size:store.readingSize)).foregroundStyle(i%2 == 0 ? mint:Color.white).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                }
                if !s.title.isEmpty { SidedText(text:s.title).font(.system(size:store.readingSize,weight:.medium)).padding(10).background(card,in:RoundedRectangle(cornerRadius:10)).textSelection(.enabled) }
                if s.status == .working && !s.activity.isEmpty { Text(s.activity).lineLimit(2).foregroundStyle(mint) }
                if s.last.isEmpty {Text(s.status == .working ? "Working…":"No response recorded yet.")}
                else {ReplyText(store:store,text:s.last,tools:store.replyTools(s,s.last) {editing = $0}).id("reply")}
            }.frame(maxWidth:.infinity,alignment:.leading).reports(to:place)
        }.onChange(of:s.id) {place.reset();editing = nil;splitting = false}
            .onChange(of:[s.id,s.last]) { old,new in
                if !store.followReplies,old[0] == new[0],!new[1].isEmpty {place.arrived()}
            }
    }
}
struct ChatList:View {
    let store:Store
    var body:some View {
        ScrollView {
            LazyVStack {
                ForEach(store.local.chats){s in
                    HStack {
                        Button{store.selected = s.id;store.screen = .detail} label:{SessionRow(s:s)}.buttonStyle(.plain)
                        Glyph("trash","Delete local chat copy"){
                            store.discardDraft(for:s)
                            store.local.chats.removeAll{$0.id == s.id};store.local.messages[s.id] = nil
                            store.local.cards.removeAll{$0.session == s.id};store.local.save();store.merge()
                        }
                    }
                }
                if store.local.chats.isEmpty {
                    Text("Start a chat with an installed agent. Use the Terminal button in a session to copy the resume command.").foregroundStyle(muted).padding()
                }
            }
        }
    }
}

/// Decode only a bounded thumbnail on a worker, and only if Inbox is visible.
private struct AttachmentThumbnail:View {
    let url:URL
    let visible:Bool
    @LocalState private var preview:NSImage?
    var body:some View {
        Group {
            if let preview { Image(nsImage:preview).resizable().scaledToFit().frame(height:90) }
            else { Label(url.lastPathComponent,systemImage:"doc").lineLimit(1) }
        }
        .task(id:visible) {
            guard visible,preview == nil else {return}
            let location = url
            let result = await Task.detached(priority:.utility) { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(location as CFURL,nil) else {return nil}
                let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:520,kCGImageSourceShouldCacheImmediately:true]
                return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
            }.value
            guard !Task.isCancelled,let result else {return}
            preview = NSImage(cgImage:result,size:.zero)
        }
    }
}
