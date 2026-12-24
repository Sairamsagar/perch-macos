import SwiftUI

/// Sessions out of sight. Only Quindeo's own list changes; no log is moved or edited.
enum Archive {
    /// A session taken out of the archive has its date under this prefix, so the rule for quiet ones
    /// leaves it alone until it is used again. Without the prefix the date is when it was put away.
    static let back = "restored:"
    static let most = 500

    /// Whether a session did something after that moment.
    static func later(_ time: Date,than date: Date) -> Bool { time.timeIntervalSince(date) >= 1 }
    /// `busy` sessions are never archived. `needed` ones only when the user says so.
    static func holds(_ session: Session,_ entries: [String:Date],days: Int,busy: Bool,needed: Bool,now: Date) -> Bool {
        if busy {return false}
        if let put = entries[session.id],!later(session.time,than:put) {return true}
        guard days > 0,!needed,now.timeIntervalSince(session.time) > Double(days)*86400 else {return false}
        return entries[back+session.id].map { later(session.time,than:$0) } ?? true
    }
    /// Drops dates that newer activity has overtaken, and forgets unknown sessions once there are many.
    /// `complete` is false while logs are still being read.
    static func pruned(_ entries: [String:Date],_ sessions: [Session],complete: Bool) -> [String:Date] {
        let times = Dictionary(sessions.map { ($0.id,$0.time) }) { a,_ in a }
        return entries.filter { key,date in
            let id = key.hasPrefix(back) ? String(key.dropFirst(back.count)):key
            if let time = times[id] {return !later(time,than:date)}
            return !complete || entries.count <= most
        }
    }
}

extension Store {
    /// Work that is going on, waits, or that the user keeps in view.
    private var busySessions: Set<String> {
        var busy = Set(local.queue.map(\.session.id)+requests.map(\.sessionID)+(local.pins ?? [])+runs.values.map(\.session.id))
        busy.formUnion(checkProcesses.keys)
        for (id,notes) in local.sessionNotes ?? [:] where notes.reminder {busy.insert(id)}
        for session in sessions where session.status == .working {
            busy.insert(session.id)
            if !session.parent.isEmpty {busy.insert(session.parent)}
        }
        return busy
    }
    func archivedIDs(at now: Date = .now,days: Int? = nil) -> Set<String> {
        let entries = local.archived ?? [:], days = days ?? archiveDays
        guard days > 0 || !entries.isEmpty else {return []}
        let busy = busySessions, needed = days > 0 ? neededSessions:[]
        let away = Set(sessions.lazy.filter { Archive.holds($0,entries,days:days,busy:busy.contains($0.id),needed:needed.contains($0.id),now:now) }.map(\.id))
        // Helpers go where the session that started them goes, unless the user put one away.
        let helpers = sessions.filter { !$0.parent.isEmpty && entries[$0.id] == nil && !busy.contains($0.id) }
        guard !helpers.isEmpty else {return away}
        let known = Set(sessions.map(\.id))
        return helpers.reduce(into:away) { all,helper in
            if away.contains(helper.parent) {all.insert(helper.id)} else if known.contains(helper.parent) {all.remove(helper.id)}
        }
    }
    /// What Sessions and Projects show: everything outside the archive, or only the archive.
    func listed(at now: Date,_ archived: Set<String>) -> [Session] {
        let recent = recentSessions(at:now)
        return archived.isEmpty && !showArchived ? recent:recent.filter { archived.contains($0.id) == showArchived }
    }
    /// Why a session has to stay in view, as the end of a sentence. Nil when it can go.
    func archiveProblem(_ session: Session) -> String? {
        if session.status == .working || runs.values.contains(where:{ $0.session.id == session.id }) {return "it is working"}
        if requests.contains(where:{ $0.sessionID == session.id }) {return "it waits for you"}
        if local.queue.contains(where:{ $0.session.id == session.id }) {return "it has a queued message"}
        if checkProcesses[session.id] != nil {return "its check is running"}
        return sessions.contains { $0.parent == session.id && $0.status == .working } ? "a helper is working":nil
    }
    func archive(_ session: Session,at now: Date = .now) {
        guard archiveProblem(session) == nil else {return}
        var all = Archive.pruned(local.archived ?? [:],sessions,complete:!reading)
        all[session.id] = max(now,session.time)
        all[Archive.back+session.id] = nil
        local.archived = all
        // Putting it away also ends what would keep it in view.
        local.pins?.removeAll { $0 == session.id }
        if var notes = local.sessionNotes?[session.id],notes.reminder {
            notes.reminder = false
            local.sessionNotes?[session.id] = notes.empty ? nil:notes
        }
        local.save()
    }
    func restore(_ session: Session,at now: Date = .now,days: Int? = nil) {
        let days = days ?? archiveDays
        var all = Archive.pruned(local.archived ?? [:],sessions,complete:!reading)
        // A helper is only back in view together with its session.
        for one in [session]+sessions.filter({ $0.id == session.parent }) {
            all[one.id] = nil
            if days > 0 && now.timeIntervalSince(one.time) > Double(days)*86400 {all[Archive.back+one.id] = max(now,one.time)}
        }
        local.archived = all.isEmpty ? nil:all
        local.save()
    }
}

/// Switches both lists to the archive and back. Hidden while nothing is in it.
struct ArchiveToggle: View {
    let store: Store
    var body: some View {
        let archived = store.archivedIDs(), on = store.showArchived
        let count = archived.isEmpty ? 0:store.recentSessions(at:.now).filter { archived.contains($0.id) && store.shows($0) }.count
        if count > 0 || on {
            Button {store.showArchived.toggle()} label:{
                HStack(spacing:4) {Image(systemName:on ? "archivebox.fill":"archivebox");Text("\(count)").monospacedDigit()}
                    .font(.system(size:11.5,weight:.medium)).foregroundStyle(on ? mint:muted).padding(.horizontal,7).frame(height:26)
                    .background(on ? mint.opacity(0.13):Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:8)).contentShape(Rectangle())
            }.buttonStyle(.plain).fixedSize().accessibilityLabel(on ? "Hide archived sessions":"Show archived sessions").accessibilityValue("\(count)")
                .accessibilityAddTraits(on ? .isSelected:[]).help(on ? "Back to your other sessions":"Show \(count) archived session"+(count == 1 ? "":"s"))
        }
    }
}

struct ArchiveLine: View {
    let store: Store
    var body: some View {
        if store.showArchived {
            HStack(spacing:6) {
                Label("Archived sessions. Newer activity brings one back.",systemImage:"archivebox.fill").font(.caption).foregroundStyle(mint).lineLimit(1)
                Glyph("xmark","Hide archived sessions") {store.showArchived = false}
                Spacer(minLength:0)
            }
        }
    }
}

struct ArchiveButton: View {
    let store: Store
    let session: Session
    let archived: Bool
    var body: some View {
        if archived {Button("Restore from the archive") {store.restore(session)}}
        else {
            let problem = store.archiveProblem(session)
            Button("Archive"+(problem.map { " (not while "+$0+")" } ?? "")) {store.archive(session)}.disabled(problem != nil)
        }
    }
}
