import SwiftUI

/// Keep the exact local ref and object the user saw, including for a queued task.
struct CopyBranch: Codable, Equatable, Identifiable {
    let name: String
    let commit: String
    var id: String {name}
    var label: String {name+" · "+commit.prefix(10)}
    static func list(_ folder: String) -> [Self] {
        let args = ["for-each-ref","--sort=-committerdate","--format=%(refname) %(objectname) %(symref)","refs/heads/"]
        guard let rows = Git.text(Git.read(folder,args,limit:2_000_000)) else {return []}
        return rows.split(separator:"\n").compactMap { row in
            let parts = row.split(separator:" ")
            guard parts.count == 2,parts[0].hasPrefix("refs/heads/"),[40,64].contains(parts[1].utf8.count),
                  parts[1].allSatisfy({$0.isASCII && $0.isHexDigit}) else {return nil}
            return Self(name:String(parts[0].dropFirst(11)),commit:String(parts[1]))
        }
    }
    func matches(_ folder: String) -> Bool {
        Self.list(folder).contains { $0.name.utf8.elementsEqual(name.utf8) && $0.commit == commit }
    }
}

struct CopyBranchMenu: View {
    let store: Store
    @LocalState private var branches = [CopyBranch]()
    @LocalState private var revision = 0
    @LocalState private var loading = true
    var body: some View {
        let folder = store.folder
        let selection = store.copyBranch
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text("Start from").foregroundStyle(muted)
                Menu {
                    Button("Current checkout at launch") {store.copyBranch = nil}
                    Divider()
                    ForEach(branches) { branch in
                        Button(branch.label) {if store.folder == folder {store.copyBranch = branch}}
                    }
                } label: {
                    Text(verbatim:selection?.label ?? "Current checkout at launch").lineLimit(1).truncationMode(.middle)
                }.menuStyle(.borderlessButton).accessibilityLabel("Starting branch")
                Glyph("arrow.clockwise","Refresh local branches") {revision += 1}
            }
            if let selection {
                Text(!loading && !branches.contains(selection) ? "This branch moved or was removed. Choose again.":"Merge target: "+selection.name+". Check that you trust its project settings before starting.")
                    .foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
            }
            if !store.also.isEmpty {Text("Additional folders use their current checkout.").foregroundStyle(muted)}
        }.font(.caption)
        .task(id:revision) {
            loading = true
            let found = await Task.detached(priority:.userInitiated) {CopyBranch.list(folder)}.value
            guard !Task.isCancelled,store.folder == folder else {return}
            branches = found;loading = false
        }
    }
}
