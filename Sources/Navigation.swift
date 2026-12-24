import SwiftUI
extension Page {
    var icon:String {
        switch self {
        case .next:return "checklist"
        case .sessions:return "rectangle.stack"
        case .providers:return "square.grid.2x2"
        case .inbox:return "tray"
        case .chats:return "checklist.unchecked"
        case .usage:return "chart.bar"
        case .ports:return "server.rack"
        case .simulator:return "iphone"
        case .compare:return "rectangle.split.2x1"
        }
    }
}
struct NavItem:View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let symbol:String
    let title:String
    let active:Bool
    var count:Int = 0
    var action:()->Void
    @LocalState private var hover = false
    var body:some View {
        Button(action:action) {
            HStack(spacing:8) {
                Image(systemName:symbol).font(.system(size:13,weight:.medium)).frame(width:16)
                Text(title).font(.system(size:12.5,weight:active ? .semibold:.medium)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:0)
                if count > 0 {Circle().fill(amber).frame(width:5,height:5)}
            }.foregroundStyle(active ? mint:(hover ? Color.white:muted))
                .frame(maxWidth:.infinity,minHeight:31).padding(.horizontal,9)
                .background(Color.white.opacity(hover && !active ? 0.066:0),in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).help(title).onHover { hover = $0 }
            .animation(reduced ? nil:.easeOut(duration:0.135),value:active)
            .animation(reduced ? nil:.easeOut(duration:0.09),value:hover)
            .accessibilityAddTraits(active ? .isSelected:[])
    }
}
struct Sidebar:View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let store:Store
    var layout:NotchLayout
    private let workspace:[Page] = [.next,.sessions,.inbox,.chats,.providers,.usage]
    private let utilities:[Page] = [.ports,.simulator,.compare]
    private var spacing:CGFloat {layout.dense ? 2:4}
    private var selectionY:CGFloat {
        if store.screen == .settings {return layout.bodyHeight - 18 - 31 - (layout.dense ? 0:21)}
        if let i = workspace.firstIndex(of:store.page) {return 12 + CGFloat(i)*(31+spacing)}
        let row = workspace.count + (utilities.firstIndex(of:store.page) ?? 0)
        return 12 + CGFloat(row)*(31+spacing) + 15 + spacing
    }
    var body:some View {
        VStack(alignment:.leading,spacing:spacing) {
            ForEach(workspace,id:\.self){ p in item(p) }
            Rectangle().fill(hairline).frame(height:1).padding(.vertical,7).padding(.horizontal,6)
            ForEach(utilities,id:\.self){ p in item(p) }
            Spacer(minLength:2)
            NavItem(symbol:"gearshape",title:"Settings",active:store.screen == .settings) {
                let wasOpen = store.screen == .settings;store.goHome();if !wasOpen {store.screen = .settings}
            }
            if !layout.dense {
                Text(store.shortcut ? "⌃  ⌥  Space":"Click to open")
                    .font(.system(size:10.5,weight:.medium)).frame(height:13).foregroundStyle(secondaryInk).padding(.leading,11).padding(.top,4)
            }
        }.padding(.horizontal,7).padding(.top,12).padding(.bottom,18).frame(width:layout.railWidth)
            .background(alignment:.top) {
                RoundedRectangle(cornerRadius:9).fill(mint.opacity(0.125)).frame(height:31)
                    .padding(.horizontal,7).offset(y:selectionY)
                    .animation(reduced ? nil:.smooth(duration:0.225),value:selectionY)
                    .allowsHitTesting(false)
            }
            .background(Color.white.opacity(0.018))
            .overlay(alignment:.trailing){Rectangle().fill(hairline).frame(width:0.5)}
    }
    private func item(_ p:Page)->some View {
        NavItem(symbol:p.icon,title:p.rawValue,active:store.page == p && store.screen != .settings,count:p == .inbox ? store.requests.count+store.local.queue.count:0) {
            store.navigate(p)
        }
    }
}
struct Crown:View {
    let store:Store
    var layout:NotchLayout
    let playback: TrayPlayback
    @Environment(\.accessibilityReduceMotion) var reduced
    var mood:Mood {store.mood()}
    @ViewBuilder private var status:some View {
        switch mood {
        case .waiting:
            Image(systemName:"bell.fill").foregroundStyle(amber)
            Text("\(min(99,store.requests.count))").fontWeight(.bold).fixedSize()
        case .finished: Image(systemName:"checkmark").fontWeight(.bold).foregroundStyle(mint)
        case .working:
            ActivityBars()
            Text("\(min(99,store.busy))").fontWeight(.semibold).fixedSize()
        case .failed: Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(danger)
        case .idle,.resting: Image(systemName:"chevron.down").fontWeight(.semibold).foregroundStyle(muted)
        }
    }
    var body:some View {
        let limit = layout.expanded ? nil:store.stripLimit
        return HStack(spacing:0) {
            HStack(spacing:layout.expanded ? 7:4) {
                if layout.expanded {Spacer().frame(width:7)}
                if store.useCompanion {Companion(index:store.bird,mood:mood,animated:layout.expanded && playback.visible).frame(width:24,height:23).help(store.moodText())}
                else if !layout.expanded, let agent = store.requests.first?.agent ?? store.sessions.first(where:{$0.status == .working})?.agent {
                    AgentIcon(agent:agent,size:min(19,layout.crown-7),tile:false)
                } else {Mark(size:min(layout.crown-5,layout.expanded ? 24:22))}
                if !layout.expanded && layout.split == 0 && (limit != nil || layout.row > 0) && mood != .idle {HStack(spacing:3) {status}}
                if layout.expanded {
                    Text("Quindeo").font(.system(size:15,weight:.semibold,design:.rounded)).tracking(-0.2).fixedSize()
                    if store.canCycleStrip {
                        Button {store.cycleStrip()} label:{
                            HStack(spacing:4) {
                                Image(systemName:"arrow.triangle.2.circlepath")
                                if layout.wing >= 178 {
                                    Text(store.stripUsage == "auto" ? "Auto":store.stripSelectionTitle)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                            }.font(.system(size:11,weight:.medium)).foregroundStyle(mint)
                                .padding(.horizontal,5).frame(height:23).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Cycle strip usage provider")
                            .accessibilityValue(store.stripSelectionTitle)
                            .help("Strip usage · "+store.stripSelectionTitle+" · Next provider (⌥⌘U)")
                    }
                    Spacer(minLength:0)
                } else if layout.split > 0 {
                    Spacer(minLength:0)
                    AgentRow(store:store,agents:store.topAgents.prefix(layout.split))
                }
            }.padding(.leading,layout.split > 0 ? 7:0).font(layout.expanded ? nil:.system(size:11,weight:.medium)).monospacedDigit().frame(width:layout.wing)
            Color.clear.frame(width:layout.gap).allowsHitTesting(false)
            HStack(spacing:3) {
                if layout.expanded {
                    Spacer(minLength:0)
                    if layout.wing >= 155 && store.busy > 0 {
                        HStack(spacing:5) { Dot();Text("\(store.busy) active").font(.system(size:11,weight:.medium)).monospacedDigit().foregroundStyle(muted) }
                            .padding(.trailing,6)
                    }
                    Glyph(store.pinned ? "pin.fill":"pin","Keep open",store.pinned ? mint:muted){store.pinned.toggle()}
                    Glyph("xmark","Collapse"){store.hide()}
                    Spacer().frame(width:11)
                } else if layout.split > 0 {
                    AgentRow(store:store,agents:store.topAgents.dropFirst(layout.split))
                    Spacer(minLength:0)
                    if mood != .idle {status}
                } else if layout.row > 0 {
                    AgentRow(store:store,agents:store.topAgents[...])
                } else if let limit {
                    StripUsage(store:store,source:limit.source,window:limit.window)
                } else {status}
            }.padding(.trailing,layout.split > 0 ? 7:0).font(.system(size:11,weight:.medium)).monospacedDigit().frame(width:layout.wing+layout.row)
        }.frame(height:layout.crown).background(Color.black)
    }
}
struct Heading:View {
    let title:String
    var count:Int? = nil
    var body:some View {
        HStack(spacing:8) {
            Text(title).font(.system(size:21,weight:.semibold)).tracking(-0.65)
            if let count {
                Text(String(count)).font(.system(size:11,weight:.semibold)).foregroundStyle(muted)
                    .padding(.horizontal,6).frame(height:19).background(.white.opacity(0.075),in:Capsule())
            }
            Spacer(minLength:2)
        }
    }
}

private struct ActivityBars:View {
    var body:some View {
        HStack(spacing:2) {
            ForEach([5.0, 13.0, 8.0], id:\.self) { height in
                Capsule().fill(mint).frame(width:2.3,height:height)
            }
        }.frame(height:13).accessibilityHidden(true)
    }
}
