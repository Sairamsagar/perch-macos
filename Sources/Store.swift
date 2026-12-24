import SwiftUI
import UniformTypeIdentifiers

struct Listener: Identifiable {
    var pid: String
    var name: String
    var port: Int
    var id: String { pid+"-"+String(port) }
    static func scan() -> [Listener] {
        let proc = Process(), pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath:"/usr/sbin/lsof")
        proc.arguments = ["-nP","-iTCP","-sTCP:LISTEN","-Fpcn"]
        proc.standardOutput = pipe; proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return [] }
        let text = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        var seen = [String:Listener](), pid = "", name = ""
        for line in text.components(separatedBy:"\n") {
            switch line.first {
            case "p": pid = String(line.dropFirst())
            case "c": name = String(line.dropFirst())
            case "n":
                let parts = line.dropFirst().split(separator:":")
                if let last = parts.last,let port = Int(last),line.hasPrefix("n*:") || line.hasPrefix("n127.0.0.1:") || line.hasPrefix("n[::1]:") {
                    let item = Listener(pid:pid,name:name,port:port)
                    seen[item.id] = item
                }
            default: break
            }
        }
        return seen.values.sorted { $0.port < $1.port }
    }
}
enum Page: String, CaseIterable {
    case next = "Next", sessions = "Sessions", providers = "Providers", inbox = "Inbox", chats = "Tasks", usage = "Usage", ports = "Servers", simulator = "Simulator", compare = "Compare"
}
enum Screen { case home, settings, composer, detail, approval, provider, changes, setup, contest, recap }

@Observable final class Store {
    var local = LocalStateFile.read()
    // Unsaved follow-up edits survive switching views, but never go to disk.
    var queueDrafts = [UUID:String]()
    var external = [String:Session]()
    let servers = Servers()
    let sim = Simulator()
    var page = Page.next {
        willSet { if page != newValue {resignEditor()} }
    }
    private func resignEditor() {
        if let window = NSApp?.keyWindow,window.firstResponder is NSTextView,!(window is PopOutWindow) {
            window.makeFirstResponder(nil)
        }
    }
    private static func discover() -> [Agent:String] {
        Dictionary(uniqueKeysWithValues:Agent.allCases.compactMap { a in a.binary.map { (a,$0) } })
    }
    #if QUINDEO_PREVIEW
    var sampleSteps: [TimelineStep]?
    var providerPaths = Store.discover()
    #else
    private(set) var providerPaths = Store.discover()
    #endif
    var installed:Dictionary<Agent,String>.Keys {providerPaths.keys}
    var focusedAgent:Agent?
    var providerFilter:Agent?
    var tagFilter: String?
    var activityRange = ActivityRange.all
    var query = ""
    var peekEnabled = !UserDefaults.standard.bool(forKey:"disablePeek") {
        didSet {UserDefaults.standard.set(!peekEnabled,forKey:"disablePeek")}
    }
    static let shortestHover = 0.1, longestHover = 3600.0
    /// Seconds the pointer must rest on the strip before the preview opens.
    var hoverDelay = Store.hover(UserDefaults.standard.object(forKey:"hoverDelay") as? Double ?? 0.5) {
        didSet {
            let value = Store.hover(hoverDelay)
            if value != hoverDelay {hoverDelay = value}
            UserDefaults.standard.set(value,forKey:"hoverDelay")
        }
    }
    static func hover(_ seconds:Double)->Double {
        seconds.isFinite ? min(longestHover,max(shortestHover,(seconds*100).rounded()/100)):0.5
    }
    /// Accepts "0.5", "0,5" and "2 s". Anything else is not a delay yet.
    static func hover(typed text:String)->Double? {
        let digits = text.trimmingCharacters(in:CharacterSet(charactersIn:"s").union(.whitespaces)).replacingOccurrences(of:",",with:".")
        guard let value = Double(digits),value.isFinite,(shortestHover...longestHover).contains(value) else {return nil}
        return hover(value)
    }
    var trackPlans = !UserDefaults.standard.bool(forKey:"pausePlanChecks") {
        didSet {
            guard trackPlans != oldValue else {return}
            UserDefaults.standard.set(!trackPlans,forKey:"pausePlanChecks")
            configurePlanChecks()
        }
    }
    /// Keyed by `PlanSource.key`.
    var checkingPlans = Set<String>()
    var planErrors = [String:String]()
    @ObservationIgnored var planChecks = [String:Date]()
    let phone = Phone()
    // Other computers, by host.
    var machineStates = [String:MachineState]()
    var remoteSessions = [String:[Session]]()
    @ObservationIgnored var mirrors = [String:Remote.Mirror]()
    @ObservationIgnored var remoteReads = [String:Date]()
    @ObservationIgnored var readingRemote = Set<String>()
    @ObservationIgnored var remoteTimer: Timer?
    @ObservationIgnored let remoteQueue = DispatchQueue(label:"quindeo.remote",qos:.utility)
    /// Where the composer starts a chat. Nil is this Mac.
    var machine: String?
    var remoteFolder = "~/"
    /// Whether a session's agent can be asked to go on.
    func reachable(_ agent: Agent,_ host: String?) -> Bool {
        host.map { host in machines.contains { $0.host == host } } ?? installed.contains(agent)
    }
    /// Whether each second account is signed in, by its folder. Missing while asking.
    var signIns = [String:Bool]()
    @ObservationIgnored var planTimer: Timer?
    @ObservationIgnored var limitTimer: Timer?
    /// The agents used most lately, for the strip.
    var topAgents = [Agent]()
    @ObservationIgnored var tracedUse = [(Agent,Date)]()
    @ObservationIgnored var tracedAt = Date.distantPast
    var showTopAgents = !UserDefaults.standard.bool(forKey:"hideTopAgents") {
        didSet {
            guard showTopAgents != oldValue else {return}
            UserDefaults.standard.set(!showTopAgents,forKey:"hideTopAgents")
            displaysChanged()
        }
    }
    /// "auto", "off" or the command name of one agent.
    var stripUsage = UserDefaults.standard.string(forKey:"stripUsage") ?? "auto" {
        didSet {
            guard stripUsage != oldValue else {return}
            UserDefaults.standard.set(stripUsage,forKey:"stripUsage")
            displaysChanged()
        }
    }
    var limitAlerts = !UserDefaults.standard.bool(forKey:"muteLimits") {
        didSet {
            UserDefaults.standard.set(!limitAlerts,forKey:"muteLimits")
            if limitAlerts {checkLimits()} else {limitTimer?.invalidate();limitTimer = nil}
        }
    }
    var alertLevels = UserDefaults.standard.array(forKey:"limitLevels") as? [Double] ?? LimitWatch.defaults {
        didSet {UserDefaults.standard.set(alertLevels,forKey:"limitLevels")}
    }
    var autoContinue = UserDefaults.standard.bool(forKey:"autoContinue") {
        didSet {
            UserDefaults.standard.set(autoContinue,forKey:"autoContinue")
            if autoContinue {continueStopped()}
        }
    }
    var banner: Banner?
    @ObservationIgnored var flash: ()->Void = {}
    /// How the Usage page and the strip draw limits.
    var usageDesign = UserDefaults.standard.string(forKey:"usageDesign").flatMap { UsageDesign(rawValue:$0) } ?? .pace {
        didSet {UserDefaults.standard.set(usageDesign.rawValue,forKey:"usageDesign")}
    }
    var askingReset = false
    /// The project whose agent setup is open. Nil means every project.
    var setupFolder: String?
    #if QUINDEO_TEST
    var setupHome = NSTemporaryDirectory()+"quindeo-setup-"+UUID().uuidString
    #else
    let setupHome = AgentSetup.userHome
    #endif
    var redeeming = false
    var redeemMessage = ""
    var jumping = false
    var changeComments = [String:[ChangeComment]]()
    /// The parts of each session's changes the user already agreed to.
    var keptBlocks = [String:Set<String>]()
    var changesTab = ChangesTab.uncommitted
    var restorePoints = RestorePoints.enabled {didSet {RestorePoints.enabled = restorePoints}}
    /// New chats work in a copy of the project.
    var separate = UserDefaults.standard.bool(forKey:"separateChats") {
        didSet {if !separate {copyBranch = nil};UserDefaults.standard.set(separate,forKey:"separateChats")}
    }
    var copyBranch: CopyBranch?
    var workspaceName = ""
    var preparing = false
    var checkRuns = [String:CheckRun]()
    @ObservationIgnored var checkProcesses = [String:CheckProcess]()
    @ObservationIgnored var checksSent = [String:Int]()
    @ObservationIgnored var livePoints = [String:RestorePoint]()
    @ObservationIgnored var pullTimer: Timer?
    var pickingIssue = false
    var chosenIssue: Issue?
    /// The new chat takes over from this agent, in the same folder.
    var continuing: Agent?
    var reviews = [String:ReviewStatus]()
    @ObservationIgnored var reviewRuns = [String:Run]()
    @ObservationIgnored var planSamples = PlanLog.read()
    var usageRows = [UsageRow]()
    @ObservationIgnored var subagentCosts = [String:Cost]()
    var usageLoaded: Date?
    @ObservationIgnored var usageWanted = false
    /// Waits for the user to trust a folder.
    var trustAsk: TrustAsk?
    var loadingUsage = false
    /// The Usage page shows tokens and budgets instead of limits.
    var usageDetails = false
    var tasksTab = TasksTab.board
    /// The waiting task open in New chat.
    var editingTask: UUID?
    var startingTasks = Set<UUID>()
    @ObservationIgnored var taskTimer: Timer?
    var taskLimit = min(taskSlots.upperBound,max(taskSlots.lowerBound,UserDefaults.standard.object(forKey:"taskLimit") as? Int ?? 2)) {
        didSet {UserDefaults.standard.set(taskLimit,forKey:"taskLimit")}
    }
    var tasksPaused = UserDefaults.standard.bool(forKey:"tasksPaused") {
        didSet {UserDefaults.standard.set(tasksPaused,forKey:"tasksPaused")}
    }
    /// Set while a new chat is being saved as a recurring job.
    var jobDraft: Job?
    @ObservationIgnored var jobRuns = [UUID:UUID]()
    @ObservationIgnored var jobTimer: Timer?
    /// Stops the Mac from sleeping by itself while agents work.
    var keepAwake = UserDefaults.standard.bool(forKey:"keepAwake") {
        didSet {UserDefaults.standard.set(keepAwake,forKey:"keepAwake");updateAwake()}
    }
    @ObservationIgnored let awake = Awake()
    // Requests 66 to 100. Settings first, then what lasts only while Quindeo runs.
    /// Points for replies and messages. The rest of the panel keeps its size.
    var readingSize = Reading.size(UserDefaults.standard.object(forKey:"readingSize") as? Double ?? Reading.standard) {
        didSet {UserDefaults.standard.set(readingSize,forKey:"readingSize")}
    }
    /// Replies as the agent wrote them, with every Markdown sign.
    var rawReplies = UserDefaults.standard.bool(forKey:"rawReplies") {
        didSet {UserDefaults.standard.set(rawReplies,forKey:"rawReplies")}
    }
    /// Every step in Activity starts open.
    var expandSteps = UserDefaults.standard.bool(forKey:"expandSteps") {
        didSet {UserDefaults.standard.set(expandSteps,forKey:"expandSteps")}
    }
    /// Every file in Changes starts open.
    var expandDiffs = UserDefaults.standard.bool(forKey:"expandDiffs") {
        didSet {UserDefaults.standard.set(expandDiffs,forKey:"expandDiffs")}
    }
    /// Conversation and Activity scroll to what is new.
    var followReplies = !UserDefaults.standard.bool(forKey:"stayPut") {
        didSet {UserDefaults.standard.set(!followReplies,forKey:"stayPut")}
    }
    /// Return sends, and Shift-Return starts a line. Off means Command-Return sends.
    var returnSends = UserDefaults.standard.bool(forKey:"returnSends") {
        didSet {UserDefaults.standard.set(returnSends,forKey:"returnSends")}
    }
    /// Red lines under misspelled words while writing.
    var checkSpelling = UserDefaults.standard.bool(forKey:"checkSpelling") {
        didSet {UserDefaults.standard.set(checkSpelling,forKey:"checkSpelling")}
    }
    /// An approval opens the panel by itself.
    var expandForApprovals = !UserDefaults.standard.bool(forKey:"quietApprovals") {
        didSet {UserDefaults.standard.set(!expandForApprovals,forKey:"quietApprovals")}
    }
    /// A question from an agent opens the panel by itself.
    var expandForQuestions = !UserDefaults.standard.bool(forKey:"quietQuestions") {
        didSet {UserDefaults.standard.set(!expandForQuestions,forKey:"quietQuestions")}
    }
    /// Resting on the strip opens the whole panel instead of the preview.
    var hoverOpens = UserDefaults.standard.bool(forKey:"hoverOpens") {
        didSet {UserDefaults.standard.set(hoverOpens,forKey:"hoverOpens")}
    }
    /// An icon in the menu bar opens Quindeo too.
    var menuBarIcon = UserDefaults.standard.bool(forKey:"menuBarIcon") {
        didSet {UserDefaults.standard.set(menuBarIcon,forKey:"menuBarIcon");displaysChanged()}
    }
    /// Days without activity before a session moves to the archive. Zero never does.
    var archiveDays = max(0,UserDefaults.standard.integer(forKey:"archiveDays")) {
        didSet {UserDefaults.standard.set(archiveDays,forKey:"archiveDays")}
    }
    /// What a new separate copy's branch starts with.
    var branchPrefix = UserDefaults.standard.string(forKey:"branchPrefix") ?? BranchPrefix.standard {
        didSet {UserDefaults.standard.set(branchPrefix,forKey:"branchPrefix")}
    }
    /// The app that opens a resume command. Empty copies it instead.
    var resumeTerminal = UserDefaults.standard.string(forKey:"resumeTerminal") ?? "" {
        didSet {UserDefaults.standard.set(resumeTerminal,forKey:"resumeTerminal")}
    }
    var showArchived = false
    /// Notes on parts of a reply, by session, until they are added to a message.
    var replyNotes = [String:[ReplyNote]]()
    var useCompanion = UserDefaults.standard.bool(forKey:"useCompanion") {
        didSet {UserDefaults.standard.set(useCompanion,forKey:"useCompanion")}
    }
    var displayPreferences = DisplayPreferences.read() {
        didSet {
            guard displayPreferences != oldValue else {return}
            displayPreferences.save()
            displaysChanged()
        }
    }
    var displays = [ConnectedDisplay]()
    @ObservationIgnored var displaysChanged: ()->Void = {}
    var hasActivity: Bool { !requests.isEmpty || busy > 0 }
    private var discoveryID = 0
    func refreshProviders() {
        discoveryID += 1
        let found = Store.discover()
        if providerPaths != found {providerPaths = found;rankAgents();displaysChanged()}
    }
    func detectChanges() {
        discoveryID += 1
        let id = discoveryID
        DispatchQueue.global(qos:.utility).async { [weak self] in
            let found = Store.discover()
            DispatchQueue.main.async { [weak self] in
                guard let self,self.discoveryID == id,self.providerPaths != found else {return}
                self.providerPaths = found
                self.rankAgents()
                self.displaysChanged()
            }
        }
    }
    func navigate(_ target:Page) {
        if screen != .home {goHome()}
        if providerFilter != nil {providerFilter = nil}
        tagFilter = nil
        if activityRange != .all {activityRange = .all}
        if showArchived {showArchived = false}
        if !query.isEmpty {query = ""}
        if projectFilter != nil {projectFilter = nil}
        if !notice.isEmpty {notice = ""}
        page = target
        if target == .ports {scan()}
        if target == .providers {detectChanges()}
        if target == .sessions && monitoring {refreshRemotes(olderThan:20)}
        if target == .usage && monitoring {refreshPlans(olderThan:60)}
    }
    func choose(_ a:Agent) {
        goHome();focusedAgent = a;screen = .provider
    }
    var screen = Screen.home {
        willSet { if screen != newValue {resignEditor()} }
    }
    var sessions = [Session]() {
        didSet {
            if !selected.isEmpty,let current {changeDraft(to:ReplyDraft.Key(current))}
        }
    }
    var requests = [Request]()
    var listeners = [Listener]()
    var selected = "" {
        didSet {
            guard selected != oldValue else {return}
            if !oldValue.isEmpty {detailTab = .latest}
            changeDraft(to:current.map(ReplyDraft.Key.init))
        }
    }
    var detailTab = DetailTab.latest
    /// Agents that get the same new task. Empty for a normal chat.
    var rivals = [Agent]()
    var contestID: UUID?
    var folder = "" {didSet {if folder != oldValue {copyBranch = nil}}}
    var agent = Agent.codex
    @ObservationIgnored var draftWrite: DispatchWorkItem?
    var draftOwner: ReplyDraft.Key?
    var draft = "" {didSet {if draft != oldValue {draftChanged()}}}
    var attachment: URL? {didSet {if attachment != oldValue {draftChanged()}}}
    var pinned = false
    var notice = ""
    var scanning = true
    var ready = false
    var shortcut = false
    var reading = true
    var before: NSImage?
    var after: NSImage?
    var bird = UserDefaults.standard.integer(forKey:"bird") { didSet { UserDefaults.standard.set(bird,forKey:"bird") } }
    var alerts = !UserDefaults.standard.bool(forKey:"muted") { didSet { UserDefaults.standard.set(!alerts,forKey:"muted") } }
    var completionDuration = CompletionDuration(rawValue: UserDefaults.standard.object(forKey:"completionDuration") as? Int ?? 7) ?? .seven {
        didSet { UserDefaults.standard.set(completionDuration.rawValue,forKey:"completionDuration") }
    }
    var watch = !UserDefaults.standard.bool(forKey:"hideHistory") {
        didSet {
            guard watch != oldValue else { return }
            UserDefaults.standard.set(!watch,forKey:"hideHistory")
            if monitoring { configureHistory() }
        }
    }
    var sounds = AlertKind.saved() {
        didSet { UserDefaults.standard.set(sounds.reduce(into:[String:String]()) { $0[$1.key.rawValue] = $1.value },forKey:"alertSounds") }
    }
    var quietWhenLooking = !UserDefaults.standard.bool(forKey:"soundWhenLooking") {
        didSet { UserDefaults.standard.set(!quietWhenLooking,forKey:"soundWhenLooking") }
    }
    #if QUINDEO_TEST
    @ObservationIgnored var played = [AlertKind]()
    #endif
    @ObservationIgnored var panelOpen: ()->Bool = {false}
    @ObservationIgnored var frontApp: ()->String? = {NSWorkspace.shared.frontmostApplication?.bundleIdentifier}
    let speaker = Speaker()
    var sessionsTab = SessionsTab.sessions
    var projectFilter: String?
    var spaceID = UserDefaults.standard.string(forKey:"space").flatMap(UUID.init) {
        didSet {UserDefaults.standard.set(spaceID?.uuidString,forKey:"space")}
    }
    /// Completions for the word being typed.
    var suggested = [Suggestion]()
    /// A message that came from a link, until the user leaves the page.
    var linked: String?
    /// More folders for the new chat.
    var also = [String]()
    /// The next message only asks for a plan.
    var planFirst = false
    /// The new chat goes on from an earlier one.
    var fork: Fork?
    /// The folder shown in Changes, for a session with several.
    var changesFolder: String?
    /// The models each CLI offers, asked once.
    var models = [Agent:[ModelChoice]]()
    var loadingModels = Set<Agent>()
    /// The list of old sessions to put away.
    var cleaning = false
    var show: (Bool)->Void = { _ in }
    var hide: ()->Void = {}
    var choosing = false
    var quitting = false
    let history = History()
    var disk = [Session]()
    /// The folder each log names, for sessions whose project moved.
    var movedFrom = [String:String]()
    var owned = [UUID:Session]()
    var runs = [UUID:Run]()
    let queue = DispatchQueue(label:"quindeo.history",qos:.utility)
    private var monitoring = false
    private var polling = false
    private var historyEvents: HistoryEvents?
    private var historyTimer: Timer?
    private var queueTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var historyGeneration = 0
    private var fullRefresh = false
    private var changedHistory = Set<String>()
    private var statusTimer: Timer?
    private var activityRevision = 0
    var current:Session? { sessions.first { $0.id == selected } }
    var busy: Int {
        _ = activityRevision
        return sessions.lazy.filter { $0.status == .working }.count
    }
    var limits:Session? { liveLimits(.codex) }
    /// Watches the logs of accounts that were just added or removed.
    func followAccounts() {
        if monitoring {configureHistory()}
    }
    func monitor() {
        ready = Bridge.listenForRequests(ask:ask,expired:remove,event:receive,report:usageReport)
        monitoring = true
        Terminals.sweep(olderThan:0)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName:NSWorkspace.didWakeNotification, object:nil, queue:.main
        ) { [weak self] _ in
            guard let self else {return}
            if self.watch { self.refreshHistory(nil) }
            else { self.drain() }
            if self.trackPlans { self.refreshPlans(olderThan:60) }
            self.runDueJobs()
        }
        merge()
        configureHistory()
        configurePlanChecks()
        schedulePulls()
        runDueJobs()
        startTasks()
    }

    private func configureHistory() {
        historyGeneration += 1
        historyEvents = nil
        historyTimer?.invalidate()
        historyTimer = nil
        fullRefresh = false
        changedHistory.removeAll()
        guard watch else {
            reading = false
            disk.removeAll()
            queue.async { [history] in history.clear() }
            // Nothing will be counted now, so stop waiting for it.
            if monitoring {runDueJobs();startTasks()}
            remoteSessions = [:]
            merge()
            scheduleRemote()
            return
        }
        reading = disk.isEmpty
        let accounts = accounts
        queue.async { [history] in if history.accounts != accounts {history.accounts = accounts} }
        historyEvents = HistoryEvents(accounts:accounts) { [weak self] paths in
            self?.refreshHistory(paths)
        }
        // Recover from missing roots, unsupported mounts or missed events.
        let interval: TimeInterval = historyEvents?.running == true ? 90 : 12
        let timer = Timer.scheduledTimer(withTimeInterval:interval,repeats:true) { [weak self] _ in
            self?.refreshHistory(nil)
        }
        timer.tolerance = interval * 0.2
        historyTimer = timer
        refreshHistory(nil)
        refreshRemotes()
        scheduleRemote()
    }

    func refreshAll() {refreshHistory(nil)}
    private func refreshHistory(_ paths: [String]?) {
        guard watch, !quitting else { return }
        if let paths {
            let accounts = accounts
            changedHistory.formUnion(paths.filter { History.affectsHistory($0,accounts:accounts) })
        } else {
            fullRefresh = true
        }
        guard !polling, fullRefresh || !changedHistory.isEmpty else { return }
        let changes = fullRefresh ? nil : changedHistory
        let generation = historyGeneration
        fullRefresh = false
        changedHistory.removeAll()
        polling = true
        queue.async { [self] in
            let items = history.poll(changes:changes)
            DispatchQueue.main.async { [self] in
                polling = false
                if watch && generation == historyGeneration {
                    if disk != items {
                        let ownedIDs = Set(owned.values.map(\.id))
                        let workingIDs = Set(disk.lazy.filter { $0.status == .working }.map(\.id))
                        let completed = items.filter {
                            ($0.phase == .finished || $0.limited == true) && workingIDs.contains($0.id) && !ownedIDs.contains($0.id)
                        }
                        disk = items
                        merge()
                        for item in completed { finished(item) }
                        checkLimits()
                        continueStopped()
                    }
                    if reading { reading = false }
                    // Token budgets need the totals even when Usage is closed.
                    if usageWanted || (local.budgets ?? []).contains(where:{ $0.agent == nil }) {loadUsage(olderThan:300)}
                    drain()
                }
                // Writes received while reading are still pending.
                refreshHistory([])
            }
        }
    }

    /// Reads tokens by day for the last month. Repeats within a minute use the same answer.
    func loadUsage(olderThan age: TimeInterval = 60) {
        guard watch,!quitting,!loadingUsage,Date().timeIntervalSince(usageLoaded ?? .distantPast) > age else {return}
        // Before the first read there is nothing to count, and zero would look like an answer.
        guard !reading else {usageWanted = true;return}
        loadingUsage = true;usageWanted = false
        let since = Calendar.current.date(byAdding:.day,value:-31,to:Calendar.current.startOfDay(for:.now)) ?? .distantPast
        queue.async { [self] in
            let rows = history.usage(since:since), subagents = history.subagents
            DispatchQueue.main.async { [self] in
                let first = usageLoaded == nil
                loadingUsage = false
                usageLoaded = .now
                let counted = placed(rows)
                if counted != usageRows {usageRows = counted}
                if subagents != subagentCosts {subagentCosts = subagents;merge()}
                checkBudgets()
                if first && monitoring {runDueJobs();startTasks()}
            }
        }
    }

    func scheduleQueueCheck() {
        queueTimer?.invalidate()
        queueTimer = nil
        guard monitoring, !quitting else { return }
        let now = Date()
        guard let next = local.queue.lazy.filter({ !$0.held }).map({ $0.at ?? now }).min() else {return}
        let delay = next > now ? next.timeIntervalSince(now) : 15
        let timer = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in
            guard let self else { return }
            if self.watch { self.refreshHistory(nil) }
            else { self.drain() }
        }
        timer.tolerance = 1
        queueTimer = timer
    }

    private func scheduleStatusExpiry() {
        statusTimer?.invalidate()
        statusTimer = nil
        let now = Date()
        guard let next = sessions.lazy.filter({ $0.phase == .working })
            .map({ $0.time.addingTimeInterval(900.1) }).filter({ $0 > now }).min() else {return}
        let timer = Timer(fire:next, interval:0, repeats:false) { [weak self] _ in
            guard let self else {return}
            self.activityRevision += 1
            self.scheduleStatusExpiry()
            self.updateAwake()
        }
        timer.tolerance = 1
        RunLoop.main.add(timer,forMode:.common)
        statusTimer = timer
    }
    func merge() {
        var all = [String:Session]()
        for s in local.chats.reversed() {all[s.id] = s}
        for s in Array(disk.reversed())+Array(external.values)+remoteSessions.sorted(by:{ $0.key < $1.key }).flatMap({ $0.value.reversed() }) {
            // Two computers can hold the same ID, for example when they sync a log folder. Neither may stand in for the other.
            if let cached = all[s.id],cached.host != s.host {
                if s.host == nil {all[s.id] = s}
                continue
            }
            if let cached = all[s.id],cached.time > s.time {continue}
            var s = s
            if let cached = all[s.id] {
                if s.last.isEmpty && s.phase != .working {s.last = cached.last}
                if s.title.isEmpty {s.title = cached.title}
                // Events from a terminal don't name the account.
                if s.account == nil {s.account = cached.account}
                if s.tokens == 0 {s.tokens = cached.tokens;s.cost = cached.cost;s.costs = cached.costs}
                else if s.agent == .claude,s.costs?.reported == nil {s.setCosts(Cost.best(cached.costs,s.costs))}
                if s.promptUsage == nil {s.promptUsage = cached.promptUsage}
                if s.limits.isEmpty {s.limits = cached.limits;s.limitsDate = cached.limitsDate}
                if s.subagents.isEmpty {s.subagents = cached.subagents}
                if s.contextWindow == nil {s.contextWindow = cached.contextWindow}
                if s.context == nil {s.context = cached.context}
            }
            if s.agent == .claude,s.host == nil,let more = subagentCosts[s.id],var costs = s.costs {
                costs += more
                if costs.reported != nil {costs.later += more.later}
                s.setCosts(costs)
            }
            all[s.id] = s
        }
        for s in owned.values.sorted(by:{ $0.time < $1.time }) {
            var s = s
            if let cached = all[s.id],cached.host != s.host,s.host != nil {continue}
            if let cached = all[s.id],cached.host == s.host {
                if s.subagents.isEmpty {s.subagents = cached.subagents}
                if s.activity.isEmpty {s.activity = cached.activity}
                if cached.time.timeIntervalSince(s.time) > 3 && s.phase != .working { continue }
                if s.limitsDate < cached.limitsDate { s.limits = cached.limits; s.limitsDate = cached.limitsDate }
                if let costs = Cost.best(s.costs,cached.costs) {s.setCosts(costs)} else if s.cost == nil {s.cost = cached.cost}
                if s.promptUsage == nil || cached.tokens > s.tokens {s.promptUsage = cached.promptUsage ?? s.promptUsage}
                s.tokens = max(cached.tokens,s.tokens)
                if s.context == nil || cached.time > s.time {s.context = cached.context ?? s.context}
                if s.contextWindow == nil {s.contextWindow = cached.contextWindow}
            }
            all[s.id] = s
        }
        func rank(_ s:Session)->Int {
            if requests.contains(where:{$0.sessionID == s.id}) {return 0}
            switch s.status {case .working:return 1;case .finished,.failed:return 2;default:return 3}
        }
        let ranked = placed(Array(all.values)).map{ (rank($0),$0) }.sorted {
            if $0.0 != $1.0 {return $0.0 < $1.0}
            if $0.1.time == $1.1.time {return $0.1.id < $1.1.id}
            return $0.1.time > $1.1.time
        }.map{$0.1}
        if sessions != ranked { sessions = ranked; scheduleStatusExpiry(); rankAgents() }
        updateAwake()
        traceUse()
    }
    func scan() {
        scanning = true
        DispatchQueue.global(qos:.utility).async {
            let ports = Listener.scan()
            DispatchQueue.main.async { self.listeners = ports; self.scanning = false }
        }
    }
    func ask(_ request:Request) {
        if local.rules.contains(where:{$0.matches(request)}) {request.decide(true,[:]);return}
        requests.append(request)
        merge()
        phone.asked(request)
        call(for:request)
        guard expands(for:request) else {return}
        if screen == .home || screen == .detail && draft.isEmpty { screen = .approval }
        show(false)
    }
    func remove(_ id:UUID) {
        requests.removeAll { $0.id == id }
        if requests.isEmpty && screen == .approval { screen = current == nil ? .home : .detail }
    }
    func goHome() {
        copyBranch = nil
        screen = .home;selected = "";draft = "";attachment = nil;notice = ""
        pickingIssue = false;chosenIssue = nil;continuing = nil;jobDraft = nil;editingTask = nil
        also = [];planFirst = false;fork = nil;rivals = [];linked = nil;suggested = []
    }
    func pick(_ directory:Bool = false) -> URL? {
        choosing = true
        defer { choosing = false; show(true) }
        let p = NSOpenPanel()
        p.canChooseDirectories = directory; p.canChooseFiles = !directory
        if !directory { p.allowedContentTypes = [.png,.jpeg,.webP] }
        NSApp.activate(ignoringOtherApps:true)
        return p.runModal() == .OK ? p.url : nil
    }
    func startNew(_ choice:Agent? = nil) {
        goHome()
        if let choice {agent = choice}
        machine = nil
        detectChanges()
        screen = .composer
        if folder.isEmpty { folder = UserDefaults.standard.string(forKey:"project") ?? "" }
    }
    func send() {
        guard !missingDraftImage else {notice = "Remove or replace the missing image.";return}
        let old = screen == .detail ? current : nil
        let project = old?.folder ?? folder, kind = old?.agent ?? agent
        let text = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {return}
        if old == nil,let machine {startRemote(kind,machine,remoteFolder,text);return}
        guard !project.isEmpty else {return}
        if let old,let place = untrusted(old) {trusting(place) { [weak self] in self?.send() };return}
        guard kind.images || attachment == nil else {notice = "Remove the image for this CLI.";return}
        if let old,old.phase == .working {
            local.queue.append(Turn(session:old,text:text,image:attachment))
            draft = "";attachment = nil;notice = "Queued";local.save();scheduleQueueCheck();return
        }
        if old == nil,let place = ([project]+(rivals.count > 1 ? also:composed.also ?? [])).first(where:{ !trusts($0) }) {trusting(place) { [weak self] in self?.send() };return}
        if old == nil,let fork {
            guard fork.session.folder == project,fork.session.agent == kind else {notice = "A fork stays with its agent and folder.";return}
            launch(kind,project,text,attachment,nil,foreground:true,options:composed,fork:fork);return
        }
        if old == nil && rivals.count > 1 {startContest(text);return}
        if old == nil && separate && continuing == nil {startSeparate(kind,project,text,attachment,name:workspaceName.trimmingCharacters(in:.whitespaces).isEmpty ? text:workspaceName,from:copyBranch,options:composed);return}
        launch(kind,project,text,attachment,old,foreground:true,options:old.map(nextOptions) ?? composed)
    }
    @discardableResult func launch(_ kind:Agent,_ project:String,_ text:String,_ image:URL?,_ old:Session?,foreground:Bool,correction:Bool = false,options:ChatOptions? = nil,fork:Fork? = nil) -> Run? {
        let host = Remote.split(project)?.host
        guard host != nil || FileManager.default.fileExists(atPath: project) else { notice = "This folder is no longer available."; return nil }
        // Every way in asks before this. A follow-up continues a chat that already ran here, unless its project moved.
        guard old.map({ untrusted($0) == nil }) ?? trusts(project) else {notice = "Trust this folder before you start a chat in it.";return nil}
        let options = options ?? old.map { self.options(for:$0.id) } ?? usualOptions(kind) ?? ChatOptions()
        let more = host == nil ? options.also ?? []:[]
        guard old != nil || more.allSatisfy(trusts) else {notice = "Trust every folder before you start a chat in it.";return nil}
        // A follow-up stays with the account that has the conversation.
        let run = Run(agent:kind,folder:project,prompt:text,image:image,resume:old?.id,options:options,fork:fork,account:old != nil ? old?.account:fork != nil ? fork?.session.account:host == nil ? account(kind,in:project)?.folder:nil)
        if let old,!correction {
            checkProcesses.removeValue(forKey:old.id)?.stop()
            checkRuns[old.id] = nil;checksSent[old.id] = nil
        }
        if old == nil && foreground && host == nil { UserDefaults.standard.set(project,forKey:"project") }
        let key = run.key
        runs[key] = run
        if old == nil {setOptions(run.options,for:run.session.id)}
        if foreground {
            selected = run.session.id
            draft = ""; attachment = nil; notice = ""; screen = .detail
            if old == nil,let chosenIssue {link(chosenIssue,to:run.session.id)}
            chosenIssue = nil; continuing = nil; self.fork = nil; also = []; planFirst = false
            // Sent by hand instead of from the board.
            if let editingTask {local.tasks?.removeAll { $0.id == editingTask };local.save()}
            editingTask = nil
        }
        if let old {run.session.started = old.started}
        if old == nil && !kind.canReply {run.session.resumable = false}
        let update = { [weak self,weak run] in
            guard let self,let run else { return }
            if let previous = self.owned[key]?.id,previous != run.session.id {
                self.move(previous,to:run.session)
            }
            self.owned[key] = run.session
            self.merge()
        }
        if host == nil {run.extra = CopySetup.environment(workspace(for:project))}
        run.changed = update
        run.taken = { [weak self] id in self?.sessions.contains { $0.id == id && $0.host != host } == true }
        run.ask = ask
        run.resolved = remove
        run.bounced = { [weak self,weak run] text,image in
            guard let self,let run,!self.quitting else {return}
            self.local.queue.append(Turn(session:run.session,text:text,image:image));self.local.save()
        }
        run.kept = { [weak self,weak run] text,image in
            guard let self,let run else {return}
            self.local.queue.append(Turn(session:run.session,text:text,image:image,held:true));self.local.save()
        }
        run.done = { [weak self,weak run] in
            update()
            guard let self,let latest = self.runs.removeValue(forKey:key)?.session else {return}
            if self.quitting {return}
            self.keep(latest)
            self.local.planned = (self.local.planned ?? []).filter { $0 != latest.id }+(run?.planning == true ? [latest.id]:[])
            self.local.save()
            self.owned.removeValue(forKey:key)
            self.merge()
            self.complete(latest,from:run?.point,direct:true)
            self.continueStopped()
            self.drain()
            if let machine = self.machines.first(where:{ $0.host == host }) {self.refreshRemote(machine)}
        }
        update()
        guard restorePoints && host == nil else {run.start();return run}
        run.session.activity = "Saving a restore point…"
        let id = run.session.id
        RestorePoints.queue.async { [weak run] in
            let point = RestorePoints.capture(project,session:id,agent:kind.rawValue,prompt:text)
            for folder in more {_ = RestorePoints.capture(folder,session:id,agent:kind.rawValue,prompt:text)}
            DispatchQueue.main.async {
                guard let run else {return}
                run.point = point
                run.session.activity = ""
                run.start()
            }
        }
        return run
    }
    var active: Run? { runs.values.first { $0.session.id == selected } }
    func stopAll() {
        flushDraft()
        stopForwards()
        quitting = true
        awake.set(false)
        historyEvents = nil
        historyTimer?.invalidate()
        queueTimer?.invalidate()
        planTimer?.invalidate()
        limitTimer?.invalidate()
        pullTimer?.invalidate()
        jobTimer?.invalidate()
        taskTimer?.invalidate()
        remoteTimer?.invalidate()
        phone.quit()
        for run in Array(reviewRuns.values) { run.finish(.stopped) }
        for check in checkProcesses.values { check.stop() }
        statusTimer?.invalidate()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        for server in servers.all { server.stop() }
        if sim.recording { sim.record() }
        for run in Array(runs.values) { run.finish(.stopped) }
    }
    func copy(_ text:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
        notice = "Copied"
        DispatchQueue.main.asyncAfter(deadline:.now()+1.6) { if self.notice == "Copied" { self.notice = "" } }
    }
}
