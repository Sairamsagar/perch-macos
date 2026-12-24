import SwiftUI

extension ReplyNote {
    /// One line without Markdown signs, short enough to recognize the place.
    static func short(_ quote: String,_ most: Int = 90) -> String {
        let plain = quote.count > 2000 ? String(quote.prefix(2000)):quote
        let line = String(RichText.inline(plain).characters).split(whereSeparator:\.isWhitespace).joined(separator:" ")
            .filter { !$0.unicodeScalars.contains { $0.properties.generalCategory == .control } }
        guard line.count > most else {return line}
        let cut = line.prefix(most-1)
        // End after a whole word, unless that would drop most of the text.
        let end = cut.lastIndex(of:" ").map { cut[..<$0] } ?? cut
        return (end.count > most/2 ? end:cut).trimmingCharacters(in:.whitespaces)+"…"
    }
    /// The notes as one message. Notes without a comment are left out.
    static func message(_ notes: [ReplyNote]) -> String {
        notes.compactMap { note in
            let text = note.text.trimmingCharacters(in:.whitespacesAndNewlines)
            return text.isEmpty ? nil:"About “"+short(note.quote)+"”: "+text
        }.joined(separator:"\n\n")
    }
}

extension Store {
    /// Starts a comment on one part, or finds the one already there.
    @discardableResult func noteReply(_ quote: String,in session: Session) -> UUID {
        if let same = replyNotes[session.id]?.first(where:{ $0.quote == quote }) {return same.id}
        let note = ReplyNote(quote:quote,text:"")
        replyNotes[session.id,default:[]].append(note)
        return note.id
    }
    func setReplyNote(_ id: UUID,_ text: String,in session: Session) {
        guard let index = replyNotes[session.id]?.firstIndex(where:{ $0.id == id }) else {return}
        replyNotes[session.id]?[index].text = text
    }
    func removeReplyNote(_ id: UUID,in session: Session) {
        replyNotes[session.id]?.removeAll { $0.id == id }
        if replyNotes[session.id]?.isEmpty == true {replyNotes[session.id] = nil}
    }
    func replyTools(_ session: Session,_ reply: String,more: [BlockTools.More] = [],edit: @escaping (UUID)->Void) -> BlockTools {
        var tools = BlockTools(noted:Set((replyNotes[session.id] ?? []).map(\.quote)),copy:{ [weak self] in self?.copy(CleanText.tidy($0)) })
        if session.agent.canReply && session.resumable {tools.comment = { [weak self] in if let self {edit(noteReply($0,in:session))} }}
        tools.more = [BlockTools.More("Copy reply") { [weak self] in self?.copy(CleanText.tidy(reply)) }]+more
        return tools
    }
    /// Only fills the message field. The user still sends it.
    func insertReplyNotes(_ session: Session) {
        let text = ReplyNote.message(replyNotes[session.id] ?? [])
        guard !text.isEmpty else {return}
        insert(text)
        replyNotes[session.id] = nil
    }
}

/// What one can do with a part of a reply.
struct BlockTools {
    struct More: Identifiable {
        let id: String
        let action: ()->Void
        init(_ title: String,_ action: @escaping ()->Void) {id = title;self.action = action}
    }
    var noted = Set<String>()
    let copy: (String)->Void
    /// Nil where no message can be sent.
    var comment: ((String)->Void)?
    var more = [More]()
}

struct BlockRow<Content: View>: View {
    let tools: BlockTools
    let source: String
    var rightToLeft = false
    @ViewBuilder let content: Content
    @LocalState private var hover = false
    var body: some View {
        let noted = tools.noted.contains(source), word = noted ? "Edit your comment":"Comment on this part"
        let row = content.padding(rightToLeft ? .leading:.trailing,noted ? 28:0).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            .overlay(alignment:rightToLeft ? .topLeading:.topTrailing) {
                if let comment = tools.comment,hover || noted {
                    Button {comment(source)} label:{
                        Image(systemName:noted ? "text.bubble.fill":"text.bubble").font(.system(size:11,weight:.medium)).foregroundStyle(noted ? mint:.white).frame(width:24,height:22).surface(7,hover:true).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(word).accessibilityHidden(true)
                }
            }
            .onHover { hover = $0 }
            .contextMenu {
                if let comment = tools.comment {Button(word) {comment(source)}}
                Button("Copy this part") {tools.copy(source)}
                if !tools.more.isEmpty {Divider()}
                ForEach(tools.more) { item in Button(item.id,action:item.action) }
            }
            .accessibilityElement(children:.combine)
        if let comment = tools.comment {row.accessibilityAction(named:word) {comment(source)}} else {row}
    }
}

/// A reply the way Settings asks for it: laid out, or exactly as written.
struct ReplyText: View {
    let store: Store
    let text: String
    let tools: BlockTools
    var body: some View {
        if store.rawReplies {
            BlockRow(tools:tools,source:text,rightToLeft:TextSide.rightToLeft(text) == true) {
                SidedText(text:text).font(.system(size:store.readingSize)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
            }
        } else {RichText(text,size:store.readingSize,tools:tools)}
    }
}

/// The comments written so far, above the message field.
struct NoteTray: View {
    let store: Store
    let session: Session
    @Binding var editing: UUID?
    @FocusState private var field: UUID?
    // Folded to one line unless a comment is being written, so the reply above stays readable.
    @LocalState private var open = false
    private func focus() {
        guard let editing else {return}
        open = true
        // The new field has to be in the window first.
        DispatchQueue.main.async {field = editing;self.editing = nil}
    }
    private func row(_ note: ReplyNote) -> some View {
        HStack(alignment:.top,spacing:6) {
            VStack(alignment:.leading,spacing:2) {
                Text(verbatim:"“"+ReplyNote.short(note.quote)+"”").font(.caption).foregroundStyle(muted).lineLimit(1)
                TextField("Your comment",text:Binding(get:{store.replyNotes[session.id]?.first { $0.id == note.id }?.text ?? ""},set:{store.setReplyNote(note.id,$0,in:session)}),axis:.vertical)
                    .lineLimit(1...3).textFieldStyle(.plain).focused($field,equals:note.id).onSubmit {field = nil;open = false}
            }.frame(maxWidth:.infinity,alignment:.leading)
            Glyph("xmark","Remove this comment") {store.removeReplyNote(note.id,in:session)}
        }.id(note.id)
    }
    var body: some View {
        let notes = store.replyNotes[session.id] ?? []
        if !notes.isEmpty {
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Caption(notes.count == 1 ? "1 comment":"\(notes.count) comments")
                    Glyph(open ? "chevron.down":"chevron.up",open ? "Hide your comments":"Show your comments") {open.toggle()}
                    Spacer(minLength:4)
                    Button("Add to message") {store.insertReplyNotes(session)}.buttonStyle(Press(primary:true)).disabled(ReplyNote.message(notes).isEmpty).help("Puts your comments into the message field. Nothing is sent yet.")
                }
                if !open {EmptyView()} else if notes.count == 1 {ForEach(notes) {row($0)}} else {
                    ScrollViewReader { proxy in
                        ScrollView {VStack(alignment:.leading,spacing:7) {ForEach(notes) {row($0)}}}.frame(height:58)
                            .onChange(of:field,initial:true) { _,id in if let id {proxy.scrollTo(id)} }
                    }
                }
            }.padding(9).surface(10).onAppear {focus()}.onChange(of:editing) {focus()}
        }
    }
}
