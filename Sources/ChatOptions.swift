import SwiftUI

/// What a chat runs with, beside its folder and message. Its follow-ups keep it.
struct ChatOptions: Codable, Equatable {
    /// Nil leaves the choice to the CLI's own settings.
    var model: String?
    var effort: String?
    /// More folders the agent may change.
    var also: [String]?
    /// Only for one message. It never stays with a session.
    var plan: Bool?

    /// The agents whose CLI takes these when Quindeo starts it.
    static let agents: [Agent] = [.claude,.codex]
    /// These end up in a command, on this Mac or another one.
    static func valid(_ value: String?) -> String? {
        value.flatMap { $0.range(of:"^[A-Za-z0-9][A-Za-z0-9._:/\\[\\]-]{0,119}$",options:.regularExpression) != nil ? $0:nil }
    }
}

struct ModelChoice: Equatable, Identifiable {
    let id: String
    let name: String
    var note = ""
    var efforts = [String]()
    /// The one the CLI uses when nothing is chosen.
    var standard = false
}

/// Asks a CLI which models this account can use. It starts no turn.
enum ModelList {
    static func arguments(_ agent: Agent) -> [String] {
        PlanReader.arguments(agent)
    }
    static func messages(_ agent: Agent) -> [JSON] {
        agent == .claude ? [["type":"control_request","request_id":"2","request":["subtype":"initialize"] as JSON]]:
            [["id":1,"method":"initialize","params":["clientInfo":["name":"quindeo","title":"Quindeo","version":appVersion]] as JSON],["method":"initialized"],["id":2,"method":"model/list","params":JSON()]]
    }
    static func parse(_ agent: Agent,_ answer: JSON) -> [ModelChoice] {
        if agent == .claude {
            return answer.obj("response").rows("models").compactMap { row in
                guard let id = ChatOptions.valid(row.str("value")) else {return nil}
                return ModelChoice(id:id,name:row.str("displayName").isEmpty ? id:row.str("displayName"),note:row.str("description"),efforts:row["supportedEffortLevels"] as? [String] ?? [],standard:id == "default")
            }
        }
        return answer.obj("result").rows("data").compactMap { row in
            guard let id = ChatOptions.valid(row.str("model")),row["hidden"] as? Bool != true else {return nil}
            return ModelChoice(id:id,name:row.str("displayName").isEmpty ? id:row.str("displayName"),note:row.str("description"),
                               efforts:row.rows("supportedReasoningEfforts").map { $0.str("reasoningEffort") },standard:row["isDefault"] as? Bool == true)
        }
    }
    static func read(_ agent: Agent,binary: String,account: String?) -> [ModelChoice] {
        guard case .success(let answer) = PlanReader.exchange(agent,binary:binary,account:account,messages:messages(agent),seconds:25) else {return []}
        return parse(agent,answer)
    }
    static func title(_ effort: String) -> String { effort == "xhigh" ? "Extra high":effort.prefix(1).uppercased()+effort.dropFirst() }
}

extension Store {
    /// What the next message uses: the open session's own choices, or the ones used last with this agent.
    var options: ChatOptions {
        get {screen == .detail ? options(for:selected):local.defaults?[agent.cli] ?? ChatOptions()}
        set {
            if screen == .detail {setOptions(newValue,for:selected)}
            else {let key = agent.cli;local.defaults = (local.defaults ?? [:]).merging([key:newValue]) { $1 }}
            local.save()
        }
    }
    func options(for id: String) -> ChatOptions { local.options?[id] ?? ChatOptions() }
    func setOptions(_ options: ChatOptions,for id: String) {
        var all = local.options ?? [:], options = options
        options.plan = nil
        all[id] = options == ChatOptions() ? nil:options
        local.options = all.isEmpty ? nil:all
    }
    /// The options a new chat with this agent starts with.
    func usualOptions(_ agent: Agent) -> ChatOptions? { ChatOptions.agents.contains(agent) ? local.defaults?[agent.cli]:nil }
    /// The options of a follow-up: the session's own, and the plan switch.
    func nextOptions(_ session: Session) -> ChatOptions {
        var made = options(for:session.id)
        if planFirst && ChatOptions.agents.contains(session.agent) {made.plan = true}
        return made
    }

    func loadModels(_ agent: Agent) {
        guard ChatOptions.agents.contains(agent),models[agent] == nil,!loadingModels.contains(agent),let binary = providerPaths[agent] else {return}
        loadingModels.insert(agent)
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let found = ModelList.read(agent,binary:binary,account:nil)
            DispatchQueue.main.async {
                self?.loadingModels.remove(agent)
                if !found.isEmpty {self?.models[agent] = found}
            }
        }
    }
}

/// The model and effort for the next message, beside the Send button.
struct ModelMenu: View {
    let store: Store
    let agent: Agent
    private func menu<Content: View>(_ title: String,_ help: String,@ViewBuilder _ content: ()->Content) -> some View {
        Menu(content:content) {
            HStack(spacing:4) {
                Text(title).lineLimit(1).frame(minWidth:title.count > 9 ? 40:nil,alignment:.leading)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:8)).foregroundStyle(muted)
            }.font(.system(size:11.5,weight:.medium)).padding(.horizontal,8).frame(height:26).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize(horizontal:false,vertical:true).help(help).accessibilityLabel(help)
    }
    var body: some View {
        if ChatOptions.agents.contains(agent) {
            let options = store.options, list = store.models[agent] ?? []
            let chosen = list.first { $0.id == options.model }
            let efforts = (chosen ?? list.first(where:\.standard))?.efforts ?? []
            menu(chosen?.name ?? options.model ?? "Usual model","Model") {
                Button((options.model == nil ? "✓ ":"")+"The CLI’s own setting") {store.options.model = nil}
                Divider()
                if list.isEmpty {Text(store.loadingModels.contains(agent) ? "Asking \(agent.short)…":"\(agent.short) didn’t list its models")}
                ForEach(list.filter { $0.id != "default" }) { model in
                    Button((options.model == model.id ? "✓ ":"")+model.name) {
                        store.options.model = model.id
                        if let effort = store.options.effort,!model.efforts.contains(effort) {store.options.effort = nil}
                    }.help(model.note)
                }
                Divider()
                PresetItems(store:store,saving:true)
            }.onAppear {store.loadModels(agent)}.onChange(of:agent) { _, agent in store.loadModels(agent) }
            if !efforts.isEmpty || options.effort != nil {
                menu(options.effort.map(ModelList.title) ?? "Usual effort","How long the model thinks. More uses more of your plan") {
                    Button((options.effort == nil ? "✓ ":"")+"The CLI’s own setting") {store.options.effort = nil}
                    Divider()
                    ForEach(efforts,id:\.self) { effort in Button((options.effort == effort ? "✓ ":"")+ModelList.title(effort)) {store.options.effort = effort} }
                }.fixedSize()
            }
        } else if store.screen == .composer,!store.presets.isEmpty {
            // Choosing one switches to an agent that has models.
            menu("Presets","Saved models") {PresetItems(store:store,saving:false)}
        }
    }
}
