import SwiftUI
import UniformTypeIdentifiers

enum DetailTab: String, CaseIterable {
    case latest = "Latest", conversation = "Conversation", steps = "Activity"
    var hint: String {
        switch self {
        case .latest: "The latest message and reply"
        case .conversation: "Every message and reply"
        case .steps: "Every step this session took"
        }
    }
}

/// A whole session as text the user can keep.
enum SavedChat {
    static func title(_ session: Session,_ name: String?) -> String {
        name ?? session.title.split(whereSeparator:\.isNewline).first.map { String($0.prefix(80)) } ?? session.project
    }
    static func markdown(_ session: Session,name: String?,steps: [TimelineStep],all: Bool) -> String {
        var out = ["# "+title(session,name),"\(session.agent.rawValue) in \(session.project), started \(session.started.formatted(date:.long,time:.shortened))"]
        for step in steps where all || step.helper.isEmpty && [.message,.reply].contains(step.kind) {
            switch step.kind {
            case .message where step.helper.isEmpty: out.append("## You"+(step.time.map { ", "+$0.formatted(date:.abbreviated,time:.shortened) } ?? "")+"\n\n"+step.detail)
            case .reply where step.helper.isEmpty: out.append("## \(session.agent.short)\n\n"+step.detail)
            default:
                let place = step.path.isEmpty ? step.title:step.path
                var line = "- "+(step.helper.isEmpty ? "":step.helper+": ")+step.kind.rawValue.capitalized+": `"+place.replacingOccurrences(of:"`",with:"'")+"`"
                if step.added+step.removed > 0 {line += " (+\(step.added) −\(step.removed))"}
                if step.failed {line += ", failed"}
                // Neighbouring steps make one list.
                if let last = out.last,last.hasPrefix("- ") {out[out.count-1] = last+"\n"+line} else {out.append(line)}
            }
        }
        return out.joined(separator:"\n\n")+"\n"
    }
    static func filename(_ title: String) -> String {
        let safe = title.map { "/:\\\0".contains($0) || $0.isNewline ? "-":$0 }
        return String(String(safe).prefix(60)).trimmingCharacters(in:.whitespaces.union(CharacterSet(charactersIn:".")))+".md"
    }
}

extension Store {
    /// The messages Quindeo itself kept, for an agent whose log it can't read.
    func keptMessages(_ session: Session) -> [TimelineStep] {
        var all = local.messages[session.id] ?? []
        if session.phase == .working || all.isEmpty {all += [session.title,session.last]}
        return all.enumerated().compactMap { index,text in
            text.isEmpty ? nil:TimelineStep(id:index,kind:index%2 == 0 ? .message:.reply,title:text,detail:text)
        }
    }
    /// Every message and reply, from the agent's own log when there is one.
    func conversation(_ session: Session) async -> [TimelineStep] {
        if hasTimeline(session),let found = await timeline(session),!found.steps.isEmpty {return found.steps}
        return keptMessages(session)
    }
    func export(_ session: Session,steps: Bool) {
        let name = name(session)
        Task { @MainActor in
            let text = SavedChat.markdown(session,name:name,steps:await conversation(session),all:steps)
            choosing = true
            defer {choosing = false;show(true)}
            let panel = NSSavePanel()
            panel.nameFieldStringValue = SavedChat.filename(SavedChat.title(session,name))
            panel.allowedContentTypes = [UTType(filenameExtension:"md") ?? .plainText]
            panel.canCreateDirectories = true
            NSApp.activate(ignoringOtherApps:true)
            guard panel.runModal() == .OK,let url = panel.url else {return}
            do {try Data(text.utf8).write(to:url,options:.atomic);notice = "Saved"} catch {notice = "Couldn’t save it there."}
        }
    }
}

struct ConversationView: View {
    let store: Store
    let session: Session
    @LocalState private var messages: [ConversationMessage]?
    @LocalState private var loadedSession = ""
    @LocalState private var jump: String?
    @LocalState private var query = ""
    @LocalState private var place = ScrollPlace()
    /// The message a jump went to, marked for a moment.
    @LocalState private var lit: String?
    @LocalState private var editing: UUID?
    private func go(_ id: String) {place.aim(id);lit = id;jump = id}
    /// The user's previous or next message among those shown.
    @discardableResult private func step(_ forward: Bool,_ shown: [ConversationMessage]) -> Bool {
        let at = place.reading(shown.map(\.id))
        guard let index = PromptJump.target(shown.map { $0.step.kind == .message },from:at?.index,inside:at?.inside ?? false,forward:forward) else {return false}
        go(shown[index].id)
        return true
    }
    var body: some View {
        let words = query.trimmingCharacters(in:.whitespaces).lowercased()
        let all = loadedSession == session.id ? (messages ?? []):[]
        let saved = Set(store.notes(session).bookmarks)
        let bookmarked = all.filter { saved.contains($0.id) }
        let missing = saved.subtracting(bookmarked.map(\.id))
        let shown = words.isEmpty ? all:all.filter { $0.step.detail.lowercased().contains(words) }
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:7) {
                Image(systemName:"magnifyingglass").foregroundStyle(muted)
                TextField("Find in this conversation",text:$query).textFieldStyle(.plain)
                if !words.isEmpty {Text("\(shown.count) of \(all.count)").font(.caption).foregroundStyle(muted);Glyph("xmark.circle.fill","Clear") {query = ""}}
                if shown.contains(where:{ $0.step.kind == .message }) {
                    HStack(spacing:0) {
                        Glyph("chevron.up","Your previous message (⌥↑)") {step(false,shown)}
                        Glyph("chevron.down","Your next message (⌥↓)") {step(true,shown)}
                    }
                }
                Glyph("number",store.rawReplies ? "Show replies laid out":"Show replies as raw text",store.rawReplies ? mint:muted) {store.rawReplies.toggle()}
                if !saved.isEmpty && loadedSession == session.id {
                    Menu {
                        ForEach(bookmarked) { message in
                            Button {
                                query = ""
                                go(message.id)
                            } label: {
                                Text(verbatim:(message.step.kind == .message ? "You":session.agent.short)+" · "+message.step.detail.shortened(54))
                            }
                        }
                        if !missing.isEmpty {
                            Divider()
                            Text("\(missing.count) unavailable in this log")
                            Button("Remove unavailable bookmarks") {
                                store.annotate(session) { $0.bookmarks.removeAll { missing.contains($0) } }
                            }
                        }
                    } label: {Label("\(saved.count)",systemImage:"bookmark.fill").foregroundStyle(mint)}
                        .menuStyle(.borderlessButton).fixedSize().help("Jump to a bookmark").accessibilityLabel("Bookmarks")
                }
            }.padding(.horizontal,10).frame(height:32).surface(10)
            if shown.isEmpty {
                Text(messages == nil || loadedSession != session.id ? "Reading the conversation…":words.isEmpty ? "Nothing recorded yet.":"No message contains this.").foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment:.leading,spacing:14) {
                            ForEach(shown) { message in
                                HStack(alignment:.top,spacing:4) {
                                    row(message.step).frame(maxWidth:.infinity,alignment:.leading)
                                        .overlay {if lit == message.id {RoundedRectangle(cornerRadius:11).strokeBorder(mint.opacity(0.7)).allowsHitTesting(false)}}
                                    let chosen = saved.contains(message.id)
                                    Glyph(chosen ? "bookmark.fill":"bookmark",chosen ? "Remove bookmark":"Bookmark this message",chosen ? mint:muted) {
                                        store.toggleBookmark(message.id,in:session)
                                    }
                                }
                                .onGeometryChange(for:CGFloat.self) { $0.frame(in:.scrollView(axis:.vertical)).minY } action:{ place.tops[message.id] = $0 }
                                .onDisappear {place.tops[message.id] = nil}
                            }
                        }.padding(.trailing,4).reports(to:place)
                    }.starts(at:words.isEmpty ? .bottom:.top,place)
                        .overlay(alignment:.bottom) {NewBelow(place:place) {if let last = shown.last {proxy.scrollTo(last.id,anchor:.bottom)}}}
                        .onChange(of:jump,initial:true) { _,key in
                            if let key {proxy.scrollTo(key,anchor:.top);jump = nil}
                        }
                }
            }
            NoteTray(store:store,session:session,editing:$editing)
        }.frame(maxHeight:.infinity,alignment:.top)
        .background(PromptKeys { forward in
            guard store.screen == .detail,store.trustAsk == nil,!store.choosing else {return false}
            return step(forward,shown)
        })
        .task(id:lit) {
            guard lit != nil else {return}
            try? await Task.sleep(for:.seconds(1.2))
            if !Task.isCancelled {lit = nil}
        }
        .task(id:session.id+"\(session.time.timeIntervalSince1970)") {
            if loadedSession != session.id {jump = nil;lit = nil;query = "";messages = nil;editing = nil;place.reset()}
            #if QUINDEO_PREVIEW
            if let sample = store.sampleSteps {messages = ConversationMessage.index(sample);loadedSession = session.id;return}
            #endif
            let read = await store.conversation(session)
            guard !Task.isCancelled else {return}
            let indexed = await Task.detached(priority:.userInitiated) {ConversationMessage.index(read)}.value
            guard !Task.isCancelled else {return}
            if !store.followReplies,loadedSession == session.id,let old = messages,Self.arrived(old,indexed,query) {place.arrived()}
            messages = indexed;loadedSession = session.id
        }
    }
    /// Whether the list on screen gets something new. A reply that grew counts too.
    static func arrived(_ old: [ConversationMessage],_ new: [ConversationMessage],_ query: String) -> Bool {
        let known = Set(old.map(\.id)), words = query.trimmingCharacters(in:.whitespaces).lowercased()
        return new.contains { !known.contains($0.id) && (words.isEmpty || $0.step.detail.lowercased().contains(words)) }
    }
    @ViewBuilder private func row(_ step: TimelineStep) -> some View {
        if step.kind == .message {
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Caption("You")
                    Spacer()
                    if let time = step.time {Text(time.formatted(date:Calendar.current.isDateInToday(time) ? .omitted:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(secondaryInk)}
                    Glyph("arrow.uturn.left","Use this message again") {store.insert(step.detail)}
                }
                SidedText(text:step.detail).font(.system(size:store.readingSize)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }.padding(.horizontal,11).padding(.bottom,10).padding(.top,3).background(card,in:RoundedRectangle(cornerRadius:11))
        } else {
            let fork = !step.mark.isEmpty && store.canFork(session) ? [BlockTools.More("Fork from this reply…") {store.fork(session,at:step)}]:[]
            ReplyText(store:store,text:step.detail,tools:store.replyTools(session,step.detail,more:fork) {editing = $0})
        }
    }
}
