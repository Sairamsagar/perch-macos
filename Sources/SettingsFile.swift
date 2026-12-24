import SwiftUI
import UniformTypeIdentifiers

/// The user's preferences as a file, for a new Mac or a reset. It never holds anything that gives permission or runs by itself:
/// no trusted folders, always-allow rules, accounts, computers, checks, setup commands, jobs or automatic continuing.
struct SettingsFile: Codable, Equatable {
    var quindeo: Int? = 1
    /// What the app wrote here when it was called Perch.
    var perch: Int?
    var peek: Bool?
    var hoverDelay: Double?
    var trackPlans: Bool?
    var topAgents: Bool?
    var stripUsage: String?
    var usageLayout: String?
    var limitAlerts: Bool?
    var alertLevels: [Double]?
    var expandWhenFinished: Bool?
    var completionDuration: Int?
    var sounds: [String:String]?
    var quietWhenLooking: Bool?
    var companion: Bool?
    var bird: Int?
    var separateCopies: Bool?
    var keepAwake: Bool?
    var taskLimit: Int?
    var models: [String:ChatOptions]?
    var messages: [SavedPrompt]?
    var spaces: [Space]?
    var readingSize: Double?
    var rawReplies: Bool?
    var expandSteps: Bool?
    var expandDiffs: Bool?
    var followReplies: Bool?
    var returnSends: Bool?
    var checkSpelling: Bool?
    var expandForApprovals: Bool?
    var expandForQuestions: Bool?
    var hoverOpens: Bool?
    var menuBarIcon: Bool?
    var archiveDays: Int?
    var branchPrefix: String?
    var presets: [ModelPreset]?

    static func read(_ data: Data) -> SettingsFile? {
        guard data.count < 2_000_000,let file = try? JSONDecoder().decode(Self.self,from:data),(file.quindeo ?? file.perch) == 1 else {return nil}
        return file
    }
    var data: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data()
    }
}

extension Store {
    var settingsFile: SettingsFile {
        SettingsFile(peek:peekEnabled,hoverDelay:hoverDelay,trackPlans:trackPlans,topAgents:showTopAgents,stripUsage:stripUsage,usageLayout:usageDesign.rawValue,
            limitAlerts:limitAlerts,alertLevels:alertLevels,expandWhenFinished:alerts,completionDuration:completionDuration.rawValue,
            sounds:Dictionary(uniqueKeysWithValues:sounds.map { ($0.key.rawValue,$0.value) }),
            quietWhenLooking:quietWhenLooking,companion:useCompanion,bird:bird,separateCopies:separate,keepAwake:keepAwake,taskLimit:taskLimit,
            models:local.defaults?.mapValues { ChatOptions(model:$0.model,effort:$0.effort) },messages:local.prompts,spaces:local.spaces,
            readingSize:readingSize,rawReplies:rawReplies,expandSteps:expandSteps,expandDiffs:expandDiffs,followReplies:followReplies,returnSends:returnSends,checkSpelling:checkSpelling,
            expandForApprovals:expandForApprovals,expandForQuestions:expandForQuestions,hoverOpens:hoverOpens,menuBarIcon:menuBarIcon,archiveDays:archiveDays,branchPrefix:branchPrefix,presets:local.presets)
    }
    /// Applies what is valid. With `replace`, saved messages and spaces become exactly those in the file.
    func apply(_ file: SettingsFile,replace: Bool = false) {
        if let value = file.peek {peekEnabled = value}
        if let value = file.hoverDelay {hoverDelay = value}
        if let value = file.trackPlans {trackPlans = value}
        if let value = file.topAgents {showTopAgents = value}
        if let value = file.stripUsage,value.count < 200 {stripUsage = value}
        if let value = file.usageLayout.flatMap(UsageDesign.init) {usageDesign = value}
        if let value = file.limitAlerts {limitAlerts = value}
        if let value = file.alertLevels,!value.isEmpty,value.count <= 8,value.allSatisfy({ (1...100).contains($0) }) {alertLevels = Set(value).sorted()}
        if let value = file.expandWhenFinished {alerts = value}
        if let value = file.completionDuration.flatMap(CompletionDuration.init(rawValue:)) {completionDuration = value}
        if let value = file.sounds {
            sounds = value.reduce(into:[:]) { made,entry in if let kind = AlertKind(rawValue:entry.key),AlertKind.names.contains(entry.value) {made[kind] = entry.value} }
        }
        if let value = file.quietWhenLooking {quietWhenLooking = value}
        if let value = file.companion {useCompanion = value}
        if let value = file.bird,sprites.indices.contains(value) {bird = value}
        if let value = file.separateCopies {separate = value}
        if let value = file.keepAwake {keepAwake = value}
        if let value = file.taskLimit,Self.taskSlots.contains(value) {taskLimit = value}
        if let value = file.rawReplies {rawReplies = value}
        if let value = file.expandSteps {expandSteps = value}
        if let value = file.expandDiffs {expandDiffs = value}
        if let value = file.followReplies {followReplies = value}
        if let value = file.returnSends {returnSends = value}
        if let value = file.checkSpelling {checkSpelling = value}
        if let value = file.expandForApprovals {expandForApprovals = value}
        if let value = file.expandForQuestions {expandForQuestions = value}
        if let value = file.hoverOpens {hoverOpens = value}
        if let value = file.menuBarIcon {menuBarIcon = value}
        if let value = file.readingSize {readingSize = Reading.size(value)}
        if let value = file.archiveDays,(0...3650).contains(value) {archiveDays = value}
        if let value = file.branchPrefix.flatMap(BranchPrefix.valid) {branchPrefix = value}
        if let value = file.presets {
            let clean = value.prefix(9).filter { !$0.name.isEmpty }.map { ModelPreset(name:String($0.name.prefix(40)),agent:$0.agent,model:$0.model.flatMap(ChatOptions.valid),effort:$0.effort.flatMap(ChatOptions.valid)) }
            let have = Set((local.presets ?? []).map(\.name))
            local.presets = replace ? clean:Array(((local.presets ?? [])+clean.filter { !have.contains($0.name) }).prefix(9))
        } else if replace {local.presets = nil}
        if let value = file.models {
            var kept = replace ? [:]:local.defaults ?? [:]
            for agent in ChatOptions.agents {
                guard let one = value[agent.cli] else {continue}
                kept[agent.cli] = ChatOptions(model:one.model.flatMap(ChatOptions.valid),effort:one.effort.flatMap(ChatOptions.valid))
            }
            local.defaults = kept
        }
        if let value = file.messages {
            let clean = value.prefix(500).filter { !$0.text.isEmpty && $0.text.count < 50_000 }.map { SavedPrompt(id:replace ? $0.id:UUID(),name:String($0.name.prefix(60)),text:$0.text) }
            let have = Set((local.prompts ?? []).map(\.text))
            local.prompts = replace ? clean:(local.prompts ?? [])+clean.filter { !have.contains($0.text) }
        } else if replace {local.prompts = nil}
        if let value = file.spaces {
            let have = Set((local.spaces ?? []).map(\.name))
            local.spaces = replace ? value:(local.spaces ?? [])+value.prefix(100).filter { !$0.name.isEmpty && !have.contains($0.name) }.map { Space(name:String($0.name.prefix(60)),folders:$0.folders.filter { $0.hasPrefix("/") }) }
        } else if replace {local.spaces = nil}
        local.save()
    }
}

struct BackupSetting: View {
    let store: Store
    @LocalState private var before: SettingsFile?
    @LocalState private var message = ""
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:7) {
                Text("Settings file")
                Spacer()
                if let before {Button("Undo") {store.apply(before,replace:true);self.before = nil;message = "Your earlier settings are back."}.buttonStyle(Press())}
                Button("Load…",action:load).buttonStyle(Press())
                Button("Save…",action:save).buttonStyle(Press())
            }
            Text(message.isEmpty ? "Your choices here, saved messages and spaces. Trusted folders, always-allow rules, accounts and commands are left out, so a file can’t give anything permission.":message)
                .font(.caption).foregroundStyle(message.isEmpty ? muted:mint).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func panel(_ panel: NSSavePanel) -> URL? {
        store.choosing = true
        defer {store.choosing = false;store.show(true)}
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps:true)
        return panel.runModal() == .OK ? panel.url:nil
    }
    private func save() {
        let chooser = NSSavePanel()
        chooser.nameFieldStringValue = "Quindeo settings.json"
        guard let url = panel(chooser) else {return}
        do {try store.settingsFile.data.write(to:url,options:.atomic);message = "Saved."} catch {message = "Couldn’t save it there."}
    }
    private func load() {
        guard let url = panel(NSOpenPanel()) else {return}
        guard let size = (try? url.resourceValues(forKeys:[.fileSizeKey]))?.fileSize,size < 2_000_000,let file = (try? Data(contentsOf:url)).flatMap(SettingsFile.read) else {message = "That isn’t a Quindeo settings file.";return}
        before = store.settingsFile
        store.apply(file)
        message = "Loaded."
    }
}
