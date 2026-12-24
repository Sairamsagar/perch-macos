import SwiftUI

struct PeekLayout {
    let frame:CGRect
    let shoulder:CGFloat
    let crown:CGFloat
    let gap:CGFloat
    let radius:CGFloat = 22
    var wing:CGFloat {(frame.width-gap)/2 - shoulder}
    init(_ compact:NotchLayout) {
        let s = compact.usable
        crown = compact.crown
        gap = compact.gap
        shoulder = compact.attached ? 11:0
        let ideal = max(compact.frame.width+56,gap+206,min(436,max(400,s.width*0.27)))
        let mid = compact.frame.midX
        let width = min(s.width-12,2*(mid-floor(mid-ideal/2)))
        let height = crown+78
        frame = compact.anchor == nil ? CGRect(x:mid-width/2,y:compact.frame.maxY-height,width:width,height:height) :
            NotchLayout.surround(compact.frame,size:CGSize(width:width,height:height),in:s)
    }
}

/// Use counts and agent identity only. A hover over a shared screen should
/// never surface a prompt, a repository path or a pending command.
struct PeekSummary {
    let agent:Agent?
    let title:String
    let detail:String
    let status:String
    let attention:Bool
    init(store:Store) {
        let count = store.requests.count
        if let banner = store.banner,banner.until > .now,count == 0 {
            agent = banner.agent
            title = banner.title
            detail = banner.detail
            status = "Plan limit"
            attention = true
            return
        }
        attention = count>0
        if let request = store.requests.first {
            agent = request.agent
            title = request.agent.rawValue
            detail = count == 1 ? "One request to review":"\(count) requests to review"
            status = "Review"
        } else if let live = store.sessions.first(where:{$0.status == .working}) {
            agent = live.agent
            title = live.agent.rawValue
            let usage = live.tokens > 0 ? "  ·  "+live.tokens.formatted(.number.notation(.compactName))+" tokens":""
            detail = live.duration+" elapsed"+usage
            status = "\(store.busy) active"
        } else {
            agent = nil
            let n = store.installed.count, total = store.sessions.count
            title = n == 0 ? "Set up a provider":"\(n) provider"+(n == 1 ? "":"s")+" ready"
            detail = store.planLine ?? (total == 0 ? "Click to open Quindeo":"\(total) local session"+(total == 1 ? "":"s"))
            status = "Quindeo"
        }
    }
}

/// An illustrative ribbon, not a usage chart. Its Bézier handles move
/// independently. The animation schedule only runs while a peek is visible.
private struct Silk:View {
    let attention:Bool
    let animate:Bool
    var body:some View {
        let tint = attention ? amber:mint
        let end = attention ? Color(red:1,green:0.39,blue:0.23):Color(red:0.32,green:0.60,blue:1)
        TimelineView(.animation(minimumInterval:1.0/60,paused:!animate)) { clock in
            let t = clock.date.timeIntervalSinceReferenceDate*1.72
            Canvas { c,size in
                let w = size.width, h = size.height
                let gradient = Gradient(colors:[tint.opacity(0),tint,tint,end,end.opacity(0)])
                for i in 0...16 {
                    let n = CGFloat(i)/16
                    let a = CGFloat(sin(t+Double(n)*1.65))
                    let b = CGFloat(cos(t*0.74-Double(n)))
                    let join = CGPoint(x:w*(0.51+0.04*a),y:h*(0.57-0.16*n+0.11*b))
                    let dx = w*0.17
                    let dy = h*(0.26-0.08*n+0.19*a)
                    var p = Path()
                    p.move(to:CGPoint(x:0,y:h*(0.52+0.14*b)))
                    p.addCurve(to:join,control1:CGPoint(x:w*0.22,y:h*(1.11-0.70*n+0.23*a)),
                               control2:CGPoint(x:join.x-dx,y:join.y+dy))
                    p.addCurve(to:CGPoint(x:w,y:h*(0.48+0.12*b)),
                               control1:CGPoint(x:join.x+dx,y:join.y-dy),
                               control2:CGPoint(x:w*0.79,y:h*(0.96-0.42*n-0.4*b)))
                    c.opacity = 0.13+0.66*Double(n*n)
                    c.stroke(p,with:.linearGradient(gradient,startPoint:.zero,endPoint:CGPoint(x:w,y:0)),lineWidth:0.67)
                }
            }
        }
        .frame(width:154,height:70)
        .background {
            RadialGradient(colors:[tint.opacity(0.19),.clear],center:.center,startRadius:1,endRadius:35)
                .scaleEffect(x:1.85,y:1)
        }
        .accessibilityHidden(true)
    }
}

@Observable final class PeekPlayback {
    private(set) var visible = false
    private(set) var animateRibbon = false
    private var stopRibbon: DispatchWorkItem?

    func setVisible(_ visible: Bool) {
        guard visible != self.visible else { return }
        self.visible = visible
        stopRibbon?.cancel()
        stopRibbon = nil
        animateRibbon = visible && !ProcessInfo.processInfo.isLowPowerModeEnabled
        guard animateRibbon else { return }
        let stop = DispatchWorkItem { [weak self] in
            self?.animateRibbon = false
            self?.stopRibbon = nil
        }
        stopRibbon = stop
        DispatchQueue.main.asyncAfter(deadline:.now()+1.15,execute:stop)
    }

    deinit { stopRibbon?.cancel() }
}

struct Peek:View {
    let store:Store
    let layout:PeekLayout
    let playback:PeekPlayback
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        TimelineView(.animation(minimumInterval:1,paused:!playback.visible)) { _ in
            content(PeekSummary(store:store))
        }
    }
    private func content(_ summary:PeekSummary)->some View {
        let accent = summary.attention ? amber:mint
        return VStack(spacing:0) {
            HStack(spacing:0) {
                HStack(spacing:5){
                    Mark(size:21)
                    Text("Quindeo").font(.system(size:13,weight:.semibold,design:.rounded))
                    Spacer(minLength:0)
                }.padding(.leading,12).frame(width:layout.wing)
                Color.clear.frame(width:layout.gap)
                HStack(spacing:6){
                    Spacer(minLength:0)
                    if summary.agent != nil {
                        Dot(color:accent)
                        Text(summary.status).foregroundStyle(accent).font(.system(size:11,weight:.medium))
                    } else {
                        Text(store.shortcut ? "⌃ ⌥ Space":"Click to open").foregroundStyle(muted).font(.system(size:11,weight:.medium))
                    }
                }.padding(.trailing,14).frame(width:layout.wing)
            }.frame(height:layout.crown)
            HStack(spacing:12) {
                Group {
                    if let agent = summary.agent {
                        AgentIcon(agent:agent,size:32,tile:false)
                    } else {
                        Image(systemName:"square.grid.2x2.fill").font(.system(size:20,weight:.medium)).foregroundStyle(mint)
                    }
                }.frame(width:46,height:46)
                    .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:14))
                    .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(.white.opacity(0.13),lineWidth:0.7))
                VStack(alignment:.leading,spacing:4) {
                    Text(summary.title).font(.system(size:16,weight:.semibold)).tracking(-0.32)
                    Text(summary.detail).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color(white:0.77)).monospacedDigit()
                }.lineLimit(1).minimumScaleFactor(0.85).layoutPriority(1)
                Spacer(minLength:0)
                Image(systemName:"arrow.up.left.and.arrow.down.right").font(.system(size:13,weight:.semibold))
                    .frame(width:31,height:31).background(.black.opacity(0.6),in:Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.26),lineWidth:0.8))
            }
            .padding(.horizontal,16).frame(height:78)
            .background(alignment:.trailing) {
                Silk(attention:summary.attention,animate:playback.animateRibbon && !reduced)
                    .padding(.trailing,20).frame(width:144,alignment:.trailing)
                    .mask(LinearGradient(colors:[.clear,.white,.white],startPoint:.leading,endPoint:.trailing))
            }
            .background(LinearGradient(colors:[Color(white:0.038),accent.opacity(0.065),Color(white:0.045)],startPoint:.leading,endPoint:.trailing))
            .overlay(alignment:.top){Rectangle().fill(hairline).frame(height:0.5)}
        }
        .frame(width:layout.frame.width-2*layout.shoulder)
        .frame(width:layout.frame.width).background(.black)
        .clipShape(IslandShape(shoulder:layout.shoulder,radius:layout.radius))
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("\(summary.title), \(summary.detail). Open Quindeo")
        .accessibilityAddTraits(.isButton).accessibilityAction {store.raiseRequest();store.show(true)}
    }
}
