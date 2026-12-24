import SwiftUI

/// Scope a follow-up to the same agent, account and working folder. Remote
/// sessions include the host in their folder. New chats have no thread yet.
struct ReplyDraft: Codable, Equatable {
    struct Key: Codable, Equatable {
        var id: String
        let agent: Agent
        let folder: String
        let account: String?
        init(_ session: Session) {
            id = session.id; agent = session.agent; folder = session.folder; account = session.account
        }
    }
    var key: Key
    var text: String
    var image: URL?
}

extension Store {
    func draftChanged() {
        guard draftOwner != nil else {return}
        draftWrite?.cancel()
        // Do not leave a sent or cleared message on disk, even briefly.
        if draft.isEmpty && attachment == nil {flushDraft();return}
        let work = DispatchWorkItem { [weak self] in self?.flushDraft() }
        draftWrite = work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45,execute:work)
    }

    func flushDraft() {
        draftWrite?.cancel();draftWrite = nil
        guard let key = draftOwner else {return}
        var list = local.replyDrafts ?? []
        let entry = ReplyDraft(key:key,text:draft,image:attachment)
        if list.first(where:{ $0.key == key }) == entry {return}
        let before = list.count
        list.removeAll { $0.key == key }
        if !draft.isEmpty || attachment != nil {list.append(entry)}
        else if before == list.count {return}
        local.replyDrafts = list.isEmpty ? nil:list
        local.save()
    }

    func changeDraft(to key: ReplyDraft.Key?) {
        guard key != draftOwner else {return}
        flushDraft()
        draftOwner = nil
        let saved = local.replyDrafts?.first { $0.key == key }
        draft = saved?.text ?? ""
        attachment = saved?.image
        suggested = []
        draftOwner = key
    }

    func moveDraft(_ old: String,to new: Session) {
        let key = ReplyDraft.Key(new)
        var previous = key
        previous.id = old
        if draftOwner == previous {draftOwner = key}
        if let index = local.replyDrafts?.firstIndex(where:{ $0.key == previous }) {
            local.replyDrafts?[index].key = key
            local.save()
        }
    }

    func discardDraft(for session: Session) {
        let key = ReplyDraft.Key(session)
        if draftOwner == key {draft = "";attachment = nil;flushDraft()}
        local.replyDrafts?.removeAll { $0.key == key }
        local.save()
    }

    var missingDraftImage: Bool {
        guard draftOwner != nil,let image = attachment else {return false}
        return !image.isFileURL || !FileManager.default.isReadableFile(atPath:image.path)
    }
}
