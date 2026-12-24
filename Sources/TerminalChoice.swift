import SwiftUI

/// An app that can continue a session outside Quindeo.
struct TerminalApp: Equatable, Identifiable {
    /// How the app takes a command: it runs a script it opens, takes one as an argument, or neither.
    enum Way: Equatable {case script,argument,copy}
    /// The bundle identifier, or the path of an app without one.
    let id: String
    let name: String
    let url: URL
    let way: Way
}

enum Terminals {
    static let known: [(id: String,name: String,way: TerminalApp.Way?)] = [
        ("com.apple.Terminal","Terminal",.script),("com.googlecode.iterm2","iTerm2",.script),("com.mitchellh.ghostty","Ghostty",.script),
        ("com.github.wez.wezterm","WezTerm",.script),("net.kovidgoyal.kitty","kitty",.script),("org.alacritty","Alacritty",.argument),("io.alacritty","Alacritty",.argument),
        // What these open depends on their version, so their own list decides.
        ("dev.warp.Warp-Stable","Warp",nil),("dev.commandline.waveterm","Wave",nil),("com.raphaelamorim.rio","Rio",nil),("org.tabby","Tabby",nil),("co.zeit.hyper","Hyper",nil)
    ]
    /// An app that says it runs scripts, and not one that would only show the text.
    static func runsScripts(_ info: [String:Any]) -> Bool {
        (info["CFBundleDocumentTypes"] as? [[String:Any]] ?? []).contains { type in
            guard type["CFBundleTypeRole"] as? String == "Shell" else {return false}
            return (type["LSItemContentTypes"] as? [String] ?? []).contains { ["com.apple.terminal.shell-script","public.shell-script","public.unix-executable"].contains($0) } ||
                (type["CFBundleTypeExtensions"] as? [String] ?? []).contains("command")
        }
    }
    static func way(_ id: String,_ info: [String:Any]) -> TerminalApp.Way {
        known.first { $0.id == id }?.way ?? (runsScripts(info) ? .script:.copy)
    }
    static func locate(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) }
    static func installed(_ find: (String)->URL? = locate) -> [TerminalApp] {
        known.compactMap { app in find(app.id).map { TerminalApp(id:app.id,name:app.name,url:$0,way:way(app.id,Bundle(url:$0)?.infoDictionary ?? [:])) } }
    }
    /// The app behind a saved choice. Nil when it is gone.
    static func app(_ saved: String,_ find: (String)->URL? = locate) -> TerminalApp? {
        guard !saved.isEmpty else {return nil}
        let url = saved.hasPrefix("/") ? URL(fileURLWithPath:saved):find(saved)
        guard let url,FileManager.default.fileExists(atPath:url.path) else {return nil}
        let name = known.first { $0.id == saved }?.name ?? url.deletingPathExtension().lastPathComponent
        return TerminalApp(id:saved,name:name,url:url,way:way(saved,Bundle(url:url)?.infoDictionary ?? [:]))
    }

    // The script a terminal opens

    static var folder: String { Bridge.directory+"/Resume" }
    /// It deletes itself first. The command runs in the user's own shell, as if pasted there, and the shell stays open after it.
    static func script(_ path: String,_ place: String?,_ command: String) -> String {
        "#!/bin/sh\n/bin/rm -f -- "+quoteShell(path)+"\n"+(place.map { "cd "+quoteShell($0)+" 2>/dev/null\n" } ?? "") +
            "S=\"${SHELL:-/bin/zsh}\"\n\"$S\" -lic "+quoteShell(command)+"\nexec \"$S\" -l\n"
    }
    static func write(_ session: Session,in folder: String = folder) -> URL? {
        let files = FileManager.default, command = session.handoff, url = URL(fileURLWithPath:folder+"/"+UUID().uuidString+".command")
        guard !command.isEmpty else {return nil}
        do {
            try files.createDirectory(atPath:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            try files.setAttributes([.posixPermissions:0o700],ofItemAtPath:folder)
        } catch {return nil}
        guard files.createFile(atPath:url.path,contents:Data(script(url.path,session.host == nil ? session.folder:nil,command).utf8),attributes:[.posixPermissions:0o700]) else {return nil}
        return url
    }
    /// Removes scripts no terminal opened.
    static func sweep(olderThan age: TimeInterval = 600,in folder: String = folder) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath:folder)) ?? [] where name.hasSuffix(".command") {
            let path = folder+"/"+name
            let time = (try? FileManager.default.attributesOfItem(atPath:path))?[.modificationDate] as? Date ?? .distantPast
            if Date().timeIntervalSince(time) >= age {try? FileManager.default.removeItem(atPath:path)}
        }
    }
}

extension Store {
    /// Continues a session in the chosen terminal, or copies the command when none is chosen. Only for a click.
    func resumeInTerminal(_ session: Session) {
        let command = session.handoff
        guard session.resumable,session.agent.canReply,!command.isEmpty else {notice = "This session can’t be continued in a terminal.";return}
        func copied(_ why: String) {copy(command);notice = why}
        guard !resumeTerminal.isEmpty else {return copied("Copied the resume command.")}
        guard let app = Terminals.app(resumeTerminal) else {return copied("The terminal chosen in Settings is gone. Copied the resume command.")}
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        Terminals.sweep()
        guard app.way != .copy,let file = Terminals.write(session) else {
            copied(app.way == .copy ? "\(app.name) can’t be given a command. Copied it, so paste it there.":"Couldn’t write the script. Copied the resume command.")
            NSWorkspace.shared.openApplication(at:app.url,configuration:configuration)
            return
        }
        let opened = { [weak self] (_: NSRunningApplication?,error: Error?) in
            guard error != nil else {return}
            try? FileManager.default.removeItem(at:file)
            DispatchQueue.main.async {
                self?.copy(command)
                self?.notice = "\(app.name) didn’t open. Copied the resume command."
            }
        }
        if !pinned {hide()}
        if app.way == .argument {
            configuration.createsNewApplicationInstance = true
            configuration.arguments = ["-e",file.path]
            NSWorkspace.shared.openApplication(at:app.url,configuration:configuration,completionHandler:opened)
        } else {NSWorkspace.shared.open([file],withApplicationAt:app.url,configuration:configuration,completionHandler:opened)}
        // Some terminals ask first, so leave time to answer.
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+660) {Terminals.sweep()}
    }
    func chooseTerminal() {
        choosing = true
        defer {choosing = false;show(true)}
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle];panel.directoryURL = URL(fileURLWithPath:"/Applications")
        panel.message = "Choose a terminal app";panel.prompt = "Choose"
        NSApp.activate(ignoringOtherApps:true)
        guard panel.runModal() == .OK,let url = panel.url else {return}
        resumeTerminal = Bundle(url:url)?.bundleIdentifier ?? url.path
    }
}

struct TerminalSetting: View {
    @Bindable var store: Store
    @LocalState private var installed = [TerminalApp]()
    var body: some View {
        let chosen = Terminals.app(store.resumeTerminal)
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text("Continue sessions in")
                Spacer()
                Menu {
                    Button((store.resumeTerminal.isEmpty ? "✓ ":"")+"Copy the command instead") {store.resumeTerminal = ""}
                    Divider()
                    ForEach(installed) { app in Button((store.resumeTerminal == app.id ? "✓ ":"")+app.name) {store.resumeTerminal = app.id} }
                    if let chosen,!installed.contains(where:{ $0.id == chosen.id }) {Button("✓ "+chosen.name) {}}
                    Divider()
                    Button("Choose app…") {store.chooseTerminal()}
                } label:{
                    HStack(spacing:6) {
                        Text(store.resumeTerminal.isEmpty ? "No app":(chosen?.name ?? "Missing app").shortened(28)).lineLimit(1)
                        Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                    }.contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Terminal for continuing sessions")
            }
            Text(hint(chosen)).font(.caption).foregroundStyle(!store.resumeTerminal.isEmpty && chosen == nil ? amber:muted).fixedSize(horizontal:false,vertical:true)
        }.onAppear {installed = Terminals.installed()}
    }
    private func hint(_ chosen: TerminalApp?) -> String {
        if store.resumeTerminal.isEmpty {return "When a session has no open window, Quindeo copies the command that continues it."}
        guard let chosen else {return "This app is no longer installed. Quindeo copies the command until you choose another one."}
        return chosen.way == .copy ? "\(chosen.name) can’t be given a command, so Quindeo copies it and opens the app.":"When a session has no open window, Quindeo continues it there."
    }
}
