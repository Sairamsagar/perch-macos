import AppKit
import SwiftUI

/// Which session has which place on screen. A window takes the lowest free one, and each remembers its frame.
struct PopOutList: Equatable {
    static let most = 4
    private(set) var places = [Int:String]()

    func place(of id: String) -> Int? { places.first { $0.value == id }?.key }
    /// The place for a new window. Nil when all are taken.
    mutating func add(_ id: String) -> Int? {
        if let place = place(of:id) {return place}
        guard let free = (0..<Self.most).first(where:{ places[$0] == nil }) else {return nil}
        places[free] = id
        return free
    }
    mutating func remove(_ id: String) {places = places.filter { $0.value != id }}
    /// False when the session already has another window.
    mutating func move(_ old: String,to new: String) -> Bool {
        guard let place = place(of:old),self.place(of:new) == nil else {return false}
        places[place] = new
        return true
    }

    /// The four corners, so that a new window never covers another or most of the panel.
    static func frame(_ place: Int,in room: CGRect) -> CGRect {
        let gap: CGFloat = 16
        let size = CGSize(width:min(370,max(PopOutWindow.least.width,room.width/2-gap*2)),height:min(460,max(PopOutWindow.least.height,(room.height-gap*3)/2)))
        return CGRect(x:place < 2 ? room.maxX-gap-size.width:room.minX+gap,
                      y:place%2 == 0 ? room.maxY-gap-size.height:room.minY+gap,width:size.width,height:size.height).integral
    }
    /// Whether enough of the title bar is on a screen to move the window.
    static func reachable(_ frame: CGRect,on screens: [CGRect]) -> Bool {
        let bar = CGRect(x:frame.minX,y:frame.maxY-20,width:frame.width,height:20)
        return screens.contains { let seen = $0.intersection(bar);return !seen.isNull && seen.width >= 60 && seen.height >= 10 }
    }
}

/// What one window shows and what the user is writing in it.
@Observable final class PopOut {
    fileprivate(set) var id: String
    var draft = ""
    var note = ""
    /// The turn that runs here. A new chat gets its real ID from the agent while it works.
    @ObservationIgnored var run: UUID?
    init(_ id: String) {self.id = id}
    /// Adds to what is already written.
    func insert(_ text: String) {
        draft = draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? text:draft+(draft.last?.isWhitespace == true ? "":"\n\n")+text
    }
}

final class PopOutWindow: NSPanel {
    static let least = CGSize(width:320,height:260)
    let item: PopOut
    init(_ item: PopOut,frame: CGRect) {
        self.item = item
        super.init(contentRect:frame,styleMask:[.titled,.closable,.resizable,.utilityWindow,.nonactivatingPanel],backing:.buffered,defer:false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = false
        collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        animationBehavior = .utilityWindow
        appearance = NSAppearance(named:.darkAqua)
        backgroundColor = NSColor(canvas)
        titlebarAppearsTransparent = true
        contentMinSize = Self.least
        setFrame(frame,display:false)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        // Escape first cancels an unfinished word of an input method.
        if event.type == .keyDown,event.keyCode == 53,(firstResponder as? NSTextView)?.hasMarkedText() != true {close();return}
        super.sendEvent(event)
    }
}

/// Small windows that each follow one session beside the panel.
final class PopOuts: NSObject, NSWindowDelegate {
    static let shared = PopOuts()
    private(set) var list = PopOutList()
    private var windows = [PopOutWindow]()
    /// Replies the user did not send before closing a window.
    private var unsent = [String:String]()
    private var leaving = [ObjectIdentifier:DispatchWorkItem]()

    func open(_ session: Session,_ store: Store) {
        if let window = windows.first(where:{ $0.item.id == session.id }) {window.orderFrontRegardless();return}
        guard let place = list.add(session.id) else {store.notice = "\(PopOutList.most) windows are open. Close one first.";return}
        let screens = NSScreen.screens, pointer = NSEvent.mouseLocation
        let room = (screens.first { $0.frame.contains(pointer) } ?? NSScreen.main ?? screens.first)?.visibleFrame ?? CGRect(x:0,y:0,width:1280,height:800)
        let item = PopOut(session.id), usual = PopOutList.frame(place,in:room), name = "QuindeoSession\(place+1)"
        item.draft = unsent.removeValue(forKey:session.id) ?? ""
        let window = PopOutWindow(item,frame:usual)
        if window.setFrameUsingName(name),!PopOutList.reachable(window.frame,on:screens.map(\.visibleFrame)) {window.setFrame(usual,display:false)}
        window.setFrameAutosaveName(name)
        window.delegate = self
        let host = NSHostingView(rootView:PopOutView(store:store,item:item))
        host.sizingOptions = []
        window.contentView = host
        windows.append(window)
        // The keyboard stays where it is until the user clicks in the window.
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? PopOutWindow,let index = windows.firstIndex(where:{ $0 === window }) else {return}
        windows.remove(at:index)
        leaving.removeValue(forKey:ObjectIdentifier(window.item))?.cancel()
        list.remove(window.item.id)
        let draft = window.item.draft.trimmingCharacters(in:.whitespacesAndNewlines)
        unsent[window.item.id] = draft.isEmpty ? nil:window.item.draft
        window.setFrameAutosaveName("")
        // The click or key that closed it is still being handled by its views.
        DispatchQueue.main.async {window.contentView = nil}
    }
    func closeAll() {for window in windows {window.close()}}

    fileprivate func title(_ item: PopOut,_ text: String) {
        if let window = windows.first(where:{ $0.item === item }),window.title != text {window.title = text}
    }

    /// Follows a session to its new ID. One that is really gone takes its window with it, after a moment
    /// in case the list is only being read again.
    fileprivate func check(_ item: PopOut,present: Bool,_ store: Store) {
        let key = ObjectIdentifier(item)
        leaving.removeValue(forKey:key)?.cancel()
        guard !present else {return}
        if let next = store.renamed(item.run),next != item.id,list.move(item.id,to:next) {item.id = next;return}
        let work = DispatchWorkItem { [weak self,weak item] in
            guard let self,let item,!store.sessions.contains(where:{ $0.id == item.id }) else {return}
            self.windows.first { $0.item === item }?.close()
        }
        leaving[key] = work
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5,execute:work)
    }

    /// Text chosen in one of these windows belongs in its own reply. False when the user is in the panel.
    func insert(_ text: String) -> Bool {
        guard let window = NSApp?.keyWindow as? PopOutWindow else {return false}
        window.item.insert(text)
        return true
    }
}

extension Store {
    /// The ID a running turn has now.
    func renamed(_ run: UUID?) -> String? { run.flatMap { owned[$0]?.id } }

    /// Sends the reply of a pop-out window. Unlike `deliver`, it leaves the panel's page, selection and draft alone.
    func reply(from item: PopOut,to session: Session) {
        let text = item.draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {return}
        let before = notice
        notice = ""
        if let queued = answer(session,text) {
            item.draft = ""
            item.note = queued ? "Queued for the next turn":"Sent"
        } else {item.note = notice.isEmpty ? "This couldn’t be sent.":notice}
        notice = before
    }
    /// Shows a session from its own window in the panel, without losing a new chat the user is writing.
    func bringBack(_ session: Session) {
        if screen == .composer,!draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {notice = "Send or clear your message first, then open that session.";show(true);return}
        if selected != session.id {goHome();selected = session.id}
        screen = .detail;notice = ""
        show(true)
    }
    func review(_ request: Request) {
        guard let index = requests.firstIndex(where:{ $0.id == request.id }) else {return}
        // The review shows the first request.
        if index > 0 {requests.insert(requests.remove(at:index),at:0)}
        screen = .approval
        show(true)
    }
}

struct PopOutView: View {
    let store: Store
    @Bindable var item: PopOut
    @FocusState private var writing: Bool
    var body: some View {
        let session = store.sessions.first { $0.id == item.id }
        let run = store.owned.first { $0.value.id == item.id }?.key
        let title = session.map { store.chatName($0).isEmpty ? $0.project:store.chatName($0) } ?? "Session"
        VStack(alignment:.leading,spacing:10) {
            if let session {
                header(session,title)
                latest(session)
                ConversationView(store:store,session:session)
                reply(session)
            } else {
                Text("This session is no longer available.").foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
        .fitted("Session window")
        .padding(.horizontal,12).padding(.top,6).padding(.bottom,12)
        .background(canvas)
        .foregroundStyle(.white).preferredColorScheme(.dark).tint(mint)
        .onChange(of:run,initial:true) { if let run {item.run = run} }
        .onChange(of:title,initial:true) {PopOuts.shared.title(item,title)}
        .onChange(of:session == nil ? item.id:"",initial:true) { _,missing in PopOuts.shared.check(item,present:missing.isEmpty,store) }
        .onChange(of:item.draft) {if !item.draft.isEmpty {item.note = ""}}
    }
    private func header(_ session: Session,_ title: String) -> some View {
        let color = session.status == .failed ? danger:session.status == .working ? mint:muted
        return HStack(spacing:9) {
            AgentIcon(agent:session.agent,size:28)
            VStack(alignment:.leading,spacing:2) {
                Text(verbatim:title).font(.system(size:13,weight:.semibold)).lineLimit(1).help(title)
                HStack(spacing:5) {
                    if session.status == .working {Dot()}
                    Text(session.status.rawValue).foregroundStyle(color).fixedSize()
                    Text(verbatim:"· "+session.project).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
                }.font(.caption)
            }
            Spacer(minLength:4)
            Glyph("arrow.up.left.and.arrow.down.right","Open in Quindeo") {store.bringBack(session)}
        }
    }
    /// What the agent does now, or the start of its latest reply.
    @ViewBuilder private func latest(_ session: Session) -> some View {
        if let request = store.requests.first(where:{ $0.sessionID == session.id }) {
            Button {store.review(request)} label:{
                HStack {Image(systemName:"bell.fill");Text(request.isQuestion ? "Asks you a question":"Needs your approval");Spacer();Image(systemName:"chevron.right")}
                    .padding(8).background(amber.opacity(0.12),in:RoundedRectangle(cornerRadius:10)).foregroundStyle(amber).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Review it in Quindeo")
        }
        let working = session.status == .working, last = CleanText.tidy(String(session.last.prefix(600)))
        if working || !last.isEmpty {
            VStack(alignment:.leading,spacing:4) {
                Caption(working ? "Now":"Latest reply")
                if working {Text(verbatim:session.activity.isEmpty ? "Working…":session.activity).foregroundStyle(mint).lineLimit(2)}
                if !last.isEmpty {Text(verbatim:last).foregroundStyle(working ? muted:.white).lineLimit(3)}
            }.font(.system(size:12)).frame(maxWidth:.infinity,alignment:.leading).padding(10).surface(11)
        }
    }
    @ViewBuilder private func reply(_ session: Session) -> some View {
        if store.canAnswer(session) {
            let word = session.phase == .working ? "Queue":"Send", empty = item.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            VStack(alignment:.leading,spacing:6) {
                TextField("Reply to \(session.agent.short)…",text:$item.draft,axis:.vertical).lineLimit(1...4).textFieldStyle(.plain).focused($writing)
                    .onKeyPress(keys:[.return,KeyEquivalent("\u{3}")],phases:[.down,.repeat]) {enter($0,session,empty)}
                HStack {
                    Text(verbatim:item.note).font(.caption).foregroundStyle(muted).lineLimit(2)
                    Spacer(minLength:4)
                    Button(word+"  "+ReturnKey.hint(store.returnSends)) {store.reply(from:item,to:session)}
                        .keyboardShortcut(.return,modifiers:.command).buttonStyle(Press(primary:true)).disabled(empty)
                }
            }.padding(10).background(card,in:RoundedRectangle(cornerRadius:12))
        } else {
            Text("This session can’t be continued here.").font(.caption).foregroundStyle(muted)
        }
    }
    private func enter(_ press: KeyPress,_ session: Session,_ empty: Bool) -> KeyPress.Result {
        let editor = NSApp?.keyWindow?.firstResponder as? NSTextView
        switch ReturnKey.action(press.modifiers,on:store.returnSends,composing:editor?.hasMarkedText() == true,suggesting:false,locked:empty,repeated:press.phase == .repeat) {
        case .pass: return .ignored
        case .nothing, .complete: break
        case .newLine: if let editor {editor.insertNewlineIgnoringFieldEditor(nil)} else {item.draft += "\n"}
        case .send: store.reply(from:item,to:session)
        }
        return .handled
    }
}
