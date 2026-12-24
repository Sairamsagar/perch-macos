import SwiftUI

// Build separately with Design/preview.sh. Sample sessions never ship in Quindeo.app.
extension AppController {
    func preview() {
        store.local = LocalStateFile()
        store.reading = false; store.shortcut = true;store.ready = true
        store.sessions = [
            Session(started:Date(timeIntervalSinceNow:-413),agent:.codex,folder:"/Projects/Orchard",title:"Add keyboard navigation to the gallery",tokens:43281,cost:0.35,phase:.working),
            Session(started:Date(timeIntervalSinceNow:-870),agent:.claude,folder:"/Projects/Fieldnotes",title:"Review the new offline sync flow",tokens:71241,cost:0.82,phase:.finished,time:Date(timeIntervalSinceNow:-240)),
            Session(started:Date(timeIntervalSinceNow:-5200),id:"cap",agent:.claude,folder:"/Projects/Harbor",title:"Split the import job",tokens:52110,cost:0.61,phase:.failed,time:Date(timeIntervalSinceNow:-1500),limited:true,limitReset:Date(timeIntervalSinceNow:2*3600)),
            Session(started:Date(timeIntervalSinceNow:-952),agent:.codex,folder:"/Projects/Tide",title:"Run the snapshot tests on macOS",tokens:17342,cost:0.15,phase:.finished,time:Date(timeIntervalSinceNow:-720))]
        let hour = 3600.0
        store.local.plans = [
            "claude":PlanReport(agent:.claude,plan:"Pro",windows:[PlanWindow(label:"5-hour",minutes:300,used:32,reset:Date(timeIntervalSinceNow:2*hour)),PlanWindow(label:"Week",minutes:10080,used:47,reset:Date(timeIntervalSinceNow:61*hour))]),
            "codex":PlanReport(agent:.codex,plan:"ChatGPT Plus",windows:[PlanWindow(label:"5-hour",minutes:300,used:88,reset:Date(timeIntervalSinceNow:hour)),PlanWindow(label:"Week",minutes:10080,used:21,reset:Date(timeIntervalSinceNow:88*hour))],notes:["1 free reset · next expires Fri, Jan 8"],resets:1),
            "agy":PlanReport(agent:.agy,plan:"",windows:[PlanWindow(label:"Gemini Models · week",minutes:0,used:6,reset:Date(timeIntervalSinceNow:120*hour))]),
            "grok":PlanReport(agent:.grok,plan:"Free",windows:[PlanWindow(label:"Weekly credits",minutes:0,used:nil,reset:Date(timeIntervalSinceNow:40*hour))],notes:["Grok reports no percentage for this plan"])]
        let out = URL(fileURLWithPath:CommandLine.arguments.dropFirst(2).first ?? NSTemporaryDirectory())
        store.providerPaths = Dictionary(uniqueKeysWithValues:Agent.allCases.map{($0,"/usr/local/bin/"+$0.cli)})
        // With a model list, the message box also shows the effort menu.
        for agent in ChatOptions.agents {store.models[agent] = [ModelChoice(id:"sample",name:"Sample model",efforts:["low","medium","high","xhigh"],standard:true)]}

        store.displays = [ConnectedDisplay(key:"a",name:"Built-in Display",movable:false),
                          ConnectedDisplay(key:"b",name:"Studio Display",movable:true),
                          ConnectedDisplay(key:"c",name:"Desk Monitor",movable:true)]
        store.local.queue = [Turn(session:store.sessions[3],text:"Update the baseline images",held:true)]
        // Text renders at the scale of the window’s display, which may not be the main one.
        guard let retina = NSScreen.screens.first(where:{ $0.backingScaleFactor >= 2 }) else {print("Previews need a Retina display");exit(1)}
        print("Vector marks loaded",Artwork.all.count)
        let screens:[(String,Page,Screen)] = [
            ("Next",.next,.home), ("Providers",.providers,.home), ("Sessions",.sessions,.home), ("Usage",.usage,.home),
            ("Chat",.providers,.composer), ("Settings",.providers,.settings),
            ("Agent",.providers,.provider), ("Approval",.sessions,.approval), ("Compact",.providers,.home), ("Peek",.providers,.home), ("Review",.providers,.approval), ("Idle",.providers,.home), ("Changes",.sessions,.changes), ("Undo",.sessions,.changes), ("Tests",.sessions,.changes), ("Pull",.sessions,.changes), ("Merge",.sessions,.changes), ("Checked",.sessions,.detail), ("Separate",.sessions,.composer), ("Trust",.sessions,.composer), ("Issue",.sessions,.composer), ("Job",.sessions,.composer), ("Jobs",.chats,.home), ("Handoff",.sessions,.composer), ("Limit",.sessions,.detail), ("Notes",.sessions,.changes), ("Linear",.sessions,.composer), ("Edit",.sessions,.approval), ("Resting",.providers,.home),
            ("Reach Settings",.providers,.settings), ("Reach Chat",.providers,.composer), ("Reach Sessions",.sessions,.home), ("Duo Accounts",.providers,.provider), ("Duo Chat",.providers,.composer), ("Board",.chats,.home), ("Tokens",.usage,.home), ("Cost Estimate",.sessions,.detail), ("Cost Exact",.sessions,.detail), ("Cost Sessions",.sessions,.home), ("Cost Provider",.usage,.provider), ("Setup",.providers,.setup),
            ("Command",.sessions,.approval), ("Cleanup",.sessions,.home), ("Causes",.usage,.home), ("Sounds",.providers,.settings), ("Reply",.sessions,.detail),
        ]
        let usageScreens:[(String,Page,Screen)] = UsageDesign.allCases.flatMap { design -> [(String,Page,Screen)] in
            ["Usage ","Hard ","Duo ","Compact ","Compact Full "].map { ($0+design.rawValue,Page.usage,Screen.home) }
        }
        let newer:[(String,Page,Screen)] = [
            ("New Activity",.sessions,.detail),("New Conversation",.sessions,.detail),("New Working",.sessions,.detail),("New Planned",.sessions,.detail),("New Menu",.sessions,.detail),
            ("New Plan",.sessions,.approval),("New Projects",.sessions,.home),("New Folders",.providers,.composer),("New Several",.providers,.composer),("New Fork",.providers,.composer),
            ("New Link",.providers,.composer),("New Files",.providers,.composer),("New Agents",.sessions,.contest),("New Recap",.next,.recap),("New Pins",.sessions,.home),("New Setup",.providers,.setup),
            ("New Options",.providers,.settings),("Compact Waiting",.providers,.home),("Compact Two",.providers,.home),("Compact One",.providers,.home),("Compact Icons",.providers,.home),("Queue order",.inbox,.home),("Queue editor",.inbox,.home),("Recent projects",.sessions,.home),("Completion timing",.providers,.settings),
            ("New Draft",.sessions,.detail),("New Bookmarks",.sessions,.detail),("New Tags",.sessions,.home),("New Branch",.providers,.composer),("New Range",.sessions,.changes),("Larger",.sessions,.home),
            ("Smaller",.sessions,.home),("New Small Reply",.sessions,.detail),("New Raw",.sessions,.detail),("New Notes",.sessions,.detail),("New Hebrew",.sessions,.detail),("New Helpers",.sessions,.detail),("New Colors",.sessions,.home),("New Archive",.sessions,.home),("New Open Steps",.sessions,.detail),("New Choices",.providers,.settings),("New Presets",.providers,.composer)]
        // A third argument draws only the screens whose names contain it.
        let only = CommandLine.arguments.dropFirst(4).first ?? ""
        let plans = store.local.plans
        // Used up, past its reset, extra limits, long names, errors and no answer yet.
        let hard = [
            "claude":PlanReport(agent:.claude,plan:"Max 20x",windows:[PlanWindow(label:"5-hour",minutes:300,used:100,reset:Date(timeIntervalSinceNow:2.2*hour)),PlanWindow(label:"Week",minutes:10080,used:97,reset:Date(timeIntervalSinceNow:61*hour)),PlanWindow(label:"Week · Opus",minutes:0,used:71,reset:Date(timeIntervalSinceNow:61*hour)),PlanWindow(label:"Week · Sonnet",minutes:0,used:3,reset:Date(timeIntervalSinceNow:61*hour))],notes:["Extra usage 40% of its monthly limit"]),
            "codex":PlanReport(agent:.codex,plan:"ChatGPT Business Premium",windows:[PlanWindow(label:"5-hour",minutes:300,used:64,reset:Date(timeIntervalSinceNow:-hour)),PlanWindow(label:"Week",minutes:10080,used:0,reset:Date(timeIntervalSinceNow:160*hour)),PlanWindow(label:"5-hour · codex-mini-research-preview",minutes:0,used:12,reset:Date(timeIntervalSinceNow:hour))]),
            "agy":PlanReport(agent:.agy,plan:"",windows:[PlanWindow(label:"Gemini Models · five hour",minutes:0,used:80,reset:nil),PlanWindow(label:"Claude and GPT Models · week",minutes:0,used:6,reset:Date(timeIntervalSinceNow:120*hour))])]
        // The widest numbers in the strip.
        let spent = Dictionary(uniqueKeysWithValues:PlanReader.agents.map { ($0.cli,PlanReport(agent:$0,plan:"Sample",windows:[PlanWindow(label:"5-hour",minutes:300,used:100,reset:Date(timeIntervalSinceNow:2.2*hour)),PlanWindow(label:"Week",minutes:10080,used:100,reset:Date(timeIntervalSinceNow:61*hour))])) })
        let day = Calendar.current.startOfDay(for:.now)
        func sampleRow(_ day: Date,_ agent: Agent,_ folder: String,_ session: String,_ model: String,_ usage: PromptUsage) -> UsageRow {
            var row = UsageRow(day:day,agent:agent,folder:folder,session:session,model:model,usage:.zero)
            row.add(Cost(usage,model:model,request:0))
            return row
        }
        store.usageRows = (0..<30).flatMap { back -> [UsageRow] in
            let date = Calendar.current.date(byAdding:.day,value:-back,to:day)!, size = [0,40,75,20,90,60,8][back%7]*10_000
            return size == 0 ? []:[sampleRow(date,.claude,"/Projects/Fieldnotes","a\(back)","claude-opus-5-6",PromptUsage(input:size*9,cached:size*8,output:size/3,written:size*3/4)),
                                  sampleRow(date,.codex,back%3 == 0 ? "/Projects/Orchard":"/Projects/Tide","b\(back)","gpt-6.2-sol",PromptUsage(input:size*5,cached:size*4,output:size/4))]
        }
        store.usageLoaded = .now
        store.local.budgets = [Budget(agent:.claude,limit:20,holds:true),Budget(folder:"/Projects/Fieldnotes",limit:2_000_000)]
        store.planSamples = [PlanSample(time:day.addingTimeInterval(-3600),agent:"claude",label:"Week",used:24,reset:Date(timeIntervalSinceNow:61*hour))]
        // Work on a copy, so the sample repository stays as it is.
        let sample = CommandLine.arguments.dropFirst(3).first ?? "/"
        var copy: Workspace?
        if sample != "/" {
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-preview-"+UUID().uuidString).path
            _ = RestorePoints.queue.sync {RestorePoints.capture(sample,session:"",agent:"Codex",prompt:"Add keyboard navigation to the gallery")}
            _ = RestorePoints.queue.sync {RestorePoints.capture(sample,session:"",agent:"Claude Code",prompt:"Write a short guide to the shortcuts")}
            if case .success(let made) = Workspaces.create(sample,name:"Gallery keys",in:temporary) {
                copy = made.workspace
                try? Data("# Keys\n".utf8).write(to:URL(fileURLWithPath:made.workspace.path+"/KEYS.md"))
            }
        }
        var tooWide = 0
        let sizes = (ProcessInfo.processInfo.environment["QUINDEO_SIZES"] ?? "").split(separator:",").map(String.init)
        func scrollers(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? []+view.subviews.flatMap(scrollers) }
        // QUINDEO_LONG=1 draws the same screens with the longest names people have.
        let long = ProcessInfo.processInfo.environment["QUINDEO_LONG"] != nil
        if long {
            for i in store.sessions.indices {
                store.sessions[i].folder = "/Projects/billing-and-invoicing-service-for-the-european-market-\(i)"
                store.sessions[i].title = "Thisisonelongwordwithoutanyspacesthatcannotbebrokenacrosslinesinasmallpanel "+store.sessions[i].title
            }
            store.folder = "/Projects/billing-and-invoicing-service-for-the-european-market-0"
            store.local.options = Dictionary(uniqueKeysWithValues:store.sessions.map { ($0.id,ChatOptions(model:"claude-opus-5-6-20260901-extended-context",effort:"high")) })
            store.local.defaults = Dictionary(uniqueKeysWithValues:Agent.allCases.map { ($0.cli,ChatOptions(model:"claude-opus-5-6-20260901-extended-context",effort:"high")) })
        }
        for (label,width,height,cut,top) in [("14",1512,982,185,32),("16",1728,1117,185,32),("scaled",1280,800,160,27),("external",1920,1080,0,0)] where sizes.isEmpty || sizes.contains(label) {
            for (name,page,scr) in screens+usageScreens+newer where only.isEmpty || only.split(separator:",").contains(where:{ name.contains($0) }) {
                store.trustAsk = name == "Trust" ? TrustAsk(folder:home+"/Projects/orchard",found:[".claude/settings.json",".mcp.json"]) {}:nil
                store.topAgents = name == "Compact Two" ? [.claude,.codex]:[.claude,.codex,.agy,name == "Compact Pace" ? .opencode:.grok]
                store.stripUsage = ["Compact One":"claude","Compact Icons":"off"][name] ?? "auto"
                store.usageDesign = UsageDesign.allCases.first { name.hasSuffix(" "+$0.rawValue) } ?? .pace
                let layout = NotchLayout.fixture(CGFloat(width),CGFloat(height),CGFloat(cut),CGFloat(top),expanded:!(name == "Resting" || name.hasPrefix("Compact")),wide:true,row:store.stripRow,roomy:name == "Larger",small:["Smaller","New Small Reply"].contains(name))
                store.page = page;store.screen = scr;store.focusedAgent = .gemini
                store.requests = scr == .approval ? [Request(agent:.codex,folder:"/Projects/Orchard",name:"Run this command?",details:"npm run build",decide:{_,_ in})]:[]
                let isPeek = ["Peek","Review","Idle"].contains(name)
                let peek = PeekLayout(NotchLayout.fixture(CGFloat(width),CGFloat(height),CGFloat(cut),CGFloat(top),expanded:false,wide:true))
                let size = isPeek ? peek.frame.size:layout.frame.size
                let original = store.sessions
                if ["Idle","Resting"].contains(name) { store.sessions = [] }
                if name == "Edit" {store.requests = [Request(agent:.claude,folder:"/Projects/Fieldnotes",name:"Allow Edit?",details:"{}",edits:Diff.edits(tool:"Edit",input:["file_path":"Sources/Sync.swift","old_string":"func sync() {\n    upload(all)\n}","new_string":"func sync() {\n    guard online else { return }\n    upload(changed)\n}"]),decide:{_,_ in})]}
                if name == "Command" {
                    var ask = Request(agent:.claude,folder:"/Projects/Fieldnotes",name:"Allow Bash?",details:"{\n  \"command\" : \"cd web && npm test …\"\n}",decide:{_,_ in});ask.expires = Date(timeIntervalSinceNow:74)
                    ask.command = "cd web && npm test 2>&1 | tail -20 && rm -rf dist ../shared/cache && git push --force origin main; frobnicate --all"
                    store.requests = [ask]
                }
                store.cleaning = name == "Cleanup"
                if name == "Changes" {store.sessions[0].folder = CommandLine.arguments.dropFirst(3).first ?? "/"
                    store.selected = store.sessions[0].id
                    store.changeComments[store.selected] = [ChangeComment(path:"Sources/Gallery.swift",line:5,code:"    var selected = 0",text:"Remember the last selection")]}
                store.changesTab = ["Undo":.undo,"Tests":.check,"Pull":.pull,"Merge":.copy][name] ?? .uncommitted
                if ["Undo","Tests","Pull","Merge","Checked"].contains(name) {
                    store.sessions[0].folder = sample
                    store.sessions[0].phase = .finished
                    store.sessions[0].last = "Arrow keys now move the selection, and Return opens the photo."
                    store.selected = store.sessions[0].id
                    if ["Merge","Checked"].contains(name),let copy {store.sessions[0].folder = copy.path;store.local.workspaces = [copy]}
                    store.setCheck(store.settingsFolder(store.sessions[0].folder),ProjectCheck(command:"npm test",enabled:true))
                    store.checkRuns[store.selected] = CheckRun(state:.failed,command:"npm test",sent:3,output:"1 failing\n  Gallery wraps at the last photo")
                }
                store.usageDesign = UsageDesign.allCases.first { name.hasSuffix(" "+$0.rawValue) } ?? .pace
                store.usageDetails = name == "Tokens"
                // Two agents with a second account each.
                let duo = name.hasPrefix("Duo") ? [Account(agent:.claude,name:long ? "Consulting for the northern region":"Work",folder:"/a/.claude-work"),Account(agent:.codex,name:long ? "University of the northern region":"University",folder:"/a/.codex-university")]:[]
                store.local.accounts = duo.isEmpty ? nil:duo
                store.local.projectAccounts = duo.isEmpty ? nil:["claude|/Projects/Orchard":"/a/.claude-work"]
                store.signIns = duo.isEmpty ? [:]:["/a/.claude-work":true,"/a/.codex-university":false]
                // Other computers and a paired phone. Drawing must not connect to anything.
                Remote.ssh = "/usr/bin/false"
                let reach = name.hasPrefix("Reach")
                store.local.machines = reach ? [Machine(host:"devbox"),Machine(host:"me@studio-mac.local")]:nil
                store.machineStates = reach ? ["devbox":MachineState(agents:[.claude,.codex]),"me@studio-mac.local":MachineState(message:"studio-mac.local can’t be reached right now.")]:[:]
                store.phone.show(reach)
                store.machine = nil
                if name == "Reach Chat" {store.choose(machine:"devbox");store.remoteFolder = "~/api-gateway"}
                if name == "Reach Sessions" {store.sessions[1].folder = "devbox:/srv/api-gateway"}
                if name == "Duo Accounts" {store.focusedAgent = .codex}
                if name == "Duo Chat" {store.agent = .claude;store.folder = "/Projects/Orchard"}
                store.local.plans = name.hasPrefix("Compact Full") ? spent:name.hasPrefix("Hard") ? hard:duo.isEmpty ? plans:(plans ?? [:]).merging([
                    "claude@/a/.claude-work":PlanReport(agent:.claude,account:"/a/.claude-work",plan:"Team",windows:[PlanWindow(label:"5-hour",minutes:300,used:41,reset:Date(timeIntervalSinceNow:3*hour)),PlanWindow(label:"Week",minutes:10080,used:62,reset:Date(timeIntervalSinceNow:90*hour))]),
                    "codex@/a/.codex-university":PlanReport(agent:.codex,account:"/a/.codex-university",plan:"ChatGPT Edu",windows:[PlanWindow(label:"5-hour",minutes:300,used:7,reset:Date(timeIntervalSinceNow:4*hour)),PlanWindow(label:"Week",minutes:10080,used:18,reset:Date(timeIntervalSinceNow:130*hour))])]) { a, _ in a }
                store.planErrors = name.hasPrefix("Hard") ? [Agent.codex.cli:"Codex did not answer in time."]:[:]
                if name.hasPrefix("Hard") {store.sessions[0].model = "sample-model-a-2026-12-01-long-context";store.sessions[1].model = "sample-model-b"}
                if name == "Board" {
                    store.tasksTab = .board
                    store.local.tasks = [BoardTask(agent:.codex,folder:"/Projects/Orchard",text:"Add a dark theme to the settings page",separate:true),
                                         BoardTask(agent:.claude,folder:"/Projects/Fieldnotes",text:"Write tests for the sync queue"),
                                         BoardTask(agent:.claude,folder:"/Projects/Harbor",text:"Find out why the import is slow and suggest a fix")]
                }
                if name.hasSuffix("Setup") {
                    let files = FileManager.default, claude = store.setupHome+"/.claude", shared = store.setupHome+"/.agents/skills"
                    for folder in [claude+"/skills/release-notes",claude+"/skills/review-checklist",shared+"/database-migrations"] {
                        try? files.createDirectory(atPath:folder,withIntermediateDirectories:true)
                        files.createFile(atPath:folder+"/SKILL.md",contents:Data())
                    }
                    try? files.createSymbolicLink(atPath:shared+"/release-notes",withDestinationPath:claude+"/skills/release-notes")
                    files.createFile(atPath:claude+"/CLAUDE.md",contents:Data("Use small commits.\n".utf8))
                    files.createFile(atPath:store.setupHome+"/.claude.json",contents:Data(#"{"mcpServers":{"docs":{"type":"http","url":"https://docs.example.com/mcp"},"tickets":{"command":"tickets-mcp","env":{"TICKETS_KEY":"x"}},"files":{"type":"sse","url":"https://files.example.com/sse"}}}"#.utf8))
                }
                if name.hasPrefix("Cost") {
                    // Real prices, sample tokens.
                    UserDefaults.standard.set(name == "Cost Estimate",forKey:"costDetails")
                    let exact = name == "Cost Exact", last = exact ? 1:0
                    var split = Cost(PromptUsage(input:54_120_400,cached:52_310_000,output:412_300,written:1_640_000,longWritten:1_640_000),model:"claude-opus-5-6")
                    split.reported = 33.04
                    store.sessions[1].started = Date(timeIntervalSinceNow:-8040);store.sessions[1].tokens = split.counted;store.sessions[1].setCosts(split)
                    let codex = Cost(PromptUsage(input:8_868_400,cached:8_606_900,output:41_200),model:"gpt-6.2-sol")
                    store.sessions[0].model = "gpt-6.2-sol";store.sessions[0].tokens = codex.counted;store.sessions[0].setCosts(codex)
                    store.sessions[0].last = "The arrow keys now move through the gallery.";store.sessions[1].last = "The sync queue keeps edits made offline."
                    store.selected = store.sessions[last].id
                    if name == "Cost Provider" {store.focusedAgent = .claude}
                }
                store.separate = name == "Separate"
                store.workspaceName = "";store.chosenIssue = nil;store.jobDraft = nil;store.continuing = nil;store.pickingIssue = name == "Linear";store.draft = "";store.reviews = [:]
                if name == "Linear" {UserDefaults.standard.set("Linear",forKey:"issueSource")}
                if name == "Issue" {store.folder = "/Projects/Orchard";store.start(from:Issue(source:.github,key:"128",title:"Arrow keys skip the last photo",body:"Open a gallery and hold the right arrow key.",url:"https://github.com/orchard/app/issues/128",author:"mira"))}
                if ["Job","Jobs"].contains(name) {
                    let job = Job(agent:.codex,folder:"/Projects/Orchard",text:"Update the packages and run the tests",separate:true)
                    store.local.jobs = [job,Job(agent:.claude,folder:"/Projects/Fieldnotes",text:"Summarize open pull requests",hour:16,minute:30,days:[6],note:"Skipped because the last run is still working.")]
                    if name == "Job" {store.folder = job.folder;store.draft = job.text;store.jobDraft = job;store.separate = true}
                }
                if name == "Jobs" {store.tasksTab = .recurring}
                if name == "Handoff" {store.folder = "/Projects/Harbor";store.continuing = .claude;store.agent = .codex;store.draft = Handoff.brief(store.sessions[2],earlier:[],files:[ChangedFile(path:"src/import.ts")])}
                if name == "Limit" {store.selected = "cap"}
                if name == "Reply" {store.selected = store.sessions[1].id;store.sessions[1].last = "The queue keeps edits made offline.\n\n```\nnpm run sync\n```"}
                if name == "Notes" {
                    store.sessions[0].folder = sample;store.sessions[0].phase = .finished;store.selected = store.sessions[0].id
                    store.changeComments[store.selected] = [ChangeComment(path:"Sources/Gallery.swift",line:5,code:"    var selected = 0",text:"This starts at the first photo even when the gallery is empty.",author:"Claude",included:false)]
                    store.reviews[store.selected] = ReviewStatus(agent:.claude,running:false,message:"Claude left 1 note. Tick the ones to send.")
                }
                if name == "Separate" {store.folder = "/Projects/Orchard";store.agent = .codex}
                store.sampleSteps = nil;store.detailTab = .latest;store.fork = nil;store.rivals = [];store.also = [];store.linked = nil;store.planFirst = false;store.suggested = []
                store.local.names = nil;store.local.pins = nil;store.local.sessionNotes = nil;store.tagFilter = nil;store.local.contests = nil;store.local.setups = nil;store.local.planned = nil;store.local.spaces = nil;store.sessionsTab = .sessions
                if name.hasPrefix("New ") {
                    store.folder = "/Projects/Orchard";store.agent = .claude
                    store.sessions[1].last = "The queue keeps edits made offline.\n\n- It retries **three** times\n- Then it asks you\n\n```\nnpm run sync\n```"
                    store.sessions[0].last = "I moved the selection into its own type."
                    store.sessions[0].activity = "Editing Sources/Gallery.swift"
                    store.selected = store.sessions[1].id
                    func step(_ kind: TimelineStep.Kind,_ title: String,_ detail: String = "",_ change: (inout TimelineStep)->Void = { _ in }) -> TimelineStep {
                        var one = TimelineStep(kind:kind,title:title,detail:detail.isEmpty ? title:detail);one.time = Date(timeIntervalSinceNow:-700);change(&one)
                        return one
                    }
                    var steps = [step(.message,"Review the new offline sync flow"),step(.reply,"I’ll read the queue first, then run its tests."),
                        step(.read,"Queue.swift") {$0.path = "/Projects/Fieldnotes/Sources/Queue.swift"},
                        step(.command,"npm test -- sync","npm test -- sync\n\n2 failing") {$0.failed = true;$0.seconds = 41},
                        step(.edit,"Queue.swift") {$0.path = "/Projects/Fieldnotes/Sources/Queue.swift";$0.added = 12;$0.removed = 4},
                        step(.reply,"The queue keeps edits made offline.",store.sessions[1].last) {$0.mark = "a"},
                        step(.message,"What happens after the third try?"),step(.reply,"It asks you","## After the third try\n\n1. The edit stays in the queue\n2. A banner says **Not saved yet**\n\n> Nothing is lost.")]
                    for index in steps.indices {steps[index].id = index}
                    store.sampleSteps = steps
                }
                store.activityRange = .all;store.rawReplies = false;store.expandSteps = false;store.readingSize = Reading.standard;store.replyNotes = [:];store.showArchived = false;store.attachment = nil
                store.local.archived = nil;store.local.projectColors = nil;store.local.presets = nil;PresetDesk.shared.close()
                let previousQueue = store.local.queue, previousDisplays = store.displays
                switch name {
                case _ where name.hasPrefix("Compact Full"):
                    for index in 0..<12 {
                        var busy = Session(agent:.codex,folder:"/Projects/Orchard",title:"Task \(index)",phase:.working);busy.id = "busy\(index)"
                        store.sessions.append(busy)
                    }
                case "Compact Waiting": store.requests = [Request(agent:.codex,folder:"/Projects/Orchard",name:"Run this command?",details:"npm run build",decide:{_,_ in})]
                case "Completion timing": store.displays = [];store.alerts = true
                case "Queue order","Queue editor":
                    store.local.queue = ["Add a keyboard shortcut","Keep the existing shortcut too","Update the tests"].map { Turn(session:store.sessions[0],text:$0) }
                    if name == "Queue editor" {store.editQueued(store.local.queue[1].id)}
                case "Recent projects":
                    store.sessionsTab = .projects;store.activityRange = .threeDays
                    store.local.spaces = [Space(name:"Client work",folders:["/Projects/Harbor"])]
                case "New Activity": store.detailTab = .steps
                case "New Conversation": store.detailTab = .conversation
                case "New Working": store.selected = store.sessions[0].id;store.draft = "Also keep the old shortcut"
                case "New Planned": store.local.planned = [store.sessions[1].id];store.sessions[1].context = 172_000;store.sessions[1].contextWindow = 200_000
                case "New Menu": store.local.names = [store.sessions[1].id:"Offline sync"];store.local.pins = [store.sessions[1].id]
                case "New Plan":
                    var ask = Request(agent:.claude,folder:"/Projects/Fieldnotes",name:"Claude has a plan",details:"",decide:{_,_ in})
                    ask.plan = "# Make sync safe offline\n\n1. Move the queue into `Queue.swift`\n2. Retry three times, then ask\n3. Add tests for a lost connection\n\n**Not included:** the settings page."
                    store.requests = [ask]
                case "New Projects": store.sessionsTab = .projects;store.local.spaces = [Space(name:"Client work",folders:["/Projects/Harbor"]),Space(name:"Own apps",folders:["/Projects/Orchard"])]
                case "New Folders": store.also = ["/Projects/Orchard-server"];store.planFirst = true;store.separate = true;store.draft = "Send the selection to the server";store.local.setups = ["/Projects/Orchard":"npm ci && cp .env.example .env"]
                case "New Several": store.rivals = [.claude,.codex,.grok];store.draft = "Make the gallery scroll smoothly"
                case "New Fork": store.fork = Fork(session:store.sessions[1],mark:"a",label:"The queue keeps edits made offline.");store.folder = "/Projects/Fieldnotes";store.draft = "Try it with a database instead"
                case "New Link": store.draft = "Fix the failing test in the gallery";store.linked = store.draft
                case "New Files":
                    store.draft = "Look at @gal"
                    store.suggested = ["Sources/Gallery.swift","Sources/GalleryView.swift","Tests/GalleryTests.swift"].map { Suggestion(title:$0,text:"@"+$0) }
                case "New Agents":
                    store.sessions[0].phase = .finished
                    let made = Contest(text:"Make the gallery scroll smoothly",folder:"/Projects/Orchard",entries:[store.sessions[0].id,store.sessions[1].id],notes:["Grok: Sign in to Grok first."])
                    store.local.contests = [made];store.contestID = made.id
                case "New Draft": store.draft = "Keep the retry count in the settings file";store.attachment = URL(fileURLWithPath:"/missing/sketch.png")
                case "New Bookmarks":
                    store.detailTab = .conversation
                    let keys = ConversationMessage.index(store.sampleSteps ?? []).map(\.id)
                    store.local.sessionNotes = [store.sessions[1].id:SessionNotes(bookmarks:[keys[2],"gone-1"])]
                case "New Tags","Larger":
                    store.local.sessionNotes = [store.sessions[1].id:SessionNotes(reminder:true,tags:["release","offline sync"],bookmarks:["a"]),store.sessions[0].id:SessionNotes(tags:["release"])]
                    if name == "New Tags" {store.tagFilter = "release"}
                case "New Branch":
                    store.folder = sample;store.separate = true
                    store.copyBranch = CopyBranch.list(sample).first
                case "New Raw": store.rawReplies = true;store.detailTab = .conversation
                case "New Notes": store.replyNotes[store.sessions[1].id] = [ReplyNote(quote:"It retries three times",text:"Make this a setting, with three as the default for new projects"),ReplyNote(quote:"Then it asks you",text:"Only once a day")]
                case "New Hebrew":
                    store.sessions[1].last = "התור שומר עריכות שנעשו במצב לא מקוון.\n\n- הוא מנסה שוב **שלוש** פעמים\n- ואז הוא שואל אותך\n\n```\nnpm run sync\n```\n\nThe rest stays in English.";store.readingSize = 16
                case "New Helpers":
                    for (index,row) in [("h1",1),("h2",-1),("h3",-2)].enumerated() {
                        var child = Session(started:Date(timeIntervalSinceNow:-300),agent:.claude,folder:"/Projects/Fieldnotes",title:"Check part \(index+1) of the queue",tokens:4200*(index+1),phase:index == 0 ? .working:.finished,time:Date(timeIntervalSinceNow:-60))
                        child.id = row.0;child.parent = index == 0 ? store.sessions[1].id:"h\(index)"
                        store.sessions.append(child)
                    }
                case "New Colors": store.local.projectColors = ["/Projects/Orchard":"green","/Projects/Fieldnotes":"blue","/Projects/Harbor":"red"]
                case "New Archive": store.local.archived = [store.sessions[1].id:Date(),store.sessions[3].id:Date()];store.showArchived = true
                case "New Open Steps": store.expandSteps = true;store.detailTab = .steps
                case "New Presets":
                    store.local.presets = [ModelPreset(name:"Deep review",agent:.claude,model:"claude-opus-5-6",effort:"high"),ModelPreset(name:"Quick fixes with a longer name",agent:.codex)]
                    PresetDesk.shared.part = .list
                case "New Range": store.sessions[1].folder = sample
                case "New Pins": store.local.names = [store.sessions[3].id:"Snapshot baseline"];store.local.pins = [store.sessions[3].id]
                default: break
                }
                // These sections sit below the fold in Settings.
                let sections = VStack(alignment:.leading,spacing:14) {if name == "Sounds" {SoundSettings(store:store)} else if name == "New Choices" {PanelSettings(store:store);Divider();ReadingSettings(store:store);ProjectSettings(store:store);TerminalSetting(store:store)} else if name == "New Options" {BackupSetting(store:store)} else if name == "Causes" {LimitCausesView(store:store)} else {MachinesView(store:store);Divider();PhoneSettings(store:store)}}
                    .font(.system(size:13)).foregroundStyle(.white).toggleStyle(.switch).tint(mint).padding(20).frame(width:size.width,height:size.height,alignment:.top).background(.black)
                let h = NSHostingView(rootView:["Reach Settings","Sounds","Causes","New Options","New Choices"].contains(name) ? AnyView(sections):isPeek ? AnyView(Peek(store:store,layout:peek,playback:PeekPlayback())) : AnyView(Panel(store:store,layout:layout)))
                let win = NSWindow(contentRect:NSRect(origin:retina.frame.origin,size:size),styleMask:.borderless,backing:.buffered,defer:false)
                win.isOpaque = false
                win.backgroundColor = .clear
                h.sizingOptions = []
                win.contentView = h
                h.appearance = NSAppearance(named:.darkAqua)
                h.frame = NSRect(origin:.zero,size:size)
                h.layoutSubtreeIfNeeded()
                if name.hasPrefix("New ") || ["Setup","Changes","Notes","Linear","Undo","Tests","Pull","Merge"].contains(name) {win.orderBack(nil);RunLoop.main.run(until:Date(timeIntervalSinceNow:0.8));h.layoutSubtreeIfNeeded()}
                // A page that needs more room than the panel gives it is a mistake, even while it is hidden.
                for (page,more) in Fitted.wide.sorted(by:{ $0.key < $1.key }) {print("WIDE \(label)-\(name): \(page) by \(Int(more.rounded(.up)))");tooWide += 1}
                Fitted.wide = [:]
                for scroll in scrollers(h) where scroll.hasVerticalScroller || scroll.documentView.map({ $0.frame.height > scroll.contentView.bounds.height+1 }) == true {
                    let more = (scroll.documentView?.frame.width ?? 0)-scroll.contentView.bounds.width
                    if more > 0.5 {print("WIDE \(label)-\(name): a list by \(Int(more.rounded(.up)))");tooWide += 1}
                }
                if let rep = h.bitmapImageRepForCachingDisplay(in:h.bounds) {
                    h.cacheDisplay(in:h.bounds,to:rep)
                    try! rep.representation(using:.png,properties:[:])?.write(to:out.appendingPathComponent("\(label)-\(name).png"))
                }
                // An open window keeps drawing and slows every page after it.
                win.isReleasedWhenClosed = false;win.contentView = nil;win.close()
                store.local.queue = previousQueue;store.queueDrafts = [:];store.displays = previousDisplays
                store.sessions = original;store.tasksTab = .board
            }
        }
        print(tooWide == 0 ? "Every page fits":"\(tooWide) pages are too wide")
        if let copy {_ = Git.act(copy.project,["worktree","remove","--force",copy.path]);_ = Git.act(copy.project,["branch","-D",copy.branch])}
        exit(tooWide == 0 ? 0:1)
    }
}
