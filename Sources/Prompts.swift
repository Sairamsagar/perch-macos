import SwiftUI

/// A message the user sends often.
struct SavedPrompt: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var text: String
}

extension Store {
    /// Named after its first line.
    func savePrompt(_ text: String) {
        let text = text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {return}
        guard local.prompts?.contains(where:{ $0.text == text }) != true else {notice = "Already saved";return}
        let name = text.split(whereSeparator:\.isNewline).first.map { String($0.prefix(60)) } ?? "Message"
        local.prompts = (local.prompts ?? [])+[SavedPrompt(name:name,text:text)]
        local.save();notice = "Saved"
    }
    func remove(_ prompt: SavedPrompt) {local.prompts?.removeAll { $0.id == prompt.id };local.save()}
    /// Adds to what is already written.
    func insert(_ text: String) {
        if PopOuts.shared.insert(text) {return}
        let blank = draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        draft = blank ? text:draft+(draft.last?.isWhitespace == true ? "":draft.contains("\n") || text.contains("\n") ? "\n\n":" ")+text
    }
    /// What the user wrote lately, newest first, without repeats.
    var recentMessages: [String] {
        var seen = Set<String>(), out = [String]()
        for session in sessions.sorted(by:{ $0.time > $1.time }).prefix(60) {
            let own = local.messages[session.id].map { all in stride(from:all.count-all.count%2-2,through:0,by:-2).map { all[$0] } } ?? []
            for text in [session.title]+own {
                let text = text.trimmingCharacters(in:.whitespacesAndNewlines)
                if text.count > 3,!text.hasPrefix("<"),session.parent.isEmpty,seen.insert(text).inserted {out.append(text)}
                if out.count == 20 {return out}
            }
        }
        return out
    }
}

struct PromptMenu: View {
    let store: Store
    let images: Bool
    private func line(_ text: String) -> String {
        let first = text.split(whereSeparator:\.isNewline).first.map(String.init) ?? text
        return first.count > 60 ? String(first.prefix(59))+"…":first
    }
    var body: some View {
        let saved = store.local.prompts ?? []
        Menu {
            if images {
                Button("Attach a screenshot…") {if let file = store.pick() {store.attachment = file}}
                Button("Paste a screenshot") {if !store.pasteImage() {store.notice = "No image on clipboard"}}
                Divider()
            }
            if saved.isEmpty {Text("No saved messages yet")}
            ForEach(saved) { prompt in Button(line(prompt.name)) {store.insert(prompt.text)} }
            Divider()
            Button("Save this message") {store.savePrompt(store.draft)}.disabled(store.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Menu("Recent messages") {ForEach(store.recentMessages,id:\.self) { text in Button(line(text)) {store.insert(text)} }}
            if !saved.isEmpty {Menu("Remove") {ForEach(saved) { prompt in Button(line(prompt.name)) {store.remove(prompt)} }}}
        } label:{Image(systemName:"plus.circle").font(.system(size:14,weight:.medium)).foregroundStyle(muted).frame(width:26,height:26).contentShape(Rectangle())}
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Pictures, saved messages and recent messages").accessibilityLabel("Add")
    }
}
