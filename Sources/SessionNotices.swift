import SwiftUI

/// Plans an agent asked about in this run of Quindeo, with the message that led to each.
enum OfferedPlan {
    nonisolated(unsafe) static var latest = [String:(title: String,text: String)]()
    static let most = 50
    static func note(_ request: Request,title: String) {
        guard !request.plan.isEmpty,!request.sessionID.isEmpty else {return}
        if latest.count >= most {latest.removeAll()}
        latest[request.sessionID] = (title,request.plan)
    }
    /// The last reply holds the plan, unless the agent showed it in a request and closed with a short remark.
    static func text(last: String,offered: String?) -> String {
        let last = last.trimmingCharacters(in:.whitespacesAndNewlines), offered = offered?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        return offered.count > last.count ? offered:last
    }
    static func message(_ plan: String) -> String { "Carry out this plan:\n\n"+plan }
}

extension Store {
    func planText(_ session: Session) -> String {
        // One from an earlier message is out of date.
        let offered = OfferedPlan.latest[session.id].flatMap { $0.title == session.title ? $0.text:nil }
        return OfferedPlan.text(last:session.last,offered:offered)
    }
    /// Opens a new chat with the plan as a message to edit. Nothing is sent.
    func carryOutFresh(_ session: Session) {
        let plan = planText(session), kept = options(for:session.id), issue = local.issues?[session.id]
        guard !plan.isEmpty else {return}
        startNew(session.agent)
        if let remote = Remote.split(session.folder) {choose(machine:remote.host);agent = session.agent;remoteFolder = remote.path}
        else {folder = session.folder}
        load(kept)
        planFirst = false
        draft = OfferedPlan.message(plan)
        // Keeps it in the same folder, without another separate copy.
        continuing = session.agent
        chosenIssue = issue
    }
}

/// What the user should know about a chat before going on with it.
struct SessionNotices: View {
    let store: Store
    let session: Session
    var body: some View {
        if store.planned(session) {plan}
        if session.agent == .claude,let old = store.movedFrom[session.id] {moved(old)}
    }
    private var plan: some View {
        let text = store.planText(session)
        return VStack(alignment:.leading,spacing:8) {
            Text("This was only a plan. The agent changed nothing.").foregroundStyle(mint).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:7) {
                Button("Copy plan") {store.copy(text)}.buttonStyle(Press()).disabled(text.isEmpty)
                Button("Carry out in a new chat") {store.carryOutFresh(session)}.buttonStyle(Press()).disabled(text.isEmpty).help("Starts without this chat’s history. You can edit the plan before you send it")
                Spacer(minLength:2)
                Button("Carry out the plan") {store.carryOut(session)}.buttonStyle(Press(primary:true)).disabled(!session.resumable || !store.reachable(session.agent,session.host))
            }
        }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(mint.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
    }
    private func moved(_ old: String) -> some View {
        HStack(spacing:8) {
            Text(verbatim:"This project moved from "+old.replacingOccurrences(of:home,with:"~").shortened(60)+". Claude Code finds a chat by its first folder, so this one can’t go on here.")
                .font(.system(size:12)).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:4)
            Button("Start fresh with a summary") {store.handOff(session,to:session.agent)}.buttonStyle(Press(primary:true)).fixedSize()
        }.padding(10).background(amber.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
    }
}
