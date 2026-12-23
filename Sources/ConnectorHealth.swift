import Foundation

/// Whether a connector (MCP server) works, as its own agent reports it. The check starts each connector once.
enum ConnectorHealth: Equatable {
    case good(String), signIn, failed(String), off

    var text: String {
        switch self {
        case .good(let note): return note.isEmpty ? "Works":"Works, "+note
        case .signIn: return "Needs you to sign in"
        case .failed(let why): return why.isEmpty ? "Doesn’t start":"Doesn’t start: "+why
        case .off: return "Not set up"
        }
    }
    var works: Bool { if case .good = self {return true};return false }

    /// Lines such as "name: command - ✔ Connected".
    static func claude(_ text: String) -> [String:ConnectorHealth] {
        var found = [String:ConnectorHealth]()
        for line in Tool.plain(text).split(whereSeparator:\.isNewline) {
            guard let colon = line.range(of:": "),let dash = line.range(of:" - ",options:.backwards),colon.upperBound <= dash.lowerBound else {continue}
            let name = String(line[..<colon.lowerBound]).trimmingCharacters(in:.whitespaces), state = line[dash.upperBound...].trimmingCharacters(in:.whitespaces)
            let low = state.lowercased()
            if low.contains("needs authentication") {found[name] = .signIn}
            else if low.contains("not configured") || low.contains("disabled") || low.contains("pending approval") {found[name] = .off}
            else if low.contains("connected") && !low.contains("failed") {found[name] = .good("")}
            else if low.contains("failed") {
                let why = state.range(of:" — ").map { String(state[$0.upperBound...]) } ?? ""
                found[name] = .failed(String(why.prefix(160)))
            }
        }
        return found
    }
    static let messages: [JSON] = [
        ["id":1,"method":"initialize","params":["clientInfo":["name":"quindeo","title":"Quindeo","version":appVersion]] as JSON],["method":"initialized"],
        ["id":2,"method":"mcpServerStatus/list","params":["detail":"toolsAndAuthOnly"] as JSON]
    ]
    static func codex(_ answer: JSON) -> [String:ConnectorHealth] {
        var found = [String:ConnectorHealth]()
        for row in answer.obj("result").rows("data") where !row.str("name").isEmpty {
            let tools = row.obj("tools").count
            if row.str("authStatus") == "notLoggedIn" {found[row.str("name")] = .signIn}
            else if !row.str("toolsError").isEmpty {found[row.str("name")] = .failed(String(row.str("toolsError").prefix(160)))}
            else {found[row.str("name")] = tools > 0 ? .good("\(tools) tool"+(tools == 1 ? "":"s")):.failed("it offers no tools")}
        }
        return found
    }
    /// Runs in an empty folder, so only the connectors set up for every project start.
    static func check(_ agent: Agent,_ binary: String) -> [String:ConnectorHealth]? {
        if agent == .claude {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-usage")
            try? FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            guard let read = Command.run(binary,["mcp","list"],environment:Tool.environment,folder:folder.path,seconds:60,limit:1_000_000),read.status == 0 else {return nil}
            return claude(String(decoding:read.output,as:UTF8.self))
        }
        guard case .success(let answer) = PlanReader.exchange(.codex,binary:binary,messages:messages,seconds:60),answer["error"] == nil else {return nil}
        return codex(answer)
    }
}
