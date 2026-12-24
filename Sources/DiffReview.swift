import Foundation

/// A branch chosen from Git's own list. Only object IDs go to merge-base and diff.
struct ReviewBase: Identifiable, Equatable {
    let id: String
    let commit: String
    var title: String {
        id.hasPrefix("refs/heads/") ? String(id.dropFirst("refs/heads/".count)):
            "Remote · "+String(id.dropFirst("refs/remotes/".count))
    }
    static func list(_ folder: String) -> [ReviewBase] {
        let args = ["for-each-ref","--sort=-committerdate","--format=%(refname) %(objectname) %(HEAD) %(symref)","refs/heads","refs/remotes"]
        guard let rows = Git.text(Git.read(folder,args,limit:1_000_000)) else {return []}
        return rows.split(separator:"\n").compactMap { line in
            // Skip HEAD and symbolic aliases, including origin/HEAD.
            let parts = line.split(separator:" ")
            guard parts.count == 2,parts[0].hasPrefix("refs/heads/") || parts[0].hasPrefix("refs/remotes/"),
                  objectID(String(parts[1])) else {return nil}
            return ReviewBase(id:String(parts[0]),commit:String(parts[1]))
        }
    }
    static func objectID(_ value: String) -> Bool {
        (value.utf8.count == 40 || value.utf8.count == 64) && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

/// The exact revision pair used for a display. A missing tip compares to the working tree.
struct DiffRange: Equatable {
    let base: String
    let tip: String?
    let hideWhitespace: Bool
    var preview: Bool { tip != nil || hideWhitespace }
    var revisions: [String] { [base] + (tip.map { [$0] } ?? []) }
    var arguments: [String] {
        ["diff"] + GitReader.options + (hideWhitespace ? ["--ignore-all-space","--ignore-blank-lines"]:[]) + revisions + ["--"]
    }
    static func committed(_ root: String,to branch: String,hideWhitespace: Bool) -> DiffRange? {
        guard let chosen = ReviewBase.list(root).first(where:{ $0.id.utf8.elementsEqual(branch.utf8) }),
              let tip = Git.text(Git.read(root,["rev-parse","--verify","HEAD^{commit}"])),ReviewBase.objectID(tip),
              let base = Git.text(Git.read(root,["merge-base",chosen.commit,tip])),ReviewBase.objectID(base) else {return nil}
        return DiffRange(base:base,tip:tip,hideWhitespace:hideWhitespace)
    }
}

/// Fill gaps without changing a block's identity, comment indices or undo range.
struct DiffGap: Equatable {
    let first: Int
    let last: Int?
    static let reach = 100

    static func before(_ block: ChangeBlock,in file: ChangedFile) -> DiffGap? {
        guard let n = block.lines.first(where:{ $0.number != nil })?.number else {return nil}
        let start = (file.lines[..<block.start].last(where:{ $0.number != nil })?.number ?? 0)+1
        return n > start ? DiffGap(first:start,last:n-1):nil
    }
    static func after(_ block: ChangeBlock,in file: ChangedFile) -> DiffGap? {
        guard block.start+block.lines.count == file.lines.count,block.lines.count >= 3,
              block.lines.suffix(3).allSatisfy({ $0.kind == .context }),let n = block.lines.last?.number else {return nil}
        return DiffGap(first:n+1,last:nil)
    }
    /// Use the same Git reader as the original diff. Never open a path obtained from patch text.
    func read(folder: String,file: ChangedFile,range: DiffRange) -> [DiffLine]? {
        guard let root = Git.root(folder),!file.path.isEmpty,!file.path.utf8.contains(0) else {return nil}
        // Limit by literal path except when Git needs both sides to recognize a rename.
        let path = file.state == .renamed ? []:[":(literal)"+file.path]
        var args = range.arguments
        args.insert("--unified=\(Self.reach+3)",at:1+GitReader.options.count)
        guard let diff = Git.read(root,args+path,limit:GitReader.maximumOutput),diff.status == 0,!diff.truncated,
              let wide = Diff.parse(String(decoding:diff.output,as:UTF8.self)).first(where:{ $0.path.utf8.elementsEqual(file.path.utf8) }),
              wide.state == file.state else {return nil}
        // The working file may have changed since the initial read. Match all original lines
        // in order, allowing only additional context or a different placement of gaps.
        var original = file.lines.filter { $0.kind != .gap }[...]
        var extra = [DiffLine]()
        for line in wide.lines where line.kind != .gap {
            if line == original.first {original.removeFirst();continue}
            guard line.kind == .context,let n = line.number else {return nil}
            if n >= first && n <= (last ?? Int.max) {extra.append(line)}
        }
        return original.isEmpty ? extra:nil
    }
}

import SwiftUI

struct DiffGapView: View {
    let gap: DiffGap
    let folder: String
    let file: ChangedFile
    let range: DiffRange
    @LocalState private var lines: [DiffLine]?
    @LocalState private var requested = false
    @LocalState private var failed = false
    @LocalState private var above = 0
    @LocalState private var below = 0

    var body: some View {
        let read = lines ?? []
        let upper = read.prefix(above)
        let lower = read.dropFirst(upper.count).suffix(below)
        let first = gap.first+upper.count
        let last = gap.last.map { $0-lower.count }
        let forward = read.dropFirst(upper.count).first?.number == first
        let backward = last != nil && read.dropLast(lower.count).last?.number == last
        VStack(alignment:.leading,spacing:0) {
            ForEach(upper,id:\.number) { DiffRow(line:$0) }
            HStack(spacing:10) {
                if failed {
                    Text("Context unavailable. Refresh to check the file.").foregroundStyle(amber)
                } else if requested && lines == nil {
                    ProgressView().controlSize(.mini)
                } else {
                    if let last,first <= last {Text("\(last-first+1) hidden").foregroundStyle(muted)}
                    if gap.first > 1 && (lines == nil || forward && first <= (last ?? Int.max)) {
                        Button("↓ Show below") {above += 10;requested = true}
                    }
                    if let last,first <= last,lines == nil || backward {
                        Button("↑ Show above") {below += 10;requested = true}
                    }
                    if !read.isEmpty {
                        Button("Collapse") {above = 0;below = 0;requested = false;lines = nil}.foregroundStyle(muted)
                    } else if lines != nil {Text("End of file").foregroundStyle(muted)}
                }
            }.font(.system(size:11)).buttonStyle(.plain).foregroundStyle(mint)
                .padding(.leading,12).frame(maxWidth:.infinity,alignment:.leading).frame(height:24).background(card)
            ForEach(lower,id:\.number) { DiffRow(line:$0) }
        }.task(id:requested) {
            guard requested,lines == nil else {return}
            let gap = gap, file = file, folder = folder, range = range
            let loaded = await Task.detached(priority:.userInitiated) {gap.read(folder:folder,file:file,range:range)}.value
            guard !Task.isCancelled else {return}
            lines = loaded;failed = loaded == nil
        }
    }
}
