import SwiftUI
typealias LocalState<T> = SwiftUI.State<T>
let mint = Color(red:0.49,green:0.93,blue:0.80)
let amber = Color(red:1,green:0.76,blue:0.42)
let danger = Color(red:1,green:0.36,blue:0.34)
let muted = Color(red:0.66,green:0.68,blue:0.71)
let secondaryInk = Color(red:0.52,green:0.55,blue:0.6)
let card = Color(red:0.094,green:0.102,blue:0.12)
let hairline = Color.white.opacity(0.075)
let canvas = Color(red:0.046,green:0.050,blue:0.062)

/// Keep original vector representations in memory. AppKit rasterizes for the host display.
enum Artwork {
    static let all:[String:NSImage] = {
        let root = Bundle.main.resourceURL!.appendingPathComponent("Assets")
        let names = Agent.allCases.map{"Providers/"+$0.cli} + ["Quindeo"]
        var result = [String:NSImage]()
        for name in names {
            // CoreSVG renders the Antigravity filter mask at low resolution.
            // A lossless render of this vector keeps the gradient crisp at 2×.
            let ext = name == "Providers/agy" ? ".png":".svg"
            guard let image = NSImage(contentsOf:root.appendingPathComponent(name+ext)) else {continue}
            result[name] = image
        }
        return result
    }()
}
struct Mark:View {
    var name:String = "Quindeo"
    var size:CGFloat = 22
    var body:some View {
        Group {
            if let image = Artwork.all[name] {
                Image(nsImage:image).renderingMode(.original).resizable().interpolation(.high).scaledToFit()
            } else {Text("?").foregroundStyle(amber)}
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
struct AgentIcon:View {
    let agent:Agent
    var size:CGFloat = 34
    var tile = true
    var body:some View {
        Mark(name:"Providers/"+agent.cli,size:tile ? size*0.66:size)
            .frame(width:size,height:size)
            .background(tile ? Color.white.opacity(0.045):.clear,in:RoundedRectangle(cornerRadius:size*0.29))
            .overlay(RoundedRectangle(cornerRadius:size*0.29).strokeBorder(tile ? hairline:.clear,lineWidth:0.6))
            .accessibilityElement().accessibilityLabel(agent.rawValue)
    }
}
struct TilePress:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration)->some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.978:1)
            .opacity(configuration.isPressed ? 0.75:1)
            .animation(reduced ? nil:.smooth(duration:0.135),value:configuration.isPressed)
    }
}
struct Press:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:12,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.87)
            .foregroundStyle(primary ? Color(red:0.01,green:0.12,blue:0.1):Color.white)
            .padding(.horizontal,11).frame(height:30)
            .background(primary ? mint:Color.white.opacity(0.08),in:RoundedRectangle(cornerRadius:9))
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(.white.opacity(primary ? 0.2:0.095),lineWidth:0.75))
            .opacity(enabled ? (configuration.isPressed ? 0.65:1):0.43)
            .scaleEffect(configuration.isPressed && !reduced ? 0.97:1).animation(reduced ? nil:.smooth(duration:0.12),value:configuration.isPressed)
    }
}
struct Glyph:View {
    let name:String
    let hint:String
    var color:Color = muted
    let action:()->Void
    @LocalState private var hover = false
    init(_ name:String,_ hint:String,_ color:Color = muted,action:@escaping()->Void) {
        self.name = name; self.hint = hint; self.color = color; self.action = action
    }
    var body:some View {
        Button(action:action) {
            Image(systemName:name).font(.system(size:13,weight:.medium)).frame(width:26,height:26)
                .foregroundStyle(hover ? Color.white:color).background(.white.opacity(hover ? 0.11:0),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(hint).accessibilityLabel(hint).onHover { hover = $0 }
    }
}
struct Dot:View {
    var color:Color = mint
    var body:some View { Circle().fill(color).frame(width:6,height:6).shadow(color:color.opacity(0.29),radius:4) }
}
struct Caption:View {
    let label:String
    init(_ label:String) {self.label = label}
    var body:some View {
        Text(label.uppercased()).font(.system(size:10,weight:.semibold)).tracking(0.8).foregroundStyle(secondaryInk)
    }
}
extension View {
    func surface(_ radius:CGFloat = 14,hover:Bool = false)->some View {
        self.background(hover ? Color(white:0.16):card,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(.white.opacity(hover ? 0.15:0.06),lineWidth:0.7))
    }
}

/// Gives a page exactly the room there is. A page that needs more can't widen the panel, so nothing else moves or gets cut off.
struct Fitted: Layout {
    var name = ""
    #if QUINDEO_TEST
    /// Pages that asked for more width than they got, with the difference.
    nonisolated(unsafe) static var wide = [String:CGFloat]()
    #endif
    func sizeThatFits(proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) -> CGSize {
        let natural = subviews.reduce(CGSize.zero) { size,view in
            let next = view.sizeThatFits(proposal)
            return CGSize(width:max(size.width,next.width),height:max(size.height,next.height))
        }
        return CGSize(width:proposal.width ?? natural.width,height:proposal.height ?? natural.height)
    }
    func placeSubviews(in bounds: CGRect,proposal: ProposedViewSize,subviews: Subviews,cache: inout ()) {
        for view in subviews {
            #if QUINDEO_TEST
            let more = view.sizeThatFits(ProposedViewSize(bounds.size)).width-bounds.width
            if more > 0.5,bounds.width > 0 {Self.wide[name] = max(more,Self.wide[name] ?? 0)}
            #endif
            view.place(at:bounds.origin,anchor:.topLeading,proposal:ProposedViewSize(bounds.size))
        }
    }
}
extension View {
    func fitted(_ name: String = "") -> some View { Fitted(name:name) {self} }
}

extension String {
    /// A name for a menu's title, which can't shrink by itself.
    func shortened(_ most: Int) -> String {
        guard count > most else {return self}
        return prefix((most-1)/2)+"…"+suffix(most-1-(most-1)/2)
    }
}
