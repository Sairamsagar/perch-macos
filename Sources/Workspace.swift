import SwiftUI

/// A separate copy of a project for one task: a Git worktree on its own branch.
struct Workspace: Identifiable, Codable, Equatable {
    var id = UUID()
    /// The project's top folder, and the folder chosen inside it.
    var project: String
    var source: String
    var path: String
    var folder: String
    var branch: String
    /// The commit the copy started from.
    var base: String
    var startingBranch: String?
    /// The first of ten ports for servers in this copy. Optional, so saved copies still decode.
    var port: Int?
    var time = Date()
    var name: String { URL(fileURLWithPath:path).lastPathComponent }
}

enum Workspaces {
    static let mostCopied = 2000
    #if QUINDEO_TEST
    static var discard: (URL) throws->Void = {try FileManager.default.removeItem(at:$0)}
    #else
    static let discard: (URL) throws->Void = {try FileManager.default.trashItem(at:$0,resultingItemURL:nil)}
    #endif
    #if QUINDEO_TEST
    /// Test parts run side by side and share the defaults, so each can have its own place.
    static var place: String?
    #endif
    static var home: String {
        get {
            #if QUINDEO_TEST
            if let place {return place}
            #endif
            return UserDefaults.standard.string(forKey:"workspaceFolder") ?? standard
        }
        set {UserDefaults.standard.set(newValue == standard ? nil:newValue,forKey:"workspaceFolder")}
    }
    static let standard = FileManager.default.homeDirectoryForCurrentUser.path+"/.quindeo/workspaces"

    struct State: Equatable {
        /// Files not committed in the copy.
        var dirty = [String]()
        var ahead = 0
        /// The branch checked out in the project, which receives the work.
        var target = ""
        var conflicts = [String]()
        /// The same files changed in another copy or in the project itself.
        var shared = [(place: String,files: [String])]()
        static func == (a: State,b: State) -> Bool {
            a.dirty == b.dirty && a.ahead == b.ahead && a.target == b.target && a.conflicts == b.conflicts &&
                a.shared.map(\.place) == b.shared.map(\.place) && a.shared.map(\.files) == b.shared.map(\.files)
        }
    }

    /// "Fix the login page, please" becomes "fix-the-login-page-please".
    static func slug(_ text: String) -> String {
        let plain = (text.applyingTransform(.toLatin,reverse:false) ?? text).applyingTransform(.stripDiacritics,reverse:false) ?? text
        let words = plain.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.prefix(6)
        var name = ""
        for word in words {
            let next = name.isEmpty ? String(word.prefix(40)):name+"-"+word
            if next.count > 40 {break}
            name = next
        }
        return name.isEmpty ? "task":name
    }

    private static func head(_ folder: String) -> String? {
        guard let head = Git.text(Git.read(folder,["rev-parse","--verify","--quiet","HEAD"])),!head.isEmpty else {return nil}
        return head
    }
    /// Nil when Git couldn't say. That is not the same as nothing to save.
    static func dirty(_ folder: String) -> [String]? {
        Git.names(Git.read(folder,["status","--porcelain=v1","-z","--no-renames","--untracked-files=all","--ignore-submodules=all"]))?.map { String($0.dropFirst(3)) }
    }
    static func unread(_ folder: String) -> ChangeFailure {
        ChangeFailure(message:"Git could not check \(URL(fileURLWithPath:folder).lastPathComponent) for unsaved work, so Quindeo left it alone. Run git status there to see why.")
    }

    /// The first free name for a copy and its branch, or nil when there is none. `refs` are the full names of the project's refs.
    static func free(_ slug: String,prefix: String,refs: [String],taken: (String)->Bool) -> (label: String,branch: String)? {
        // A Mac's disk usually ignores case, and Git stores a branch as a file.
        let refs = Set(refs.map { $0.lowercased() })
        var prefix = prefix
        // A branch "me" leaves no room for "me/task", whatever the number.
        let parts = prefix.lowercased().split(separator:"/",omittingEmptySubsequences:false).dropLast()
        if parts.indices.contains(where:{ refs.contains("refs/heads/"+parts[...$0].joined(separator:"/")) }) {prefix = prefix.replacingOccurrences(of:"/",with:"-")}
        var parents = Set<String>()
        for ref in refs where ref.hasPrefix("refs/heads/") {
            var place = ref[...]
            while let slash = place.lastIndex(of:"/") {place = place[..<slash];parents.insert(String(place))}
        }
        for count in 1..<1000 {
            let label = count == 1 ? slug:slug+"-\(count)", branch = prefix+label, low = branch.lowercased()
            // Without a prefix, Git could read the name as a tag or as HEAD instead.
            let clash = low == "head" || refs.contains("refs/heads/"+low) || refs.contains("refs/tags/"+low) || refs.contains("refs/"+low) || parents.contains("refs/heads/"+low)
            if !clash && !taken(label) {return (label,branch)}
        }
        return nil
    }

    static func create(_ source: String,name: String,from choice: CopyBranch? = nil,prefix: String = BranchPrefix.standard,in home: String = Workspaces.home) -> Result<(workspace: Workspace,copied: Int),ChangeFailure> {
        func fail(_ text: String) -> Result<(workspace: Workspace,copied: Int),ChangeFailure> {.failure(ChangeFailure(message:text))}
        guard let root = Git.root(source) else {return fail("A separate copy needs a Git project. Turn the option off to work in this folder.")}
        if let choice,!choice.matches(root) {return fail("The starting branch changed or disappeared. Refresh local branches and choose again.")}
        guard let base = choice?.commit ?? head(root) else {return fail("Make a first commit before you use a separate copy.")}
        guard let common = Git.text(Git.read(root,["rev-parse","--path-format=absolute","--git-common-dir"])) else {return fail("Quindeo could not read this project.")}
        let real = URL(fileURLWithPath:source).resolvingSymlinksInPath().path, top = URL(fileURLWithPath:root).resolvingSymlinksInPath().path
        let place = URL(fileURLWithPath:home).resolvingSymlinksInPath().path
        guard !(place+"/").hasPrefix(top+"/") else {return fail("Choose a workspace folder outside the project in Settings.")}
        // Copies of a copy still belong to the original project's folder.
        let project = common.hasSuffix("/.git") ? URL(fileURLWithPath:common).deletingLastPathComponent().lastPathComponent:URL(fileURLWithPath:root).lastPathComponent
        let parent = home+"/"+project, slug = slug(name)
        guard (try? FileManager.default.createDirectory(atPath:parent,withIntermediateDirectories:true)) != nil else {return fail("Quindeo can’t write to \(home). Choose another workspace folder in Settings.")}
        guard let refs = Git.text(Git.read(root,["for-each-ref","--format=%(refname)","refs/heads","refs/tags","refs/stash"])) else {return fail("Quindeo could not read this project’s branches.")}
        guard let (label,branch) = free(slug,prefix:BranchPrefix.valid(prefix) ?? BranchPrefix.standard,refs:refs.split(separator:"\n").map(String.init),
                                        taken:{ FileManager.default.fileExists(atPath:parent+"/"+$0) }) else {return fail("Choose another name for this copy.")}
        let path = parent+"/"+label
        let made = Git.act(root,["worktree","add","-b",branch,path,base])
        guard made?.status == 0,Git.root(path) != nil else {return .failure(Git.reason(made,"Git could not make a separate copy."))}
        let inner = real.hasPrefix(top+"/") ? String(real.dropFirst(top.count)):""
        let folder = FileManager.default.fileExists(atPath:path+inner) ? path+inner:path
        return .success((Workspace(project:root,source:source,path:path,folder:folder,branch:branch,base:base,startingBranch:choice?.name),include(root,path)))
    }

    /// A copy of each project one chat works in. It looks at all of them before it makes the first.
    static func create(_ sources: [String],name: String,from choice: CopyBranch? = nil,prefix: String = BranchPrefix.standard,in home: String = Workspaces.home) -> Result<[(workspace: Workspace,copied: Int)],ChangeFailure> {
        if sources.count > 1 {
            for source in sources where Git.root(source).flatMap(head) == nil {
                return .failure(ChangeFailure(message:"\(URL(fileURLWithPath:source).lastPathComponent) needs Git and a first commit for a separate copy. Turn the option off to work in the folders themselves."))
            }
        }
        var made = [(workspace: Workspace,copied: Int)]()
        for source in sources {
            switch create(source,name:name,from:made.isEmpty ? choice:nil,prefix:prefix,in:home) {
            case .success(let one): made.append(one)
            case .failure(let failure):
                let left = made.isEmpty ? "":" The copy in "+made.map(\.workspace.path).joined(separator:", ")+" was already made."
                return .failure(ChangeFailure(message:failure.message+left))
            }
        }
        return .success(made)
    }

    /// Copies ignored files, such as .env, that the project lists in .worktreeinclude.
    static func include(_ root: String,_ path: String) -> Int {
        let list = root+"/.worktreeinclude"
        guard FileManager.default.fileExists(atPath:list),
              let matching = Git.names(Git.read(root,["ls-files","--others","--ignored","--exclude-from="+list,"-z"])),!matching.isEmpty,
              // Only files Git ignores: everything else reaches the copy through a commit.
              let ignored = Git.names(Git.read(root,["check-ignore","-z","--stdin"],input:Git.list(matching))) else {return 0}
        var count = 0
        for name in ignored.prefix(mostCopied) {
            let from = URL(fileURLWithPath:root+"/"+name), to = URL(fileURLWithPath:path+"/"+name)
            guard let values = try? from.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]),values.isRegularFile == true,values.isSymbolicLink != true,
                  !FileManager.default.fileExists(atPath:to.path) else {continue}
            try? FileManager.default.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
            // The copied folders came from Git, so check that none is a link that leads out.
            guard to.deletingLastPathComponent().resolvingSymlinksInPath().path.appending("/").hasPrefix(URL(fileURLWithPath:path).resolvingSymlinksInPath().path+"/") else {continue}
            if (try? FileManager.default.copyItem(at:from,to:to)) != nil {count += 1}
        }
        return count
    }

    private static func touched(_ folder: String,since base: String) -> Set<String> {
        // Only for the note about files that two copies change.
        Set(Git.names(Git.read(folder,["diff","--no-ext-diff","--no-textconv","--no-renames","--ignore-submodules=all","--name-only","-z",base,"--"])) ?? []).union(dirty(folder) ?? [])
    }

    static func state(_ workspace: Workspace,others: [Workspace]) -> Result<State,ChangeFailure> {
        guard FileManager.default.fileExists(atPath:workspace.path),Git.root(workspace.path) != nil else {return .failure(ChangeFailure(message:"This copy was removed. Its branch \(workspace.branch) may still be in the project."))}
        var state = State()
        guard let files = dirty(workspace.path) else {return .failure(unread(workspace.path))}
        state.dirty = files
        state.target = Git.text(Git.read(workspace.project,["symbolic-ref","--short","--quiet","HEAD"])) ?? ""
        state.ahead = Int(Git.text(Git.read(workspace.project,["rev-list","--count","HEAD.."+workspace.branch])) ?? "") ?? 0
        state.conflicts = conflicts(workspace)
        let mine = touched(workspace.path,since:workspace.base)
        for other in others where other.id != workspace.id && other.project == workspace.project && FileManager.default.fileExists(atPath:other.path) {
            let both = mine.intersection(touched(other.path,since:other.base)).sorted()
            if !both.isEmpty {state.shared.append((other.name,both))}
        }
        let project = mine.intersection(dirty(workspace.project) ?? []).sorted()
        if !project.isEmpty {state.shared.append(("your project folder",project))}
        return .success(state)
    }

    /// Asks Git to try the merge without touching any file.
    static func conflicts(_ workspace: Workspace) -> [String] {
        guard let output = Git.read(workspace.project,["merge-tree","--write-tree","--name-only","--no-messages","-z","HEAD",workspace.branch]),output.status == 1 else {return []}
        return output.output.split(separator:0).dropFirst().map { String(decoding:$0,as:UTF8.self) }
    }

    /// Commits everything in the copy to its own branch.
    static func commit(_ workspace: Workspace,_ message: String,hooks: Bool = true) -> ChangeFailure? {
        guard Git.text(Git.read(workspace.path,["symbolic-ref","--short","--quiet","HEAD"])) == workspace.branch else {return ChangeFailure(message:"This copy is no longer on \(workspace.branch), so Quindeo left it alone.")}
        guard let files = dirty(workspace.path) else {return unread(workspace.path)}
        guard !files.isEmpty else {return nil}
        let added = Git.act(workspace.path,["add","--all"])
        guard added?.status == 0 else {return Git.reason(added,"Git could not add the files.")}
        let made = Git.act(workspace.path,["commit","--quiet","-F","-"]+(hooks ? []:["--no-verify"]),input:Data(message.utf8),seconds:300)
        return made?.status == 0 ? nil:Git.reason(made,"Git could not commit the changes.")
    }

    static func merge(_ workspace: Workspace,into target: String) -> ChangeFailure? {
        let project = workspace.project
        if let expected = workspace.startingBranch,!target.utf8.elementsEqual(expected.utf8) {
            return ChangeFailure(message:"This copy was started from "+expected+". Check out that branch before merging.")
        }
        guard !target.isEmpty,Git.text(Git.read(project,["symbolic-ref","--short","--quiet","HEAD"])) == target else {return ChangeFailure(message:"The project changed branch. Look again before you merge.")}
        guard Git.read(project,["rev-parse","--verify","--quiet","MERGE_HEAD"])?.status != 0 else {return ChangeFailure(message:"Finish the merge that is already open in the project first.")}
        // The merge takes commits only, so anything unsaved would stay behind unnoticed.
        if FileManager.default.fileExists(atPath:workspace.path) {
            guard let left = dirty(workspace.path) else {return unread(workspace.path)}
            guard left.isEmpty else {return ChangeFailure(message:"This copy has files that aren’t committed. Commit them before you merge.")}
        }
        guard conflicts(workspace).isEmpty else {return ChangeFailure(message:"This work conflicts with \(target).")}
        let merged = Git.act(project,["merge","--no-edit","--no-autostash",workspace.branch],seconds:300)
        if merged?.status == 0 {return nil}
        if Git.read(project,["rev-parse","--verify","--quiet","MERGE_HEAD"])?.status == 0 {_ = Git.act(project,["merge","--abort"])}
        return Git.reason(merged,"Git did not merge the work, and your project is as it was.")
    }

    /// Moves the copy to the Trash. Uncommitted work is committed first, and
    /// the branch stays unless the project already has all of it.
    static func remove(_ workspace: Workspace) -> Result<Bool,ChangeFailure> {
        if FileManager.default.fileExists(atPath:workspace.path) {
            if let failure = commit(workspace,"Save work in progress",hooks:false) {return .failure(failure)}
            do {try discard(URL(fileURLWithPath:workspace.path))}
            catch {return .failure(ChangeFailure(message:"Quindeo could not move the copy to the Trash. "+error.localizedDescription))}
        }
        _ = Git.act(workspace.project,["worktree","prune"])
        // Lowercase -d refuses to delete a branch with work that isn't merged.
        return .success(Git.act(workspace.project,["branch","-d",workspace.branch])?.status != 0)
    }
}

extension Store {
    func workspace(for folder: String) -> Workspace? {
        local.workspaces?.first { folder == $0.path || folder.hasPrefix($0.path+"/") }
    }
    /// Settings made for a project also apply to its copies.
    func settingsFolder(_ folder: String) -> String { workspace(for:folder)?.source ?? folder }

    /// With `started`, the chat begins without taking over the screen and reports back.
    func startSeparate(_ kind: Agent,_ project: String,_ text: String,_ image: URL?,name: String,from choice: CopyBranch? = nil,options: ChatOptions? = nil,copied: (()->Void)? = nil,started: ((Result<Run?,ChangeFailure>)->Void)? = nil) {
        // Making a copy already runs the project's own Git hooks.
        guard ([project]+(options?.also ?? [])).allSatisfy(trusts) else {
            let text = "Trust every folder before you start a chat in it."
            copied?()
            if let started {started(.failure(ChangeFailure(message:text)))} else {notice = text}
            return
        }
        if started == nil {
            guard !preparing else {return}
            preparing = true;notice = "Making a separate copy…"
        }
        let prefix = branchPrefix
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let result = Workspaces.create([project]+(options?.also ?? []),name:name,from:choice,prefix:prefix)
            DispatchQueue.main.async {
                guard let self,!self.quitting else {return}
                copied?()
                switch result {
                case .failure(let failure):
                    if let started {started(.failure(failure))} else {self.preparing = false;self.notice = failure.message}
                case .success(let all):
                    let made = all[0], copied = all.reduce(0) { $0+$1.copied }
                    var places = [Workspace]()
                    for one in all {
                        let place = self.givePort(one.workspace)
                        places.append(place);self.local.workspaces = [place]+(self.local.workspaces ?? [])
                    }
                    var options = options ?? self.usualOptions(kind)
                    if all.count > 1 {options?.also = all.dropFirst().map(\.workspace.folder)}
                    self.local.save()
                    let chosen = options
                    self.prepare(places[...]) { [weak self] in
                        guard let self else {return}
                        if let started {
                            started(.success(self.launch(kind,made.workspace.folder,text,image,nil,foreground:false,options:chosen)))
                            return
                        }
                        self.preparing = false
                        self.workspaceName = ""
                        let failed = self.notice
                        self.launch(kind,made.workspace.folder,text,image,nil,foreground:self.screen == .composer,options:chosen)
                        UserDefaults.standard.set(project,forKey:"project")
                        if !failed.isEmpty {self.notice = failed}
                        else if copied > 0 {self.notice = "Copied \(copied) file"+(copied == 1 ? "":"s")+" from .worktreeinclude"}
                    }
                }
            }
        }
    }

    /// Sends now, or queues behind the turn that is running.
    func deliver(_ text: String,to session: Session) {
        // Changes may be showing another of its folders.
        let session = sessions.first { $0.id == session.id } ?? session
        if session.phase == .working {
            local.queue.append(Turn(session:session,text:text))
            local.save();scheduleQueueCheck()
            screen = .detail;notice = "Queued"
        } else {launch(session.agent,session.folder,text,nil,session,foreground:true,options:nextOptions(session))}
    }
}

/// Brings the work of a separate copy back, or puts the copy away.
struct WorkspaceView: View {
    let store: Store
    let session: Session
    let workspace: Workspace
    @LocalState private var state = Workspaces.State()
    @LocalState private var loading = true
    @LocalState private var busy = false
    @LocalState private var text = ""
    @LocalState private var message = ""
    @LocalState private var failed = false
    @LocalState private var removing = false
    @LocalState private var revision = 0

    var body: some View {
        let working = store.working(in:workspace.path) != nil
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                VStack(alignment:.leading,spacing:5) {
                    Text(verbatim:"Branch "+workspace.branch).font(.system(size:12.5,weight:.semibold))
                    Text(verbatim:workspace.path).font(.caption).foregroundStyle(muted).textSelection(.enabled)
                    if !loading {
                        Text(summary).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                    }
                }
                ForEach(state.shared,id:\.place) { item in
                    Text("Also changed in \(item.place): "+item.files.prefix(4).joined(separator:", ")+(item.files.count > 4 ? " and \(item.files.count-4) more":""))
                        .font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                }
                if !message.isEmpty {Text(message).font(.callout).foregroundStyle(failed ? amber:mint).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)}
                if let expected = workspace.startingBranch,!state.target.utf8.elementsEqual(expected.utf8) {
                    Text("This copy started at \(expected) · \(String(workspace.base.prefix(10))). Check out \(expected) in the original project and reopen this page to merge." as String)
                        .foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                } else if !state.conflicts.isEmpty {
                    VStack(alignment:.leading,spacing:8) {
                        Text("This work conflicts with \(state.target) in "+state.conflicts.prefix(6).joined(separator:", ")+".").fixedSize(horizontal:false,vertical:true)
                        if session.agent.canReply && session.resumable {
                            Button("Ask \(session.agent.short) to resolve it") {
                                store.deliver("Merge the branch \(state.target) into this branch and resolve the conflicts in: "+state.conflicts.joined(separator:", ")+". Keep the intent of both sides, then commit the merge here.",to:session)
                            }.buttonStyle(Press(primary:true)).disabled(working)
                        }
                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading).surface(12)
                } else if !state.dirty.isEmpty || state.ahead > 0 {
                    VStack(alignment:.leading,spacing:8) {
                        Text("Bring this work into \(state.target.isEmpty ? "the project":state.target)").font(.system(size:12.5,weight:.semibold))
                        if !state.dirty.isEmpty {
                            TextField("Describe the change",text:$text,axis:.vertical).textFieldStyle(.plain).lineLimit(1...3).padding(9).background(canvas,in:RoundedRectangle(cornerRadius:9))
                        }
                        Text((state.dirty.isEmpty ? "":"Commits \(state.dirty.count) file"+(state.dirty.count == 1 ? "":"s")+" here, then merges ")+(state.dirty.isEmpty ? "Merges ":"")+"\(workspace.branch) into \(state.target) in your project folder. Nothing is pushed.")
                            .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                        let secrets = state.dirty.filter(Ship.sensitive)
                        if !secrets.isEmpty {Text("This includes "+secrets.prefix(3).joined(separator:", ")+", which may hold a secret.").font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)}
                        Button("Merge into \(state.target)") {merge()}.buttonStyle(Press(primary:true))
                            .disabled(busy || working || state.target.isEmpty || !state.dirty.isEmpty && text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading).surface(12)
                }
                VStack(alignment:.leading,spacing:8) {
                    if removing {
                        Text("Move this copy to the Trash? "+(state.dirty.isEmpty ? "":"Its \(state.dirty.count) uncommitted file"+(state.dirty.count == 1 ? " is":"s are")+" committed to \(workspace.branch) first. ")+"The branch stays unless your project already has all of its work.")
                            .font(.callout).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button("Cancel") {removing = false}.buttonStyle(Press())
                            Button("Move to Trash") {remove()}.buttonStyle(Press(primary:true)).disabled(busy || working)
                        }
                    } else {Button("Remove this copy…") {removing = true}.buttonStyle(Press()).disabled(busy || working)}
                    if working {Text("Wait for the agent to finish in this copy.").font(.caption).foregroundStyle(amber)}
                }
            }.padding(.trailing,4)
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        .task(id:"\(revision) \(session.status == .working ? 0:session.time.timeIntervalSince1970)") {
            let workspace = workspace, others = store.local.workspaces ?? []
            let result = await Task.detached(priority:.userInitiated) {Workspaces.state(workspace,others:others)}.value
            guard !Task.isCancelled else {return}
            loading = false
            switch result {
            case .success(let value): state = value;if text.isEmpty {text = String(session.title.split(whereSeparator:\.isNewline).first?.prefix(72) ?? "")}
            case .failure(let failure): message = failure.message;failed = true
            }
        }
    }

    private var summary: String {
        if state.dirty.isEmpty && state.ahead == 0 {return "Everything here is already in \(state.target.isEmpty ? "the project":state.target), or nothing has changed yet."}
        return "\(state.dirty.count) uncommitted file"+(state.dirty.count == 1 ? "":"s")+", \(state.ahead) commit"+(state.ahead == 1 ? "":"s")+" that \(state.target.isEmpty ? "the project":state.target) doesn’t have."
    }

    private func merge() {
        busy = true;message = ""
        let workspace = workspace, target = state.target, note = text.trimmingCharacters(in:.whitespacesAndNewlines)
        Task {
            let failure = await Task.detached(priority:.userInitiated) {
                Workspaces.commit(workspace,note) ?? Workspaces.merge(workspace,into:target)
            }.value
            busy = false;revision += 1
            failed = failure != nil
            message = failure?.message ?? "Merged into \(target). You can remove this copy."
        }
    }
    private func remove() {
        busy = true;message = ""
        let workspace = workspace
        Task {
            let result = await Task.detached(priority:.userInitiated) {Workspaces.remove(workspace)}.value
            busy = false;removing = false
            switch result {
            case .success(let kept):
                store.local.workspaces?.removeAll { $0.id == workspace.id };store.local.save()
                store.changesTab = .uncommitted
                store.screen = .detail
                store.notice = kept ? "Copy moved to the Trash. Its work is on \(workspace.branch).":"Copy moved to the Trash"
            case .failure(let failure): failed = true;message = failure.message
            }
        }
    }
}
