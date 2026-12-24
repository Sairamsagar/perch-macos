import Foundation

/// The branch a folder is on, read from Git's own small files without starting Git.
enum CheckoutLabel {
    /// The current branch, or the short commit when no branch is checked out. Nil outside Git.
    static func read(_ folder: String) -> String? {
        guard let git = directory(folder),let head = text(git.path+"/HEAD") else {return nil}
        return label(head)
    }

    /// Whether the folder belongs to a linked worktree rather than the main checkout.
    static func isWorktree(_ folder: String) -> Bool {
        // Only a linked worktree's Git folder points back at a shared one; a submodule's does not.
        guard let git = directory(folder),git.linked else {return false}
        return text(git.path+"/commondir") != nil
    }

    /// Whether the folder is in a repository at all.
    static func covers(_ folder: String) -> Bool { directory(folder) != nil }

    static func label(_ head: String) -> String? {
        let head = head.trimmingCharacters(in:.whitespacesAndNewlines)
        if head.hasPrefix("ref:") {
            let ref = head.dropFirst(4).trimmingCharacters(in:.whitespaces)
            let name = ref.hasPrefix("refs/heads/") ? String(ref.dropFirst(11)):ref
            // Repositories with Git's newer ref store keep a placeholder here.
            guard !name.isEmpty,name != ".invalid",!name.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) }) else {return nil}
            return name
        }
        guard head.count == 40 || head.count == 64,head.allSatisfy({ $0.isASCII && $0.isHexDigit }) else {return nil}
        return String(head.prefix(7))
    }

    /// The Git folder for a path: `.git` here or in a parent, or where a `.git` file points.
    private static func directory(_ folder: String) -> (path: String, linked: Bool)? {
        guard folder.hasPrefix("/") else {return nil}
        var place = URL(fileURLWithPath:folder).standardizedFileURL.path
        for _ in 0..<64 {
            let entry = (place == "/" ? "":place)+"/.git"
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath:entry,isDirectory:&isFolder) {
                if isFolder.boolValue {
                    // An empty or broken .git folder is not a repository; Git keeps looking above it.
                    if FileManager.default.fileExists(atPath:entry+"/HEAD") {return (entry,false)}
                } else {
                    guard let line = text(entry)?.trimmingCharacters(in:.whitespacesAndNewlines),line.hasPrefix("gitdir:") else {return nil}
                    let target = line.dropFirst(7).trimmingCharacters(in:.whitespaces)
                    guard !target.isEmpty else {return nil}
                    return (URL(fileURLWithPath:target.hasPrefix("/") ? target:place+"/"+target).standardizedFileURL.path,true)
                }
            }
            if place == "/" {return nil}
            place = (place as NSString).deletingLastPathComponent
        }
        return nil
    }

    /// A regular file of at most 4 KB. A pipe or device is never opened.
    private static func text(_ path: String) -> String? {
        var info = stat()
        guard stat(path,&info) == 0,info.st_mode & S_IFMT == S_IFREG,info.st_size <= 4096,let file = FileHandle(forReadingAtPath:path) else {return nil}
        defer { try? file.close() }
        guard let data = try? file.read(upToCount:4097),data.count <= 4096 else {return nil}
        return String(data:data,encoding:.utf8)
    }
}
