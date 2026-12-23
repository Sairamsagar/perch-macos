import SwiftUI

/// Agents such as Claude Code run a project's own hooks and tools as soon as a
/// chat starts. In Terminal they ask about a new folder first. Started by an app
/// they don't, so Perch asks.
struct TrustAsk {
    let folder: String
    /// The project's own agent settings, as far as Perch can see them.
    var found = [String]()
    let then: ()->Void

    static let files = [".claude/settings.json",".claude/settings.local.json",".claude/agents",".claude/skills",".mcp.json",".codex/config.toml",".codex/hooks.json",
                        ".gemini/settings.json",".grok/settings.json",".cursor/mcp.json","opencode.json",".opencode",".amp/settings.json",".factory"]
}

extension Store {
    /// A copy shares its project's answer. Links are followed, so a folder can't be swapped behind one.
    private func trustKey(_ folder: String) -> String {
        Remote.split(folder) != nil ? folder:URL(fileURLWithPath:settingsFolder(folder)).resolvingSymlinksInPath().path
    }
    func trusts(_ folder: String) -> Bool { local.trusted?.contains(trustKey(folder)) == true }
    func trust(_ folder: String) {
        guard !trusts(folder) else {return}
        local.trusted = ((local.trusted ?? [])+[trustKey(folder)]).sorted()
        local.save()
    }
    func distrust(_ folder: String) {
        local.trusted?.removeAll { $0 == folder }
        local.save()
    }
    /// Runs the step now for a folder the user trusts. For any other folder it asks first.
    func trusting(_ folder: String,_ then: @escaping ()->Void) {
        guard !trusts(folder) else {return then()}
        let place = settingsFolder(folder)
        let found = Remote.split(folder) != nil ? []:TrustAsk.files.filter { FileManager.default.fileExists(atPath:place+"/"+$0) }
        notice = ""
        trustAsk = TrustAsk(folder:place,found:found,then:then)
    }
    func answerTrust(_ yes: Bool) {
        guard let ask = trustAsk else {return}
        trustAsk = nil
        guard yes else {notice = "Nothing was started.";return}
        trust(ask.folder)
        ask.then()
        startTasks()
    }
}

struct TrustSetting: View {
    let store: Store
    var body: some View {
        if let trusted = store.local.trusted,!trusted.isEmpty {
            HStack {
                Text("Folders you trust")
                Spacer()
                Menu {
                    ForEach(trusted,id:\.self) { folder in
                        Button("Ask again for "+folder.replacingOccurrences(of:home,with:"~")) {store.distrust(folder)}
                    }
                } label: {
                    HStack(spacing:6) {
                        Text("\(trusted.count)")
                        Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                    }.contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Folders you trust")
            }
        }
    }
}

struct TrustView: View {
    let store: Store
    let ask: TrustAsk
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Do you trust this folder?").font(.title3.bold())
            Text(verbatim:ask.folder.replacingOccurrences(of:home,with:"~")).font(.system(size:12.5,design:.monospaced)).lineLimit(2).truncationMode(.middle)
                .textSelection(.enabled).padding(12).frame(maxWidth:.infinity,alignment:.leading).surface(11)
            Text("An agent can change files here. A project can also have settings that run its own programs as soon as a chat starts, without asking you. Say no if you downloaded it from someone you don’t know.")
                .fixedSize(horizontal:false,vertical:true)
            if !ask.found.isEmpty {
                Label("This project has its own agent settings: "+ask.found.joined(separator:", "),systemImage:"exclamationmark.triangle")
                    .font(.callout).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            }
            Text("Perch asks once for each folder. You can take it back in Settings.").font(.caption).foregroundStyle(muted)
            Spacer(minLength:1)
            HStack {
                Button("Don’t start") {store.answerTrust(false)}.buttonStyle(Press())
                Spacer()
                Button("Trust and continue") {store.answerTrust(true)}.buttonStyle(Press(primary:true))
            }
        }
    }
}
