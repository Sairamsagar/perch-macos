import SwiftUI

/// Named models with an effort. The first nine have a key: ⌃1 to ⌃9.
enum Presets {
    static let most = 9
    static let keys = Set("123456789".map { KeyEquivalent($0) })

    /// One line without spaces around it.
    static func clean(_ name: String) -> String {
        String(name.split(whereSeparator:\.isWhitespace).joined(separator:" ").prefix(40)).trimmingCharacters(in:.whitespaces)
    }
    /// What is wrong with a name.
    static func problem(_ name: String,_ list: [ModelPreset],except id: UUID? = nil) -> String? {
        let name = clean(name)
        if name.isEmpty {return "Give the preset a name."}
        return list.contains { $0.id != id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame } ? "Another preset has this name.":nil
    }
    static func moved(_ list: [ModelPreset],_ id: UUID,by step: Int) -> [ModelPreset] {
        guard let from = list.firstIndex(where:{ $0.id == id }),list.indices.contains(from+step) else {return list}
        var list = list
        list.insert(list.remove(at:from),at:from+step)
        return list
    }
    /// Only the model and effort change. Extra folders stay.
    static func options(_ preset: ModelPreset,keeping old: ChatOptions) -> ChatOptions {
        var made = old
        made.model = ChatOptions.valid(preset.model);made.effort = ChatOptions.valid(preset.effort)
        return made
    }
    /// `fixed` is a chat that already belongs to one agent.
    static func usable(_ agent: Agent,with current: Agent,fixed: Bool,reachable: Bool) -> Bool {
        ChatOptions.agents.contains(agent) && (agent == current || !fixed && reachable)
    }
    static func about(_ preset: ModelPreset,_ models: [ModelChoice]) -> String {
        [preset.agent.short,preset.model.map { id in models.first { $0.id == id }?.name ?? id } ?? "Usual model",preset.effort.map(ModelList.title) ?? "Usual effort"].joined(separator:" · ")
    }
}

/// Which part of the preset editor is open above the message.
@Observable final class PresetDesk {
    enum Part {case closed,naming,list}
    static let shared = PresetDesk()
    var part = Part.closed
    /// The cursor is in a preset's name, so Command-Return must not send the message.
    var typing = false
    func close() {part = .closed;typing = false}
}

extension Store {
    var presets: [ModelPreset] { local.presets ?? [] }
    /// The agent the message goes to.
    var writingAgent: Agent { screen == .detail ? current?.agent ?? agent:agent }
    private func keep(_ presets: [ModelPreset]) {local.presets = presets.isEmpty ? nil:presets;local.save()}

    /// Returns what went wrong.
    func savePreset(_ name: String) -> String? {
        guard ChatOptions.agents.contains(writingAgent) else {return "\(writingAgent.short) has no models to choose here."}
        guard presets.count < Presets.most else {return "Nine presets are the most. Delete one first."}
        if let problem = Presets.problem(name,presets) {return problem}
        keep(presets+[ModelPreset(name:Presets.clean(name),agent:writingAgent,model:options.model,effort:options.effort)])
        return nil
    }
    func renamePreset(_ id: UUID,_ name: String) -> String? {
        if let problem = Presets.problem(name,presets,except:id) {return problem}
        var list = presets
        guard let index = list.firstIndex(where:{ $0.id == id }) else {return nil}
        if list[index].name != Presets.clean(name) {list[index].name = Presets.clean(name);keep(list)}
        return nil
    }
    func movePreset(_ id: UUID,by step: Int) {keep(Presets.moved(presets,id,by:step))}
    func removePreset(_ id: UUID) {keep(presets.filter { $0.id != id })}

    func canUse(_ preset: ModelPreset) -> Bool {
        let there = machine != nil ? Remote.agents.contains(preset.agent):installed.contains(preset.agent)
        return Presets.usable(preset.agent,with:writingAgent,fixed:screen == .detail || fork != nil || !rivals.isEmpty,reachable:there)
    }
    func use(_ preset: ModelPreset) {
        guard canUse(preset) else {
            notice = screen == .detail || fork != nil ? "“\(preset.name)” is for \(preset.agent.short). This chat runs in \(writingAgent.short).":"“\(preset.name)” can’t be used here."
            return
        }
        if screen != .detail,agent != preset.agent {
            agent = preset.agent
            if !agent.images {attachment = nil}
            notice = ""
        }
        options = Presets.options(preset,keeping:options)
    }
    /// The key of a preset. False when no preset has that number, so the key keeps its usual meaning.
    @discardableResult func usePreset(_ number: Int) -> Bool {
        guard [.composer,.detail].contains(screen),presets.indices.contains(number-1),number <= Presets.most else {return false}
        use(presets[number-1])
        return true
    }
}

/// The part of the model menu with the presets.
struct PresetItems: View {
    let store: Store
    let saving: Bool
    var body: some View {
        let now = store.options, agent = store.writingAgent
        ForEach(Array(store.presets.prefix(Presets.most).enumerated()),id:\.element.id) { index,preset in
            let on = preset.agent == agent && preset.model == now.model && preset.effort == now.effort
            Button((on ? "✓ ":"")+preset.name+(preset.agent == agent ? "":" · "+preset.agent.short)) {store.use(preset)}
                .keyboardShortcut(KeyEquivalent(Character(String(index+1))),modifiers:.control).disabled(!store.canUse(preset))
                .help(Presets.about(preset,store.models[preset.agent] ?? []))
        }
        if saving {Button("Save as a preset…") {PresetDesk.shared.part = .naming}.disabled(store.presets.count >= Presets.most)}
        if !store.presets.isEmpty {Button("Edit presets…") {PresetDesk.shared.part = .list}}
    }
}

/// Keeps the keys working while the menu is closed and the cursor is elsewhere on the page.
struct PresetKeys: View {
    let store: Store
    var body: some View {
        ZStack {
            ForEach(1...Presets.most,id:\.self) { number in
                if number <= store.presets.count {Button("") {store.usePreset(number)}.keyboardShortcut(KeyEquivalent(Character(String(number))),modifiers:.control)}
            }
        }.buttonStyle(.plain).opacity(0).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Names a new preset, or changes the saved ones. It opens above the message.
struct PresetEditor: View {
    let store: Store
    private static let fresh = UUID()
    @LocalState private var name = ""
    @LocalState private var names = [UUID:String]()
    @LocalState private var problem = ""
    @FocusState private var focus: UUID?
    var body: some View {
        let desk = PresetDesk.shared
        if desk.part != .closed {
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Caption(desk.part == .naming ? "New preset":"Presets")
                    Spacer()
                    if desk.part == .list {Glyph("checkmark","Done",action:finish)}
                }
                if desk.part == .naming {naming} else {list}
                if !problem.isEmpty {Text(problem).font(.caption).foregroundStyle(amber)}
            }.padding(9).background(Color.black.opacity(0.22),in:RoundedRectangle(cornerRadius:10))
                .onChange(of:focus) { old,now in
                    desk.typing = now != nil
                    if let old,old != Self.fresh {rename(old)}
                }
                .onChange(of:desk.part) {problem = ""}
                .onChange(of:store.selected) {desk.close()}
                .onChange(of:store.screen) {desk.close()}
                .onDisappear {desk.close()}
        }
    }
    private var naming: some View {
        HStack(spacing:8) {
            field(Binding(get:{name},set:{name = $0}),Self.fresh,"Name, such as Quick fixes",save)
            Text(verbatim:Presets.about(ModelPreset(name:"",agent:store.writingAgent,model:store.options.model,effort:store.options.effort),store.models[store.writingAgent] ?? []))
                .font(.caption).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
            Button("Cancel") {PresetDesk.shared.close()}.buttonStyle(Press())
            Button("Save",action:save).buttonStyle(Press(primary:true)).disabled(Presets.clean(name).isEmpty)
        }.onAppear {name = "";focus = Self.fresh}
    }
    private var list: some View {
        let presets = store.presets
        return ScrollView {
            VStack(spacing:4) {
                ForEach(Array(presets.enumerated()),id:\.element.id) { index,preset in
                    HStack(spacing:6) {
                        Text("⌃\(index+1)").font(.caption).monospacedDigit().foregroundStyle(secondaryInk).frame(width:20,alignment:.leading)
                        field(Binding(get:{names[preset.id] ?? preset.name},set:{names[preset.id] = $0}),preset.id,"Name") {rename(preset.id)}
                        Text(verbatim:Presets.about(preset,store.models[preset.agent] ?? [])).font(.caption).foregroundStyle(muted).lineLimit(1).truncationMode(.middle).frame(maxWidth:.infinity,alignment:.leading)
                        Glyph("chevron.up","Move \(preset.name) up") {store.movePreset(preset.id,by:-1)}.disabled(index == 0)
                        Glyph("chevron.down","Move \(preset.name) down") {store.movePreset(preset.id,by:1)}.disabled(index == presets.count-1)
                        Glyph("trash","Delete \(preset.name)") {
                            store.removePreset(preset.id);names[preset.id] = nil
                            if store.presets.isEmpty {PresetDesk.shared.close()}
                        }
                    }
                }
            }
        }.frame(height:min(116,CGFloat(presets.count)*31)).onAppear {names = [:]}
    }
    private func field(_ text: Binding<String>,_ id: UUID,_ hint: String,_ done: @escaping ()->Void) -> some View {
        TextField(hint,text:text).textFieldStyle(.plain).font(.system(size:12)).focused($focus,equals:id).onSubmit(done)
            .padding(.horizontal,8).frame(minWidth:90,maxWidth:170).frame(height:27).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7)).accessibilityLabel("Preset name")
    }
    private func save() {
        if let message = store.savePreset(name) {problem = message} else {PresetDesk.shared.close()}
    }
    private func rename(_ id: UUID) {
        guard let typed = names[id],store.presets.contains(where:{ $0.id == id }) else {return}
        if let message = store.renamePreset(id,typed) {problem = message} else {problem = "";names[id] = nil}
    }
    private func finish() {
        var wrong = ""
        for id in Array(names.keys) {rename(id);if !problem.isEmpty {wrong = problem}}
        problem = wrong
        if wrong.isEmpty {PresetDesk.shared.close()}
    }
}
