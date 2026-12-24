import SwiftUI

/// Something that completes what the user is typing: a project file after "@", or a skill after "/".
struct Suggestion: Identifiable, Equatable {
    var title: String
    var note = ""
    /// What takes the place of the typed word.
    var text: String
    var icon = "doc"
    var id: String { icon+text }
}

enum Mention: Equatable {
    case file(String), skill(String)

    /// The word being typed, when it asks for a list.
    static func at(_ draft: String) -> Mention? {
        guard draft.count < 40_000 else {return nil}
        let word = draft.reversed().prefix { !$0.isWhitespace }.reversed()
        guard let first = word.first,word.count < 120 else {return nil}
        if first == "@" {return .file(String(word.dropFirst()))}
        if first == "/" && word.count == draft.count && !word.dropFirst().contains("/") {return .skill(String(word.dropFirst()))}
        return nil
    }
    static func replace(_ draft: String,with text: String) -> String {
        let word = draft.reversed().prefix { !$0.isWhitespace }.count
        return draft.dropLast(word)+text+" "
    }
    /// How a file is written in a message. Claude Code opens a file named after "@".
    static func reference(_ path: String,_ agent: Agent) -> String {
        let quoted = path.contains(where:\.isWhitespace) ? "\""+path.replacingOccurrences(of:"\"",with:"\\\"")+"\"":path
        return (agent == .claude ? "@":"")+quoted
    }

    // Files

    static func files(_ folder: String) -> [String] {
        if let names = Git.names(Git.read(folder,["ls-files","-co","--exclude-standard","--deduplicate","-z"],seconds:8,limit:8_000_000)) {return Array(names.prefix(50_000))}
        // Without Git, look a little way down and leave the big folders out.
        let skip: Set = ["node_modules","build","dist","target","Pods","vendor"], root = URL(fileURLWithPath:folder).resolvingSymlinksInPath()
        guard let walker = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.isDirectoryKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) else {return []}
        var found = [String]()
        for case let url as URL in walker {
            if (try? url.resourceValues(forKeys:[.isDirectoryKey]))?.isDirectory == true {
                if skip.contains(url.lastPathComponent) || walker.level > 5 {walker.skipDescendants()}
            } else {found.append(String(url.resolvingSymlinksInPath().path.dropFirst(root.path.count+1)))}
            if found.count >= 5000 {break}
        }
        return found
    }
    static func rank(_ files: [String],_ typed: String,most: Int = 7) -> [String] {
        let typed = typed.lowercased()
        guard !typed.isEmpty else {return Array(files.sorted { ($0.filter { $0 == "/" }.count,$0) < ($1.filter { $0 == "/" }.count,$1) }.prefix(most))}
        var found = [(Int,Int,String)]()
        for file in files {
            let low = file.lowercased()
            guard low.contains(typed) else {continue}
            let name = low.split(separator:"/").last.map(String.init) ?? low
            found.append((name == typed ? 0:name.hasPrefix(typed) ? 1:name.contains(typed) ? 2:3,file.count,file))
        }
        return found.sorted { $0 < $1 }.prefix(most).map(\.2)
    }

    // Skills

    /// The one-line description at the top of a skill or command file.
    static func about(_ file: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom:file) else {return ""}
        defer {try? handle.close()}
        let text = String(decoding:(try? handle.read(upToCount:6000)) ?? Data(),as:UTF8.self), lines = text.components(separatedBy:"\n")
        guard lines.first?.trimmingCharacters(in:.whitespaces) == "---" else {return ""}
        for (index,line) in lines.enumerated().dropFirst() {
            if line.hasPrefix("---") {break}
            guard line.hasPrefix("description:") else {continue}
            var value = line.dropFirst(12).trimmingCharacters(in:.whitespaces)
            if ["",">","|",">-","|-"].contains(value),lines.indices.contains(index+1) {value = lines[index+1].trimmingCharacters(in:.whitespaces)}
            return String(value.trimmingCharacters(in:CharacterSet(charactersIn:"\"'")).prefix(140))
        }
        return ""
    }
    static func skills(_ agent: Agent,_ setups: [AgentSetup]) -> [Suggestion] {
        guard ChatOptions.agents.contains(agent) else {return []}
        var found = [String:Suggestion]()
        // A project's own skill comes last, so it wins over a personal one with the same name.
        for setup in setups {
            for skill in setup.skills() {
                guard let place = agent == .claude ? skill.claude:skill.codex else {continue}
                found[skill.name] = Suggestion(title:skill.name,note:about(place.appendingPathComponent("SKILL.md")),text:(agent == .claude ? "/":"$")+skill.name,icon:"wand.and.stars")
            }
            guard agent == .claude else {continue}
            let folder = setup.claudeSkills.deletingLastPathComponent().appendingPathComponent("commands")
            for name in (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? [] where name.hasSuffix(".md") && !name.hasPrefix(".") {
                let short = String(name.dropLast(3))
                found[short] = Suggestion(title:short,note:about(folder.appendingPathComponent(name)),text:"/"+short,icon:"terminal")
            }
        }
        return found.values.filter { !$0.title.contains(where:\.isWhitespace) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    static func rank(_ skills: [Suggestion],_ typed: String,most: Int = 7) -> [Suggestion] {
        let typed = typed.lowercased()
        if typed.isEmpty {return Array(skills.prefix(most))}
        let first = skills.filter { $0.title.lowercased().hasPrefix(typed) }
        let rest = skills.filter { !$0.title.lowercased().hasPrefix(typed) && ($0.title+" "+$0.note).lowercased().contains(typed) }
        return Array((first+rest).prefix(most))
    }
}

extension Store {
    /// Where the message being written goes. Nil for another computer.
    var writingPlace: (agent: Agent,folder: String)? {
        if screen == .detail {return current.flatMap { $0.host == nil && !$0.folder.isEmpty ? ($0.agent,$0.folder):nil }}
        return machine == nil && !folder.isEmpty ? (agent,folder):nil
    }
    func complete(_ suggestion: Suggestion) {draft = Mention.replace(draft,with:suggestion.text);suggested = []}
    /// Files dropped on the message: one picture is attached, and other files are named in the text.
    @discardableResult func drop(_ files: [URL]) -> Bool {
        let files = files.filter(\.isFileURL)
        guard !files.isEmpty else {return false}
        guard let place = writingPlace else {notice = "Choose a project on this Mac first.";return false}
        let root = URL(fileURLWithPath:place.folder).resolvingSymlinksInPath().path+"/"
        for file in files.prefix(20) {
            if attachment == nil,place.agent.images,["png","jpg","jpeg","webp"].contains(file.pathExtension.lowercased()) {attachment = file;continue}
            let path = file.resolvingSymlinksInPath().path
            insert(Mention.reference(path.hasPrefix(root) ? String(path.dropFirst(root.count)):path,place.agent))
        }
        return true
    }
}

struct Suggestions: View {
    let store: Store
    @LocalState private var files = [String:[String]]()
    @LocalState private var skills = [String:[Suggestion]]()
    var body: some View {
        let mention = Mention.at(store.draft), place = store.writingPlace
        VStack(alignment:.leading,spacing:1) {
            ForEach(store.suggested) { item in
                Button {store.complete(item)} label:{
                    HStack(spacing:8) {
                        Image(systemName:item.icon).foregroundStyle(mint).frame(width:15)
                        Text(verbatim:item.title).lineLimit(1).truncationMode(.head).layoutPriority(1)
                        Text(verbatim:item.note).foregroundStyle(muted).lineLimit(1)
                        Spacer(minLength:2)
                        if item == store.suggested.first {Text(store.returnSends ? "↵":"tab").font(.caption2).foregroundStyle(secondaryInk)}
                    }.font(.system(size:12)).padding(.horizontal,8).frame(height:25)
                        .background(item == store.suggested.first ? Color.white.opacity(0.07):.clear,in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .task(id:"\(String(describing:mention))\(place?.folder ?? "")\(place?.agent.cli ?? "")") {
            #if QUINDEO_PREVIEW
            return
            #else
            guard let mention,let place else {if !store.suggested.isEmpty {store.suggested = []};return}
            switch mention {
            case .file(let typed):
                let known = files[place.folder]
                let all = known != nil ? known!:await Task.detached(priority:.userInitiated) {Mention.files(place.folder)}.value
                if known == nil {files[place.folder] = all}
                let found = await Task.detached(priority:.userInitiated) {Mention.rank(all,typed)}.value
                guard !Task.isCancelled else {return}
                store.suggested = found.map { Suggestion(title:$0,text:Mention.reference($0,place.agent)) }
            case .skill(let typed):
                let key = place.agent.cli+place.folder, home = store.setupHome, project = store.settingsFolder(place.folder)
                let known = skills[key]
                let all = known != nil ? known!:await Task.detached(priority:.userInitiated) {Mention.skills(place.agent,[AgentSetup(home:home,project:nil),AgentSetup(home:home,project:project)])}.value
                guard !Task.isCancelled else {return}
                skills[key] = all;store.suggested = Mention.rank(all,typed)
            }
            #endif
        }
    }
}

/// The Mac's own dictation. It asks for the microphone itself, so Quindeo needs no permission and hears nothing.
enum Dictation {
    static let action = Selector(("startDictation:"))
    static var available: Bool { NSApplication.shared.responds(to:action) }
    static func start() {
        NSApp.activate(ignoringOtherApps:true)
        // The text field needs to have the cursor first.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15) {_ = NSApp.perform(action,with:nil)}
    }
}
