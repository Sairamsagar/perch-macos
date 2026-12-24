import Foundation
import CryptoKit

/// Local annotations only. Bookmarks contain no message text or log paths.
struct SessionNotes: Codable, Equatable {
    var reminder = false
    var tags = [String]()
    var bookmarks = [String]()
    var empty: Bool { !reminder && tags.isEmpty && bookmarks.isEmpty }

    static func parseTags(_ input: String) -> [String] {
        var tags = [String]()
        for part in input.split(separator:",") {
            let words = part.split(whereSeparator:\.isWhitespace).joined(separator:" ").lowercased()
            let tag = String(words.prefix(32))
            if !tag.isEmpty && !tags.contains(tag) {tags.append(tag)}
            if tags.count == 12 {break}
        }
        return tags
    }
}

/// Step numbers change when helper events arrive. Derive a stable reference
/// from provider information and the message, with a tie breaker for repeats.
struct ConversationMessage: Identifiable {
    let id: String
    let step: TimelineStep

    static func index(_ steps: [TimelineStep]) -> [Self] {
        var counts = [String:Int]()
        var messages = [Self]()
        for step in steps where step.helper.isEmpty && (step.kind == .message || step.kind == .reply) {
            let identity = [step.kind.rawValue,step.mark,step.time.map { String($0.timeIntervalSince1970) } ?? "",step.detail]
            let key = Data(SHA256.hash(data:Data(identity.joined(separator:"\0").utf8))).base64EncodedString()
            counts[key,default:0] += 1
            messages.append(Self(id:key+"-"+String(counts[key]!),step:step))
        }
        return messages
    }
}

extension Store {
    func notes(_ session: Session) -> SessionNotes { local.sessionNotes?[session.id] ?? SessionNotes() }

    func annotate(_ session: Session,_ change: (inout SessionNotes)->Void) {
        var entry = notes(session)
        change(&entry)
        if local.sessionNotes == nil {local.sessionNotes = [:]}
        local.sessionNotes?[session.id] = entry.empty ? nil:entry
        if let tagFilter,!sessionTags.contains(tagFilter) {self.tagFilter = nil}
        local.save()
    }

    var sessionTags: [String] {
        Set((local.sessionNotes ?? [:]).values.flatMap(\.tags)).sorted()
    }

    func toggleBookmark(_ key: String,in session: Session) {
        annotate(session) { entry in
            if entry.bookmarks.contains(key) {entry.bookmarks.removeAll { $0 == key }}
            else {entry.bookmarks.append(key)}
        }
    }

    func canRemind(_ session: Session) -> Bool {
        session.parent.isEmpty && session.phase == .finished && !stoppedAtLimit(session)
    }
    func markUnread(_ session: Session) {
        guard canRemind(session) else {return}
        local.reviewed?[session.id] = nil
        annotate(session) { $0.reminder = true }
    }
}
