import SwiftUI
struct SettingsView:View {
    @Bindable var store:Store
    let playback: TrayPlayback
    @LocalState var pendingConnection:Agent?
    @LocalState var connectionMessage = ""
    @LocalState var enabling = false
    let connections = Connections()
    @LocalState private var status:[Agent:(connected:Bool,update:Bool)] = [:]
    @LocalState private var revision = 0
    private func loadStatus() async {
        let reader = connections
        let result = await Task.detached(priority:.utility) {
            Dictionary(uniqueKeysWithValues:Agent.allCases.filter{$0.settings != nil}.map {
                ($0,(reader.connected($0),reader.needsUpdate($0)))
            })
        }.value
        if !Task.isCancelled {status = result}
    }

    var body:some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:14) {
                HoverSetting(store:store)
                DisplaySettings(store:store)
                HStack {Text("Show an animated companion");Spacer();Toggle("Show an animated companion",isOn:$store.useCompanion).labelsHidden()}
                if store.useCompanion {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:7),spacing:6){
                    ForEach(names.indices,id:\.self) { i in
                        Button {store.bird = i;store.useCompanion = true} label:{
                            VStack(spacing:3) {
                                Companion(index:i,mood:i == store.bird ? .working:.idle,animated:i == store.bird && store.screen == .settings && playback.visible).frame(width:34,height:32)
                                Text(names[i]).font(.caption2).foregroundStyle(i == store.bird ? mint:muted)
                            }.frame(maxWidth:.infinity).padding(.vertical,5).background(store.bird == i ? card:.clear,in:RoundedRectangle(cornerRadius:9))
                        }.buttonStyle(.plain)
                    }
                }
                }
                HStack {Text("Show recent sessions from local agent logs");Spacer();Toggle("Show recent sessions from local agent logs",isOn:$store.watch).labelsHidden()}
                HStack {Text("Expand when a session finishes");Spacer();Toggle("Expand when a session finishes",isOn:$store.alerts).labelsHidden()}
                if store.alerts {
                    HStack {
                        Text("Keep the panel open")
                        Spacer()
                        Picker("Keep the panel open after a session finishes",selection:$store.completionDuration) {
                            ForEach(CompletionDuration.allCases,id:\.self) { Text($0.label).tag($0) }
                        }.labelsHidden().pickerStyle(.menu).fixedSize()
                    }
                }
                PanelSettings(store:store)
                SoundSettings(store:store)
                Divider()
                ReadingSettings(store:store)
                Divider()
                HStack {
                    Text("Show plan usage in the strip")
                    Spacer()
                    Menu {
                        Button("Automatic") {store.stripUsage = "auto"}
                        ForEach(store.planSources) { source in Button(source.fullTitle) {store.stripUsage = source.key} }
                        Divider()
                        Button("Off") {store.stripUsage = "off"}
                    } label: {
                        HStack(spacing:6) {
                            Text(store.stripSelectionTitle.shortened(28)).lineLimit(1)
                            Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                        }.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Plan usage in the strip")
                }
                HStack {Text("Show your four most used agents in the strip");Spacer();Toggle("Show your four most used agents in the strip",isOn:$store.showTopAgents).labelsHidden()}
                HStack {Text("Usage layout, also used in the strip");Spacer();DesignMenu(store:store)}
                Text("Automatic shows the four agents you used most lately. With those off, it follows the working agent, or the limit closest to running out. Press ⌥⌘U in the panel to cycle available plans. Selecting one replaces the four agents until you return to Automatic.").font(.caption).foregroundStyle(muted)
                AlertSetting(store:store)
                HStack {Text("Continue stopped work after a limit resets");Spacer();Toggle("Continue stopped work after a limit resets",isOn:$store.autoContinue).labelsHidden()}
                Text("Sends “Continue where you left off.” once to each session that a plan limit stopped. It uses your plan while you’re away. Requests still wait for you.")
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                HStack {Text("Keep this Mac awake while agents work");Spacer();Toggle("Keep this Mac awake while agents work",isOn:$store.keepAwake).labelsHidden()}
                Text("The display can still turn off. Closing the lid still puts a MacBook to sleep.").font(.caption).foregroundStyle(muted)
                TrustSetting(store:store)
                RestoreSetting(store:store)
                WorkspaceSetting()
                ProjectSettings(store:store)
                TerminalSetting(store:store)
                HStack {Text("Check plan usage every 10 minutes");Spacer();Toggle("Check plan usage every 10 minutes",isOn:$store.trackPlans).labelsHidden()}
                HStack {Text("Keep images viewed by connected agents");Spacer();Toggle("Keep images viewed by connected agents",isOn:Binding(get:{store.local.keepImages},set:store.keepScreenshots)).labelsHidden()}
                Text("Turning this off deletes Quindeo’s saved copies of viewed images. Photos sent directly stay in Inbox.").font(.caption).foregroundStyle(muted)
                Divider()
                HStack {
                    VStack(alignment:.leading,spacing:2) {
                        Text("Agent setup").font(.headline)
                        Text("Share instructions, skills and connectors between Claude Code and Codex.").font(.caption).foregroundStyle(muted)
                    }
                    Spacer()
                    Button("Open") {store.screen = .setup}.buttonStyle(Press())
                }
                Divider()
                MachinesView(store:store)
                ForwardsView(store:store)
                Divider()
                PhoneSettings(store:store)
                Divider()
                Text("Terminal connections").font(.headline)
                Text(store.ready ? "Optional for external CLI sessions. Keep Quindeo in this location after connecting." : "Terminal bridge unavailable. Chats started here still work.").foregroundStyle(muted)
                if !connectionMessage.isEmpty { Text(connectionMessage).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true) }
                if let target = pendingConnection {
                    VStack(alignment:.leading,spacing:8) {
                        Text(enabling ? "Enable Quindeo hooks for \(target.rawValue)?" : "Remove this Quindeo hook from \(target.rawValue)?").bold()
                        Text("Quindeo will back up the existing file beside it, then update \(connections.path(target).path).").foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button("Cancel") { pendingConnection = nil }.buttonStyle(Press())
                            Button(enabling ? "Confirm connection":"Remove hook") {
                                do {
                                    try connections.set(target,enabled:enabling)
                                    revision += 1
                                    connectionMessage = enabling && target == .codex ? "Restart Codex and review the hook with /hooks." : "Updated. Restart the CLI to apply."
                                } catch { connectionMessage = error.localizedDescription }
                                pendingConnection = nil
                            }.buttonStyle(Press(primary:true))
                        }
                    }.padding(10).background(card,in:RoundedRectangle(cornerRadius:12))
                }
                ForEach(Agent.allCases.filter{$0.settings != nil},id:\.self) { agent in
                    HStack {
                        AgentIcon(agent:agent)
                        VStack(alignment:.leading) {
                            Text(agent.rawValue).bold()
                            Text("~/"+(agent.settings ?? "")).foregroundStyle(muted).font(.caption)
                        }
                        Spacer()
                        Glyph("doc.on.doc","Copy hook JSON") { store.copy(Bridge.config(agent)) }
                        let connected = status[agent]?.connected ?? false
                        if status[agent]?.update == true {
                            Button("Update"){connectionMessage = "";enabling = true;pendingConnection = agent}.buttonStyle(Press(primary:true))
                        }
                        Button(connected ? "Disconnect":"Connect") {
                            connectionMessage = ""; enabling = !connected; pendingConnection = agent
                        }.buttonStyle(Press()).disabled(status[agent] == nil || (!store.ready && !connected))
                    }
                }
                Divider()
                Text("Direct connections").font(.headline)
                Text("Use New chat for agents with a direct CLI connection. Grok’s optional pre-tool check can decline a tool but still respects its CLI permissions.").foregroundStyle(muted)
                ForEach(Agent.allCases.filter{$0.settings == nil},id:\.self){a in
                    Button {store.choose(a)} label:{HStack { AgentIcon(agent:a,size:28);Text(a.rawValue);Spacer();Text(!store.installed.contains(a) ? "CLI not found":"Installed").foregroundStyle(!store.installed.contains(a) ? muted:mint);Image(systemName:"chevron.right").font(.caption).foregroundStyle(muted) }.contentShape(Rectangle())}.buttonStyle(.plain)
                }
                Button("Copy quindeo shell alias"){store.copy("alias quindeo="+quoteShell(Bundle.main.executableURL!.path))}.buttonStyle(Press())
                ForEach(store.local.rules){ rule in
                    HStack {Text(rule.folder+" · "+rule.pattern);Spacer();Button("Revoke"){store.local.rules.removeAll{$0.id == rule.id};store.local.save()}.buttonStyle(Press())}
                }
                Divider()
                BackupSetting(store:store)
                Text("Quindeo \(appVersion)  ·  ⌃ ⌥ Space").font(.caption).foregroundStyle(muted)
            }.padding(.trailing,4).toggleStyle(.switch).controlSize(.small)
        }
        .task(id:store.screen == .settings ? revision:nil) {
            if store.screen == .settings {await loadStatus()}
            else {status = [:]}
        }
    }
}

private struct HoverSetting:View {
    @Bindable var store:Store
    @LocalState private var text = ""
    @FocusState private var editing:Bool
    private var valid:Bool {Store.hover(typed:text) != nil}
    private func label(_ value:Double)->String {value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))}
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:8) {
                Text("Peek on hover")
                Spacer()
                if store.peekEnabled {
                    Text("after").font(.caption).foregroundStyle(muted)
                    TextField("Seconds",text:$text).textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit()
                        .focused($editing).frame(width:52).padding(.horizontal,8).frame(height:26).surface(8)
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(editing ? (valid ? mint:amber):.clear,lineWidth:1))
                        .accessibilityLabel("Seconds before the preview opens")
                        // Each valid value applies as it is typed. Leaving the field tidies it.
                        .onChange(of:text) { _, value in
                            if let seconds = Store.hover(typed:value),seconds != store.hoverDelay {store.hoverDelay = seconds}
                        }
                        .onChange(of:editing) { _, active in if !active {text = label(store.hoverDelay)} }
                        .onSubmit {editing = false;text = label(store.hoverDelay)}
                        .onAppear {text = label(store.hoverDelay)}
                    Text("seconds").font(.caption).foregroundStyle(muted)
                }
                Toggle("Peek on hover",isOn:$store.peekEnabled).labelsHidden()
            }
            if store.peekEnabled && !text.isEmpty && !valid {
                Text("Type a number of seconds from 0.1 to 3600.").font(.caption).foregroundStyle(amber)
            }
        }
    }
}

private struct RestoreSetting:View {
    @Bindable var store:Store
    @LocalState private var confirming = false
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text("Save a restore point before each turn")
                Spacer()
                if !confirming {Button("Delete all…"){confirming = true}.buttonStyle(Press())}
                Toggle("Save a restore point before each turn",isOn:$store.restorePoints).labelsHidden()
            }
            Text("Copies changed and new files, except ignored ones, to Quindeo’s own folder on this Mac. Your Git history isn’t touched. Quindeo keeps the last 60 per project, for 14 days.")
                .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            if confirming {
                HStack {
                    Text("Delete every restore point? This can’t be undone.").foregroundStyle(amber)
                    Spacer()
                    Button("Cancel"){confirming = false}.buttonStyle(Press())
                    Button("Delete all"){confirming = false;DispatchQueue.global(qos:.utility).async {RestorePoints.deleteAll()}}.buttonStyle(Press())
                }
            }
        }
    }
}

private struct WorkspaceSetting:View {
    @LocalState private var text = Workspaces.home
    @FocusState private var editing:Bool
    private func path(_ value:String)->String {(value.trimmingCharacters(in:.whitespaces) as NSString).expandingTildeInPath}
    var body:some View {
        let valid = path(text).hasPrefix("/") && path(text).count > 1
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text("Separate copies go in")
                Spacer()
                TextField("Folder",text:$text).textFieldStyle(.plain).focused($editing).multilineTextAlignment(.trailing).padding(.horizontal,8).frame(width:270,height:26).surface(8)
                    .accessibilityLabel("Folder for separate copies")
                    .onChange(of:text) { _, value in if path(value).hasPrefix("/") && path(value).count > 1 {Workspaces.home = path(value)} }
                    .onChange(of:editing) { _, active in if !active {text = Workspaces.home} }
            }
            Text(valid ? "A project can list ignored files to copy, such as .env, in a .worktreeinclude file.":"Type a full folder path.").font(.caption).foregroundStyle(valid ? muted:amber)
        }
    }
}

private struct AlertSetting:View {
    @Bindable var store:Store
    @LocalState private var text = ""
    @FocusState private var editing:Bool
    private var valid:Bool {LimitWatch.levels(typed:text) != nil}
    private var label:String {store.alertLevels.map { $0.formatted(.number.precision(.fractionLength(0...1))) }.joined(separator:", ")}
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:8) {
                Text("Alert me about plan limits")
                Spacer()
                if store.limitAlerts {
                    Text("at").font(.caption).foregroundStyle(muted)
                    TextField("Percentages",text:$text).textFieldStyle(.plain).multilineTextAlignment(.trailing).monospacedDigit()
                        .focused($editing).frame(width:76).padding(.horizontal,8).frame(height:26).surface(8)
                        .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(editing ? (valid ? mint:amber):.clear,lineWidth:1))
                        .accessibilityLabel("Percentages used that send an alert")
                        .onChange(of:text) { _, value in
                            if let levels = LimitWatch.levels(typed:value),levels != store.alertLevels {store.alertLevels = levels}
                        }
                        .onChange(of:editing) { _, active in if !active {text = label} }
                        .onSubmit {editing = false}
                        .onAppear {text = label}
                    Text("% used").font(.caption).foregroundStyle(muted)
                }
                Toggle("Alert me about plan limits",isOn:$store.limitAlerts).labelsHidden()
            }
            if store.limitAlerts {
                Text(editing && !valid ? "Type percentages from 1 to 100, such as 75, 90.":"Also tells you when a limit you were warned about resets.")
                    .font(.caption).foregroundStyle(editing && !valid ? amber:muted)
            }
        }
    }
}

/// Every connected display has its own strip. Dragging is the quick way to
/// place one. The menus do the same by keyboard and VoiceOver.
private struct DisplaySettings:View {
    @Bindable var store:Store
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            Text("Displays").font(.headline)
            if store.displays.contains(where:\.movable) {
                Text("Drag the small Quindeo strip anywhere on a display without a notch. Each display remembers its own spot.")
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
            ForEach(store.displays) { display in row(display) }
        }
    }
    private func row(_ display:ConnectedDisplay)->some View {
        let others = store.displays.filter { $0.movable && $0.key != display.key }
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Image(systemName:display.movable ? "display":"laptopcomputer").foregroundStyle(muted).frame(width:18)
                Text(display.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:4)
                if display.movable {
                    Menu {
                        ForEach(StripAnchor.presets,id:\.name) { preset in
                            Button(preset.name) {store.displayPreferences[display.key].anchor = preset.anchor}
                        }
                    } label: {
                        HStack(spacing:6) {
                            Text(StripAnchor.name(store.displayPreferences[display.key].anchor)).lineLimit(1)
                            Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)
                        }.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .accessibilityLabel("Position on "+display.name)
                } else {
                    Text("Beside the camera").font(.caption).foregroundStyle(muted)
                }
            }
            HStack(spacing:6) {
                ForEach(StripVisibility.allCases,id:\.self) { choice in visibility(choice,display) }
            }
            if display.movable {
                HStack {
                    Text("Panel size")
                    Spacer()
                    Picker("Panel size on "+display.name,selection:$store.displayPreferences[display.key].size) {
                        ForEach(PanelSize.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().pickerStyle(.menu).fixedSize()
                }.help("Larger has more room for reading and stays clear of the menu bar and Dock. Smaller covers less of what is behind it.")
            }
            if display.movable && !others.isEmpty {
                Button("Use on every display without a notch") {
                    var all = store.displayPreferences
                    for other in others {all[other.key] = all[display.key]}
                    store.displayPreferences = all
                }.buttonStyle(.plain).font(.caption).foregroundStyle(muted)
            }
        }.padding(.horizontal,10).padding(.vertical,9).surface(11)
    }
    /// On its own with typed colors, because the compiler took 4 seconds to check it inside `row`.
    private func visibility(_ choice:StripVisibility,_ display:ConnectedDisplay)->some View {
        let selected = store.displayPreferences[display.key].visibility == choice
        let text:Color = selected ? mint:.white
        let fill:Color = selected ? mint.opacity(0.15):.white.opacity(0.06)
        let border:Color = selected ? mint.opacity(0.4):.clear
        return Button {store.displayPreferences[display.key].visibility = choice} label:{
            Text(choice.label).font(.system(size:11.5,weight:selected ? .semibold:.medium)).lineLimit(1).minimumScaleFactor(0.85)
                .foregroundStyle(text).frame(maxWidth:.infinity).frame(height:26)
                .background(fill,in:RoundedRectangle(cornerRadius:8))
                .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(border,lineWidth:0.8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityLabel(choice.label+" on "+display.name)
    }
}
