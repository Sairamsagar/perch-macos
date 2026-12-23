import SwiftUI

/// Another sign-in for Claude Code or Codex, kept in its own settings folder. The CLI
/// signs in and keeps its own credentials. Quindeo only names the folder.
struct Account: Codable, Equatable, Identifiable {
    var agent: Agent
    var name: String
    /// Full path. It also identifies the account.
    var folder: String
    var id: String { folder }

    static let agents: [Agent] = [.claude,.codex]
    static func variable(_ agent: Agent) -> String? {
        agent == .claude ? "CLAUDE_CONFIG_DIR":agent == .codex ? "CODEX_HOME":nil
    }
    /// Nothing for the main account, which uses the CLI's normal folder.
    static func environment(_ agent: Agent,_ folder: String?) -> [String:String] {
        guard let folder,let name = variable(agent) else {return [:]}
        return [name:folder]
    }
    /// Typed in Terminal before a command.
    static func prefix(_ agent: Agent,_ folder: String?) -> String {
        environment(agent,folder).map { $0+"="+quoteShell($1)+" " }.joined()
    }

    /// Makes the folder, or takes one that already belongs to this CLI.
    static func make(_ agent: Agent,_ name: String,home: String = home,known: [Account] = []) -> Result<Account,ChangeFailure> {
        func fail(_ text: String) -> Result<Account,ChangeFailure> { .failure(ChangeFailure(message:text)) }
        let name = name.trimmingCharacters(in:.whitespacesAndNewlines)
        let slug = String(name.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0:"-" }).split(separator:"-").joined(separator:"-")
        guard agents.contains(agent),!slug.isEmpty,name.count <= 16 else {return fail("Use a name of up to 16 letters or numbers.")}
        guard !known.contains(where:{ $0.agent == agent && $0.name.lowercased() == name.lowercased() }) else {return fail("You already have an account with this name.")}
        let folder = home+(agent == .claude ? "/.claude-":"/.codex-")+slug
        guard !known.contains(where:{ $0.folder == folder }) else {return fail("Another account already uses this folder.")}
        let kind = try? FileManager.default.attributesOfItem(atPath:folder)[.type] as? FileAttributeType
        guard kind == nil || kind == .typeDirectory else {return fail("Something else is already at \(folder).")}
        do {try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            // One that was already there may be open to other accounts on this Mac.
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:folder)}
        catch {return fail("Quindeo could not make \(folder).")}
        return .success(Account(agent:agent,name:name,folder:folder))
    }

    /// Where the user signs in. The CLI opens the browser and asks its own questions.
    static func signIn(_ agent: Agent,_ folder: String?,binary: String) -> String {
        prefix(agent,folder)+quoteShell(binary)+(agent == .claude ? " auth login":" login")
    }
    /// Asks the CLI, which answers with its exit status. Its text can hold an address, so Quindeo ignores it.
    static func signedIn(_ agent: Agent,_ folder: String?,binary: String) -> Bool? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:binary)
        process.arguments = agent == .claude ? ["auth","status"]:["login","status"]
        process.standardInput = FileHandle.nullDevice;process.standardOutput = FileHandle.nullDevice;process.standardError = FileHandle.nullDevice
        process.environment = Tool.environment.merging(environment(agent,folder)) { _, new in new }
        let done = DispatchSemaphore(value:0)
        process.terminationHandler = { _ in done.signal() }
        guard (try? process.run()) != nil else {return nil}
        guard done.wait(timeout:.now()+20) == .success else {process.terminate();return nil}
        return process.terminationStatus == 0
    }
}

/// One sign-in whose limits Quindeo follows. The key of the main one is the CLI's name.
struct PlanSource: Identifiable, Equatable {
    let agent: Agent
    var account: Account?
    var key: String { agent.cli+(account.map { "@"+$0.folder } ?? "") }
    var id: String { key }
    /// The agent's icon is always beside it, so an account shows only its own name.
    var title: String { account?.name ?? agent.short }
    var fullTitle: String { agent.short+(account.map { " "+$0.name } ?? "") }
}

extension Store {
    var accounts: [Account] { local.accounts ?? [] }
    func accounts(_ agent: Agent) -> [Account] { accounts.filter { $0.agent == agent } }
    func account(_ folder: String?) -> Account? { folder.flatMap { folder in accounts.first { $0.folder == folder } } }

    var planSources: [PlanSource] {
        planAgents.flatMap { agent in [PlanSource(agent:agent)]+accounts(agent).map { PlanSource(agent:agent,account:$0) } }
    }

    /// The account the user chose for a project and its separate copies. Nil is the main one.
    func account(_ agent: Agent,in folder: String) -> Account? {
        account(local.projectAccounts?[agent.cli+"|"+settingsFolder(folder)])
    }
    func use(_ account: Account?,for agent: Agent,in folder: String) {
        guard !folder.isEmpty else {return}
        let key = agent.cli+"|"+settingsFolder(folder)
        var chosen = local.projectAccounts ?? [:]
        chosen[key] = account?.folder
        local.projectAccounts = chosen
        local.save()
    }

    /// Returns what went wrong.
    func addAccount(_ agent: Agent,_ name: String,home: String = home) -> String? {
        switch Account.make(agent,name,home:home,known:accounts) {
        case .failure(let failure): return failure.message
        case .success(let account):
            local.accounts = accounts+[account]
            local.save();followAccounts();checkSignIn(account)
            return nil
        }
    }
    /// Forgets the account. Its folder and sign-in stay where they are.
    func removeAccount(_ account: Account) {
        local.accounts?.removeAll { $0.id == account.id }
        local.projectAccounts = local.projectAccounts?.filter { $0.value != account.folder }
        let key = PlanSource(agent:account.agent,account:account).key
        local.plans?[key] = nil;planErrors[key] = nil;planChecks[key] = nil;signIns[account.id] = nil
        if stripUsage == key {stripUsage = "auto"}
        local.save();followAccounts()
    }
    func checkSignIn(_ account: Account) {
        guard let binary = account.agent.binary else {return}
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let answer = Account.signedIn(account.agent,account.folder,binary:binary)
            DispatchQueue.main.async {
                guard let self,self.accounts.contains(account) else {return}
                self.signIns[account.id] = answer
                if answer == true {self.refreshPlans(olderThan:5)}
            }
        }
    }
}

/// The accounts of one agent, on its page.
struct AccountsView: View {
    let store: Store
    let agent: Agent
    @LocalState private var adding = false
    @LocalState private var name = ""
    @LocalState private var problem = ""
    @LocalState private var removing = ""
    var body: some View {
        let mine = store.accounts(agent)
        VStack(alignment:.leading,spacing:9) {
            HStack {
                VStack(alignment:.leading,spacing:2) {
                    Text("Accounts").font(.system(size:13,weight:.semibold))
                    Text("Keep work and personal sign-ins apart, and choose one for each project").font(.caption).foregroundStyle(muted)
                }
                Spacer(minLength:4)
                if !adding {Button("Add account…") {adding = true;problem = ""}.buttonStyle(Press())}
            }
            if !mine.isEmpty {
                HStack(spacing:8) {
                    AgentIcon(agent:agent,size:15,tile:false)
                    Text(agent.short).fontWeight(.medium)
                    Text("Main, used unless you choose another").font(.caption).foregroundStyle(muted)
                }
            }
            ForEach(mine) { row($0) }
            if adding {
                HStack(spacing:8) {
                    TextField("Name, such as Work",text:$name).textFieldStyle(.plain).padding(.horizontal,10).frame(height:30)
                        .background(Color.black.opacity(0.25),in:RoundedRectangle(cornerRadius:8)).onSubmit(add)
                    Button("Cancel") {adding = false;name = ""}.buttonStyle(Press())
                    Button("Add",action:add).buttonStyle(Press(primary:true)).disabled(name.trimmingCharacters(in:.whitespaces).isEmpty)
                }
                Text(problem.isEmpty ? "The account gets its own settings folder, so your instructions, skills and connectors for \(agent.short) don’t carry over. Use accounts you are allowed to use. Quindeo never switches accounts to get around a limit.":problem)
                    .font(.caption).foregroundStyle(problem.isEmpty ? muted:amber).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading).surface(12)
            .onAppear {for account in mine where store.signIns[account.id] == nil {store.checkSignIn(account)}}
    }
    private func add() {
        if let message = store.addAccount(agent,name) {problem = message} else {adding = false;name = "";problem = ""}
    }
    @ViewBuilder private func row(_ account: Account) -> some View {
        let signedIn = store.signIns[account.id]
        VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                AgentIcon(agent:agent,size:15,tile:false)
                Text(account.name).fontWeight(.medium).lineLimit(1)
                Text(signedIn == nil ? "Checking…":signedIn! ? "Signed in":"Not signed in").font(.caption).foregroundStyle(signedIn == false ? amber:muted)
                Spacer(minLength:4)
                if signedIn == false {Button("Check again") {store.checkSignIn(account)}.buttonStyle(Press())}
                Glyph("folder","Show \(account.folder.replacingOccurrences(of:home,with:"~"))") {NSWorkspace.shared.open(URL(fileURLWithPath:account.folder))}
                Glyph("xmark","Remove this account from Quindeo") {removing = removing == account.id ? "":account.id}
            }
            if signedIn == false,let binary = store.providerPaths[agent] {
                HStack(spacing:8) {
                    Text("Run the sign-in command in Terminal, then check again.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    Button("Copy command") {store.copy(Account.signIn(agent,account.folder,binary:binary))}.buttonStyle(Press(primary:true))
                }
            }
            if removing == account.id {
                HStack(spacing:8) {
                    Text("Quindeo forgets this account and its projects use the main one. The folder and its sign-in stay on your Mac.").font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:4)
                    Button("Remove") {store.removeAccount(account);removing = ""}.buttonStyle(Press())
                }
            }
        }
    }
}

/// Which account a new chat in this folder uses. Hidden until there is a choice.
struct AccountMenu: View {
    let store: Store
    let agent: Agent
    let folder: String
    var body: some View {
        let others = store.accounts(agent)
        if !others.isEmpty && !folder.isEmpty {
            let chosen = store.account(agent,in:folder)
            HStack(spacing:7) {
                Caption("Account")
                Spacer()
                Menu {
                    Button(agent.short+", main account") {store.use(nil,for:agent,in:folder)}
                    ForEach(others) { account in Button(account.name) {store.use(account,for:agent,in:folder)} }
                } label: {
                    HStack(spacing:6) {
                        Text((chosen?.name ?? agent.short+", main account").shortened(32)).fontWeight(.semibold).lineLimit(1)
                        Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                    }.contentShape(Rectangle())
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Quindeo remembers this for the project")
            }
        }
    }
}
