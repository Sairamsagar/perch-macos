import Foundation

/// The repositories a session works in, when its folder holds several or it was given more folders.
struct RepoScan: Equatable {
    struct Place: Equatable, Identifiable {
        let folder: String
        let name: String
        /// Nil when it is not a repository, or Git couldn't say.
        var changed: Int?
        var id: String { folder }
    }
    var places: [Place]
    /// The first folder with changes.
    var first: String? { places.first { ($0.changed ?? 0) > 0 }?.folder }

    static let most = 12
    /// Entries looked at before the search gives up, so a huge folder can't hold it up.
    static let reach = 4000
    /// macOS asks the user before an app may look into these.
    static let personal: Set<String> = ["Desktop","Documents","Downloads","Library","Movies","Music","Pictures","Public"]

    /// Repositories one or two levels below a folder that is not in one itself.
    static func inside(_ folder: String,home: String = home) -> [String] {
        let top = URL(fileURLWithPath:folder).standardizedFileURL.path
        guard folder.hasPrefix("/"),!["/","/Users","/Volumes"].contains(top),!CheckoutLabel.covers(top) else {return []}
        var left = reach
        func children(_ place: String) -> [String] {
            let keys: [URLResourceKey] = [.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
            guard let list = FileManager.default.enumerator(at:URL(fileURLWithPath:place),includingPropertiesForKeys:keys,options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles]) else {return []}
            var out = [String]()
            while left > 0,let url = list.nextObject() as? URL {
                left -= 1
                let name = url.lastPathComponent
                guard !name.hasPrefix("."),name != "node_modules",place != home || !personal.contains(name),
                      let values = try? url.resourceValues(forKeys:Set(keys)),values.isDirectory == true,values.isSymbolicLink != true,values.isPackage != true else {continue}
                out.append(place+"/"+name)
            }
            return out.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        func repository(_ place: String) -> Bool { FileManager.default.fileExists(atPath:place+"/.git") && CheckoutLabel.covers(place) }
        var found = [String]()
        for child in children(top) {
            guard found.count < most else {break}
            if repository(child) {found.append(child)}
            else {found += children(child).filter(repository).prefix(most-found.count)}
        }
        return found
    }

    /// How many files differ from the last commit, counted like the list in Changes.
    static func changed(_ folder: String) -> Int? {
        guard let root = Git.root(folder),let base = GitReader.base(root,nil),
              let names = Git.names(Git.read(root,["diff","--name-only","-z"]+GitReader.options.filter { $0 != "--unified=3" }+[base,"--"])),
              let new = Git.names(Git.read(root,["ls-files","--others","--exclude-standard","-z"])) else {return nil}
        return names.count+new.count
    }

    /// `name` says what to call a folder that was given, such as a copy by its project's name.
    static func read(_ folders: [String],home: String = home,name: (String)->String) -> RepoScan {
        var places = [Place](), seen = Set<String>()
        func add(_ folder: String,_ name: String) {if seen.insert(folder).inserted {places.append(Place(folder:folder,name:name))}}
        var room = most
        for folder in folders {
            add(folder,name(folder))
            let inside = inside(folder,home:home).prefix(room)
            room -= inside.count
            let top = URL(fileURLWithPath:folder).standardizedFileURL.path
            for child in inside {add(child,String(child.dropFirst(top.count+1)))}
        }
        guard places.count > 1 else {return RepoScan(places:places)}
        var counts = [Int?](repeating:nil,count:places.count)
        let lock = NSLock(), all = places
        DispatchQueue.concurrentPerform(iterations:all.count) { index in
            let count = changed(all[index].folder)
            lock.lock();counts[index] = count;lock.unlock()
        }
        for index in places.indices {places[index].changed = counts[index]}
        return RepoScan(places:places)
    }
}
