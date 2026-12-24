import SwiftUI

enum Reading {
    static let standard = 12.5, sizes = [11.5,12.5,14,16,18]
    static func size(_ value: Double) -> Double { value.isFinite ? min(18,max(11.5,value)):standard }
}

enum BranchPrefix {
    static let standard = "quindeo/"
    /// Nil when Git would refuse a branch that starts like this.
    static func valid(_ text: String) -> String? {
        let text = text.trimmingCharacters(in:.whitespaces)
        guard text.count <= 40,!text.hasPrefix("/"),!text.hasPrefix("-"),!text.hasPrefix("."),!text.contains(".."),!text.contains("//"),!text.contains("/."),!text.contains(".lock/"),
              text.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "/-_.".unicodeScalars.contains($0) }) else {return nil}
        return text
    }
}

/// A comment on one part of a reply.
struct ReplyNote: Identifiable, Equatable {
    var id = UUID()
    let quote: String
    var text: String
}

/// A model and effort the user switches to by name or key.
struct ModelPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var agent: Agent
    var model: String?
    var effort: String?
}

/// A port of another computer, opened on this Mac over SSH.
struct PortForward: Codable, Equatable, Identifiable {
    var id = UUID()
    var host: String
    var remote: Int
    var local: Int
}

/// One line with a switch, as the rest of Settings draws it.
struct SwitchRow: View {
    let title: String
    @Binding var on: Bool
    var hint = ""
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {Text(title);Spacer();Toggle(title,isOn:$on).labelsHidden()}
            if !hint.isEmpty {Text(hint).font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)}
        }
    }
}

struct ReadingSettings: View {
    @Bindable var store: Store
    var body: some View {
        Text("Reading and writing").font(.headline)
        HStack {
            Text("Text size of replies")
            Spacer()
            Picker("Text size of replies",selection:$store.readingSize) {
                ForEach(Reading.sizes,id:\.self) { size in Text(size == Reading.standard ? "Standard":"\(size.formatted()) pt").tag(size) }
            }.labelsHidden().pickerStyle(.menu).fixedSize()
        }
        SwitchRow(title:"Show replies as raw text",on:$store.rawReplies)
        SwitchRow(title:"Open every step in Activity",on:$store.expandSteps)
        SwitchRow(title:"Open every file in Changes",on:$store.expandDiffs)
        SwitchRow(title:"Scroll to new messages",on:$store.followReplies,hint:"Turn this off to keep your place while an agent writes.")
        SwitchRow(title:"Return sends a message",on:$store.returnSends,hint:"Shift-Return then starts a new line. Command-Return always sends.")
        SwitchRow(title:"Check spelling while typing",on:$store.checkSpelling)
    }
}

struct PanelSettings: View {
    @Bindable var store: Store
    var body: some View {
        SwitchRow(title:"Open the whole panel on hover",on:$store.hoverOpens,hint:"Replaces the small preview. It uses the same delay.").disabled(!store.peekEnabled)
        SwitchRow(title:"Show an icon in the menu bar",on:$store.menuBarIcon,hint:"You can then hide the strip on any display.")
        SwitchRow(title:"Expand when an agent needs approval",on:$store.expandForApprovals)
        SwitchRow(title:"Expand when an agent asks a question",on:$store.expandForQuestions,hint:"With these off, the strip and sounds still tell you that something waits.")
    }
}

struct ProjectSettings: View {
    @Bindable var store: Store
    @LocalState private var prefix = ""
    var body: some View {
        HStack {
            Text("Archive sessions without activity")
            Spacer()
            Picker("Archive sessions without activity",selection:$store.archiveDays) {
                Text("Never").tag(0)
                ForEach([7,14,30,90],id:\.self) { Text("After \($0) days").tag($0) }
            }.labelsHidden().pickerStyle(.menu).fixedSize()
        }
        Text("Archiving only hides a session in Quindeo. Its files stay where they are.").font(.caption).foregroundStyle(muted)
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text("Branches of separate copies start with")
                Spacer()
                TextField("Prefix",text:$prefix).textFieldStyle(.plain).multilineTextAlignment(.trailing).padding(.horizontal,8).frame(width:150,height:26).surface(8)
                    .onAppear {prefix = store.branchPrefix}
                    .onChange(of:prefix) { _,value in if let good = BranchPrefix.valid(value) {store.branchPrefix = good} }
            }
            if BranchPrefix.valid(prefix) == nil {Text("Git doesn’t allow that. Use letters, digits, /, - and _.").font(.caption).foregroundStyle(amber)}
        }
    }
}
