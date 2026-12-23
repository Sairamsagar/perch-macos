import Foundation

/// Installer used only after a user confirms the settings change in Quindeo.
struct Connections {
    let base: String
    init(base: String = home) { self.base = base }
    struct Invalid: LocalizedError {
        var errorDescription: String? { "Unsupported settings file. Use Copy to merge the hook manually." }
    }
    func path(_ agent:Agent)->URL {
        URL(fileURLWithPath:base).appendingPathComponent(agent.settings ?? ".quindeo-unsupported")
    }
    func read(_ agent:Agent) throws -> (Data?,JSON) {
        guard agent.settings != nil else { throw Invalid() }
        let url = path(agent)
        if (try? FileManager.default.destinationOfSymbolicLink(atPath:url.path)) != nil { throw Invalid() }
        guard FileManager.default.fileExists(atPath:url.path) else { return (nil,[:]) }
        guard try url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile == true else { throw Invalid() }
        let data = try Data(contentsOf:url)
        guard let obj = json(data) else { throw Invalid() }
        return (data,obj)
    }
    func command(_ agent:Agent, mode:String = "--hook")->String {
        quoteShell(Bundle.main.executableURL!.path)+" "+mode+" "+agent.cli
    }
    func connected(_ agent:Agent)->Bool {
        guard let event = agent.events.first,let (_,settings) = try? read(agent) else { return false }
        return settings.obj("hooks").rows(event).contains { $0.rows("hooks").contains { $0.str("command") == command(agent) } }
    }
    func needsUpdate(_ agent:Agent)->Bool {
        guard connected(agent),let (_,settings) = try? read(agent) else {return false}
        return agent.events.contains { name in
            !settings.obj("hooks").rows(name).contains { $0.rows("hooks").contains { $0.str("command") == command(agent) } }
        }
    }
    func hasLimits()->Bool { (try? read(.claude).1.obj("statusLine").str("command")) == command(.claude,mode:"--usage") }
    func enableLimits(_ on:Bool) throws {
        let (before,original) = try read(.claude)
        var settings = original
        guard settings["statusLine"] == nil || hasLimits() else { throw Invalid() }
        if on { settings["statusLine"] = ["type":"command","command":command(.claude,mode:"--usage")] }
        else { settings.removeValue(forKey:"statusLine") }
        try save(.claude,settings,before)
    }
    func set(_ agent:Agent, enabled:Bool) throws {
        let (before,original) = try read(agent)
        var settings = original
        guard settings["hooks"] == nil || settings["hooks"] is JSON else { throw Invalid() }
        var hooks = settings.obj("hooks")
        let target = command(agent)
        let template = json(Data(Bridge.config(agent).utf8))!.obj("hooks")
        for event in agent.events {
            guard hooks[event] == nil || hooks[event] is [JSON] else { throw Invalid() }
            var groups = hooks.rows(event)
            if enabled {
                if groups.contains(where:{ $0.rows("hooks").contains { $0.str("command") == target } }) { continue }
                groups += template.rows(event)
            } else {
                groups = groups.compactMap { group in
                    guard group["hooks"] is [JSON] else { return group }
                    let prior = group.rows("hooks"),kept = prior.filter { $0.str("command") != target }
                    guard kept.count < prior.count else { return group }
                    if kept.isEmpty { return nil }
                    var updated = group; updated["hooks"] = kept; return updated
                }
            }
            if groups.isEmpty { hooks.removeValue(forKey:event) } else { hooks[event] = groups }
        }
        if hooks.isEmpty { settings.removeValue(forKey:"hooks") } else { settings["hooks"] = hooks }
        if pretty(settings) != pretty(original) { try save(agent,settings,before) }
    }
    private func save(_ agent:Agent,_ settings:JSON,_ before:Data?) throws {
        let fm = FileManager.default, url = path(agent)
        let data = try JSONSerialization.data(withJSONObject:settings,options:[.sortedKeys,.prettyPrinted,.withoutEscapingSlashes]) + Data([10])
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let staging = url.deletingLastPathComponent().appendingPathComponent(".quindeo-\(UUID().uuidString).tmp")
        guard fm.createFile(atPath:staging.path,contents:data,attributes:[.posixPermissions:0o600]) else { throw Invalid() }
        defer { if fm.fileExists(atPath:staging.path) { try? fm.removeItem(at:staging) } }
        if let before {
            let backup = url.appendingPathExtension("quindeo-\(UUID().uuidString).bak")
            guard fm.createFile(atPath:backup.path,contents:before,attributes:[.posixPermissions:0o600]), try Data(contentsOf:backup) == before else { throw Invalid() }
        }
        guard try read(agent).0 == before else { throw Invalid() }
        if before == nil { try fm.moveItem(at:staging,to:url) }
        else if rename(staging.path,url.path) != 0 { throw Invalid() }
    }
}
