import Foundation

/// Quindeo was called Perch before version 2.0. Its first start copies what Perch saved and leaves Perch's own files alone.
enum Moved {
    static let app = "local.perch.agentpanel"
    static let folder = home+"/Library/Application Support/Perch"

    /// Copies the settings once. Something already set here wins.
    static func settings(from domain: String = app,to defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey:"movedFromPerch") else {return}
        defaults.set(true,forKey:"movedFromPerch")
        for (key,value) in defaults.persistentDomain(forName:domain) ?? [:] where !key.hasPrefix("NS") && defaults.object(forKey:key) == nil {defaults.set(value,forKey:key)}
    }
    /// Copies chats, plans, restore points and provider tools into a folder that isn't there yet. Returns what it could not copy.
    static func files(from old: String = folder,to new: String) -> [String] {
        let fm = FileManager.default, staging = new+".moving"
        guard !fm.fileExists(atPath:new),let names = try? fm.contentsOfDirectory(atPath:old) else {return []}
        try? fm.removeItem(atPath:staging)
        guard (try? fm.createDirectory(atPath:staging,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])) != nil else {return names}
        var missing = [String]()
        for name in names.sorted() {
            let type = (try? fm.attributesOfItem(atPath:old+"/"+name))?[.type] as? FileAttributeType
            guard type == .typeRegular || type == .typeDirectory else {continue}
            if (try? fm.copyItem(atPath:old+"/"+name,toPath:staging+"/"+name)) == nil {missing.append(name)}
        }
        // Saved cards name their images by path.
        let activity = URL(fileURLWithPath:staging+"/activity.json")
        if let text = try? String(contentsOf:activity,encoding:.utf8) {
            var changed = text
            for slash in ["/","\\/"] {
                func written(_ path: String) -> String { (path+"/").replacingOccurrences(of:"/",with:slash) }
                changed = changed.replacingOccurrences(of:written(old),with:written(new))
            }
            if changed != text {try? Data(changed.utf8).write(to:activity,options:.atomic)}
            try? fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:activity.path)
        }
        guard (try? fm.moveItem(atPath:staging,toPath:new)) != nil else {return names}
        return missing
    }
}
