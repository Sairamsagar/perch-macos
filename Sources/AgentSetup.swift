import SwiftUI

/// Something Quindeo changed, and how to put it back.
struct SetupChange {
    let message: String
    let undo: ()->String
}
typealias SetupResult = Result<SetupChange,ChangeFailure>

/// Where Claude Code and Codex keep what they share. Tests use another home.
struct AgentSetup {
    static let userHome = FileManager.default.homeDirectoryForCurrentUser.path
    var home = userHome
    /// Nil means the settings for every project.
    var project: String?
    var claudeBinary: String?
    var codexBinary: String?

    private var base: String { project ?? home }
    var codexFile: URL { URL(fileURLWithPath:project.map { $0+"/AGENTS.md" } ?? home+"/.codex/AGENTS.md") }
    var claudeFile: URL { URL(fileURLWithPath:project.map { $0+"/CLAUDE.md" } ?? home+"/.claude/CLAUDE.md") }
    var importLine: String { project == nil ? "@~/.codex/AGENTS.md":"@AGENTS.md" }
    static let codexLimit = 32*1024

    // MARK: Instructions

    enum Sharing: Equatable {
        case none, shared, claudeOnly, codexOnly, separate
        /// The files can't be joined safely, and why.
        case blocked(String)
    }

    private static func text(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf:url),data.count < 1_000_000 else {return nil}
        return String(data:data,encoding:.utf8)
    }
    private static func isLink(_ url: URL) -> Bool { (try? FileManager.default.destinationOfSymbolicLink(atPath:url.path)) != nil }
    private static func exists(_ url: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath:url.path)) != nil }
    private static func empty(_ text: String?) -> Bool { text?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ?? true }
    /// Claude Code reads other files named with @. Codex doesn't.
    static func includesFiles(_ text: String) -> Bool {
        text.range(of:#"(^|\s)@(~/|\./|\.\./|/|[\w.-]+/|[\w-]+\.\w+)"#,options:.regularExpression) != nil
    }

    func sharing() -> Sharing {
        let claude = Self.text(claudeFile), codex = Self.text(codexFile)
        if Self.isLink(claudeFile),claudeFile.resolvingSymlinksInPath().path == codexFile.resolvingSymlinksInPath().path {return .shared}
        if let claude,claude.components(separatedBy:"\n").contains(where:{ $0.trimmingCharacters(in:.whitespaces) == importLine }),codex != nil {return .shared}
        for (url,text) in [(claudeFile,claude),(codexFile,codex)] where text == nil && Self.exists(url) {
            return .blocked("Quindeo can’t read \(url.lastPathComponent).")
        }
        if project == nil,Self.exists(codexFile.deletingLastPathComponent().appendingPathComponent("AGENTS.override.md")) {
            return .blocked("Codex uses AGENTS.override.md here, so it ignores AGENTS.md.")
        }
        if Self.empty(claude) && Self.empty(codex) {return .none}
        if Self.isLink(claudeFile) || Self.isLink(codexFile) {return .blocked("One of these files is a link to somewhere else. Join them by hand.")}
        if Self.empty(claude) {return .codexOnly}
        if Self.empty(codex) {
            return Self.includesFiles(claude!) ? .blocked("CLAUDE.md includes other files with @, which Codex can’t read. Move what Codex needs into AGENTS.md."):.claudeOnly
        }
        return .separate
    }

    /// Keeps one file, AGENTS.md. CLAUDE.md includes it, so nothing is copied.
    func share() -> SetupResult {
        let state = sharing(), claude = Self.text(claudeFile), codex = Self.text(codexFile)
        switch state {
        case .shared: return .failure(ChangeFailure(message:"These instructions are already shared."))
        case .blocked(let reason): return .failure(ChangeFailure(message:reason))
        case .none:
            return write([(codexFile,"# Instructions for every agent\n\n"),(claudeFile,importLine+"\n")],"Made AGENTS.md. Open it to add your instructions.")
        case .claudeOnly:
            return write([(codexFile,claude!),(claudeFile,importLine+"\n")],"Moved your instructions to AGENTS.md. Claude Code now reads them from there.")
        case .codexOnly:
            return write([(claudeFile,importLine+"\n")],"Claude Code now reads AGENTS.md too.")
        case .separate:
            return write([(claudeFile,importLine+"\n\n"+claude!)],"Claude Code now reads AGENTS.md first, then the rest of CLAUDE.md."+(codex == nil ? "":" Codex reads AGENTS.md only."))
        }
    }

    private func write(_ files: [(URL,String)],_ message: String) -> SetupResult {
        let before = files.map { ($0.0,try? Data(contentsOf:$0.0)) }
        let folder = URL(fileURLWithPath:Bridge.directory+"/setup-backups")
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            for (url,data) in before {
                guard let data,!data.isEmpty else {continue}
                let copy = folder.appendingPathComponent("\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(4))-\(url.lastPathComponent)")
                try data.write(to:copy)
                try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:copy.path)
            }
            for (url,text) in files {
                try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
                try Data(text.utf8).write(to:url,options:.atomic)
            }
        } catch {
            for (url,data) in before where (try? Data(contentsOf:url)) != data {Self.put(url,data)}
            return .failure(ChangeFailure(message:"Nothing changed. "+error.localizedDescription))
        }
        return .success(SetupChange(message:message) {
            guard files.allSatisfy({ (try? Data(contentsOf:$0.0)) == Data($0.1.utf8) }) else {return "These files changed since, so Quindeo left them alone."}
            for (url,data) in before {Self.put(url,data)}
            return "Put the files back as they were."
        })
    }
    private static func put(_ url: URL,_ data: Data?) {
        if let data {try? data.write(to:url,options:.atomic)} else {try? FileManager.default.removeItem(at:url)}
    }

    // MARK: Skills

    struct Skill: Identifiable, Equatable {
        var name: String
        var claude: URL?
        var codex: URL?
        /// Both agents open the same folder.
        var linked = false
        var id: String { name }
    }
    var claudeSkills: URL { URL(fileURLWithPath:base+"/.claude/skills") }
    var codexSkills: URL { URL(fileURLWithPath:base+"/.agents/skills") }

    func skills() -> [Skill] {
        func found(_ folder: URL) -> [String:URL] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath:folder.path)) ?? []
            return Dictionary(uniqueKeysWithValues:names.filter { !$0.hasPrefix(".") }.map { ($0,folder.appendingPathComponent($0)) }
                .filter { FileManager.default.fileExists(atPath:$0.1.appendingPathComponent("SKILL.md").path) })
        }
        var codex = found(codexSkills)
        // Codex still reads its older personal folder.
        if project == nil {codex.merge(found(URL(fileURLWithPath:home+"/.codex/skills"))) { new, _ in new }}
        let claude = found(claudeSkills)
        return Set(claude.keys).union(codex.keys).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            let a = claude[name], b = codex[name]
            return Skill(name:name,claude:a,codex:b,linked:a != nil && a?.resolvingSymlinksInPath().path == b?.resolvingSymlinksInPath().path)
        }
    }
    /// Links the folder into the other agent, so there is one copy to edit.
    func share(_ skill: Skill) -> SetupResult {
        guard (skill.claude == nil) != (skill.codex == nil),let source = skill.claude ?? skill.codex else {return .failure(ChangeFailure(message:"Both agents already have a skill named \(skill.name)."))}
        let folder = skill.claude == nil ? claudeSkills:codexSkills, link = folder.appendingPathComponent(skill.name)
        // A relative link still works after the project is cloned somewhere else.
        let target = project == nil ? source.path:"../../"+(skill.claude == nil ? ".agents":".claude")+"/skills/"+skill.name
        do {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try FileManager.default.createSymbolicLink(atPath:link.path,withDestinationPath:target)
        } catch {return .failure(ChangeFailure(message:"Nothing changed. "+error.localizedDescription))}
        return .success(SetupChange(message:"\(skill.claude == nil ? "Claude Code":"Codex") can use \(skill.name) now. New chats pick it up.") {
            guard Self.isLink(link) else {return "That link changed since, so Quindeo left it alone."}
            try? FileManager.default.removeItem(at:link)
            return "Removed the link. The skill itself is untouched."
        })
    }

    // MARK: Connectors

    /// A tool connection (MCP server) set up for one agent. Values of variables are never shown.
    struct Connector: Identifiable, Equatable {
        var name: String
        var command = ""
        var arguments = [String]()
        var url = ""
        var variables = [String:String]()
        /// Why it can't be copied to the other agent.
        var blocked: String?
        var id: String { name }
        var detail: String {
            url.isEmpty ? URL(fileURLWithPath:command).lastPathComponent:URL(string:url)?.host ?? "Web address"
        }
    }

    func claudeConnectors() -> [Connector] {
        guard let data = try? Data(contentsOf:URL(fileURLWithPath:home+"/.claude.json")),
              let all = (try? JSONSerialization.jsonObject(with:data)) as? JSON else {return []}
        return all.obj("mcpServers").compactMap { name, value in
            guard let row = value as? JSON else {return nil}
            var item = Connector(name:name,command:row.str("command"),arguments:row["args"] as? [String] ?? [],url:row.str("url"),variables:row["env"] as? [String:String] ?? [:])
            let kind = row.str("type"), known: Set<String> = ["type","command","args","env","url"]
            if !["","stdio","http"].contains(kind) {item.blocked = "Codex can’t use this kind of connection."}
            else if let extra = row.keys.filter({ !known.contains($0) }).sorted().first {item.blocked = "Uses “\(extra)”, which needs setting up by hand."}
            else if ([item.command,item.url]+item.arguments+item.variables.values).contains(where:{ $0.contains("${") }) {item.blocked = "Uses variables that Codex doesn’t fill in."}
            return Self.checked(item)
        }.sorted { $0.name < $1.name }
    }
    func codexConnectors() -> [Connector] {
        guard let codexBinary,let output = Command.run(codexBinary,["mcp","list","--json"],environment:environment,seconds:20,limit:2_000_000),output.status == 0,
              let rows = (try? JSONSerialization.jsonObject(with:output.output)) as? [JSON] else {return []}
        return rows.map(Self.codex).sorted { $0.name < $1.name }
    }
    private static func codex(_ row: JSON) -> Connector {
        let from = row.obj("transport")
        var item = Connector(name:row.str("name"),command:from.str("command"),arguments:from["args"] as? [String] ?? [],url:from.str("url"),variables:from["env"] as? [String:String] ?? [:])
        func filled(_ key: String) -> Bool {
            if let list = from[key] as? [Any] {return !list.isEmpty}
            if let map = from[key] as? JSON {return !map.isEmpty}
            return !from.str(key).isEmpty
        }
        if row["enabled"] as? Bool == false {item.blocked = "Turned off in Codex."}
        else if filled("env_vars") || filled("cwd") {item.blocked = "Depends on how Codex starts it."}
        else if filled("bearer_token_env_var") || filled("http_headers") || filled("env_http_headers") {item.blocked = "Signs in with a header, which needs setting up by hand."}
        else if item.variables.keys.contains(where:{ $0.hasPrefix("CODEX_") }) {item.blocked = "Made for Codex."}
        return checked(item)
    }
    private static func checked(_ item: Connector) -> Connector {
        var item = item
        if item.blocked == nil {
            if item.name.range(of:#"^[A-Za-z0-9_-]{1,64}$"#,options:.regularExpression) == nil {item.blocked = "Its name can’t be used in both agents."}
            else if item.command.isEmpty == item.url.isEmpty {item.blocked = "Quindeo doesn’t recognize this connection."}
            else if !item.url.isEmpty,URL(string:item.url).map({ $0.user != nil || $0.query != nil }) ?? true {item.blocked = "Its address may contain a key. Set it up by hand."}
            else if item.command.hasPrefix(".") {item.blocked = "It starts from a folder that only one agent knows."}
        }
        return item
    }
    private var environment: [String:String] {
        // Tests point both CLIs at a temporary home.
        home == AgentSetup.userHome ? Tool.environment:Tool.environment.merging(["HOME":home,"CLAUDE_CONFIG_DIR":home,"CODEX_HOME":home+"/.codex"]) { $1 }
    }

    /// Claude Code adds it itself. The details go through its input, not its arguments.
    func copyToClaude(_ item: Connector) -> SetupResult {
        guard item.blocked == nil,let claudeBinary else {return .failure(ChangeFailure(message:item.blocked ?? "Claude Code isn’t installed."))}
        var row: JSON = item.url.isEmpty ? ["type":"stdio","command":item.command,"args":item.arguments]:["type":"http","url":item.url]
        if !item.variables.isEmpty {row["env"] = item.variables}
        guard !claudeConnectors().contains(where:{ $0.name == item.name }),let data = try? JSONSerialization.data(withJSONObject:row) else {
            return .failure(ChangeFailure(message:"Claude Code already has a connector named \(item.name)."))
        }
        let output = Command.run(claudeBinary,["mcp","add-json","--scope","user",item.name,"-"],environment:environment,input:data,errors:true,seconds:30,limit:100_000)
        guard output?.status == 0,claudeConnectors().contains(where:{ $0.name == item.name }) else {
            let said = Tool.plain(String(decoding:output?.output ?? Data(),as:UTF8.self)).trimmingCharacters(in:.whitespacesAndNewlines)
            return .failure(ChangeFailure(message:"Claude Code didn’t add \(item.name)."+(said.isEmpty ? "":" "+String(said.prefix(200)))))
        }
        return .success(SetupChange(message:"Claude Code can use \(item.name) in new chats. If it needs a sign-in, run /mcp in Claude Code.") {
            Command.run(claudeBinary,["mcp","remove","--scope","user",item.name],environment:environment,seconds:30,limit:100_000)?.status == 0 ? "Removed \(item.name) from Claude Code.":"Claude Code didn’t remove \(item.name)."
        })
    }

    static func toml(_ text: String) -> String {
        "\""+text.unicodeScalars.map { scalar -> String in
            switch scalar {
            case "\"": return "\\\""
            case "\\": return "\\\\"
            case _ where scalar.value < 0x20 || scalar.value == 0x7f: return String(format:"\\u%04X",scalar.value)
            default: return String(scalar)
            }
        }.joined()+"\""
    }
    static func block(_ item: Connector) -> String {
        var lines = ["","[mcp_servers.\(toml(item.name))]"]
        if item.url.isEmpty {
            lines += ["command = "+toml(item.command),"args = ["+item.arguments.map(toml).joined(separator:", ")+"]"]
            if !item.variables.isEmpty {lines += ["","[mcp_servers.\(toml(item.name)).env]"]+item.variables.sorted { $0.key < $1.key }.map { toml($0.key)+" = "+toml($0.value) }}
        } else {lines.append("url = "+toml(item.url))}
        return lines.joined(separator:"\n")+"\n"
    }
    /// Codex's own command would put values where other programs can see them, so
    /// Quindeo adds the lines to its settings and asks Codex to read them back.
    func copyToCodex(_ item: Connector) -> SetupResult {
        guard item.blocked == nil,codexBinary != nil else {return .failure(ChangeFailure(message:item.blocked ?? "Codex isn’t installed."))}
        guard !codexConnectors().contains(where:{ $0.name == item.name }) else {return .failure(ChangeFailure(message:"Codex already has a connector named \(item.name)."))}
        // Settings can be a link into a folder of dotfiles.
        let file = URL(fileURLWithPath:home+"/.codex/config.toml").resolvingSymlinksInPath()
        let before = try? Data(contentsOf:file)
        guard before != nil || !Self.exists(file) else {return .failure(ChangeFailure(message:"Quindeo can’t read Codex’s settings."))}
        let addition = Data(((before?.isEmpty ?? true) || before?.last == 10 ? "":"\n").utf8)+Data(Self.block(item).utf8), after = (before ?? Data())+addition
        func save(_ data: Data?) -> Bool {
            guard let data else {return (try? FileManager.default.removeItem(at:file)) != nil}
            let mode = (try? FileManager.default.attributesOfItem(atPath:file.path))?[.posixPermissions] ?? 0o600
            guard (try? data.write(to:file,options:.atomic)) != nil else {return false}
            try? FileManager.default.setAttributes([.posixPermissions:mode],ofItemAtPath:file.path)
            return true
        }
        guard save(after) else {return .failure(ChangeFailure(message:"Quindeo can’t change Codex’s settings."))}
        guard let found = codexConnectors().first(where:{ $0.name == item.name }),found.command == item.command,found.arguments == item.arguments,found.url == item.url,found.variables == item.variables else {
            if (try? Data(contentsOf:file)) == after {_ = save(before)}
            return .failure(ChangeFailure(message:"Codex didn’t accept \(item.name), so Quindeo put its settings back."))
        }
        return .success(SetupChange(message:"Codex can use \(item.name) in new chats. If it needs a sign-in, run “codex mcp login \(item.name)”.") {
            guard let now = try? Data(contentsOf:file),let range = now.range(of:addition) else {return "Codex’s settings changed since, so Quindeo left them alone."}
            return save(now.subdata(in:0..<range.lowerBound)+now.subdata(in:range.upperBound..<now.count)) ? "Removed \(item.name) from Codex.":"Quindeo can’t change Codex’s settings."
        })
    }
}

/// One place to see what Claude Code and Codex share, and to fill the gaps.
struct SetupView: View {
    let store: Store
    @LocalState private var sharing = AgentSetup.Sharing.none
    @LocalState private var skills = [AgentSetup.Skill]()
    @LocalState private var claude = [AgentSetup.Connector]()
    @LocalState private var codex = [AgentSetup.Connector]()
    @LocalState private var loading = true
    @LocalState private var working = false
    @LocalState private var message = ""
    @LocalState private var failed = false
    @LocalState private var undo: (()->String)?
    @LocalState private var asking: String?
    @LocalState private var health = [Agent:[String:ConnectorHealth]]()
    @LocalState private var checking = false
    @LocalState private var unchecked = [Agent]()

    private var setup: AgentSetup {
        AgentSetup(home:store.setupHome,project:store.setupFolder,claudeBinary:store.providerPaths[.claude],codexBinary:store.providerPaths[.codex])
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:8) {
                    Menu {
                        Button("Every project") {store.setupFolder = nil}
                        let folders = Array(Set(store.sessions.prefix(60).map { store.settingsFolder($0.folder) })).filter { !$0.isEmpty && $0 != AgentSetup.userHome && $0 != "/" }.sorted()
                        ForEach(folders.prefix(12),id:\.self) { path in Button(URL(fileURLWithPath:path).lastPathComponent) {store.setupFolder = path} }
                        Divider()
                        Button("Choose a folder…") {if let url = store.pick(true) {store.setupFolder = url.path}}
                    } label:{
                        HStack(spacing:6) {
                            Image(systemName:store.setupFolder == nil ? "square.stack":"folder").foregroundStyle(muted)
                            Text(store.setupFolder.map { URL(fileURLWithPath:$0).lastPathComponent.shortened(26) } ?? "Every project").lineLimit(1)
                            Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                        }.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Where these settings apply")
                    Spacer()
                    if loading || working {ProgressView().controlSize(.mini)}
                }
                if !message.isEmpty {
                    HStack(alignment:.firstTextBaseline,spacing:8) {
                        Text(message).foregroundStyle(failed ? amber:mint).fixedSize(horizontal:false,vertical:true)
                        Spacer(minLength:4)
                        if let undo {Button("Undo") {revert(undo)}.buttonStyle(Press()).disabled(working)}
                    }.padding(10).surface(10)
                }
                instructions
                skillList
                if store.setupFolder == nil {connectorList}
                Text("Changes apply to chats you start after this. Quindeo keeps a private copy of any instructions it changes.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }.font(.system(size:12)).padding(.trailing,4)
        }.task(id:store.setupFolder) {message = "";undo = nil;asking = nil;await load()}
    }

    private var instructions: some View {
        let setup = setup
        let (title,detail,action): (String,String,String?) = {
            switch sharing {
            case .none: return ("No instructions yet","Write them once and both agents follow them.","Create AGENTS.md")
            case .shared: return ("Shared","Both agents read AGENTS.md.",nil)
            case .claudeOnly: return ("Only Claude Code has instructions","Quindeo moves them to AGENTS.md, and CLAUDE.md includes that file.","Share with Codex")
            case .codexOnly: return ("Only Codex has instructions","Claude Code gets a CLAUDE.md that includes AGENTS.md.","Share with Claude Code")
            case .separate: return ("Two separate files","CLAUDE.md would include AGENTS.md and keep its own text. Codex keeps reading AGENTS.md only.","Join them")
            case .blocked(let reason): return ("Not shared",reason,nil)
            }
        }()
        return group("Instructions",hint:"What agents should know and how they should work") {
            HStack(alignment:.top,spacing:10) {
                Image(systemName:sharing == .shared ? "checkmark.circle.fill":"doc.text").foregroundStyle(sharing == .shared ? mint:muted).frame(width:16)
                VStack(alignment:.leading,spacing:3) {
                    Text(title).font(.system(size:12.5,weight:.medium))
                    Text(detail).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                    if sharing == .shared,let size = (try? FileManager.default.attributesOfItem(atPath:setup.codexFile.path))?[.size] as? Int,size > AgentSetup.codexLimit {
                        Text("AGENTS.md is over 32 KB. Codex stops reading there unless you raise its limit.").font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    }
                }
                Spacer(minLength:6)
                if let action {Button(action) {perform(setup.share)}.buttonStyle(Press(primary:true)).disabled(working)}
                else if FileManager.default.fileExists(atPath:setup.codexFile.path) {
                    Button("Open") {NSWorkspace.shared.open(setup.codexFile)}.buttonStyle(Press())
                }
            }
        }
    }
    private var skillList: some View {
        group("Skills",hint:"Folders of steps that an agent can follow") {
            if skills.isEmpty && !loading {Text("No skills here yet.").foregroundStyle(muted)}
            ForEach(skills) { skill in
                row(skill.name,skill.claude != nil,skill.codex != nil,note:skill.claude != nil && skill.codex != nil && !skill.linked ? "Two separate copies":nil) {
                    if (skill.claude == nil) != (skill.codex == nil) {
                        Button("Share") {perform {setup.share(skill)}}.buttonStyle(Press()).disabled(working)
                    }
                }
            }
        }
    }
    private var connectorList: some View {
        let names = Set(claude.map(\.name)).union(codex.map(\.name)).sorted()
        return group("Connectors",hint:"Tools and services that agents can use, also called MCP servers") {
            if names.isEmpty && !loading {Text("No connectors here yet.").foregroundStyle(muted)}
            else {
                HStack(spacing:8) {
                    Text(unchecked.isEmpty ? "A check starts each connector once, as a new chat would.":unchecked.map(\.short).joined(separator:" and ")+" didn’t answer. Update it, then try again.").font(.caption).foregroundStyle(unchecked.isEmpty ? muted:amber).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    Button(checking ? "Checking…":"Check connections",action:checkHealth).buttonStyle(Press()).disabled(checking || loading)
                }
            }
            ForEach(names,id:\.self) { name in
                let a = claude.first { $0.name == name }, b = codex.first { $0.name == name }, item = a ?? b!, both = a != nil && b != nil
                row(name,a != nil,b != nil,note:both ? item.detail:item.blocked ?? item.detail) {
                    if !both && item.blocked == nil {
                        Button("Copy") {if item.variables.isEmpty {copy(item,toCodex:b == nil)} else {asking = name}}.buttonStyle(Press()).disabled(working || asking == name)
                    }
                }
                ForEach([Agent.claude,.codex],id:\.self) { agent in
                    if let state = health[agent]?[name] {
                        HStack(alignment:.firstTextBaseline,spacing:6) {
                            Image(systemName:state.works ? "checkmark.circle.fill":state == .off ? "minus.circle":"exclamationmark.triangle.fill").foregroundStyle(state.works ? mint:state == .off ? muted:amber)
                            Text(agent.short+": ").foregroundStyle(muted)+Text(verbatim:state.text)
                        }.font(.caption).fixedSize(horizontal:false,vertical:true)
                    }
                }
                if asking == name {
                    VStack(alignment:.leading,spacing:7) {
                        Text("This also copies the saved values of \(item.variables.keys.sorted().joined(separator:", ")) into \(b == nil ? "Codex":"Claude Code")’s settings on this Mac. They may be keys.").foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button("Cancel") {asking = nil}.buttonStyle(Press())
                            Button("Copy with values") {asking = nil;copy(item,toCodex:b == nil)}.buttonStyle(Press(primary:true))
                        }
                    }.padding(.leading,4)
                }
            }
        }
    }
    private func checkHealth() {
        let programs = [Agent.claude,.codex].compactMap { agent in store.providerPaths[agent].map { (agent,$0) } }
        checking = true;unchecked = []
        Task {
            await withTaskGroup(of:(Agent,[String:ConnectorHealth]?).self) { group in
                for (agent,binary) in programs {group.addTask(priority:.userInitiated) {(agent,ConnectorHealth.check(agent,binary))}}
                for await (agent,found) in group {
                    if let found {health[agent] = found} else {unchecked.append(agent)}
                }
            }
            checking = false
        }
    }
    private func copy(_ item: AgentSetup.Connector,toCodex: Bool) {
        let setup = setup
        perform {toCodex ? setup.copyToCodex(item):setup.copyToClaude(item)}
    }

    private func group<Content: View>(_ title: String,hint: String,@ViewBuilder _ content: ()->Content) -> some View {
        VStack(alignment:.leading,spacing:9) {
            VStack(alignment:.leading,spacing:2) {
                Text(title).font(.system(size:13.5,weight:.semibold))
                Text(hint).font(.caption).foregroundStyle(muted)
            }
            content()
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).surface(13)
    }
    private func row<Action: View>(_ name: String,_ claude: Bool,_ codex: Bool,note: String?,@ViewBuilder _ action: ()->Action) -> some View {
        HStack(spacing:9) {
            VStack(alignment:.leading,spacing:1) {
                Text(name).font(.system(size:12.5,weight:.medium)).lineLimit(1).truncationMode(.middle)
                if let note {Text(note).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)}
            }
            Spacer(minLength:6)
            ForEach([(Agent.claude,claude),(Agent.codex,codex)],id:\.0) { agent, has in
                AgentIcon(agent:agent,size:15,tile:false).opacity(has ? 1:0.22).help(agent.short+(has ? " has it":" doesn’t have it")).accessibilityLabel(agent.short+(has ? " has it":" doesn’t have it"))
            }
            action()
        }.frame(minHeight:30)
    }

    private func load() async {
        let setup = setup
        loading = true
        async let files = Task.detached(priority:.userInitiated) { (setup.sharing(),setup.skills(),setup.project == nil ? setup.claudeConnectors():[]) }.value
        async let listed = Task.detached(priority:.userInitiated) { setup.project == nil ? setup.codexConnectors():[] }.value
        (sharing,skills,claude) = await files
        codex = await listed
        loading = false
    }
    private func perform(_ work: @escaping ()->SetupResult) {
        working = true
        Task {
            switch await Task.detached(priority:.userInitiated,operation:work).value {
            case .success(let change): message = change.message;undo = change.undo;failed = false
            case .failure(let failure): message = failure.message;undo = nil;failed = true
            }
            await load();working = false
        }
    }
    private func revert(_ back: @escaping ()->String) {
        working = true;undo = nil
        Task {
            message = await Task.detached(priority:.userInitiated,operation:back).value;failed = false
            await load();working = false
        }
    }
}
