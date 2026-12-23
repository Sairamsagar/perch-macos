import Foundation
import CryptoKit

/// One connected part of a file's changes, which can be kept or undone by itself.
struct ChangeBlock: Identifiable, Equatable {
    let path: String
    let state: ChangedFile.State
    /// Where its lines start in the file's list.
    let start: Int
    let lines: [DiffLine]
    var id: String { path+"\u{0}\(start)" }
    /// The same change has the same key after other parts of the file moved.
    var key: String {
        let text = path+"\u{0}"+lines.map { ($0.kind == .added ? "+":$0.kind == .removed ? "-":" ")+$0.text }.joined(separator:"\n")
        return SHA256.hash(data:Data(text.utf8)).prefix(12).map { String(format:"%02x",$0) }.joined()
    }
}

extension ChangedFile {
    var blocks: [ChangeBlock] {
        var out = [ChangeBlock](), from = 0
        for index in 0...lines.count where index == lines.count || lines[index].kind == .gap {
            if index > from {out.append(ChangeBlock(path:path,state:state,start:from,lines:Array(lines[from..<index])))}
            from = index+1
        }
        return out
    }
}

/// Returns one block to how it was. The whole project is saved first, and a
/// file that no longer matches what was shown is left alone.
enum Blocks {
    struct Hunk: Equatable {
        /// The first line it covers in the current file, from zero.
        var at = 0
        var old = [Data]()
        var new = [Data]()
    }
    private static let stale = ChangeFailure(message:"This file changed after it was shown. Look at it again before you undo.")

    /// The hunks of a diff of one file, with exact bytes and line endings.
    static func hunks(_ diff: Data) -> [Hunk] {
        var out = [Hunk](), old = 0, new = 0, last = UInt8(0)
        for line in diff.split(separator:10,omittingEmptySubsequences:false) {
            if line.first == UInt8(ascii:"\\"),!out.isEmpty {
                // "\ No newline at end of file" is about the line before it.
                if last != UInt8(ascii:"+"),let text = out[out.count-1].old.popLast() {out[out.count-1].old.append(text.dropLast())}
                if last != UInt8(ascii:"-"),let text = out[out.count-1].new.popLast() {out[out.count-1].new.append(text.dropLast())}
                continue
            }
            if old > 0 || new > 0 {
                let mark = line.first ?? UInt8(ascii:" "), text = Data(line.dropFirst())+Data([10])
                last = mark
                if mark != UInt8(ascii:"+") {out[out.count-1].old.append(text);old -= 1}
                if mark != UInt8(ascii:"-") {out[out.count-1].new.append(text);new -= 1}
            } else if let hunk = Diff.hunk(Substring(String(decoding:line.prefix(200),as:UTF8.self))) {
                (old,new) = (hunk.0,hunk.1)
                // Without lines on the new side, the number is the line before the gap.
                out.append(Hunk(at:max(0,hunk.1 == 0 ? hunk.2:hunk.2-1)))
            }
        }
        return out
    }
    static func split(_ data: Data) -> [Data] {
        var out = [Data](), from = data.startIndex
        while let end = data[from...].firstIndex(of:10) {out.append(Data(data[from...end]));from = end+1}
        if from < data.endIndex {out.append(Data(data[from...]))}
        return out
    }
    /// The file with one hunk returned, or nil when its lines aren't there any more.
    static func reverse(_ data: Data,_ hunk: Hunk) -> Data? {
        var lines = split(data)
        guard hunk.at+hunk.new.count <= lines.count,Array(lines[hunk.at..<hunk.at+hunk.new.count]) == hunk.new else {return nil}
        lines.replaceSubrange(hunk.at..<hunk.at+hunk.new.count,with:hunk.old)
        return Data(lines.joined())
    }

    /// Nil when it worked. Reads and writes one file inside the project.
    static func undo(_ block: ChangeBlock,in folder: String,since: Date?,session: String,agent: String) -> ChangeFailure? {
        RestorePoints.queue.sync {
            guard let root = Git.root(folder),let base = GitReader.base(root,since) else {return ChangeFailure(message:"Quindeo could not read this project’s files.")}
            let url = URL(fileURLWithPath:root).appendingPathComponent(block.path)
            // A linked folder could lead outside the project.
            let parent = url.deletingLastPathComponent()
            func real(_ url: URL) -> String { url.resolvingSymlinksInPath().path }
            let place = real(URL(fileURLWithPath:root)), inside = real(parent)
            guard !block.path.isEmpty,!block.path.split(separator:"/").contains(".."),inside == place || inside.hasPrefix(place+"/") else {return ChangeFailure(message:"This file is outside the project.")}
            // Git's own files are never part of a change, and a link on the way could lead there or anywhere else.
            var step = URL(fileURLWithPath:root)
            for name in block.path.split(separator:"/") {
                guard name.lowercased() != ".git" else {return ChangeFailure(message:"This file belongs to Git itself.")}
                step.appendPathComponent(String(name))
                var link = stat()
                if step.path != url.path,lstat(step.path,&link) == 0,link.st_mode & S_IFMT != S_IFDIR {return ChangeFailure(message:"A folder of this file was replaced since. Use Undo for the whole turn.")}
            }
            var info = stat()
            let exists = lstat(url.path,&info) == 0, regular = exists && info.st_mode & S_IFMT == S_IFREG

            var content: Data?, mode = info.st_mode & 0o777
            switch block.state {
            case .renamed: return ChangeFailure(message:"A renamed file can only be returned as a whole, under Undo.")
            case .deleted:
                guard !exists else {return stale}
                let entry = Git.text(Git.read(root,["ls-tree",base,"--",block.path]))?.split(separator:" ") ?? []
                guard entry.count >= 3,["100644","100755"].contains(entry[0]) else {return ChangeFailure(message:"Only ordinary files can be returned here. Use Undo for this one.")}
                guard let blob = Git.read(root,["cat-file","blob",String(entry[2].prefix { $0 != "\t" })]),blob.status == 0,!blob.truncated else {return ChangeFailure(message:"The earlier file can’t be read any more.")}
                content = blob.output;mode = entry[0] == "100755" ? 0o755:0o644
            case .added:
                guard regular,let now = GitReader.untracked(block.path,root:root).blocks.first,now.lines == block.lines else {return stale}
            case .modified:
                guard regular,let data = try? Data(contentsOf:url),
                      let diff = Git.read(root,["diff"]+GitReader.options+[base,"--",":(literal)"+block.path]),diff.status == 0,!diff.truncated,
                      let file = Diff.parse(String(decoding:diff.output,as:UTF8.self)).first else {return stale}
                let shown = file.blocks, exact = hunks(diff.output)
                guard shown.count == exact.count,let index = shown.firstIndex(where:{ $0.lines == block.lines }) else {return stale}
                guard let changed = reverse(data,exact[index]) else {return ChangeFailure(message:"Git stores this file with different line endings, so a part of it can’t be undone. Use Undo for the whole turn.")}
                content = changed
            }
            switch RestorePoints.safety(folder,session:session,agent:agent,"Before undoing a change in "+block.path) {
            case .failure(let failure): return failure
            case .success(let skipped): if block.state == .added && skipped.contains(block.path) {return ChangeFailure(message:"This file is too large to save first, so Quindeo left it alone.")}
            }
            do {
                if let content {
                    try FileManager.default.createDirectory(at:parent,withIntermediateDirectories:true)
                    try content.write(to:url,options:block.state == .deleted ? .withoutOverwriting:.atomic)
                    try FileManager.default.setAttributes([.posixPermissions:Int(mode)],ofItemAtPath:url.path)
                } else {try Workspaces.discard(url)}
                return nil
            } catch {return ChangeFailure(message:"The file could not be written: "+error.localizedDescription)}
        }
    }
}
