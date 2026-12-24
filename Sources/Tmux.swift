import AppKit
import Darwin

/// Finds the pane of a session that runs inside tmux. It asks tmux for names and numbers, never for what a pane shows.
enum Tmux {
    struct Pane: Equatable {
        let tty,pane,window,session,name: String
    }
    /// A terminal that shows a tmux session.
    struct Client: Equatable {
        let tty: String
        let pid: pid_t
        let session: String
        let active: Int
    }
    struct Place: Equatable {
        let binary,socket: String
        let pane: Pane
        /// Typed by the user to see the session again.
        var attach: String { "tmux -S "+quoteShell(socket)+" attach-session -t "+quoteShell(pane.session) }
        var selection: [String] { ["-S",socket,"select-window","-t",pane.session+":"+pane.window,";","select-pane","-t",pane.pane] }
    }

    // Tabs would arrive as underscores when tmux has no UTF-8 locale. Only the name, which comes last, can hold a space.
    static let panes = ["list-panes","-a","-F","#{pane_tty} #{pane_id} #{window_id} #{session_id} #{session_name}"]
    static let clients = ["list-clients","-F","#{client_tty} #{client_pid} #{session_id} #{client_activity}"]

    private static func id(_ text: String,_ sign: Character) -> Bool { text.first == sign && text.count > 1 && text.dropFirst().allSatisfy { $0.isASCII && $0.isNumber } }
    static func panes(_ text: String) -> [Pane] {
        text.split(separator:"\n").compactMap { line in
            let parts = line.split(separator:" ",maxSplits:4,omittingEmptySubsequences:false).map(String.init)
            guard parts.count == 5,parts[0].hasPrefix("/dev/"),id(parts[1],"%"),id(parts[2],"@"),id(parts[3],"$") else {return nil}
            return Pane(tty:parts[0],pane:parts[1],window:parts[2],session:parts[3],name:parts[4])
        }
    }
    static func clients(_ text: String) -> [Client] {
        text.split(separator:"\n").compactMap { line in
            let parts = line.split(separator:" ",omittingEmptySubsequences:false).map(String.init)
            guard parts.count == 4,parts[0].hasPrefix("/dev/"),let pid = pid_t(parts[1]),pid > 1,id(parts[2],"$") else {return nil}
            return Client(tty:parts[0],pid:pid,session:parts[2],active:Int(parts[3]) ?? 0)
        }
    }
    /// The pane with this terminal device, and the clients that show its session, the last used one first.
    /// A window can belong to several sessions. The one somebody looks at wins.
    static func choose(_ tty: String,_ panes: [Pane],_ clients: [Client]) -> (pane: Pane,clients: [Client])? {
        let mine = panes.filter { $0.tty == tty }
        let shown = clients.filter { client in mine.contains { $0.session == client.session } }.sorted { $0.active > $1.active }
        guard let pane = shown.first.flatMap({ client in mine.first { $0.session == client.session } }) ?? mine.first else {return nil}
        return (pane,shown.filter { $0.session == pane.session })
    }

    // The server

    static func isServer(_ path: String) -> Bool { path.split(separator:"/").last == "tmux" }
    /// The tmux server a process runs under, and the terminal device of its pane.
    static func server(above process: RunningProcess) -> (server: RunningProcess,tty: String)? {
        var next: RunningProcess? = process, tty = process.tty
        for _ in 0..<24 {
            guard let current = next else {return nil}
            if isServer(current.path) {return tty.map { (current,$0) }}
            tty = tty ?? current.tty
            next = current.parent > 1 ? RunningProcess(current.parent):nil
        }
        return nil
    }
    static func binary(_ server: String,home: String = home) -> String? {
        ([server]+["/opt/homebrew/bin","/usr/local/bin","/opt/local/bin",home+"/.nix-profile/bin","/run/current-system/sw/bin",home+"/.local/bin","/usr/bin"].map { $0+"/tmux" })
            .first { FileManager.default.isExecutableFile(atPath:$0) }
    }
    /// The Unix sockets a process holds. A server started with -L or -S can have its socket anywhere.
    static func sockets(_ pid: pid_t) -> [String] {
        let bytes = proc_pidinfo(pid,PROC_PIDLISTFDS,0,nil,0)
        guard bytes > 0 else {return []}
        var list = [proc_fdinfo](repeating:proc_fdinfo(),count:Int(bytes)/MemoryLayout<proc_fdinfo>.size+16), found = [String]()
        let filled = proc_pidinfo(pid,PROC_PIDLISTFDS,0,&list,Int32(list.count*MemoryLayout<proc_fdinfo>.size))
        for file in list.prefix(max(0,Int(filled))/MemoryLayout<proc_fdinfo>.size) where file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid,file.proc_fd,PROC_PIDFDSOCKETINFO,&info,size) == size,Int(info.psi.soi_kind) == Int(SOCKINFO_UN) else {continue}
            var address = info.psi.soi_proto.pri_un.unsi_addr.ua_sun
            let path = withUnsafeBytes(of:&address.sun_path) { String(decoding:$0.prefix { $0 != 0 },as:UTF8.self) }
            if path.hasPrefix("/"),!found.contains(path) {found.append(path)}
        }
        return found
    }
    /// Whether only this user can put a socket in a folder. Anyone may make one in /tmp under this name, and a server
    /// can tell its client to run a command. tmux checks the same before it uses the folder.
    static func own(_ folder: String,user: uid_t = getuid()) -> Bool {
        var info = stat()
        return lstat(folder,&info) == 0 && info.st_mode & S_IFMT == S_IFDIR && info.st_uid == user && info.st_mode & 0o022 == 0
    }
    /// Where tmux puts sockets by itself, the default one first.
    static func usual(_ folders: [String] = [ProcessInfo.processInfo.environment["TMUX_TMPDIR"],"/private/tmp"].compactMap { $0 }) -> [String] {
        folders.flatMap { folder -> [String] in
            let place = folder+"/tmux-\(getuid())"
            guard own(place) else {return []}
            let names = ((try? FileManager.default.contentsOfDirectory(atPath:place)) ?? []).sorted { ($0 == "default" ? 0:1,$0) < ($1 == "default" ? 0:1,$1) }
            return names.map { place+"/"+$0 }.filter { (try? FileManager.default.attributesOfItem(atPath:$0))?[.type] as? FileAttributeType == .typeSocket }
        }
    }
    private static func ask(_ binary: String,_ socket: String,_ question: [String]) -> String? {
        guard let result = Command.run(binary,["-u","-S",socket]+question,seconds:4,limit:2_000_000),result.status == 0,!result.truncated else {return nil}
        return String(decoding:result.output,as:UTF8.self)
    }
    /// Asks each server until one has the pane.
    static func find(_ tty: String,_ binary: String,_ sockets: [String]) -> (place: Place,clients: [Client])? {
        for socket in sockets {
            guard let all = ask(binary,socket,panes).map({ panes($0) }),all.contains(where:{ $0.tty == tty }),
                  let chosen = choose(tty,all,ask(binary,socket,clients).map { clients($0) } ?? []) else {continue}
            return (Place(binary:binary,socket:socket,pane:chosen.pane),chosen.clients)
        }
        return nil
    }

    /// Call off the main thread. A client can itself run inside another tmux.
    static func target(_ session: Session,_ process: RunningProcess,depth: Int = 0) -> AgentWindow.Target? {
        guard let (server,tty) = server(above:process),let binary = binary(server.path) else {return nil}
        let own = sockets(server.pid)
        guard let found = find(tty,binary,own+usual().filter { !own.contains($0) }) else {return nil}
        for client in found.clients {
            guard let process = RunningProcess(client.pid) else {continue}
            if let host = AgentWindow.host(of:process) {return .tmux(found.place,shown:AgentWindow.target(for:session,host:host,tty:client.tty))}
            if depth < 3,let outer = target(session,process,depth:depth+1) {return .tmux(found.place,shown:outer)}
        }
        return .tmux(found.place,shown:nil)
    }
    @discardableResult static func select(_ place: Place) -> Bool {
        Command.run(place.binary,place.selection,seconds:4,limit:10_000)?.status == 0
    }
}
