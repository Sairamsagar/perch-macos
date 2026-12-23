import SwiftUI

/// What the agents did in one stretch of time, for a stand-up or a weekly note.
struct Recap: Equatable {
    enum Span: String, CaseIterable, Identifiable {
        case today = "Today", yesterday = "Yesterday", week = "This week"
        var id: String { rawValue }
        func range(now: Date = .now,calendar: Calendar = .current) -> Range<Date> {
            let day = calendar.startOfDay(for:now)
            switch self {
            case .today: return day..<now.addingTimeInterval(1)
            case .yesterday: return calendar.date(byAdding:.day,value:-1,to:day)!..<day
            case .week: return (calendar.dateInterval(of:.weekOfYear,for:now)?.start ?? day)..<now.addingTimeInterval(1)
            }
        }
    }
    struct Row: Identifiable, Equatable {
        var folder: String
        var name = ""
        /// What each session was asked, newest first.
        var asked = [String]()
        var agents = [Agent]()
        var tokens = 0
        var cost = 0.0
        /// The user's own commits, from Git.
        var commits = [String]()
        var id: String { folder }
    }
    var rows = [Row]()

    static func make(_ span: Span,sessions: [Session],usage: [UsageRow],folder place: (String)->String,name: (Session)->String?,now: Date = .now) -> Recap {
        let range = span.range(now:now)
        var rows = [String:Row]()
        func row(_ folder: String,_ change: (inout Row)->Void) {
            var one = rows[folder] ?? Row(folder:folder,name:URL(fileURLWithPath:folder).lastPathComponent)
            change(&one);rows[folder] = one
        }
        for used in usage where range.contains(used.day) && !used.folder.isEmpty {
            row(place(used.folder)) {$0.tokens += used.usage.fresh;$0.cost += used.cost.estimate}
        }
        // A session counts when any part of it falls in the range.
        for session in sessions.sorted(by:{ $0.time > $1.time }) where session.parent.isEmpty && !session.folder.isEmpty && session.time >= range.lowerBound && session.started < range.upperBound {
            row(place(session.folder)) { one in
                let text = name(session) ?? session.title.split(whereSeparator:\.isNewline).first.map(String.init) ?? ""
                if !text.isEmpty,!one.asked.contains(text) {one.asked.append(text)}
                if !one.agents.contains(session.agent) {one.agents.append(session.agent)}
            }
        }
        return Recap(rows:rows.values.filter { !$0.asked.isEmpty || $0.tokens > 0 }.sorted { ($0.asked.count,$0.tokens,$1.name) > ($1.asked.count,$1.tokens,$0.name) })
    }
    /// Subjects of the commits the user made in that time, on any branch.
    static func commits(_ folder: String,_ range: Range<Date>) -> [String] {
        guard let mail = Git.text(Git.read(folder,["config","user.email"])),!mail.isEmpty else {return []}
        let read = Git.read(folder,["log","--branches","--no-merges","--fixed-strings","--author="+mail,"--since=@\(Int(range.lowerBound.timeIntervalSince1970))","--until=@\(Int(range.upperBound.timeIntervalSince1970)-1)","--max-count=100","--format=%s"],seconds:10,limit:200_000)
        return Git.text(read)?.split(whereSeparator:\.isNewline).map(String.init) ?? []
    }
    func markdown(_ title: String) -> String {
        var out = ["## "+title]
        for row in rows {
            var lines = ["### "+row.name]
            lines += row.asked.prefix(12).map { "- "+String($0.prefix(160)) }
            if row.asked.count > 12 {lines.append("- and \(row.asked.count-12) more")}
            if !row.commits.isEmpty {lines.append("\nCommits:");lines += row.commits.prefix(20).map { "- "+$0 }}
            out.append(lines.joined(separator:"\n"))
        }
        return out.joined(separator:"\n\n")+"\n"
    }
}

struct RecapView: View {
    let store: Store
    @LocalState private var span = Recap.Span.today
    @LocalState private var commits = [String:[String]]()
    @LocalState private var open: String?
    var body: some View {
        var recap = Recap.make(span,sessions:store.sessions,usage:store.usageRows,folder:store.settingsFolder,name:store.name)
        for index in recap.rows.indices {recap.rows[index].commits = commits[recap.rows[index].folder] ?? []}
        let made = recap
        return ScrollView {
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:6) {
                    ForEach(Recap.Span.allCases) { choice in Button(choice.rawValue) {span = choice}.buttonStyle(Press(primary:span == choice)) }
                    Spacer()
                    Button("Copy as text") {store.copy(made.markdown(span.rawValue))}.buttonStyle(Press()).disabled(made.rows.isEmpty)
                }
                if made.rows.isEmpty {
                    Text(store.loadingUsage || store.reading ? "Reading your sessions…":"No agent worked \(span == .week ? "this week":span.rawValue.lowercased()).").foregroundStyle(muted).padding(.vertical,18).frame(maxWidth:.infinity)
                } else {
                    let tokens = made.rows.reduce(0) { $0+$1.tokens }, cost = made.rows.reduce(0) { $0+$1.cost }
                    HStack(spacing:7) {
                        figure("\(made.rows.reduce(0) { $0+$1.asked.count })","Tasks");figure("\(made.rows.reduce(0) { $0+$1.commits.count })","Commits")
                        figure(tokens.formatted(.number.notation(.compactName)),"New tokens");figure(money(cost,exact:false),"API value")
                    }
                    ForEach(made.rows) {row($0)}
                    Text("Commits are your own, on any branch of the project. API value is what the tokens would cost through the API. It isn’t a charge to your plan.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
                }
            }.font(.system(size:12)).padding(.trailing,4)
        }
        .onAppear {store.loadUsage()}
        .task(id:span.rawValue+made.rows.map(\.folder).sorted().joined(separator:"\n")) {
            let folders = made.rows.map(\.folder).filter { Remote.split($0) == nil }, range = span.range()
            commits = await Task.detached(priority:.utility) {Dictionary(uniqueKeysWithValues:folders.prefix(30).map { ($0,Recap.commits($0,range)) })}.value
        }
    }
    private func figure(_ value: String,_ label: String) -> some View {
        VStack(alignment:.leading,spacing:1) {
            Text(value).font(.system(size:17,weight:.semibold)).monospacedDigit()
            Text(label).font(.system(size:11)).foregroundStyle(muted)
        }.lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,10).padding(.vertical,8).surface(11)
    }
    private func row(_ row: Recap.Row) -> some View {
        let all = open == row.folder, count = all ? 40:3
        return VStack(alignment:.leading,spacing:6) {
            HStack(spacing:7) {
                Text(verbatim:row.name).font(.system(size:13,weight:.semibold)).lineLimit(1)
                ForEach(row.agents) {AgentIcon(agent:$0,size:14,tile:false)}
                Spacer(minLength:4)
                if row.tokens > 0 {Text(row.tokens.formatted(.number.notation(.compactName))+" tokens").foregroundStyle(muted)}
                if row.cost > 0 {Text(money(row.cost,exact:false)).foregroundStyle(muted)}
            }.monospacedDigit()
            ForEach(row.asked.prefix(count),id:\.self) {Text(verbatim:$0).lineLimit(all ? 3:1).foregroundStyle(Color(white:0.85))}
            ForEach(Array(row.commits.prefix(count).enumerated()),id:\.offset) { _,text in
                HStack(spacing:6) {Image(systemName:"checkmark.seal").foregroundStyle(mint);Text(verbatim:text).lineLimit(1)}
            }
            let hidden = max(0,row.asked.count-count)+max(0,row.commits.count-count)
            if hidden > 0 || all {Button(all ? "Show less":"\(hidden) more") {open = all ? nil:row.folder}.buttonStyle(.plain).font(.caption).foregroundStyle(muted)}
        }.padding(11).frame(maxWidth:.infinity,alignment:.leading).surface(13)
    }
}
