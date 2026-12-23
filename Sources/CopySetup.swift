import SwiftUI

/// Gets a new separate copy ready before its agent starts. The command is typed in Quindeo and
/// never read from the repository, so opening a project can't run anything.
enum CopySetup {
    static let ports = 4100...4990
    /// The first of ten ports in a row that no other copy has.
    static func port(_ taken: Set<Int>) -> Int? { stride(from:ports.lowerBound,through:ports.upperBound,by:10).first { !taken.contains($0) } }
    static func environment(_ copy: Workspace?) -> [String:String] {
        guard let copy else {return [:]}
        return ["QUINDEO_COPY":copy.path,"QUINDEO_PROJECT":copy.source].merging(copy.port.map { ["QUINDEO_PORT":String($0)] } ?? [:]) { $1 }
    }
    static func suggestions(_ folder: String) -> [String] {
        let files = [("pnpm-lock.yaml","pnpm install"),("yarn.lock","yarn install"),("bun.lock","bun install"),("package-lock.json","npm ci"),("uv.lock","uv sync"),("Gemfile.lock","bundle install"),("Cargo.lock","cargo fetch")]
        return files.filter { FileManager.default.fileExists(atPath:folder+"/"+$0.0) }.map(\.1)
    }
}

extension Store {
    func setup(for folder: String) -> String? { local.setups?[settingsFolder(folder)] }
    func setSetup(_ command: String,for folder: String) {
        let key = settingsFolder(folder), command = command.trimmingCharacters(in:.whitespacesAndNewlines)
        local.setups = (local.setups ?? [:]).merging([key:command]) { $1 }.filter { !$0.value.isEmpty }
        local.save()
    }
    func givePort(_ copy: Workspace) -> Workspace {
        var copy = copy
        copy.port = CopySetup.port(Set((local.workspaces ?? []).compactMap(\.port)))
        return copy
    }
    /// Runs the setup of each copy in turn, then `done`. A failed setup is reported, and the agent still starts.
    func prepare(_ copies: ArraySlice<Workspace>,_ done: @escaping ()->Void) {
        guard let copy = copies.first else {return done()}
        guard let command = local.setups?[copy.source] else {return prepare(copies.dropFirst(),done)}
        let runner = CheckProcess()
        checkProcesses["setup "+copy.path] = runner
        notice = "Setting up \(copy.name)…"
        runner.start(command,in:copy.folder,extra:CopySetup.environment(copy)) { [weak self] status,output,stopped in
            guard let self,!self.quitting else {return}
            self.checkProcesses["setup "+copy.path] = nil
            self.notice = ""
            if status != 0 {
                self.card("Setup \(stopped ? "stopped":"failed") in \(copy.name)","\(command)\n"+String(Tool.plain(output).suffix(1500)),expand:false)
                self.notice = "The setup of \(copy.name) failed. The agent started anyway. See Inbox."
            }
            self.prepare(copies.dropFirst(),done)
        }
    }
}

/// Shown under the switch for separate copies.
struct SetupCommandField: View {
    let store: Store
    @LocalState private var editing = false
    @LocalState private var text = ""
    var body: some View {
        let saved = store.setup(for:store.folder)
        if !store.folder.isEmpty {
            if editing {
                VStack(alignment:.leading,spacing:7) {
                    TextField("Command, such as npm ci",text:$text).textFieldStyle(.plain).font(.system(size:12,design:.monospaced)).padding(.horizontal,9).frame(height:28).surface(8).onSubmit(save)
                    let ideas = CopySetup.suggestions(store.folder)
                    HStack {
                        ForEach(ideas.prefix(2),id:\.self) { idea in Button(idea) {text = idea}.buttonStyle(Press()) }
                        Spacer(minLength:2)
                        Button("Cancel") {editing = false}.buttonStyle(Press())
                        Button("Save",action:save).buttonStyle(Press(primary:true))
                    }
                    Text("Runs in each new copy of this project before the agent starts, with your permissions. QUINDEO_PORT holds a port no other copy uses.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }.padding(9).surface(10)
            } else {
                HStack(spacing:7) {
                    if let saved {
                        Text("Setup").font(.caption).foregroundStyle(muted)
                        Text(verbatim:saved).font(.system(size:11.5,design:.monospaced)).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength:2)
                        Button("Edit") {text = saved;editing = true}.buttonStyle(.plain).font(.caption).foregroundStyle(muted)
                    } else {
                        Button("Set up each copy with a command…") {text = CopySetup.suggestions(store.folder).first ?? "";editing = true}.buttonStyle(.plain).font(.caption).foregroundStyle(muted)
                    }
                }
            }
        }
    }
    private func save() {store.setSetup(text,for:store.folder);editing = false}
}
