import SwiftUI

/// A project folder the user moved, and which of Quindeo's settings went along, so undo takes back exactly those.
struct FolderMove: Codable, Equatable {
    struct Part: Codable, Equatable {
        var kind: String
        /// The entry in a list. Empty for settings kept by folder.
        var id = ""
        var from: String
        /// Empty when the new folder was already in that list.
        var to: String
    }
    var old: String
    var new: String
    var parts = [Part]()
}

enum FolderMoves {
    static func inside(_ path: String,_ folder: String) -> Bool { path == folder || path.hasPrefix(folder+"/") }
    /// The same place under the new folder. Nil for a path that was not in the old one.
    static func place(_ path: String,_ old: String,_ new: String) -> String? { inside(path,old) ? new+path.dropFirst(old.count):nil }
    /// A folder on this Mac that isn't there any more.
    static func gone(_ folder: String) -> Bool {
        guard folder.hasPrefix("/"),!FileManager.default.fileExists(atPath:folder) else {return false}
        // A drive that isn't connected is not a moved project.
        let parts = folder.split(separator:"/")
        return parts.first != "Volumes" || parts.count < 2 || FileManager.default.fileExists(atPath:"/Volumes/"+parts[1])
    }
    /// Where a folder is now. The closest moved folder above it counts, and a circle leads nowhere.
    static func resolve(_ folder: String,_ map: [String:String]) -> String {
        var here = folder, seen: Set = [folder]
        while let key = map.keys.filter({ inside(here,$0) }).max(by:{ $0.count < $1.count }),let new = map[key],let next = place(here,key,new) {
            guard seen.insert(next).inserted,seen.count < 32 else {return folder}
            here = next
        }
        return here
    }
    /// The map with one more move. Earlier moves into the old folder now lead to the new one.
    static func adding(_ old: String,_ new: String,to map: [String:String]) -> Result<[String:String],ChangeFailure> {
        guard !inside(new,old) else {return .failure(ChangeFailure(message:"A folder can’t move into itself. Choose where it is now."))}
        var map = map
        // It came back to a place it had left.
        map[new] = nil
        guard !map.keys.contains(where:{ inside(new,$0) }) else {return .failure(ChangeFailure(message:"That folder is inside one you already marked as moved. Undo that move first."))}
        for (key,value) in map {if let moved = place(value,old,new) {map[key] = moved}}
        map[old] = new
        // Every folder has to lead somewhere final.
        for key in map.keys where map.keys.contains(where:{ inside(resolve(key,map),$0) }) {
            return .failure(ChangeFailure(message:"These moves would lead in a circle. Undo an earlier one first."))
        }
        return .success(map)
    }
    static func map(_ moves: [FolderMove]) -> [String:String] {
        moves.reduce([:]) { map,move in if case .success(let next) = adding(move.old,move.new,to:map) {return next};return map }
    }

    // Quindeo's own settings by folder

    private struct Field {
        let kind: String
        let keys: (LocalStateFile)->[String]
        let move: (inout LocalStateFile,String,String)->Bool
        init<T>(_ kind: String,_ path: WritableKeyPath<LocalStateFile,[String:T]?>) {
            self.kind = kind
            keys = { ($0[keyPath:path] ?? [:]).keys.sorted() }
            move = { state,from,to in
                // What the other folder already has stays.
                guard var all = state[keyPath:path],let value = all[from],all[to] == nil else {return false}
                all[from] = nil;all[to] = value
                state[keyPath:path] = all
                return true
            }
        }
    }
    private static let fields = [Field("check",\.checks),Field("setup",\.setups),Field("color",\.projectColors),Field("guide",\.reviewGuides),Field("diff",\.diffCommands),Field("account",\.projectAccounts)]
    /// Accounts are kept by "agent|folder".
    private static func key(_ key: String,_ old: String,_ new: String) -> String? {
        guard !key.hasPrefix("/"),let bar = key.firstIndex(of:"|") else {return place(key,old,new)}
        return place(String(key[key.index(after:bar)...]),old,new).map { key[...bar]+$0 }
    }
    /// Hands every folder in a list to `change`, with what it belongs to.
    private static func visit(_ state: inout LocalStateFile,_ change: (String,String,String)->String) {
        func options(_ options: ChatOptions?,_ kind: String,_ id: String) -> ChatOptions? {
            guard var options,let also = options.also else {return options}
            options.also = also.map { change(kind,id,$0) }
            return options
        }
        state.budgets = state.budgets?.map { var one = $0;one.folder = change("budget",one.id.uuidString,one.folder);return one }
        state.contests = state.contests?.map { var one = $0;one.folder = change("contest",one.id.uuidString,one.folder);return one }
        state.pulls = state.pulls?.map { var one = $0;one.folder = change("pull",one.session,one.folder);return one }
        state.jobs = state.jobs?.map { var one = $0;let id = one.id.uuidString;one.folder = change("job",id,one.folder);one.options = options(one.options,"job",id);return one }
        state.tasks = state.tasks?.map { var one = $0;let id = one.id.uuidString;one.folder = change("task",id,one.folder);one.options = options(one.options,"task",id);return one }
        state.workspaces = state.workspaces?.map { copy in
            var one = copy
            one.source = change("copy",copy.id.uuidString,copy.source)
            one.project = change("copy",copy.id.uuidString,copy.project)
            // Only the inner folder was chosen. The project's top moved too when the rest of the path still fits.
            if one.project == copy.project,one.source != copy.source,copy.source.hasPrefix(copy.project+"/") {
                let inner = String(copy.source.dropFirst(copy.project.count))
                if one.source.hasSuffix(inner) {one.project = String(one.source.dropLast(inner.count))}
            }
            return one
        }
        if let all = state.options {state.options = Dictionary(uniqueKeysWithValues:all.map { ($0.key,options($0.value,"options",$0.key) ?? $0.value) })}
        state.queue = state.queue.map { turn in
            var one = turn
            one.session.folder = change("queue",turn.session.id,turn.session.folder)
            // The user looks at it once before it runs somewhere else.
            if one.session.folder != turn.session.folder {one.held = true}
            return one
        }
        state.replyDrafts = state.replyDrafts?.map { var one = $0;one.key = moved(one.key,change("draft",one.key.id,one.key.folder));return one }
    }
    static func moved(_ key: ReplyDraft.Key,_ folder: String) -> ReplyDraft.Key {
        folder == key.folder ? key:ReplyDraft.Key(Session(id:key.id,agent:key.agent,account:key.account,folder:folder))
    }
    /// Follows a chat rather than a setting, so undo finds them by the chat.
    private static let chats = ["queue","draft"]

    /// Trust and always-allow rules stay behind on purpose: the user decides again about the new folder.
    static func move(_ state: inout LocalStateFile,_ old: String,_ new: String) -> [FolderMove.Part] {
        var parts = [FolderMove.Part]()
        for field in fields {
            for from in field.keys(state) {
                if let to = key(from,old,new),field.move(&state,from,to) {parts.append(FolderMove.Part(kind:field.kind,from:from,to:to))}
            }
        }
        visit(&state) { kind,id,path in
            guard let to = place(path,old,new) else {return path}
            if !chats.contains(kind) {parts.append(FolderMove.Part(kind:kind,id:id,from:path,to:to))}
            return to
        }
        for i in (state.spaces ?? []).indices {
            for from in state.spaces?[i].folders ?? [] {
                guard let to = place(from,old,new),let at = state.spaces?[i].folders.firstIndex(of:from) else {continue}
                let there = state.spaces?[i].folders.contains(to) == true
                if there {state.spaces?[i].folders.remove(at:at)} else {state.spaces?[i].folders[at] = to}
                parts.append(FolderMove.Part(kind:"space",id:state.spaces?[i].id.uuidString ?? "",from:from,to:there ? "":to))
            }
        }
        return parts
    }
    /// `chats` are the sessions that only show the new folder because of a move.
    static func undo(_ move: FolderMove,in state: inout LocalStateFile,chats moved: Set<String>) {
        for field in fields {
            for part in move.parts where part.kind == field.kind {_ = field.move(&state,part.to,part.from)}
        }
        visit(&state) { kind,id,path in
            if chats.contains(kind) {return moved.contains(id) ? place(path,move.new,move.old) ?? path:path}
            return move.parts.first { $0.kind == kind && $0.id == id && $0.to == path }?.from ?? path
        }
        for part in move.parts where part.kind == "space" {
            guard let i = state.spaces?.firstIndex(where:{ $0.id.uuidString == part.id }),state.spaces?[i].folders.contains(part.from) == false else {continue}
            if part.to.isEmpty {state.spaces?[i].folders.append(part.from)}
            else if let at = state.spaces?[i].folders.firstIndex(of:part.to) {state.spaces?[i].folders[at] = part.from}
        }
    }
}

struct MoveNote: Equatable {
    var text: String
    var move: FolderMove?
}

extension Store {
    /// Moves that count now. Once something is at the old place again, it is a folder of its own.
    private var activeMoves: [String:String] { (local.movedFolders ?? [:]).filter { !FileManager.default.fileExists(atPath:$0.key) } }
    /// Logs keep the folder a chat began in. Sessions show where that folder is now.
    func placed(_ list: [Session]) -> [Session] {
        let map = activeMoves
        var from = [String:String]()
        let out = map.isEmpty ? list:list.map { session in
            guard session.folder.hasPrefix("/") else {return session}
            var session = session
            let folder = FolderMoves.resolve(session.folder,map)
            guard folder != session.folder else {return session}
            from[session.id] = session.folder
            session.folder = folder
            // Claude Code looks a chat up by its first folder, so it can't go on from the new one.
            if session.agent == .claude {session.resumable = false}
            return session
        }
        if from != movedFrom {movedFrom = from}
        return out
    }
    func placed(_ rows: [UsageRow]) -> [UsageRow] {
        let map = activeMoves
        return map.isEmpty ? rows:rows.map { var row = $0;row.folder = FolderMoves.resolve(row.folder,map);return row }
    }
    /// A folder of this chat that moved and that the user hasn't trusted at its new place.
    func untrusted(_ session: Session) -> String? {
        guard session.host == nil,let moved = local.movedFolders,!moved.isEmpty else {return nil}
        return folders(of:session).first { folder in moved.values.contains { FolderMoves.inside(folder,$0) } && !trusts(folder) }
    }
    /// The move that brought a project here, while nothing later builds on it.
    func lastMove(to folder: String) -> FolderMove? {
        guard let moves = local.folderMoves,let i = moves.lastIndex(where:{ $0.new == folder }) else {return nil}
        return moves[(i+1)...].contains { FolderMoves.inside($0.old,folder) || FolderMoves.inside(folder,$0.old) } ? nil:moves[i]
    }

    /// Returns why it could not, or nil.
    func moveFolder(_ old: String,to place: String) -> String? {
        let new = URL(fileURLWithPath:place).path
        var isFolder: ObjCBool = false
        guard FolderMoves.gone(old) else {return "This project’s folder is still where it was."}
        guard FileManager.default.fileExists(atPath:new,isDirectory:&isFolder),isFolder.boolValue else {return "That folder isn’t there."}
        guard new != "/",new != home else {return "Choose the project’s own folder."}
        guard workspace(for:new) == nil else {return "That is one of Quindeo’s separate copies. Choose the project itself."}
        let map: [String:String]
        switch FolderMoves.adding(old,new,to:local.movedFolders ?? [:]) {
        case .failure(let failure): return failure.message
        case .success(let made): map = made
        }
        flushDraft()
        var state = local
        let parts = FolderMoves.move(&state,old,new)
        state.movedFolders = map
        state.folderMoves = (state.folderMoves ?? [])+[FolderMove(old:old,new:new,parts:parts)]
        local = state
        // The open chat keeps its draft.
        if let key = draftOwner,let there = FolderMoves.place(key.folder,old,new) {draftOwner = FolderMoves.moved(key,there)}
        if let there = FolderMoves.place(folder,old,new) {folder = there}
        if let filter = projectFilter,let there = FolderMoves.place(filter,old,new) {projectFilter = there}
        if let last = UserDefaults.standard.string(forKey:"project"),let there = FolderMoves.place(last,old,new) {UserDefaults.standard.set(there,forKey:"project")}
        usageRows = placed(usageRows)
        settled()
        return nil
    }
    func undoMove(_ move: FolderMove) {
        guard lastMove(to:move.new) == move,var moves = local.folderMoves,let i = moves.lastIndex(of:move) else {return}
        flushDraft()
        moves.remove(at:i)
        let chats = Set(movedFrom.keys)
        var state = local
        FolderMoves.undo(move,in:&state,chats:chats)
        state.folderMoves = moves.isEmpty ? nil:moves
        state.movedFolders = moves.isEmpty ? nil:FolderMoves.map(moves)
        local = state
        if let key = draftOwner,chats.contains(key.id),let there = FolderMoves.place(key.folder,move.new,move.old) {draftOwner = FolderMoves.moved(key,there)}
        if projectFilter == move.new {projectFilter = nil}
        // The logs still name the first folder, so count them again.
        usageLoaded = nil
        settled()
        loadUsage()
    }
    private func settled() {
        FolderFacts.forget()
        local.save()
        merge()
    }

    /// Asks where a project went. Nil when the user closed the panel.
    func findMoved(_ folder: String) -> MoveNote? {
        guard let url = pick(true) else {return nil}
        if let problem = moveFolder(folder,to:url.path) {return MoveNote(text:problem)}
        guard let move = local.folderMoves?.last else {return nil}
        // A project may run its own programs, so its new place needs an answer of its own.
        trusting(move.new) {}
        return MoveNote(text:moveText(move),move:move)
    }
    func moveText(_ move: FolderMove) -> String {
        var text = URL(fileURLWithPath:move.old).lastPathComponent+" is now "+move.new.replacingOccurrences(of:home,with:"~")+". Its settings came along. Trust and always-allow rules did not."
        if sessions.contains(where:{ $0.agent == .claude && movedFrom[$0.id] != nil && FolderMoves.inside($0.folder,move.new) }) {text += " Claude Code chats can’t go on there, so open one to start fresh with a summary."}
        if move.parts.contains(where:{ $0.kind == "copy" }) {text += " Its separate copies work again after “git worktree repair” with their paths, run in the new folder."}
        return text
    }
}

/// For the menus of a project and of a session.
struct MovedFolderButtons: View {
    let store: Store
    let folder: String
    let missing: Bool
    let done: (MoveNote)->Void
    var body: some View {
        if missing {Button("Find the moved folder…") {if let note = store.findMoved(folder) {done(note)}}}
        if let move = store.lastMove(to:folder) {
            Button("Undo the move from "+move.old.replacingOccurrences(of:home,with:"~").shortened(44)) {store.undoMove(move);done(MoveNote(text:"The move is undone."))}
        }
    }
}
