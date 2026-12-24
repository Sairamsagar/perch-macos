import SwiftUI

struct DiffLine: Equatable {
    enum Kind { case context, added, removed, gap }
    let kind: Kind
    var number: Int?
    let text: String
    /// The text was shortened.
    var cut = false
}

struct ChangedFile: Identifiable, Equatable {
    enum State: String { case modified = "Changed", added = "New", deleted = "Deleted", renamed = "Renamed" }
    var path: String
    var state = State.modified
    var lines = [DiffLine]()
    var note = ""
    var id: String { path }
    var added: Int { lines.lazy.filter { $0.kind == .added }.count }
    var removed: Int { lines.lazy.filter { $0.kind == .removed }.count }
    /// A line was too long to show in full.
    var cut: Bool { lines.contains(where:\.cut) }
}

struct ChangeFailure: Error, Equatable { let message: String }

struct ChangeSet: Equatable {
    var files = [ChangedFile]()
    var truncated = false
    var range: DiffRange?
}

enum Diff {
    static let longestLine = 400

    /// Parses `git diff` output. Hunk headers say how many lines follow, so a
    /// removed line such as "-- old" is never mistaken for a file header.
    static func parse(_ text: String) -> [ChangedFile] {
        var files = [ChangedFile]()
        var old = 0, new = 0, number = 0
        // Swift treats a Windows line ending as one character, so split on plain ones.
        for line in text.replacingOccurrences(of:"\r\n",with:"\n").split(separator:"\n",omittingEmptySubsequences:false) {
            if old > 0 || new > 0 {
                let mark = line.first ?? " "
                switch mark {
                case "+": files[files.count-1].lines.append(clip(.added,number,line.dropFirst()));new -= 1;number += 1;continue
                case "-": files[files.count-1].lines.append(clip(.removed,nil,line.dropFirst()));old -= 1;continue
                case "\\": continue
                default: files[files.count-1].lines.append(clip(.context,number,line.dropFirst()));old -= 1;new -= 1;number += 1;continue
                }
            }
            if line.hasPrefix("diff --git ") {
                files.append(ChangedFile(path:header(line)))
            } else if files.isEmpty {
                continue
            } else if let hunk = hunk(line) {
                if !files[files.count-1].lines.isEmpty {files[files.count-1].lines.append(DiffLine(kind:.gap,text:""))}
                (old,new,number) = hunk
            } else if line.hasPrefix("+++ "),let path = name(line.dropFirst(4)) {files[files.count-1].path = path}
            else if line.hasPrefix("--- "),let path = name(line.dropFirst(4)) {files[files.count-1].path = path}
            else if line.hasPrefix("new file") {files[files.count-1].state = .added}
            else if line.hasPrefix("deleted file") {files[files.count-1].state = .deleted}
            else if line.hasPrefix("rename to ") {files[files.count-1].state = .renamed;files[files.count-1].path = unquote(line.dropFirst(10))}
            else if line.hasPrefix("Binary files") {files[files.count-1].note = "Binary file"}
            else if line.hasPrefix("new mode") {files[files.count-1].note = "File permissions changed"}
        }
        return files
    }

    /// "@@ -12,4 +12,6 @@" gives the old count, the new count and the first new line.
    static func hunk(_ line: Substring) -> (Int,Int,Int)? {
        guard line.hasPrefix("@@ -") else {return nil}
        let parts = line.split(separator:" ")
        guard parts.count >= 4,parts[2].hasPrefix("+") else {return nil}
        func range(_ value: Substring) -> (Int,Int)? {
            let numbers = value.dropFirst().split(separator:",").map { Int($0) }
            guard let start = numbers.first ?? nil else {return nil}
            return (start,numbers.count > 1 ? numbers[1] ?? 1:1)
        }
        guard let a = range(parts[1]),let b = range(parts[2]),[a.0,a.1,b.0,b.1].allSatisfy((0...1_000_000_000).contains) else {return nil}
        return (a.1,b.1,b.0)
    }

    static func clip(_ kind: DiffLine.Kind,_ number: Int?,_ text: Substring) -> DiffLine {
        guard text.count > longestLine else {return DiffLine(kind:kind,number:number,text:String(text))}
        return DiffLine(kind:kind,number:number,text:String(text.prefix(longestLine))+"…",cut:true)
    }
    private static func header(_ line: Substring) -> String {
        // Replaced by the ---, +++ or rename line when the file has one.
        let names = line.dropFirst(11)
        if let split = names.range(of:" b/",options:.backwards) {return unquote(names[split.upperBound...])}
        return unquote(names)
    }
    private static func name(_ value: Substring) -> String? {
        let path = unquote(value)
        return path == "/dev/null" ? nil:String(path.dropFirst(2))
    }
    private static func unquote(_ value: Substring) -> String {
        var text = value
        // Git ends a name that contains spaces with a tab.
        if text.last == "\t" {text = text.dropLast()}
        guard text.first == "\"",text.last == "\"",text.count > 1 else {return String(text)}
        return text.dropFirst().dropLast().replacingOccurrences(of:"\\\"",with:"\"").replacingOccurrences(of:"\\\\",with:"\\")
    }

    /// An edit that replaces one passage with another, trimmed to what differs.
    static func replace(_ old: String,_ new: String) -> [DiffLine] {
        func split(_ text: String) -> [String] { text.isEmpty ? []:text.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n") }
        let a = split(old), b = split(new)
        var head = 0, tail = 0
        while head < min(a.count,b.count),a[head] == b[head] {head += 1}
        while tail < min(a.count,b.count)-head,a[a.count-1-tail] == b[b.count-1-tail] {tail += 1}
        func lines(_ values: ArraySlice<String>,_ kind: DiffLine.Kind) -> [DiffLine] { values.map { clip(kind,nil,$0[...]) } }
        let after = a.count-tail
        return lines(a[max(0,head-3)..<head],.context) + lines(a[head..<after],.removed) +
            lines(b[head..<(b.count-tail)],.added) + lines(a[after..<min(a.count,after+3)],.context)
    }

    /// The file edits inside a Claude Code permission request.
    static func edits(tool: String,input: JSON) -> [ChangedFile] {
        let path = input.str("file_path")
        guard !path.isEmpty else {return []}
        switch tool {
        case "Edit": return [ChangedFile(path:path,lines:replace(input.str("old_string"),input.str("new_string")))]
        case "MultiEdit":
            let parts = input.rows("edits").map { replace($0.str("old_string"),$0.str("new_string")) }
            return [ChangedFile(path:path,lines:Array(parts.joined(separator:[DiffLine(kind:.gap,text:"")])))]
        case "Write": return [ChangedFile(path:path,note:"Replaces the whole file",lines:replace("",input.str("content")))]
        default: return []
        }
    }

    /// The file edits inside a Codex approval.
    static func edits(codex changes: [JSON]) -> [ChangedFile] {
        changes.compactMap { change in
            let path = change.str("path"), diff = change.str("diff")
            guard !path.isEmpty else {return nil}
            let type = change.obj("kind").str("type")
            if type == "add" {return ChangedFile(path:path,state:.added,lines:replace("",diff))}
            if type == "delete" {return ChangedFile(path:path,state:.deleted,lines:replace(diff,""))}
            var file = parse("diff --git a/x b/x\n"+diff).first ?? ChangedFile(path:path)
            file.path = path
            return file
        }
    }
}

extension ChangedFile {
    init(path: String,note: String,lines: [DiffLine]) {self.init(path:path,state:.modified,lines:lines,note:note)}
}

/// Reads a project's changes with Git. It never writes to the repository.
enum GitReader {
    static let maximumOutput = 3_000_000
    static let maximumFiles = 200
    private static let emptyTree = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
    /// Apple's /usr/bin/git opens an installer when the tools are missing.
    static var binary: String? {
        ["/opt/homebrew/bin/git","/usr/local/bin/git","/Library/Developer/CommandLineTools/usr/bin/git",
         "/Applications/Xcode.app/Contents/Developer/usr/bin/git"].first(where:FileManager.default.isExecutableFile)
    }

    private static func git(_ binary: String,_ folder: String,_ arguments: [String]) -> Command.Output? {
        Git.read(folder,arguments,seconds:20,limit:maximumOutput)
    }
    private static func text(_ output: Command.Output?) -> String? { Git.text(output) }

    static let options = ["--no-ext-diff","--no-textconv","--no-color","--find-renames","--ignore-submodules=all","--src-prefix=a/","--dst-prefix=b/","--unified=3"]
    /// The commit that changes are counted from.
    static func base(_ root: String,_ since: Date?) -> String? {
        guard let binary else {return nil}
        let head = text(git(binary,root,["rev-parse","--verify","--quiet","HEAD"])) ?? emptyTree
        guard let since,head != emptyTree else {return head}
        let earlier = text(git(binary,root,["rev-list","-1","--before=\(Int(since.timeIntervalSince1970))","HEAD"])) ?? ""
        return earlier.isEmpty ? emptyTree:earlier
    }

    static func read(_ folder: String,since: Date? = nil,committedTo branch: String? = nil,hideWhitespace: Bool = false) -> Result<ChangeSet,ChangeFailure> {
        guard let binary else {return .failure(ChangeFailure(message:"Install Git to see changes."))}
        guard let root = text(git(binary,folder,["rev-parse","--show-toplevel"])),!root.isEmpty else {
            return .failure(ChangeFailure(message:"This folder is not a Git repository, so Quindeo can’t list its changes."))
        }
        let range: DiffRange
        if let branch {
            guard let comparison = DiffRange.committed(root,to:branch,hideWhitespace:hideWhitespace) else {
                return .failure(ChangeFailure(message:"Choose a branch that shares history with HEAD. Refresh if a branch moved."))
            }
            range = comparison
        } else {
            guard let base = base(root,since) else {return .failure(ChangeFailure(message:"Git could not read the changes in this folder."))}
            range = DiffRange(base:base,tip:nil,hideWhitespace:hideWhitespace)
        }
        guard let diff = git(binary,root,range.arguments),diff.status == 0 || diff.truncated else {
            return .failure(ChangeFailure(message:"Git could not read the changes in this folder."))
        }
        var result = ChangeSet(files:Diff.parse(String(decoding:diff.output,as:UTF8.self)),truncated:diff.truncated,range:range)
        let listed = range.tip == nil ? git(binary,root,["ls-files","--others","--exclude-standard","-z"]):nil
        let names = (listed?.output ?? Data()).split(separator:0).map { String(decoding:$0,as:UTF8.self) }
        let total = result.files.count+names.count
        for name in names.prefix(max(0,maximumFiles-result.files.count)) {result.files.append(untracked(name,root:root))}
        result.files = Array(result.files.prefix(maximumFiles))
        if total > maximumFiles || listed?.truncated == true {result.truncated = true}
        return .success(result)
    }

    static func untracked(_ name: String,root: String) -> ChangedFile {
        let url = URL(fileURLWithPath:root).appendingPathComponent(name)
        var file = ChangedFile(path:name,state:.added)
        guard let values = try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              values.isRegularFile == true,values.isSymbolicLink != true,let size = values.fileSize else {file.note = "Not a regular file";return file}
        guard size <= 200_000,let data = try? Data(contentsOf:url) else {file.note = "Large file";return file}
        guard !data.contains(0) else {file.note = "Binary file";return file}
        var lines = String(decoding:data,as:UTF8.self).replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
        if lines.last == "" {lines.removeLast()}
        file.lines = lines.enumerated().map { Diff.clip(.added,$0.offset+1,$0.element[...]) }
        return file
    }
}

/// A note on one line, or on a whole file, that goes back to the agent.
struct ChangeComment: Identifiable, Equatable {
    var id = UUID()
    let path: String
    var line: Int?
    var code = ""
    var text: String
    /// The reviewing agent, or empty for the user's own notes.
    var author = ""
    var included = true
    /// Set when it is not the session's own folder.
    var folder: String?

    static func message(_ comments: [ChangeComment]) -> String {
        "I reviewed your changes. Please address these comments:\n\n"+comments.map { comment in
            let place = (comment.folder.map { $0+"/" } ?? "")+comment.path+(comment.line.map { ":\($0)" } ?? "")
            let code = comment.code.trimmingCharacters(in:.whitespaces)
            return "- "+place+(code.isEmpty ? "":" (`"+code.replacingOccurrences(of:"`",with:"'")+"`)")+": "+comment.text
        }.joined(separator:"\n")
    }
}

extension Store {
    func openChanges(_ session: Session) {
        selected = session.id
        notice = ""
        changesTab = .uncommitted
        changesFolder = nil
        screen = .changes
    }

    /// Sends the comments as one message, or queues it behind the current turn.
    func sendComments(_ session: Session) {
        guard let comments = changeComments[session.id]?.filter(\.included),!comments.isEmpty else {return}
        changeComments[session.id]?.removeAll(where:\.included)
        deliver(ChangeComment.message(comments),to:session)
    }
}

/// Which files start open in a list of changes.
enum OpenFiles {
    /// Lines that open by themselves. The rest wait for a click, so a huge change set still appears at once.
    static let mostLines = 4000
    /// Lines of one file that are ever drawn.
    static let shownLines = 500
    private static func cost(_ file: ChangedFile) -> Int { min(file.lines.count,shownLines)+10 }
    private static func fill(_ files: some Sequence<ChangedFile>,_ room: Int) -> [Int] {
        var room = room, out = [Int]()
        for (index,file) in files.enumerated() where cost(file) <= room {room -= cost(file);out.append(index)}
        return out
    }
    static func start(_ files: [ChangedFile],all: Bool) -> Set<Int> {
        Set(all ? fill(files,mostLines):Array(files.indices.prefix(files.count > 6 ? 1:6)))
    }
    /// After another read. What the user closed stays closed, and with `all` a file that is new here opens.
    static func again(_ files: [ChangedFile],opened: Set<String>,known: Set<String>,all: Bool) -> Set<String> {
        guard all else {return opened}
        let room = mostLines-files.reduce(0) { $0+(opened.contains($1.path) ? cost($1):0) }
        let new = files.filter { !known.contains($0.path) }
        return opened.union(fill(new,room).map { new[$0].path })
    }
}

/// The title line of a changed file.
struct ChangedFileRow: View {
    let file: ChangedFile
    let open: Bool
    var body: some View {
        HStack(spacing:7) {
            Image(systemName:open ? "chevron.down":"chevron.right").font(.system(size:9,weight:.semibold)).foregroundStyle(muted).frame(width:10)
            Text(verbatim:file.path).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.head)
            if file.state != .modified {Text(file.state.rawValue).font(.caption).foregroundStyle(muted)}
            Spacer(minLength:4)
            if file.added > 0 {Text("+\(file.added)").foregroundStyle(mint)}
            if file.removed > 0 {Text("−\(file.removed)").foregroundStyle(danger)}
        }.font(.system(size:11)).monospacedDigit().contentShape(Rectangle())
    }
}

struct DiffLines: View {
    let lines: [DiffLine]
    var limit = 400
    var body: some View {
        let marks = LineMarks.marks(lines,limit:limit)
        LazyVStack(alignment:.leading,spacing:0) {
            ForEach(lines.indices.prefix(limit),id:\.self) { DiffRow(line:lines[$0],mark:marks[$0]) }
            if lines.count > limit {Text("\(lines.count-limit) more lines").font(.caption).foregroundStyle(muted).padding(8)}
        }
    }
}

struct DiffRow: View {
    let line: DiffLine
    /// The characters that differ from the line's counterpart.
    var mark: Range<Int>? = nil
    var comment: (()->Void)? = nil
    @LocalState private var hover = false
    private func content(_ tint: Color) -> Text {
        guard let mark,!mark.isEmpty,mark.upperBound <= line.text.count else {return Text(verbatim:line.text.isEmpty ? " ":line.text)}
        let text = Array(line.text)
        var middle = AttributedString(String(text[mark]))
        middle.backgroundColor = tint.opacity(0.34)
        return Text(AttributedString(String(text[..<mark.lowerBound]))+middle+AttributedString(String(text[mark.upperBound...])))
    }
    var body: some View {
        if line.kind == .gap {
            Text("⋯").font(.system(size:11)).foregroundStyle(secondaryInk).frame(maxWidth:.infinity,alignment:.leading).padding(.leading,38).frame(height:18)
        } else {
            let tint: Color = line.kind == .added ? mint:line.kind == .removed ? danger:.clear
            HStack(alignment:.firstTextBaseline,spacing:6) {
                Text(line.number.map(String.init) ?? "").foregroundStyle(secondaryInk).frame(width:32,alignment:.trailing)
                Text(line.kind == .added ? "+":line.kind == .removed ? "−":" ").foregroundStyle(tint)
                content(tint).foregroundStyle(line.kind == .context ? Color(white:0.72):.white)
                    .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                if comment != nil {
                    Image(systemName:"plus.bubble").font(.system(size:11)).foregroundStyle(mint).opacity(hover ? 1:0).padding(.trailing,6)
                }
            }.font(.system(size:11,design:.monospaced)).padding(.vertical,1)
                .background(tint.opacity(line.kind == .context ? 0:hover ? 0.2:0.11))
                .background(Color.white.opacity(hover && comment != nil && line.kind == .context ? 0.06:0))
                .contentShape(Rectangle()).onHover { hover = comment != nil && $0 }
                .onTapGesture {comment?()}
                .accessibilityElement(children:.combine)
                .accessibilityAddTraits(comment == nil ? []:.isButton)
                .accessibilityAction {comment?()}
        }
    }
}

enum ChangesTab { case uncommitted, session, undo, check, pull, copy }

struct ChangesView: View {
    let store: Store
    let session: Session
    /// The files may be different now, so counts elsewhere should be read again.
    var reread: ()->Void = {}
    private struct Spot: Equatable { let path: String;let index: Int? }
    @LocalState private var changes = ChangeSet()
    @LocalState private var error = ""
    @LocalState private var loading = true
    @LocalState private var revision = 0
    @LocalState private var opened = Set<String>()
    @LocalState private var spot: Spot?
    @LocalState private var text = ""
    @LocalState private var undoing = ""
    @LocalState private var outcome = ""
    @LocalState private var refused = false
    /// Kept parts that were opened again.
    @LocalState private var shown = Set<String>()
    @FocusState private var writing: Bool
    private static let shownLines = OpenFiles.shownLines
    /// The changed characters inside lines, by file.
    @LocalState private var marks = [String:[Int:Range<Int>]]()
    /// Shows the output of the user's own command instead of Git's changes.
    @LocalState private var own = false
    @LocalState private var guiding = false

    /// Another folder of this session, instead of its own.
    private var extra: String? { store.sessions.first { $0.id == session.id }.flatMap { $0.folder == session.folder ? nil:session.folder } }
    private var place: String { session.id+(extra ?? "") }
    private var wholeSession: Bool { store.changesTab == .session }
    @LocalState private var branches = [ReviewBase]()
    @LocalState private var selectedBase: ReviewBase?
    @LocalState private var hideWhitespace = false
    @LocalState private var loaded: Load?
    @LocalState private var snapshot = UUID()
    private struct Load: Equatable {
        let session: String
        let whole: Bool
        let revision: Int
        let time: Date
        let branch: String?
        let whitespace: Bool
    }
    private var load: Load {
        Load(session:session.id,whole:wholeSession,revision:revision,
             time:session.status == .working ? .distantPast:session.time,
             branch:wholeSession ? nil:selectedBase?.id,whitespace:hideWhitespace)
    }
    private var preview: Bool { load.branch != nil || hideWhitespace }
    private var editable: Bool { !preview && !loading && loaded == load && changes.range?.preview == false }
    /// An agent that works above a repository also works in it.
    private var occupied: Bool {
        store.working(in:session.folder) != nil || extra != nil && store.sessions.contains { $0.id == session.id && $0.status == .working }
    }
    private var options: some View {
        HStack(spacing:8) {
            if !wholeSession {
                Menu {
                    Button("Working tree") {selectedBase = nil;own = false}
                    Button(store.diffCommand(for:session.folder) == nil ? "Your command…":"Your command") {own = true}
                    Divider()
                    Text("Committed changes since branching from")
                    if branches.isEmpty {Text("No other branches")}
                    ForEach(branches) { branch in
                        Button(branch.title) {selectedBase = branch;own = false}
                    }
                } label:{
                    Text(own ? "Your command":selectedBase.map { "Committed vs "+$0.title } ?? "Working tree").lineLimit(1).truncationMode(.middle)
                }.menuStyle(.borderlessButton).accessibilityLabel("Compare changes").disabled(!undoing.isEmpty)
            } else {Text("Since session start").foregroundStyle(muted)}
            Spacer(minLength:0)
            if !own {
                Toggle("Hide whitespace",isOn:$hideWhitespace).toggleStyle(.checkbox).fixedSize()
                    .disabled(!undoing.isEmpty).help("Preview only. Indentation can affect how code runs.")
            }
        }.font(.system(size:12))
    }

    var body: some View {
        let comments = (store.changeComments[session.id] ?? []).filter { $0.folder == extra }
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:5) {
                choice("Files",.uncommitted)
                choice("Session",.session)
                choice("Undo",.undo)
                choice("Tests",.check)
                choice("Pull request",.pull)
                if store.workspace(for:session.folder) != nil {choice("Merge",.copy)}
                Spacer(minLength:0)
                if [.uncommitted,.session].contains(store.changesTab) {Glyph("arrow.clockwise","Read the changes again") {revision += 1}}
            }
            switch store.changesTab {
            case .uncommitted,.session: files(comments)
            case .undo: RestoreView(store:store,session:session)
            case .check: ChecksView(store:store,session:session)
            case .pull: PullRequestView(store:store,session:session)
            case .copy: if let copy = store.workspace(for:session.folder) {WorkspaceView(store:store,session:session,workspace:copy)}
            }
        }
        // Coming back to this page must not start the command again.
        .onChange(of:store.changesTab) {own = false}
    }

    private func files(_ comments: [ChangeComment]) -> some View {
        VStack(alignment:.leading,spacing:10) {
            options
            if own {OwnDiffView(store:store,session:session,revision:revision) {own = false}} else {changed(comments)}
        }
        .onChange(of:revision) {reread()}
        .onChange(of:store.reviews[session.id]?.running) { _, running in
            // Show the files the reviewer wrote about.
            if editable && running == false {opened.formUnion(comments.filter { !$0.author.isEmpty }.map(\.path))}
        }
        .task(id:revision) {
            let folder = session.folder
            let list = await Task.detached(priority:.utility) {ReviewBase.list(folder)}.value
            if !Task.isCancelled {branches = list}
        }
        .task(id:load) {
            let request = load
            loading = true
            let folder = session.folder, since = wholeSession ? session.started:nil
            let (result,found) = await Task.detached(priority:.userInitiated) {
                let result = GitReader.read(folder,since:since,committedTo:request.branch,hideWhitespace:request.whitespace)
                let files = (try? result.get().files) ?? []
                return (result,Dictionary(files.map { ($0.path,LineMarks.marks($0.lines,limit:OpenFiles.shownLines)) }) { $1 })
            }.value
            guard !Task.isCancelled,request == load else {return}
            let switched = loaded?.branch != request.branch || loaded?.whole != request.whole || loaded?.whitespace != request.whitespace
            loaded = request;loading = false;snapshot = UUID()
            switch result {
            case .success(let value):
                let all = store.expandDiffs
                if switched || changes.files.isEmpty {opened = Set(OpenFiles.start(value.files,all:all).map { value.files[$0].path })}
                else {opened = OpenFiles.again(value.files,opened:opened,known:Set(changes.files.map(\.path)),all:all)}
                changes = value;marks = found;error = ""
            case .failure(let failure): error = failure.message
            }
        }
    }

    private func changed(_ comments: [ChangeComment]) -> some View {
        VStack(alignment:.leading,spacing:10) {
            if !preview,let review = store.reviews[session.id] {
                HStack(spacing:8) {
                    if review.running {ProgressView().controlSize(.mini)}
                    Text(review.running ? "\(review.agent.short) is reviewing. It can read files but not change them.":review.message).font(.system(size:12)).foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    if review.running {Button("Stop") {store.stopReview(session)}.buttonStyle(Press())}
                    else {Glyph("xmark","Hide") {store.reviews[session.id] = nil}}
                }.padding(.horizontal,10).padding(.vertical,6).surface(11)
            }
            if !preview && !outcome.isEmpty {Text(outcome).font(.system(size:12)).foregroundStyle(refused ? amber:mint).fixedSize(horizontal:false,vertical:true)}
            if loading || loaded != load {
                ProgressView("Reading changes…").frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if !error.isEmpty {
                Text(error).foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if changes.files.isEmpty {
                VStack(spacing:8) {
                    if preview {Text(summary).font(.caption)}
                    Text(preview ? "No differences in this preview.":"No changes in this folder.")
                }.foregroundStyle(muted).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:8) {
                        Text(summary).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                        ForEach(changes.files) { file($0,comments:comments) }
                    }.padding(.trailing,4)
                }
                if editable {footer(comments)}
            }
        }
    }

    /// Not every file could start open.
    private var partly: Bool { store.expandDiffs && OpenFiles.start(changes.files,all:true).count < changes.files.count }
    private var summary: String {
        let count = changes.files.count
        let added = changes.files.reduce(0) { $0+$1.added }, removed = changes.files.reduce(0) { $0+$1.removed }
        var description = "\(count) file"+(count == 1 ? "":"s")+", \(added) line\(added == 1 ? "":"s") added, \(removed) removed."
        if let range = changes.range,let tip = range.tip {
            description += " Merge base \(range.base.prefix(10)) → HEAD \(tip.prefix(10)). Committed files only."
        } else {description += " Includes your own edits."}
        if hideWhitespace {description += " Whitespace hidden, including indentation."}
        description += preview ? " Read-only preview.":" Keep or undo each part, or click a line to comment."
        if changes.truncated {description += " The list is cut short because it is very large."}
        if partly {description += " Some files start closed because there is so much to show."}
        return description
    }

    private func choice(_ title: String,_ tab: ChangesTab) -> some View {
        let selected = store.changesTab == tab
        return Button {store.changesTab = tab} label:{
            Text(title).font(.system(size:11.5,weight:selected ? .semibold:.medium)).foregroundStyle(selected ? mint:Color.white).lineLimit(1).fixedSize()
                .padding(.horizontal,9).frame(height:26)
                .background(selected ? mint.opacity(0.15):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
    }

    private func file(_ file: ChangedFile,comments: [ChangeComment]) -> some View {
        let open = opened.contains(file.path)
        let own = editable ? comments.filter { $0.path == file.path }:[]
        return VStack(alignment:.leading,spacing:0) {
            HStack(spacing:7) {
                Button {if open {opened.remove(file.path)} else {opened.insert(file.path)}} label:{
                    ChangedFileRow(file:file,open:open)
                }.buttonStyle(.plain).accessibilityLabel(file.path+(open ? ", expanded":", collapsed"))
                if editable {Glyph("text.bubble","Comment on this file") {begin(Spot(path:file.path,index:nil))}}
            }.padding(.leading,9).padding(.trailing,4).frame(height:34)
            if editable && spot == Spot(path:file.path,index:nil) {editor(file,nil)}
            ForEach(own.filter { $0.line == nil && $0.code.isEmpty }) {note($0)}
            if open {
                if !file.note.isEmpty {Text(file.note).font(.caption).foregroundStyle(muted).padding(.horizontal,12).padding(.bottom,8)}
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(file.blocks.filter { $0.start < Self.shownLines }) { block in
                        let key = block.key, kept = editable && keptBlocks.contains(key)
                        if let gap = DiffGap.before(block,in:file),let range = changes.range {
                            DiffGapView(gap:gap,folder:session.folder,file:file,range:range).id(snapshot)
                        }
                        if editable {bar(block,key:key,kept:kept)}
                        if !kept || shown.contains(key) {
                            ForEach(block.lines.indices.prefix(Self.shownLines-block.start),id:\.self) { offset in
                                let line = block.lines[offset], index = block.start+offset
                                if editable {DiffRow(line:line,mark:marks[file.path]?[index]) {begin(Spot(path:file.path,index:index))}}
                                else {DiffRow(line:line,mark:marks[file.path]?[index])}
                                if editable && spot == Spot(path:file.path,index:index) {editor(file,line)}
                                ForEach(own.filter { ($0.line != nil || !$0.code.isEmpty) && $0.line == line.number && $0.code == line.text }) {note($0)}
                            }
                        }
                        if file.lines.count <= Self.shownLines,let gap = DiffGap.after(block,in:file),let range = changes.range {
                            DiffGapView(gap:gap,folder:session.folder,file:file,range:range).id(snapshot)
                        }
                    }
                    if file.lines.count > Self.shownLines {
                        Text("\(file.lines.count-Self.shownLines) more lines. Open the file to see them.").font(.caption).foregroundStyle(muted).padding(10)
                    }
                }.padding(.bottom,file.lines.isEmpty ? 0:6)
            }
        }.padding(.bottom,open ? 4:0).surface(11)
    }

    private var keptBlocks: Set<String> { store.keptBlocks[place] ?? [] }
    private func bar(_ block: ChangeBlock,key: String,kept: Bool) -> some View {
        HStack(spacing:6) {
            if kept {
                Button {if shown.remove(key) == nil {shown.insert(key)}} label:{
                    HStack(spacing:5) {
                        Image(systemName:"checkmark").foregroundStyle(mint)
                        Text("Kept, \(block.lines.lazy.filter { $0.kind == .added || $0.kind == .removed }.count) lines").foregroundStyle(muted)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(shown.contains(key) ? "Hide this part":"Show this part")
            } else {Text(block.start == 0 ? "":"⋯").foregroundStyle(secondaryInk)}
            Spacer(minLength:0)
            if undoing == block.id {ProgressView().controlSize(.mini)}
            else {
                small(kept ? "Not yet":"Keep",mint) {if kept {store.keptBlocks[place]?.remove(key)} else {store.keptBlocks[place,default:[]].insert(key)}}
                if !kept && block.state != .renamed {small("Undo",danger) {undo(block)}.disabled(!undoing.isEmpty || occupied).help(occupied ? "Wait until the agent in this folder is done":"Return this part to how it was")}
            }
        }.font(.system(size:11)).padding(.leading,38).padding(.trailing,8).frame(height:24)
    }
    private func small(_ title: String,_ color: Color,_ action: @escaping ()->Void) -> some View {
        Button(action:action) {Text(title).font(.system(size:11,weight:.semibold)).foregroundStyle(color).padding(.horizontal,8).frame(height:19).background(color.opacity(0.13),in:RoundedRectangle(cornerRadius:6)).contentShape(Rectangle())}.buttonStyle(.plain)
    }
    private func undo(_ block: ChangeBlock) {
        guard editable else {return}
        undoing = block.id;outcome = ""
        let folder = session.folder, since = wholeSession ? session.started:nil, id = session.id, agent = session.agent.rawValue
        Task {
            let failure = await Task.detached(priority:.userInitiated) {Blocks.undo(block,in:folder,since:since,session:id,agent:agent)}.value
            undoing = "";refused = failure != nil
            outcome = failure?.message ?? "Undone. Your files from just before are at the top of the Undo list."
            revision += 1
            // The agent still remembers the lines that are now gone.
            if failure == nil,session.agent.canReply,session.resumable,store.selected == id,store.draft.isEmpty {
                store.draft = "I undid part of your change in "+(extra.map { $0+"/" } ?? "")+block.path+". Read the file again before you edit it."
            }
        }
    }

    private func begin(_ next: Spot) {
        text = ""
        spot = spot == next ? nil:next
        writing = spot != nil
    }

    private func editor(_ file: ChangedFile,_ line: DiffLine?) -> some View {
        func save() {
            let value = text.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !value.isEmpty else {return}
            store.changeComments[session.id,default:[]].append(ChangeComment(path:file.path,line:line?.number,code:line?.text ?? "",text:value,folder:extra))
            text = "";spot = nil
        }
        return HStack(spacing:8) {
            TextField("What should change here?",text:$text,axis:.vertical).textFieldStyle(.plain).lineLimit(1...4).focused($writing).onSubmit(save)
            Button("Cancel") {spot = nil}.buttonStyle(Press())
            Button("Add",action:save).buttonStyle(Press(primary:true)).disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }.padding(8).background(canvas)
    }

    private func note(_ comment: ChangeComment) -> some View {
        HStack(spacing:8) {
            if comment.author.isEmpty {Image(systemName:"text.bubble.fill").font(.system(size:11)).foregroundStyle(amber)}
            else {
                Toggle("Send this note",isOn:Binding(get:{comment.included},set:{ on in
                    if let index = store.changeComments[session.id]?.firstIndex(where:{ $0.id == comment.id }) {store.changeComments[session.id]?[index].included = on}
                })).labelsHidden().toggleStyle(.checkbox)
            }
            Text(verbatim:(comment.author.isEmpty ? "":comment.author+": ")+comment.text).font(.system(size:12)).frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
            Glyph("xmark","Remove comment") {store.changeComments[session.id]?.removeAll { $0.id == comment.id }}
        }.padding(.leading,12).padding(.trailing,4).padding(.vertical,4).background(amber.opacity(0.1))
    }

    @ViewBuilder private func footer(_ comments: [ChangeComment]) -> some View {
        let comments = comments.filter(\.included)
        let reviewers = Reviewer.agents.filter { store.installed.contains($0) }
        if comments.isEmpty,!reviewers.isEmpty,store.reviews[session.id]?.running != true {
            let guide = store.reviewGuide(for:session.folder)
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:8) {
                    Text("Second opinion").font(.system(size:12,weight:.medium))
                    Glyph("text.badge.checkmark",guide.isEmpty ? "Say what a reviewer should look for":"Edit what a reviewer looks for",guide.isEmpty ? muted:mint) {guiding.toggle()}
                    Spacer()
                    // Another provider's agent comes first.
                    ForEach(reviewers.sorted { ($0 != session.agent ? 0:1) < ($1 != session.agent ? 0:1) }) { agent in
                        Button("Review with \(agent.short)") {store.review(session,by:agent,files:changes.files)}.buttonStyle(Press())
                    }
                }
                if guiding {ReviewGuideEditor(store:store,folder:session.folder) {guiding = false}}
                else if !guide.isEmpty {Text(verbatim:"Looks for: "+guide.replacingOccurrences(of:"\n",with:" ")).font(.caption).foregroundStyle(muted).lineLimit(1)}
            }.padding(10).surface(12)
        }
        if !comments.isEmpty {
            let direct = session.agent.canReply && session.resumable && store.installed.contains(session.agent)
            HStack(spacing:8) {
                Text("\(comments.count) comment"+(comments.count == 1 ? "":"s")).font(.system(size:12,weight:.medium))
                Spacer()
                Button("Copy") {store.copy(ChangeComment.message(comments))}.buttonStyle(Press())
                if direct {
                    Button(session.phase == .working ? "Queue for \(session.agent.short)":"Send to \(session.agent.short)") {store.sendComments(session)}
                        .buttonStyle(Press(primary:true))
                }
            }.padding(10).surface(12)
        }
    }
}
