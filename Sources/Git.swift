import Foundation

/// Every Git command Quindeo starts goes through here.
enum Git {
    /// For reading, and for Quindeo's own store. A repository's settings must
    /// not start programs or wait for input.
    static func read(_ folder: String,_ arguments: [String],environment: [String:String] = [:],input: Data? = nil,
                     seconds: Double = 20,limit: Int = 100_000_000) -> Command.Output? {
        guard let binary = GitReader.binary else {return nil}
        func run(_ arguments: [String],_ more: [String:String],_ input: Data?) -> Command.Output? {
            Command.run(binary,["-C",folder,"-c","core.fsmonitor=false","-c","core.hooksPath=/dev/null","-c","core.quotePath=false"]+arguments,
                environment:["GIT_OPTIONAL_LOCKS":"0","GIT_TERMINAL_PROMPT":"0","GIT_NO_LAZY_FETCH":"1","GIT_PAGER":"cat","LC_ALL":"C"]
                    .merging(environment) { _, new in new }.merging(more) { _, new in new },
                input:input,seconds:seconds,limit:limit)
        }
        guard ["diff","status","merge-tree"].contains(arguments.first) else {return run(arguments,[:],input)}
        // These three also run filters and merge drivers. One that the project itself names is
        // switched off. The user's own, such as Git LFS, keep working.
        guard let listed = run(["config","--show-scope","--includes","--name-only","-z","--list"],[:],nil),listed.status == 0,!listed.truncated,
              let off = silenced(listed.output) else {return nil}
        return run(arguments,off,input)
    }
    /// Settings that switch off the programs a repository's own config names. `listed` has scopes and names in turn.
    /// Nil when one can't be named exactly. macOS rewrites accents on their way to another program, so only plain ASCII is exact.
    static func silenced(_ listed: Data) -> [String:String]? {
        let parts = listed.split(separator:0,omittingEmptySubsequences:false).map { Array($0) }
        var off = [(String,String)](), seen = Set<[UInt8]>()
        for index in stride(from:0,to:parts.count-1,by:2) where [Array("local".utf8),Array("worktree".utf8)].contains(parts[index]) {
            let name = parts[index+1]
            guard let kind = ["filter.","merge."].first(where:{ name.starts(with:$0.utf8) }) else {continue}
            guard let dot = name.lastIndex(of:UInt8(ascii:".")),dot >= kind.utf8.count else {continue}
            let bytes = Array(name[..<dot])
            guard seen.insert(bytes).inserted else {continue}
            guard bytes.allSatisfy({ $0 < 0x80 }) else {return nil}
            let driver = String(decoding:bytes,as:UTF8.self)
            off += kind == "filter." ? [(driver+".clean",""),(driver+".process",""),(driver+".required","false")]:[(driver+".driver","false")]
        }
        guard !off.isEmpty else {return [:]}
        var values = ["GIT_CONFIG_COUNT":"\(off.count)"]
        for (index,entry) in off.enumerated() {values["GIT_CONFIG_KEY_\(index)"] = entry.0;values["GIT_CONFIG_VALUE_\(index)"] = entry.1}
        return values
    }

    /// For a step the user clicked, such as a commit. It behaves like the same
    /// command typed in Terminal, so the project's own hooks run. The output
    /// includes what Git says when it refuses.
    static func act(_ folder: String,_ arguments: [String],input: Data? = nil,seconds: Double = 120) -> Command.Output? {
        guard let binary = GitReader.binary else {return nil}
        return Command.run(binary,["-C",folder,"-c","core.quotePath=false"]+arguments,environment:Tool.environment,
                           input:input,errors:true,seconds:seconds,limit:2_000_000)
    }

    static func text(_ output: Command.Output?) -> String? {
        guard let output,output.status == 0,!output.truncated else {return nil}
        return String(decoding:output.output,as:UTF8.self).trimmingCharacters(in:.newlines)
    }
    static func names(_ output: Command.Output?) -> [String]? {
        guard let output,output.status == 0,!output.truncated else {return nil}
        return output.output.split(separator:0).map { String(decoding:$0,as:UTF8.self) }
    }
    static func list(_ names: some Sequence<String>) -> Data {
        var data = Data()
        for name in names {data.append(contentsOf:name.utf8);data.append(0)}
        return data
    }
    static func root(_ folder: String) -> String? {
        guard let root = text(read(folder,["rev-parse","--show-toplevel"])),!root.isEmpty else {return nil}
        return root
    }
    /// The last lines Git printed, short enough for a message.
    static func reason(_ output: Command.Output?,_ fallback: String) -> ChangeFailure {
        guard let output else {return ChangeFailure(message:fallback)}
        let lines = String(decoding:output.output,as:UTF8.self).split(whereSeparator:\.isNewline)
            .map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("hint:") }
        let text = lines.suffix(6).joined(separator:"\n")
        return ChangeFailure(message:text.isEmpty ? fallback:fallback+"\n"+String(text.suffix(700)))
    }
}

enum Tool {
    /// Apps opened from Finder get a short PATH. Hooks and tests need the usual one.
    static var environment: [String:String] {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return ["PATH":searchPaths.joined(separator:":")+":"+path,"GIT_TERMINAL_PROMPT":"0","GIT_PAGER":"cat","GIT_EDITOR":"true",
                "GIT_SSH_COMMAND":"ssh -oBatchMode=yes","GH_PROMPT_DISABLED":"1","GH_NO_UPDATE_NOTIFIER":"1","NO_COLOR":"1"]
    }
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of:"\u{1B}\\[[0-9;?]*[a-zA-Z]",with:"",options:.regularExpression).replacingOccurrences(of:"\r\n",with:"\n")
    }
}
