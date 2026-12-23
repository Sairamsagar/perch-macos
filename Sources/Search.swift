import Foundation

/// Finds words inside past conversations, straight from the agents' own logs.
enum SessionSearch {
    static let longestLine = 4_000_000

    /// Session ids with the text around the first match. Newest files first.
    static func find(_ query: String,base: String = home,accounts: [Account] = [],most: Int = 80,stop: @escaping ()->Bool = { false }) -> [String:String] {
        let words = query.trimmingCharacters(in:.whitespacesAndNewlines)
        // Logs are JSON, so quotes and backslashes are escaped in them.
        guard words.count > 1,let quoted = try? JSONSerialization.data(withJSONObject:[words],options:.withoutEscapingSlashes) else {return [:]}
        let needle = [UInt8](quoted.dropFirst(2).dropLast(2)).map(lower)
        let keys: [URLResourceKey] = [.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]
        var files = [(URL,Date,Bool)]()
        for root in History.roots(base,accounts) {
            let claude = root.agent == .claude
            guard let walker = FileManager.default.enumerator(at:root.url,includingPropertiesForKeys:keys,options:.skipsHiddenFiles) else {continue}
            for case let url as URL in walker {
                if url.lastPathComponent == "subagents" {walker.skipDescendants();continue}
                guard url.pathExtension == "jsonl",let values = try? url.resourceValues(forKeys:Set(keys)),values.isRegularFile == true,values.isSymbolicLink != true else {continue}
                files.append((url,values.contentModificationDate ?? .distantPast,claude))
            }
        }
        files.sort { $0.1 > $1.1 }
        let lock = NSLock()
        var found = [String:String](), next = 0
        // Four readers at once keep the rest of the Mac responsive.
        DispatchQueue.concurrentPerform(iterations:4) { _ in
            while !stop() {
                lock.lock()
                guard next < files.count,found.count < most else {lock.unlock();return}
                let (url,_,claude) = files[next];next += 1
                lock.unlock()
                autoreleasepool {
                    let name = url.deletingPathExtension().lastPathComponent
                    let id = claude ? name:String(name.suffix(36))
                    if let text = match(url,needle,words,claude:claude) {
                        lock.lock();found[id] = text;lock.unlock()
                    }
                }
            }
        }
        return found
    }

    private static func lower(_ byte: UInt8) -> UInt8 { byte >= 65 && byte <= 90 ? byte+32:byte }

    private static func match(_ url: URL,_ needle: [UInt8],_ words: String,claude: Bool) -> String? {
        guard let data = try? Data(contentsOf:url,options:.mappedIfSafe),data.count >= needle.count else {return nil}
        let size = needle.count
        // Skip ahead by the last letter seen, which reads only part of a long file.
        var skip = [Int](repeating:size,count:256)
        for (index,byte) in needle.dropLast().enumerated() {
            skip[Int(byte)] = size-1-index
            if byte >= 97 && byte <= 122 {skip[Int(byte-32)] = size-1-index}
        }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> String? in
            var at = 0, tries = 0
            while at+size <= bytes.count,tries < 400 {
                var back = size-1
                while back >= 0,lower(bytes[at+back]) == needle[back] {back -= 1}
                guard back < 0 else {at += skip[Int(bytes[at+size-1])];continue}
                var start = at, end = at+size
                while start > 0,bytes[start-1] != 10 {start -= 1}
                while end < bytes.count,bytes[end] != 10 {end += 1}
                tries += 1
                if end-start < longestLine,let event = json(Data(bytes[start..<end])) {
                    // Only what a person or the agent wrote counts, not tool output.
                    for text in said(event,claude:claude) {
                        if let range = text.range(of:words,options:[.caseInsensitive]) {return snippet(text,range)}
                    }
                }
                at = end+1
            }
            return nil
        }
    }

    static func said(_ event: JSON,claude: Bool) -> [String] {
        if claude {
            guard ["user","assistant"].contains(event.str("type")) else {return []}
            let message = event.obj("message"), plain = message.str("content")
            if !plain.isEmpty {return plain.hasPrefix("<") ? []:[plain]}
            return message.rows("content").filter { $0.str("type") == "text" }.map { $0.str("text") }
        }
        let item = event.obj("payload")
        if event.str("type") == "event_msg" {return ["user_message","agent_message"].contains(item.str("type")) ? [item.str("message")]:[]}
        guard event.str("type") == "response_item",item.str("type") == "message",["user","assistant"].contains(item.str("role")) else {return []}
        return item.rows("content").map { $0.str("text") }.filter { !$0.hasPrefix("<") && !$0.hasPrefix("# AGENTS.md") }
    }

    static func snippet(_ text: String,_ range: Range<String.Index>) -> String {
        let start = text.index(range.lowerBound,offsetBy:-40,limitedBy:text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound,offsetBy:90,limitedBy:text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…":"")+text[start..<end].split(whereSeparator:\.isWhitespace).joined(separator:" ")+(end < text.endIndex ? "…":"")
    }
}
