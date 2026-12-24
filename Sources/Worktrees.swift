import SwiftUI

/// A checkout that already belongs to a project, from Git's own list.
struct Worktree: Identifiable, Equatable {
    let path: String
    var commit = ""
    var branch: String?
    var bare = false
    var locked = false
    /// Git says its folder is gone.
    var missing = false
    var id: String { path }
    var title: String {
        let place = URL(fileURLWithPath:path).lastPathComponent, detached = commit.isEmpty ? "No branch":"No branch, \(commit.prefix(7))"
        return "\(branch ?? detached) · \(place)\(locked ? " (locked)":"")"
    }

    /// Reads `git worktree list --porcelain -z`. Fields end with a zero byte, and an empty field ends an entry.
    static func parse(_ data: Data) -> [Worktree] {
        var out = [Worktree](), current: Worktree?
        for part in data.split(separator:0,omittingEmptySubsequences:false) {
            let field = String(decoding:part,as:UTF8.self)
            if field.isEmpty {if let done = current {out.append(done)};current = nil;continue}
            let space = field.firstIndex(of:" "), name = field[..<(space ?? field.endIndex)]
            let value = space.map { String(field[field.index(after:$0)...]) } ?? ""
            if name == "worktree" {if let done = current {out.append(done)};current = Worktree(path:value);continue}
            switch name {
            case "HEAD": current?.commit = value
            case "branch": current?.branch = value.hasPrefix("refs/heads/") ? String(value.dropFirst(11)):value
            case "bare": current?.bare = true
            case "locked": current?.locked = true
            case "prunable": current?.missing = true
            default: break
            }
        }
        if let done = current {out.append(done)}
        return out
    }

    /// The project's other checkouts that a chat can work in.
    static func others(_ folder: String) -> [Worktree] {
        guard !folder.isEmpty,let listed = Git.read(folder,["worktree","list","--porcelain","-z"],limit:2_000_000),listed.status == 0,!listed.truncated else {return []}
        let own = Git.root(folder).map(real)
        return parse(listed.output).filter { entry in
            var isFolder: ObjCBool = false
            return !entry.bare && !entry.missing && entry.path.hasPrefix("/") && real(entry.path) != own &&
                FileManager.default.fileExists(atPath:entry.path,isDirectory:&isFolder) && isFolder.boolValue
        }
    }
    /// The same folder inside another checkout, or its top when it isn't there.
    static func place(_ folder: String,in tree: Worktree) -> String {
        guard let root = Git.root(folder).map(real) else {return tree.path}
        let folder = real(folder)
        guard folder.hasPrefix(root+"/") else {return tree.path}
        let inner = tree.path+folder.dropFirst(root.count)
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath:inner,isDirectory:&isFolder) && isFolder.boolValue ? inner:tree.path
    }
    private static func real(_ path: String) -> String { URL(fileURLWithPath:path).resolvingSymlinksInPath().path }
}

extension Store {
    /// The chat works in that checkout itself. Its folder is new to Quindeo, so the question about trust still comes.
    func use(_ tree: String) {
        separate = false
        also.removeAll { $0 == tree }
        folder = tree
        notice = ""
    }
}

/// The folder of a new chat on this Mac, and the project's other worktrees when it has some.
struct ProjectFolder: View {
    let store: Store
    private struct Found: Equatable { var folder = "";var trees = [Worktree]();var places = [String:String]() }
    @LocalState private var found = Found()
    var body: some View {
        let folder = store.folder
        VStack(alignment:.leading,spacing:7) {
            Button { if let url = store.pick(true) { store.folder = url.path } } label:{
                HStack { Image(systemName:"folder").foregroundStyle(mint); Text(verbatim:folder.isEmpty ? "Choose project folder":folder).lineLimit(1).truncationMode(.middle); Spacer(); Image(systemName:"chevron.down").foregroundStyle(muted) }.padding(12).surface(11)
            }.buttonStyle(.plain)
            // A take-over stays in its folder, and several agents always get copies of their own.
            if found.folder == folder,!found.trees.isEmpty,store.continuing == nil,store.rivals.isEmpty {
                HStack(spacing:7) {
                    Image(systemName:"arrow.triangle.branch").foregroundStyle(muted)
                    Menu {
                        ForEach(found.trees) { tree in
                            Button(tree.title) {if store.folder == folder {store.use(found.places[tree.path] ?? tree.path)}}
                        }
                    } label: {
                        Text("Use an existing worktree").lineLimit(1)
                    }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Use an existing worktree")
                    Spacer(minLength:0)
                }.font(.system(size:12)).padding(.leading,3).help("Work in another checkout of this project instead of a new copy")
            }
        }
        .task(id:folder) {
            let read = await Task.detached(priority:.userInitiated) {
                let trees = Array(Worktree.others(folder).prefix(40))
                return Found(folder:folder,trees:trees,places:Dictionary(trees.map { ($0.path,Worktree.place(folder,in:$0)) }) { $1 })
            }.value
            if !Task.isCancelled {found = read}
        }
    }
}
