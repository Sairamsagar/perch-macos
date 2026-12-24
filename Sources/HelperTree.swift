import SwiftUI

/// One helper in the tree below a session.
struct HelperRow: Identifiable, Equatable {
    let session: Session
    let depth: Int
    /// Every helper below this one.
    let below: Int
    let open: Bool
    var id: String { session.id }

    /// Helpers of helpers as rows, parents first. `toggled` holds those the user opened or closed against the usual.
    /// A helper appears once, even when the logs name each other as parents.
    static func tree(_ sessions: [Session],under root: String,toggled: Set<String> = [],deepest: Int = 3) -> [HelperRow] {
        guard !root.isEmpty else {return []}
        let children = Dictionary(grouping:sessions.filter { !$0.parent.isEmpty },by:\.parent)
        // First the whole tree in order, then what is folded. Without recursion, so a long chain can't exhaust the stack.
        var seen: Set<String> = [root], all = [(session:Session,depth:Int)]()
        var stack = (children[root] ?? []).reversed().map { ($0,0) }
        while let (session,depth) = stack.popLast() {
            guard seen.insert(session.id).inserted else {continue}
            all.append((session,depth))
            stack += (children[session.id] ?? []).reversed().map { ($0,depth+1) }
        }
        // A row's helpers follow it until the depth comes back to its own.
        var below = [Int](repeating:0,count:all.count), parents = [Int]()
        for index in all.indices {
            while let last = parents.last,all[last].depth >= all[index].depth {parents.removeLast();if let up = parents.last {below[up] += below[last]+1}}
            parents.append(index)
        }
        while let last = parents.popLast() {if let up = parents.last {below[up] += below[last]+1}}
        var out = [HelperRow](), hidden: Int?
        for (index,item) in all.enumerated() {
            if let limit = hidden {if item.depth > limit {continue};hidden = nil}
            let open = below[index] > 0 && (item.depth < deepest-1) != toggled.contains(item.session.id)
            if below[index] > 0,!open {hidden = item.depth}
            out.append(HelperRow(session:item.session,depth:item.depth,below:below[index],open:open))
        }
        return out
    }
}

struct HelperTreeView: View {
    static let most = 12
    let store: Store
    let root: String
    @LocalState private var toggled = Set<String>()
    @LocalState private var all = false
    var body: some View {
        let rows = HelperRow.tree(store.sessions,under:root,toggled:toggled)
        VStack(alignment:.leading,spacing:2) {
            ForEach(all ? rows[...]:rows.prefix(Self.most)) { row($0) }
            if rows.count > Self.most {
                Button(all ? "Show fewer":"Show \(rows.count-Self.most) more") {all.toggle()}.buttonStyle(Press()).padding(.top,4)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).onChange(of:root) {all = false}
    }
    private func row(_ row: HelperRow) -> some View {
        let s = row.session, name = store.name(s) ?? s.summary.split(whereSeparator:\.isNewline).first.map(String.init) ?? s.agent.rawValue
        return HStack(spacing:4) {
            if row.below > 0 {
                Glyph(row.open ? "chevron.down":"chevron.right",row.open ? "Hide its helpers":"Show its helpers") {if toggled.remove(s.id) == nil {toggled.insert(s.id)}}
            } else {Color.clear.frame(width:26,height:26).accessibilityHidden(true)}
            Button {store.selected = s.id} label:{
                HStack(spacing:7) {
                    AgentIcon(agent:s.agent,size:15,tile:false)
                    Text(verbatim:name).lineLimit(1).truncationMode(.tail)
                    if row.below > 0,!row.open {Text("+\(row.below)").font(.caption).foregroundStyle(muted).accessibilityLabel(row.below == 1 ? "1 helper below":"\(row.below) helpers below")}
                    Spacer(minLength:4)
                    HStack(spacing:7) {
                        Text(s.status.rawValue).foregroundStyle(s.status == .working ? mint:s.status == .failed ? danger:muted)
                        Text(s.duration).foregroundStyle(muted)
                        if s.tokens > 0 {Text(s.tokenText).foregroundStyle(muted)}
                    }.font(.caption).monospacedDigit().lineLimit(1).fixedSize()
                }.frame(height:26).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open this helper").accessibilityElement(children:.combine).accessibilityValue("Level \(row.depth+1)")
        }.font(.system(size:12)).padding(.leading,CGFloat(min(row.depth,6))*16)
    }
}
