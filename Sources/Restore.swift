import SwiftUI
import CryptoKit

/// A project's files as they were before one agent turn.
struct RestorePoint: Identifiable, Codable, Equatable {
    var id = UUID().uuidString.lowercased()
    var session = ""
    var agent = ""
    var prompt = ""
    var time = Date()
    /// The commit that was checked out. Undo returns files, never commits.
    var head = ""
    /// New files too large to save. Undo leaves them alone.
    var skipped = [String]()
    /// Saved by an undo, so the undo can be undone.
    var undo: Bool?
    var tree = ""
}

/// Saves restore points in Quindeo's own Git store. The project's branch,
/// staged files, history and object store are never written.
enum RestorePoints {
    static let largestFile = 25_000_000, largestTotal = 500_000_000, mostFiles = 200_000
    static let kept = 60, keptDays = 14.0
    static let queue = DispatchQueue(label:"quindeo.restore",qos:.userInitiated)
    static var base: String {Bridge.directory+"/Restore"}
    static var enabled: Bool {
        get {!UserDefaults.standard.bool(forKey:"skipRestorePoints")}
        set {UserDefaults.standard.set(!newValue,forKey:"skipRestorePoints")}
    }

    struct Preview: Equatable {
        var changes: ChangeSet
        /// The files when the preview was made. Undo stops if they changed since.
        var tree: String
        /// The agent also committed during or after this turn.
        var committed: Bool
    }
    struct Outcome: Equatable {
        var changed = 0
        var left = [String]()
    }

    private struct Shadow {
        let root: String
        let directory: String
        func git(_ arguments: [String],index: String? = nil,environment: [String:String] = [:],input: Data? = nil,limit: Int = 100_000_000) -> Command.Output? {
            var environment = environment
            if let index {environment["GIT_INDEX_FILE"] = index}
            return Git.read(root,["--git-dir="+directory,"--work-tree="+root,"-c","core.bare=false","-c","core.symlinks=true","-c","core.fileMode=true"]+arguments,
                            environment:environment,input:input,seconds:30,limit:limit)
        }
    }

    private static func open(_ folder: String,create: Bool) -> Shadow? {
        guard let root = Git.root(folder) else {return nil}
        let name = SHA256.hash(data:Data(root.utf8)).prefix(16).map { String(format:"%02x",$0) }.joined()
        let shadow = Shadow(root:root,directory:base+"/"+name+".git"), files = FileManager.default
        if !files.fileExists(atPath:shadow.directory+"/HEAD") {
            guard create,(try? files.createDirectory(atPath:shadow.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])) != nil,
                  Git.read("/",["init","--quiet","--bare","--template=","--object-format="+(Git.text(Git.read(root,["rev-parse","--show-object-format"])) ?? "sha1"),shadow.directory])?.status == 0
            else {return nil}
        }
        guard create else {return shadow}
        // Unchanged files are read from the project's own store instead of copied.
        guard let objects = Git.text(Git.read(root,["rev-parse","--path-format=absolute","--git-path","objects"])) else {return nil}
        for part in ["info","objects/info"] {try? files.createDirectory(atPath:shadow.directory+"/"+part,withIntermediateDirectories:true)}
        // Keep exact bytes. Without filters, no program from the project runs here.
        guard (try? Data((objects+"\n").utf8).write(to:URL(fileURLWithPath:shadow.directory+"/objects/info/alternates"))) != nil,
              (try? Data("* -text -filter -ident !eol !working-tree-encoding\n".utf8).write(to:URL(fileURLWithPath:shadow.directory+"/info/attributes"))) != nil else {return nil}
        return shadow
    }

    private static func kind(_ path: String) -> mode_t? {
        var info = stat()
        return lstat(path,&info) == 0 ? info.st_mode & S_IFMT:nil
    }

    /// Writes the current files as a Git tree. Call on `queue`.
    private static func snapshot(_ shadow: Shadow) -> (tree: String,skipped: [String])? {
        // Only this queue uses the store, so a lock here is left from a crash.
        try? FileManager.default.removeItem(atPath:shadow.directory+"/index.lock")
        guard let tracked = Git.names(Git.read(shadow.root,["ls-files","-s","-z"])),
              let others = Git.names(Git.read(shadow.root,["ls-files","--others","--exclude-standard","-z"])),
              tracked.count+others.count <= mostFiles else {return nil}
        var folders = [Substring:Bool](), wanted = Set<String>(), skipped = [String](), total = 0
        func inside(_ path: Substring) -> Bool {
            guard let slash = path.lastIndex(of:"/") else {return true}
            let parent = path[..<slash]
            if let known = folders[parent] {return known}
            let real = inside(parent) && kind(shadow.root+"/"+parent) == S_IFDIR
            folders[parent] = real
            return real
        }
        for line in tracked {
            // A submodule is another repository. It keeps its own history.
            guard !line.hasPrefix("160000 "),let tab = line.firstIndex(of:"\t") else {continue}
            let path = String(line[line.index(after:tab)...])
            // A tracked file may be gone, or a folder may have taken its name.
            if let kind = kind(shadow.root+"/"+path),kind == S_IFREG || kind == S_IFLNK,inside(path[...]) {wanted.insert(path)}
        }
        for path in others where !path.hasSuffix("/") {
            var info = stat()
            guard lstat(shadow.root+"/"+path,&info) == 0 else {continue}
            let size = Int(info.st_size)
            if size > largestFile || total+size > largestTotal {skipped.append(path);continue}
            total += size
            wanted.insert(path)
        }
        let known = Git.names(shadow.git(["ls-files","-z"])) ?? []
        let stale = known.filter { !wanted.contains($0) }
        if !stale.isEmpty {guard shadow.git(["update-index","--force-remove","-z","--stdin"],input:Git.list(stale))?.status == 0 else {return nil}}
        if !wanted.isEmpty {guard shadow.git(["update-index","--add","--remove","--replace","-z","--stdin"],input:Git.list(wanted))?.status == 0 else {return nil}}
        guard let tree = Git.text(shadow.git(["write-tree"])),!tree.isEmpty else {return nil}
        return (tree,skipped)
    }

    private static func save(_ shadow: Shadow,_ point: RestorePoint) -> Bool {
        guard let message = try? JSONEncoder().encode(point) else {return false}
        let author = ["GIT_AUTHOR_NAME":"Quindeo","GIT_AUTHOR_EMAIL":"quindeo@localhost","GIT_COMMITTER_NAME":"Quindeo","GIT_COMMITTER_EMAIL":"quindeo@localhost"]
        guard let commit = Git.text(shadow.git(["commit-tree",point.tree,"-F","-"],environment:author,input:message)),!commit.isEmpty else {return false}
        return shadow.git(["update-ref","refs/points/"+point.id,commit])?.status == 0
    }

    /// Call on `queue`.
    static func capture(_ folder: String,session: String,agent: String,prompt: String) -> RestorePoint? {
        guard let shadow = open(folder,create:true),let now = snapshot(shadow) else {return nil}
        let point = RestorePoint(session:session,agent:agent,prompt:String(prompt.prefix(300)),
            head:Git.text(Git.read(shadow.root,["rev-parse","--verify","--quiet","HEAD"])) ?? "",skipped:now.skipped,tree:now.tree)
        guard save(shadow,point) else {return nil}
        prune(shadow)
        return point
    }

    /// Saves the current files before a small undo, and says which new files were too large for it. Call on `queue`.
    static func safety(_ folder: String,session: String,agent: String,_ label: String) -> Result<[String],ChangeFailure> {
        guard let shadow = open(folder,create:true),let now = snapshot(shadow) else {return .failure(ChangeFailure(message:"Quindeo could not read this project’s files."))}
        var point = RestorePoint(session:session,agent:agent,prompt:String(label.prefix(300)),skipped:now.skipped,undo:true,tree:now.tree)
        point.head = Git.text(Git.read(shadow.root,["rev-parse","--verify","--quiet","HEAD"])) ?? ""
        guard save(shadow,point) else {return .failure(ChangeFailure(message:"Quindeo could not save the current files, so nothing was changed."))}
        prune(shadow)
        return .success(now.skipped)
    }

    private static func points(_ shadow: Shadow) -> [RestorePoint] {
        let lines = Git.text(shadow.git(["for-each-ref","--format=%(contents:subject)","refs/points"]))?.split(separator:"\n") ?? []
        return lines.compactMap { try? JSONDecoder().decode(RestorePoint.self,from:Data($0.utf8)) }.sorted { $0.time > $1.time }
    }
    static func list(_ folder: String) -> [RestorePoint] {
        queue.sync {open(folder,create:false).map(points) ?? []}
    }
    /// The project's current files, to compare with a point. Call on `queue`.
    static func current(_ folder: String) -> String? {open(folder,create:true).flatMap(snapshot)?.tree}

    private static func prune(_ shadow: Shadow) {
        let all = points(shadow), limit = Date(timeIntervalSinceNow:-keptDays*86400)
        let old = all.enumerated().filter { $0.offset >= kept || $0.element.time < limit }.map(\.element)
        guard !old.isEmpty else {return}
        for point in old {_ = shadow.git(["update-ref","-d","refs/points/"+point.id])}
        _ = shadow.git(["-c","gc.auto=500","-c","gc.autoDetach=false","gc","--auto","--quiet","--prune=now"])
    }
    static func deleteAll() {
        queue.sync {try? FileManager.default.removeItem(atPath:base)}
    }

    static func preview(_ folder: String,_ point: RestorePoint) -> Result<Preview,ChangeFailure> {
        queue.sync {
            guard let shadow = open(folder,create:true),let now = snapshot(shadow) else {return .failure(ChangeFailure(message:"Quindeo could not read this project’s files."))}
            guard let diff = shadow.git(["diff","--no-ext-diff","--no-textconv","--no-color","--no-renames","--src-prefix=a/","--dst-prefix=b/","--unified=3",now.tree,point.tree,"--"],limit:GitReader.maximumOutput),
                  diff.status == 0 || diff.truncated else {return .failure(ChangeFailure(message:"This restore point can’t be read any more."))}
            let kept = Set(point.skipped)
            let files = Diff.parse(String(decoding:diff.output,as:UTF8.self)).filter { !($0.state == .deleted && kept.contains($0.path)) }
            let head = Git.text(Git.read(shadow.root,["rev-parse","--verify","--quiet","HEAD"])) ?? ""
            return .success(Preview(changes:ChangeSet(files:Array(files.prefix(GitReader.maximumFiles)),truncated:diff.truncated || files.count > GitReader.maximumFiles),
                                    tree:now.tree,committed:head != point.head))
        }
    }

    /// Returns the files to a point. The current files are saved first, and a
    /// file that isn't in that save is never overwritten or deleted.
    static func restore(_ folder: String,_ point: RestorePoint,expecting tree: String) -> Result<Outcome,ChangeFailure> {
        queue.sync {
            guard let shadow = open(folder,create:true),let now = snapshot(shadow) else {return .failure(ChangeFailure(message:"Quindeo could not read this project’s files."))}
            guard now.tree == tree else {return .failure(ChangeFailure(message:"The files changed after this preview. Look at the new preview before you undo."))}
            guard let list = Git.names(shadow.git(["diff","--no-ext-diff","--no-renames","--name-status","-z",now.tree,point.tree,"--"])) else {
                return .failure(ChangeFailure(message:"This restore point can’t be read any more."))
            }
            // Check that every saved file is still readable before changing any.
            let index = shadow.directory+"/restore-index"
            try? FileManager.default.removeItem(atPath:index)
            defer {try? FileManager.default.removeItem(atPath:index)}
            guard shadow.git(["read-tree",point.tree],index:index)?.status == 0 else {return .failure(ChangeFailure(message:"This restore point can’t be read any more."))}
            var removed = [String](), written = [(path:String,new:Bool)]()
            for item in stride(from:0,to:list.count-1,by:2) {
                if list[item] == "D" {removed.append(list[item+1])} else {written.append((list[item+1],list[item] == "A"))}
            }
            if !written.isEmpty {
                let wanted = Data(written.map { ":"+$0.path }.joined(separator:"\n").utf8)
                // Names with line breaks can't be listed this way, so they are checked as they are written.
                let answer = shadow.git(["cat-file","--batch-check=%(objecttype)"],index:index,input:wanted)
                guard let answer,answer.status == 0,!String(decoding:answer.output,as:UTF8.self).contains(" missing\n") || written.contains(where:{ $0.path.contains("\n") }) else {
                    return .failure(ChangeFailure(message:"Some saved files can’t be read any more, so nothing was changed."))
                }
            }
            var safety = RestorePoint(session:point.session,agent:point.agent,prompt:"Before undo: "+point.prompt,skipped:now.skipped,undo:true,tree:now.tree)
            safety.head = Git.text(Git.read(shadow.root,["rev-parse","--verify","--quiet","HEAD"])) ?? ""
            guard save(shadow,safety) else {return .failure(ChangeFailure(message:"Quindeo could not save the current files, so nothing was changed."))}

            var outcome = Outcome()
            let keep = Set(point.skipped)
            var parents = Set<String>()
            for path in removed {
                let full = shadow.root+"/"+path
                guard !keep.contains(path),let kind = kind(full),kind != S_IFDIR else {continue}
                guard unlink(full) == 0 else {outcome.left.append(path);continue}
                outcome.changed += 1
                var parent = (path as NSString).deletingLastPathComponent
                while !parent.isEmpty,parents.insert(parent).inserted {parent = (parent as NSString).deletingLastPathComponent}
            }
            // rmdir only removes a folder that is already empty.
            for parent in parents.sorted(by:{ $0.count > $1.count }) {rmdir(shadow.root+"/"+parent)}

            let safe = written.filter { item in
                var parent = (item.path as NSString).deletingLastPathComponent
                while !parent.isEmpty {
                    if let kind = kind(shadow.root+"/"+parent),kind != S_IFDIR {return false}
                    parent = (parent as NSString).deletingLastPathComponent
                }
                guard let kind = kind(shadow.root+"/"+item.path) else {return true}
                return !item.new && kind != S_IFDIR
            }
            outcome.left += Set(written.map(\.path)).subtracting(safe.map(\.path)).sorted()
            if !safe.isEmpty {
                guard shadow.git(["checkout-index","--force","-z","--stdin"],index:index,input:Git.list(safe.map(\.path)))?.status == 0 else {
                    return .failure(ChangeFailure(message:"Some files could not be written. Your files from before this undo are saved at the top of the list."))
                }
                outcome.changed += safe.count
            }
            return .success(outcome)
        }
    }
}

extension Store {
    /// Another agent working in the same folder would be cut off mid-edit.
    func working(in folder: String) -> Session? {
        // An agent in a folder above the project, such as Documents, doesn't count.
        var root = URL(fileURLWithPath:folder).standardizedFileURL
        while root.path != "/",!FileManager.default.fileExists(atPath:root.path+"/.git") {root.deleteLastPathComponent()}
        let place = root.path == "/" ? folder:root.path
        return sessions.first { session in
            session.status == .working && folders(of:session).contains { $0 == place || $0.hasPrefix(place+"/") }
        }
    }
}

struct RestoreView: View {
    let store: Store
    let session: Session
    @LocalState private var points = [RestorePoint]()
    @LocalState private var loading = true
    @LocalState private var chosen: RestorePoint?
    @LocalState private var preview: RestorePoints.Preview?
    @LocalState private var message = ""
    @LocalState private var failed = false
    @LocalState private var busy = false
    @LocalState private var revision = 0

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            if !message.isEmpty {
                Text(message).font(.callout).foregroundStyle(failed ? amber:mint).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
            }
            if let chosen {review(chosen)}
            else if points.isEmpty {
                Text(loading ? "Reading restore points…":RestorePoints.enabled ? "No restore points yet. Quindeo saves one before each turn of a chat started here, and of a terminal agent connected in Settings. The folder must be a Git project.":"Restore points are off. Turn them on in Settings.")
                    .foregroundStyle(muted).multilineTextAlignment(.center).padding(.horizontal,30).frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:6) {
                        Text("Each entry is the whole project just before that message, whichever agent got it.").font(.caption).foregroundStyle(muted)
                        ForEach(points) {row($0)}
                    }.padding(.trailing,4)
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .task(id:"\(revision) \(session.time.timeIntervalSince1970)") {
            let folder = session.folder
            points = await Task.detached(priority:.userInitiated) {RestorePoints.list(folder)}.value
            loading = false
        }
    }

    private func row(_ point: RestorePoint) -> some View {
        Button {open(point)} label:{
            HStack(spacing:9) {
                Image(systemName:point.undo == true ? "arrow.uturn.forward":"arrow.uturn.backward").foregroundStyle(mint).frame(width:16)
                VStack(alignment:.leading,spacing:2) {
                    Text(verbatim:point.prompt.split(whereSeparator:\.isNewline).joined(separator:" ")).font(.system(size:12,weight:.medium)).lineLimit(1)
                    Text((point.agent.isEmpty ? "":point.agent+" · ")+point.time.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(muted)
                }
                Spacer(minLength:4)
                Text("Preview").font(.system(size:11.5,weight:.medium)).foregroundStyle(muted)
            }.padding(.horizontal,10).padding(.vertical,8).contentShape(Rectangle())
        }.buttonStyle(.plain).surface(11).disabled(busy)
    }

    private func open(_ point: RestorePoint) {
        chosen = point;preview = nil;message = "";busy = true
        let folder = session.folder
        Task {
            let result = await Task.detached(priority:.userInitiated) {RestorePoints.preview(folder,point)}.value
            busy = false
            guard chosen == point else {return}
            switch result {
            case .success(let value): preview = value
            case .failure(let failure): message = failure.message;failed = true;chosen = nil
            }
        }
    }

    @ViewBuilder private func review(_ point: RestorePoint) -> some View {
        let files = preview?.changes.files ?? []
        let blocker = store.working(in:session.folder)
        ScrollView {
            LazyVStack(alignment:.leading,spacing:8) {
                Text(verbatim:"Before “"+String(point.prompt.prefix(120))+"”").font(.system(size:12.5,weight:.semibold)).fixedSize(horizontal:false,vertical:true)
                if let preview {
                    Text(files.isEmpty ? "The files are the same as they were then.":"Undo would change \(files.count) file"+(files.count == 1 ? "":"s")+(preview.changes.truncated ? " or more":"")+". This includes edits you made since. Your current files are saved first, so you can come back.")
                        .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                    if preview.committed {Text("The branch has moved since then. Undo returns the files and leaves every commit in place.").font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
                    ForEach(files) { file in
                        DisclosureGroup {
                            if !file.note.isEmpty {Text(file.note).font(.caption).foregroundStyle(muted)}
                            DiffLines(lines:file.lines,limit:200)
                        } label:{
                            HStack(spacing:7) {
                                Text(verbatim:file.path).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.head)
                                if file.state != .modified {Text(file.state == .deleted ? "Removed":"Brought back").font(.caption).foregroundStyle(muted)}
                                Spacer(minLength:4)
                                if file.added > 0 {Text("+\(file.added)").foregroundStyle(mint)}
                                if file.removed > 0 {Text("−\(file.removed)").foregroundStyle(danger)}
                            }.font(.system(size:11)).monospacedDigit()
                        }.padding(9).surface(11)
                    }
                } else {Text("Comparing files…").foregroundStyle(muted)}
            }.padding(.trailing,4)
        }
        HStack(spacing:8) {
            Button("Back") {chosen = nil;message = ""}.buttonStyle(Press())
            Spacer()
            if let blocker {Text("\(blocker.agent.short) is working here").font(.caption).foregroundStyle(amber)}
            Button("Undo to this point") {undo(point)}.buttonStyle(Press(primary:true)).disabled(busy || files.isEmpty || blocker != nil)
        }
    }

    private func undo(_ point: RestorePoint) {
        guard let tree = preview?.tree,store.working(in:session.folder) == nil else {return}
        busy = true
        let folder = session.folder
        Task {
            let result = await Task.detached(priority:.userInitiated) {RestorePoints.restore(folder,point,expecting:tree)}.value
            busy = false;revision += 1
            switch result {
            case .success(let outcome):
                chosen = nil;failed = !outcome.left.isEmpty
                message = "Changed \(outcome.changed) file"+(outcome.changed == 1 ? "":"s")+". The top entry brings back what you had."+(outcome.left.isEmpty ? "":" Left alone because they weren’t saved: "+outcome.left.prefix(5).joined(separator:", ")+".")
                // The agent still remembers the edits that are now gone.
                if session.agent.canReply,session.resumable,store.selected == session.id,store.draft.isEmpty {
                    store.draft = "I returned the project’s files to how they were before “"+String(point.prompt.prefix(80))+"”. Read the files again before you edit them."
                }
            case .failure(let failure):
                failed = true
                open(point)
                message = failure.message
            }
        }
    }
}
