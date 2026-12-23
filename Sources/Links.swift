import SwiftUI

/// A quindeo:// link from a script, a note or a web page. It can fill in a message but never send one.
enum QuindeoLink: Equatable {
    case new(Agent?,folder: String?,text: String)
    case session(String)
    case page(Page)

    static let longest = 4000
    /// Without characters that could hide part of a message from the person reading it.
    static func clean(_ text: String) -> String {
        let hidden: Set<Unicode.GeneralCategory> = [.control,.format,.privateUse,.surrogate,.unassigned]
        var out = String.UnicodeScalarView()
        for scalar in text.replacingOccurrences(of:"\r\n",with:"\n").unicodeScalars where scalar == "\n" || !hidden.contains(scalar.properties.generalCategory) && !scalar.properties.isDefaultIgnorableCodePoint && scalar != "\u{2800}" {out.append(scalar)}
        // Long gaps could push the rest out of sight.
        let close = String(out).replacingOccurrences(of:"[^\\S\n]{20,}",with:" ",options:.regularExpression).replacingOccurrences(of:"\n(?:[^\\S\n]*\n){2,}",with:"\n\n",options:.regularExpression)
        return String(close.prefix(longest)).trimmingCharacters(in:.whitespacesAndNewlines)
    }
    init?(_ url: URL) {
        // Links made for Perch, the app's first name, still work.
        guard ["quindeo","perch"].contains(url.scheme?.lowercased()),let parts = URLComponents(url:url,resolvingAgainstBaseURL:false) else {return nil}
        func value(_ name: String) -> String? { parts.queryItems?.first { $0.name == name }?.value }
        switch (parts.host ?? "").lowercased() {
        case "new":
            var folder = value("folder").map { ($0 as NSString).expandingTildeInPath }
            var directory: ObjCBool = false
            if let given = folder {
                // Only looking at a path under /net can already reach another computer.
                guard given.hasPrefix("/"),!["net","network"].contains((given as NSString).standardizingPath.split(separator:"/").first?.lowercased() ?? ""),!given.unicodeScalars.contains(where:Remote.control),FileManager.default.fileExists(atPath:given,isDirectory:&directory),directory.boolValue else {return nil}
                folder = URL(fileURLWithPath:given).standardizedFileURL.path
            }
            self = .new(value("agent").flatMap { name in Agent.allCases.first { $0.cli == name.lowercased() } },folder:folder,text:QuindeoLink.clean(value("text") ?? ""))
        case "session":
            let id = parts.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
            guard !id.isEmpty,id.count < 200 else {return nil}
            self = .session(id)
        case "usage": self = .page(.usage)
        case "sessions": self = .page(.sessions)
        case "tasks": self = .page(.chats)
        default: return nil
        }
    }
}

extension Store {
    func open(_ url: URL) {
        guard let link = QuindeoLink(url) else {notice = "Quindeo can’t open that link.";show(true);return}
        // Never throw away what the user is writing.
        guard draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {notice = "A link was opened. Send or clear your message first, then open it again.";show(true);return}
        switch link {
        case .new(let agent,let folder,let text):
            startNew(agent)
            if let folder {self.folder = folder}
            draft = text;linked = text.isEmpty ? nil:text
        case .session(let id):
            if let session = sessions.first(where:{ $0.id == id }) {goHome();selected = session.id;screen = .detail} else {navigate(.sessions);notice = "That session isn’t on this Mac."}
        case .page(let page): navigate(page)
        }
        show(true)
    }
}

/// Shows all of a message that a link wrote, so nothing is sent unread.
struct LinkedNote: View {
    let store: Store
    var body: some View {
        if let text = store.linked {
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    Text("A link wrote this message, \(text.count) characters long. Read all of it before you send it.").foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    Button("Clear") {store.draft = "";store.linked = nil}.buttonStyle(Press())
                }
                ScrollView {Text(verbatim:text).font(.system(size:12)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(maxHeight:110).fixedSize(horizontal:false,vertical:text.count < 300)
            }.padding(10).background(amber.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
        }
    }
}
