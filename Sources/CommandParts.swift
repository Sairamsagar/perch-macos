import SwiftUI

/// One step of a shell command, with what it does in plain words. Quindeo knows common
/// commands only, so a part without a warning isn't proof that it is safe.
struct CommandPart: Equatable {
    enum Risk: Int, Comparable {
        case unknown, fine, care, danger
        static func < (a: Self,b: Self) -> Bool { a.rawValue < b.rawValue }
    }
    var text: String
    /// How it follows the part before it.
    var join = ""
    var says = ""
    var risk = Risk.unknown

    /// The word before a part, for people who don't read shell.
    var after: String {
        switch join {
        case "&&": return "then, if that worked"
        case "||": return "or, if that failed"
        case "|","|&": return "which passes its output to"
        case "in": return "with this inside"
        case "#": return "with this note"
        case "": return ""
        default: return "then"
        }
    }
}

enum CommandReader {
    static let most = 40

    /// Every part of a command, in order. Text in quotes stays whole.
    /// The project, and where the command is after each "cd".
    private struct Place {
        var project: String
        var now: String
        mutating func go(_ words: [String]) {
            let target = words.dropFirst().first { !$0.hasPrefix("-") } ?? "~"
            if target.contains("$") || words.contains("-") {now = "";return}
            guard target.hasPrefix("/") || target.hasPrefix("~") || !now.isEmpty else {return}
            now = target.hasPrefix("~") ? home+target.dropFirst():target.hasPrefix("/") ? target:now+"/"+target
        }
    }
    static func parts(_ command: String,in folder: String = "") -> [CommandPart] {
        var place = Place(project:folder,now:folder)
        return parts(command,&place,0)
    }
    private static func parts(_ command: String,_ place: inout Place,_ depth: Int) -> [CommandPart] {
        var found = [CommandPart]()
        for (text,join) in split(command) {
            if join == Self.whole {found.append(CommandPart(text:text,says:"Too long to explain step by step. Read all of it",risk:.care));continue}
            if join == "#" {found.append(CommandPart(text:text,join:join,says:"Quindeo reads this as a comment"));continue}
            let words = words(text)
            // Agents wrap most commands in a shell. What it runs is what matters.
            // The same for a group in brackets, which also goes back to its folder afterwards.
            let group = text.count > 2 && text.hasPrefix("(") && text.hasSuffix(")") ? String(text.dropFirst().dropLast()):nil
            if depth < 3,let inner = group ?? wrapped(text) {
                var own = place, inside = parts(inner,&own,depth+1)
                if !inside.isEmpty {inside[0].join = join;found += inside;continue}
            }
            var part = CommandPart(text:text,join:join)
            (part.says,part.risk) = explain(words,text,place)
            found.append(part)
            if program(words) == "cd",!join.hasPrefix("|") {place.go(words)}
            if depth < 3 {
                for inner in substitutions(text) {
                    var own = place, inside = parts(inner,&own,depth+1)
                    if !inside.isEmpty {inside[0].join = "in"}
                    found += inside
                }
            }
        }
        // A download that goes straight into a shell runs code nobody has read.
        for index in found.indices.dropFirst() where found[index].join.hasPrefix("|") && shells.contains(program(words(found[index].text))) {
            let earlier = found[..<index].contains { ["curl","wget"].contains(program(words($0.text))) }
            found[index].says = earlier ? "Runs whatever was downloaded, without showing it first":"Runs the text it receives as commands"
            found[index].risk = .danger
        }
        let sends = found.contains { ["curl","wget","nc","scp","rsync","ssh"].contains(program(words($0.text))) }
        for index in found.indices {
            guard let secret = words(found[index].text).first(where:isSecret) else {continue}
            found[index].says += (found[index].says.isEmpty ? "Uses ":". Uses ")+short(secret)+", which may hold passwords or keys"
            found[index].risk = max(found[index].risk,sends ? .danger:.care)
        }
        return found
    }

    /// Marks a command that is shown as one piece.
    private static let whole = "…"
    private static let longest = 20_000
    /// Cuts at && || ; | & and new lines, outside quotes and brackets. Every character stays in some piece, comments too.
    static func split(_ command: String) -> [(String,String)] {
        // Each here-document is read by a call inside the one before, so a very long row of them would use up the stack.
        if command.utf8.count > longest || command.components(separatedBy:"<<").count > most+1 {return [(command,whole)]}
        var out = [(String,String)](), current = "", join = "", quote: Character?, depth = 0, escaped = false
        /// Whether a word starts here. Only there does # begin a comment.
        var fresh = true, coded = false
        let text = Array(command)
        var i = 0
        func end(_ next: String) {
            let trimmed = current.trimmingCharacters(in:.whitespacesAndNewlines)
            if !trimmed.isEmpty {out.append((trimmed,join));join = next} else if out.isEmpty {join = ""} else if next != ";" {join = next}
            current = ""
        }
        while i < text.count {
            let c = text[i], next = i+1 < text.count ? text[i+1]:" "
            if escaped {current.append(c);escaped = false;fresh = false;i += 1;continue}
            if c == "\\" && (quote != "'" || coded) {current.append(c);escaped = true;i += 1;continue}
            if let open = quote {
                if c == open {quote = nil;coded = false}
                current.append(c);i += 1;continue
            }
            // $'…' is the one kind of single quotes with escapes.
            if c == "'" || c == "\"" || c == "`" {quote = c;coded = c == "'" && current.last == "$";fresh = false;current.append(c);i += 1;continue}
            // The lines of a here-document are text for the program, not commands.
            if c == "<" && next == "<" && depth == 0 {
                if i+2 < text.count,text[i+2] == "<" {current += "<<<";i += 3;continue}
                let rest = String(text[i...])
                let word = rest.drop { "<-".contains($0) }.drop { $0 == " " }.prefix { !$0.isWhitespace && !";|&".contains($0) }
                let mark = word.filter { !"'\"\\".contains($0) }
                if !mark.isEmpty,let line = rest.firstIndex(where:\.isNewline) {
                    let body = rest[rest.index(after:line)...]
                    let lines = body.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline)
                    if let last = lines.firstIndex(where:{ $0.drop { $0 == "\t" } == mark }) {
                        let length = lines[...last].reduce(0) { $0+$1.count+1 }-1
                        let after = String(body.dropFirst(length)), head = String(rest[..<line])
                        let tail = split(head), others = split(after)
                        if (tail+others).contains(where:{ $0.1 == whole }) {return [(command,whole)]}
                        // Only the first line can hold more commands.
                        current += tail.first?.0 ?? head
                        current += "\n"+body.prefix(length)
                        end(tail.count > 1 ? tail[1].1:"\n")
                        for (index,more) in tail.dropFirst().enumerated() {out.append((more.0,more.1));join = index+2 < tail.count ? tail[index+2].1:"\n"}
                        for (index,more) in others.enumerated() {out.append((more.0,index == 0 ? "\n":more.1))}
                        return out.count > most ? [(command,whole)]:out
                    }
                }
            }
            if c == "(" || c == "{" && (next.isWhitespace || current.last == "$") {depth += 1}
            if (c == ")" || c == "}") && depth > 0 {depth -= 1}
            if c == "#" && depth == 0 && fresh {
                var note = ""
                while i < text.count && !text[i].isNewline {note.append(text[i]);i += 1}
                if !current.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {end(";")}
                out.append((note,"#"))
                continue
            }
            fresh = c.isWhitespace || ";|&()<>".contains(c)
            if depth == 0 {
                if c == "&" && next == "&" {end("&&");i += 2;continue}
                if c == "|" && next == "|" {end("||");i += 2;continue}
                if c == "|" {end("|");i += next == "&" ? 2:1;continue}
                if c == ";" || c.isNewline {end(";");i += 1;continue}
                // Not the & of 2>&1 or &>file.
                if c == "&" && current.last != ">" && current.last != "<" && next != ">" {end(";");i += 1;continue}
            }
            current.append(c);i += 1
        }
        end("")
        // Something Quindeo can't show in full is shown as one piece.
        return out.count > most ? [(command,whole)]:out
    }

    /// Words with their quotes removed.
    static func words(_ text: String) -> [String] {
        var out = [String](), current = "", quote: Character?, escaped = false, open = false
        for c in text {
            if escaped {current.append(c);escaped = false;open = true;continue}
            if c == "\\" && quote != "'" {escaped = true;continue}
            if let mark = quote {if c == mark {quote = nil} else {current.append(c)};continue}
            if c == "'" || c == "\"" {quote = c;open = true;continue}
            if c.isWhitespace {if open || !current.isEmpty {out.append(current)};current = "";open = false;continue}
            current.append(c)
        }
        if open || !current.isEmpty {out.append(current)}
        return out
    }

    private static func substitutions(_ text: String) -> [String] {
        var out = [String](), single = false
        let all = Array(text)
        var i = 0
        while i < all.count {
            if all[i] == "\\" {i += 2;continue}
            if all[i] == "'" {single.toggle()}
            if !single,all[i] == "`",let end = all[(i+1)...].firstIndex(of:"`") {out.append(String(all[(i+1)..<end]));i = end+1;continue}
            if !single,i+1 < all.count,"$<>".contains(all[i]),all[i+1] == "(",i+2 >= all.count || all[i+2] != "(" {
                var depth = 0, end = i+1
                while end < all.count {
                    if all[end] == "(" {depth += 1} else if all[end] == ")" {depth -= 1;if depth == 0 {break}}
                    end += 1
                }
                if end > i+2 {out.append(String(all[(i+2)..<min(end,all.count)]))}
                i = end
            }
            i += 1
        }
        return out
    }

    private static let shells: Set<String> = ["sh","bash","zsh","dash","fish","ksh"]
    /// The command inside sh -c '…', only when that is all there is: a shell, one flag and one quoted text.
    private static func wrapped(_ text: String) -> String? {
        guard let match = text.wholeMatch(of:#/(?<shell>[A-Za-z0-9_.\/-]+)\s+-[a-z]*c\s+(?:'(?<plain>[^']*)'|"(?<double>(?:[^"\\]|\\[\s\S])*)"|(?<word>[A-Za-z0-9_.\/-]+))/#),shells.contains(name(String(match.shell))) else {return nil}
        if let plain = match.plain ?? match.word {return String(plain)}
        guard let double = match.double else {return nil}
        // Inside double quotes a backslash only covers these.
        var out = "", covered = false
        for c in double {
            if covered {
                if c.isNewline {} else if "$`\"\\".contains(c) {out.append(c)} else {out += "\\"+String(c)}
                covered = false
            } else if c == "\\" {covered = true} else {out.append(c)}
        }
        return out
    }
    private static func name(_ word: String) -> String { word.split(separator:"/").last.map(String.init) ?? word }
    /// The words after settings such as KEY=value and helpers such as env.
    private static func bare(_ words: [String]) -> [String] {
        var words = words[...]
        while let first = words.first {
            let isSetting = first.range(of:"^[A-Za-z_][A-Za-z0-9_]*=",options:.regularExpression) != nil
            guard isSetting || ["env","command","time","nohup","exec","builtin","(","{","!","then","do","else","if","while","nice","caffeinate"].contains(first) else {break}
            words = words.dropFirst()
        }
        return Array(words)
    }
    private static func program(_ words: [String]) -> String { bare(words).first.map { name($0.trimmingCharacters(in:CharacterSet(charactersIn:"("))) } ?? "" }
    private static func short(_ text: String) -> String { text.count > 60 ? text.prefix(28)+"…"+text.suffix(28):text }

    static func isSecret(_ word: String) -> Bool {
        let word = word.split(separator:"=").last.map(String.init) ?? word, last = name(word).lowercased()
        if [".env.example",".env.sample",".env.template"].contains(last) || last.hasSuffix(".pub") {return false}
        return word.contains(".ssh/") || word.contains(".aws/") || word.contains(".gnupg/") || last == ".env" || last.hasPrefix(".env.") || last == ".netrc" || last == ".npmrc"
            || last.hasPrefix("id_rsa") || last.hasPrefix("id_ed25519") || last.hasSuffix(".pem") || last == "auth.json" || last == "credentials" || last == "credentials.json"
    }
    /// Whether a path leads out of the project. Unknown when the project is.
    private static func outside(_ path: String,_ place: Place) -> Bool {
        let folder = place.project
        guard folder.hasPrefix("/"),!path.isEmpty,!path.contains("$"),!place.now.isEmpty || path.hasPrefix("/") || path.hasPrefix("~") else {return false}
        let raw = path.hasPrefix("~") ? home+path.dropFirst():path.hasPrefix("/") ? path:place.now+"/"+path
        let full = URL(fileURLWithPath:raw).standardizedFileURL.path, root = URL(fileURLWithPath:folder).standardizedFileURL.path
        return full != root && !full.hasPrefix(root+"/")
    }

    private static func explain(_ words: [String],_ text: String,_ folder: Place) -> (String,CommandPart.Risk) {
        var words = bare(words), says = "", risk = CommandPart.Risk.unknown
        guard let first = words.first else {return ("Sets a value for later",.fine)}
        if ["sudo","doas"].contains(name(first)) {
            words.removeFirst()
            while words.first?.hasPrefix("-") == true {words.removeFirst()}
            let inner = explain(words,text,folder)
            return ("Runs with administrator rights"+(inner.0.isEmpty ? "":". "+inner.0),.danger)
        }
        let tool = name(first), rest = Array(words.dropFirst())
        let flags = rest.filter { $0.hasPrefix("-") }, plain = rest.filter { !$0.hasPrefix("-") }
        func has(_ names: String...) -> Bool { flags.contains { flag in names.contains { name in
            // -rf holds both -r and -f. Long options are compared whole.
            name.hasPrefix("--") ? flag == name || flag.hasPrefix(name+"="):!flag.hasPrefix("--") && flag.dropFirst().contains(name.dropFirst().first!)
        } } }
        // Files a redirect writes are not arguments.
        let writes = redirects(text)
        let targets = plain.filter { !$0.contains(">") && !$0.contains("<") && !writes.map(\.path).contains($0) }
        func names(_ list: [String]) -> String { list.prefix(3).map(short).joined(separator:", ")+(list.count > 3 ? " and \(list.count-3) more":"") }
        var touched = [String]()

        switch tool {
        case "rm","rmdir","unlink","shred":
            says = (has("-r","-R","--recursive") ? "Deletes for good, with everything inside: ":"Deletes for good: ")+names(targets)
            let wide = targets.contains { ["/","~","*",".","..","./","../","/*","~/","$HOME","./*"].contains($0) || $0.hasPrefix("$") }
            risk = has("-r","-R","-f","--recursive","--force") || wide ? .danger:.care;touched = targets
        case "mv": says = "Moves or renames "+names(targets.dropLast())+" to "+(targets.last.map(short) ?? "");risk = .care;touched = targets
        case "cp","ditto","install": says = "Copies "+names(targets.dropLast())+" to "+(targets.last.map(short) ?? "");risk = .fine;touched = Array(targets.suffix(1))
        case "mkdir": says = "Makes a folder: "+names(targets);risk = .fine;touched = targets
        case "touch","ln","tee","truncate": says = "Makes or changes "+names(targets);risk = tool == "truncate" ? .care:.fine;touched = targets
        case "chmod","chown","xattr":
            says = "Changes who can use "+names(Array(targets.dropFirst()))
            risk = targets.first?.contains("777") == true || has("-R") ? .danger:.care;touched = Array(targets.dropFirst())
        case "dd","mkfs","fdisk","newfs": says = "Writes straight to a disk or file";risk = .danger
        case "diskutil": risk = targets.first.map { ["list","info"].contains($0) } == true ? .fine:.danger;says = risk == .fine ? "Lists disks":"Changes a disk"
        case "kill","pkill","killall": says = "Stops running programs: "+names(targets);risk = .care
        case "launchctl","crontab","defaults","networksetup","scutil","systemsetup","spctl","csrutil": says = "Reads or changes settings of this Mac";risk = .care
        case "osascript": says = "Controls other apps on this Mac";risk = .care
        case "security": says = "Works with the Keychain, where passwords are kept";risk = .danger
        case "open": says = "Opens "+names(targets);risk = .fine
        case "eval","source",".": says = "Runs commands from "+(targets.isEmpty ? "text":names(targets));risk = .care
        case "xargs":
            // Its own options come first, some with a value.
            let own = rest.prefix { $0.hasPrefix("-") || Int($0) != nil || $0.contains("{}") || $0 == "%" }
            let inner = explain(Array(rest.dropFirst(own.count)),"",folder)
            says = inner.0.isEmpty ? "Runs a command for every line it receives":"For every line it receives: "+inner.0;risk = max(inner.1,.care)
        case "find":
            if rest.contains("-delete") {says = "Finds files and deletes them for good";risk = .danger}
            else if let at = rest.firstIndex(where:{ ["-exec","-execdir","-ok"].contains($0) }) {
                let inner = explain(Array(rest[(at+1)...].prefix { ![";","+"].contains($0) }),"",folder)
                says = "For every file it finds: "+(inner.0.isEmpty ? "runs a command":inner.0);risk = max(inner.1,.care)
            } else {says = "Looks for files";risk = .fine}
        case "sed","perl":
            if has("-i","--in-place") {says = "Changes files in place: "+names(Array(targets.dropFirst()));risk = .care;touched = Array(targets.dropFirst())}
            else if tool == "perl" {says = "Runs code written in the command";risk = .care} else {says = "Reads and filters text";risk = .fine}
        case "ls","cat","head","tail","less","more","wc","sort","uniq","cut","tr","grep","egrep","fgrep","rg","ag","jq","yq","diff","cmp","file","stat","du","df","tree","nl","column","awk","strings","md5","shasum","bat","fd","comm","paste","fold","hexdump","xxd","realpath","basename","dirname":
            says = "Reads files or text";risk = .fine
        case "echo","printf","pwd","cd","pushd","popd","true","false","test","[","[[","date","which","type","whoami","uname","sleep","wait","id","hostname","env","printenv","set","export","unset","read","return","exit","fi","done","esac","seq","sw_vers","ps","lsof","uptime","history","alias","local","for","case":
            says = tool == "cd" ? "Goes to "+(targets.first.map(short) ?? "the home folder"):["ps","lsof","sw_vers","uname","whoami","id","hostname","uptime"].contains(tool) ? "Reads information about this Mac":"Prints or checks something";risk = .fine
            if ["env","printenv"].contains(tool) && targets.isEmpty {says = "Prints every environment variable, which can include keys";risk = .care}
        case "git": (says,risk) = git(rest,has("--force","--force-with-lease","-f"),names)
        case "gh","glab":
            let step = targets.prefix(2).joined(separator:" ")
            if targets.contains("delete") {says = "Deletes something on GitHub or GitLab";risk = .danger}
            else if ["merge","create","close","edit","comment","review","upload","run","rerun","set","ready","cancel"].contains(targets.dropFirst().first ?? "") {says = "Changes something online: "+step;risk = .care}
            else if targets.first == "api" {let sends = has("-X","-f","-F","--method","--field","--raw-field","--input");says = sends ? "Sends a request that can change things online":"Reads from the service";risk = sends ? .care:.fine}
            else {says = "Reads from the service: "+step;risk = .fine}
        case "npm","pnpm","yarn","bun":
            let step = targets.first ?? "install"
            if ["publish","unpublish","deprecate"].contains(step) {says = "Publishes or withdraws a package for everyone";risk = .danger}
            else if ["install","i","ci","add","update","up","upgrade"].contains(step) {says = "Downloads and installs packages"+(targets.count > 1 ? ": "+names(Array(targets.dropFirst())):"")+". Packages can run their own scripts";risk = .care}
            else if ["exec","x","dlx","create","init"].contains(step) {says = "Downloads and runs a package";risk = .care}
            else if ["uninstall","remove","rm"].contains(step) {says = "Removes packages: "+names(Array(targets.dropFirst()));risk = .care}
            else {says = "Runs the project’s script “"+(step == "run" ? targets.dropFirst().first ?? "":step)+"”";risk = .fine}
        case "npx","bunx","uvx","pipx": says = "Downloads and runs a package: "+(targets.first.map(short) ?? "");risk = .care
        case "pip","pip3","uv","poetry","gem","brew","apt","apt-get","dnf","yum","port","conda":
            if ["uninstall","remove","purge","rm","autoremove"].contains(targets.first ?? "") {says = "Removes software: "+names(Array(targets.dropFirst()));risk = .care}
            else if ["install","add","upgrade","update","sync","reinstall","tap","cask"].contains(targets.first ?? "") {says = "Downloads and installs software: "+names(Array(targets.dropFirst()));risk = .care}
            else if tool == "uv" || tool == "poetry" {says = "Runs a Python tool";risk = .care} else {says = "Lists or checks installed software";risk = .fine}
        case "cargo","go","swift","make","cmake","xcodebuild","swiftc","gradle","mvn","tsc","pytest","jest","vitest","eslint","prettier","ruff","mypy","ctest","bazel","clang","gcc","rustc","javac","dotnet","rake","just":
            if targets.contains("publish") {says = "Publishes a package for everyone";risk = .danger}
            else if targets.first == "clean" || targets.first == "install" {says = "Runs the project’s “"+targets[0]+"” step";risk = .care}
            else {says = "Builds, checks or tests the project";risk = .fine}
        case "python","python3","node","ruby","deno","php","sh","bash","zsh","tsx","ts-node","Rscript":
            if has("-c","-e","--eval") {says = "Runs code written in the command";risk = .care}
            else if text.contains("<<") {says = "Runs the code that follows it";risk = .care}
            else if rest.contains("-m") {says = "Runs the module "+(targets.first ?? "");risk = targets.first == "pip" ? .care:.fine}
            else if let script = targets.first {says = "Runs the script "+short(script);risk = .care;if outside(script,folder) {says += ", which is outside this project"}}
            else {says = flags.isEmpty ? "Opens an interpreter":"Asks the interpreter about itself";risk = .fine}
        case "curl","wget":
            let place = rest.compactMap { word in URL(string:word).flatMap { ["http","https"].contains($0.scheme ?? "") ? $0.host:nil } }.first
            let local = ["localhost","127.0.0.1","0.0.0.0","::1"].contains(place ?? "")
            let sends = has("-d","-F","-T","--data","--data-raw","--data-binary","--data-urlencode","--json","--form","--upload-file","--post-data","--post-file") || rest.contains { ["POST","PUT","DELETE","PATCH"].contains($0.replacingOccurrences(of:"-X",with:"")) }
            says = (sends ? "Sends data to ":"Downloads from ")+(place ?? "the internet")+(local ? ", on this Mac":"");risk = local ? .fine:sends ? .care:.fine
        case "ssh","scp","rsync","sftp","nc","telnet","ftp": says = tool == "rsync" && has("--delete") ? "Copies files and deletes the ones that aren’t in the source":"Connects to, or copies files with, another place";risk = tool == "rsync" && has("--delete") ? .danger:.care
        case "docker","podman","docker-compose":
            let step = targets.first ?? ""
            if ["rm","rmi","prune","kill","down"].contains(step) || targets.contains("prune") || targets.contains("rm") {says = "Removes containers, images or their data";risk = targets.contains("prune") || has("-v","--volumes") ? .danger:.care}
            else if ["ps","images","logs","inspect","version","info"].contains(step) {says = "Reads information about containers";risk = .fine}
            else {says = step == "push" ? "Publishes an image":"Builds or runs containers";risk = .care}
        case "kubectl","helm","terraform","tofu","aws","gcloud","az","fly","flyctl","vercel","netlify","wrangler","cf","heroku","firebase","supabase","pulumi","doctl":
            let reads = targets.contains { ["get","list","ls","describe","logs","status","plan","show","whoami","version","validate","fmt","init"].contains($0) || $0.hasPrefix("describe-") || $0.hasPrefix("list-") || $0.hasPrefix("get-") }
            let deletes = targets.contains { ["delete","destroy","rm","rb","remove","uninstall","terminate","purge"].contains($0) || $0.hasPrefix("delete-") || $0.hasPrefix("terminate-") }
            says = deletes ? "Deletes something on a live service":reads ? "Reads from a cloud service":"Changes or deploys to a live service";risk = deletes ? .danger:reads ? .fine:.care
        case "psql","mysql","sqlite3","mongosh","redis-cli","bq":
            let harmful = text.range(of:"\\b(drop|truncate|delete|flushall|flushdb|alter|update)\\b",options:[.regularExpression,.caseInsensitive]) != nil
            says = harmful ? "Changes or deletes data in a database":"Works with a database";risk = harmful ? .danger:.care
        case "tar","zip","unzip","gzip","gunzip","7z": says = "Packs or unpacks files";risk = .fine
        default:
            if first.hasPrefix("./") || first.hasPrefix("/") || first.hasPrefix("../") {says = "Runs the program "+short(first)+(outside(first,folder) && !first.hasPrefix("/usr/") && !first.hasPrefix("/bin/") ? ", which is outside this project":"");risk = .care}
        }
        for write in writes where !["/dev/null","/dev/stderr","/dev/stdout","/dev/tty"].contains(write.path) {
            says += (says.isEmpty ? "":". ")+(write.adds ? "Adds to ":"Replaces ")+short(write.path)
            risk = max(risk,write.adds ? .fine:.care);touched.append(write.path)
        }
        if let away = touched.first(where:{ outside($0,folder) }),!away.hasPrefix("/tmp/"),!away.hasPrefix("/dev/") {
            says += ". "+short(away)+" is outside this project";risk = max(risk,.care)
        }
        return (says,risk)
    }

    private static func git(_ rest: [String],_ force: Bool,_ names: ([String])->String) -> (String,CommandPart.Risk) {
        // Options before the step, such as -C folder, come with a value.
        var rest = rest[...]
        while let first = rest.first,first.hasPrefix("-") {rest = rest.dropFirst(["-C","-c","--git-dir","--work-tree"].contains(first) ? 2:1)}
        guard let step = rest.first else {return ("Uses Git",.fine)}
        let after = Array(rest.dropFirst()), plain = after.filter { !$0.hasPrefix("-") }
        switch step {
        case "push":
            if force || plain.contains(where:{ $0.hasPrefix("+") }) {return ("Replaces commits on the remote. Other people’s work there can be lost",.danger)}
            if after.contains("--delete") || after.contains("-d") || plain.contains(where:{ $0.hasPrefix(":") }) {return ("Deletes a branch or tag on the remote",.danger)}
            return ("Sends commits to the remote",.care)
        case "reset": return after.contains("--hard") ? ("Throws away changes that aren’t committed",.danger):("Takes back commits or staged files, and keeps the files",.care)
        case "clean": return after.contains(where:{ $0.hasPrefix("-n") || $0 == "--dry-run" }) ? ("Lists untracked files",.fine):("Deletes files that Git doesn’t track, for good",.danger)
        case "checkout","switch","restore":
            if step == "restore" && !after.contains("--staged") || force || after.contains("--discard-changes") || after.contains("--") || plain.first == "." {return ("Throws away changes in "+(plain.isEmpty ? "the project":names(plain)),.danger)}
            return step == "restore" ? ("Unstages files",.fine):("Changes to the branch "+(plain.last ?? ""),.fine)
        case "branch","tag": return after.contains(where:{ ["-D","-d","--delete"].contains($0) }) ? ("Deletes "+(step == "tag" ? "a tag":"a branch"),after.contains("-D") ? .danger:.care):("Lists or makes a "+step,.fine)
        case "stash": return ["drop","clear"].contains(plain.first ?? "") ? ("Deletes work that was set aside",.danger):("Sets changes aside or brings them back",.care)
        case "rebase","filter-branch","filter-repo": return ("Rewrites commits",.care)
        case "commit": return after.contains("--amend") ? ("Rewrites the last commit",.care):("Saves a commit",.fine)
        case "merge","pull","cherry-pick","revert","am","apply": return ("Brings other commits or changes into this branch",.care)
        case "add","rm","mv": return step == "rm" ? ("Removes files from the project",.care):("Prepares files for a commit",.fine)
        case "fetch","clone","submodule": return ("Downloads from the remote",.fine)
        case "config": return plain.count > 1 ? ("Changes a Git setting",.care):("Reads a Git setting",.fine)
        case "worktree": return plain.first == "remove" ? ("Removes a worktree",.care):("Lists or makes worktrees",.fine)
        case "status","diff","log","show","blame","ls-files","rev-parse","describe","remote","grep","reflog","shortlog","rev-list","cat-file","merge-base","for-each-ref","symbolic-ref": return step == "remote" && plain.count > 1 && !["show","get-url"].contains(plain[0]) ? ("Changes where the project is sent",.care):("Reads the project’s history",.fine)
        default: return ("",.unknown)
        }
    }

    /// Files that > and >> write to, outside quotes.
    private static func redirects(_ text: String) -> [(path: String,adds: Bool)] {
        var out = [(path: String,adds: Bool)](), quote: Character?, i = 0
        let head = text.contains("<<") ? String(text.prefix { !$0.isNewline }):text
        let all = Array(head)
        while i < all.count {
            let c = all[i]
            if c == "\\" {i += 2;continue}
            if let open = quote {if c == open {quote = nil};i += 1;continue}
            if c == "'" || c == "\"" {quote = c;i += 1;continue}
            guard c == ">" else {i += 1;continue}
            let adds = i+1 < all.count && all[i+1] == ">"
            i += adds ? 2:1
            if i < all.count,all[i] == "|" {i += 1}
            if i < all.count,all[i] == "&" || all[i] == "(" {i += 1;continue}
            if let path = words(String(all[i...])).first?.prefix(while:{ !"><;|&".contains($0) }),!path.isEmpty {out.append((String(path),adds))}
        }
        return out
    }
}

enum ShownText {
    /// The text as it will run, with a sign for each character that would be invisible, turn the text around or push a part out of sight.
    static func exact(_ text: String) -> String {
        var out = "", blanks = 0, lines = 0
        func settle() {
            if lines > 3 {out += "\n‹\(lines-1) empty lines›\n"} else {out += String(repeating:"\n",count:lines)}
            if blanks > 40 {out += "‹\(blanks) spaces›"} else {out += String(repeating:" ",count:blanks)}
            lines = 0;blanks = 0
        }
        for scalar in text.replacingOccurrences(of:"\r\n",with:"\n").unicodeScalars {
            if scalar == "\n" {if blanks > 40 {settle()};blanks = 0;lines += 1;continue}
            if scalar == " " || scalar == "\t" {blanks += scalar == "\t" ? 4:1;continue}
            if lines > 0 || blanks > 0 {settle()}
            let kind = scalar.properties.generalCategory
            if [.control,.format,.privateUse,.unassigned,.lineSeparator,.paragraphSeparator,.spaceSeparator].contains(kind) || scalar.properties.isDefaultIgnorableCodePoint || scalar == "\u{2800}" {
                out += "‹U+"+String(format:"%04X",scalar.value)+"›"
            } else {out.unicodeScalars.append(scalar)}
        }
        settle()
        return out
    }
}

/// The whole command first, exactly as it will run. The explanation below is only help: it can be wrong.
struct CommandPartsView: View {
    let command: String
    let parts: [CommandPart]
    var body: some View {
        let risky = parts.filter { $0.risk == .danger }.count, alone = parts.count == 1
        VStack(alignment:.leading,spacing:9) {
            Text(verbatim:ShownText.exact(command)).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                .padding(9).frame(maxWidth:.infinity,alignment:.leading).background(canvas,in:RoundedRectangle(cornerRadius:9)).overlay(RoundedRectangle(cornerRadius:9).strokeBorder(hairline))
            if !alone {Text("Step by step").font(.caption).foregroundStyle(muted)}
            // The risky step may be further down than the buttons.
            if risky > 0,parts.count > 2 {Text(risky == 1 ? "1 of these \(parts.count) steps is risky":"\(risky) of these \(parts.count) steps are risky").fontWeight(.semibold).foregroundStyle(danger)}
            ForEach(parts.indices,id:\.self) { index in
                let part = parts[index], tint = part.risk == .danger ? danger:part.risk == .care ? amber:muted
                VStack(alignment:.leading,spacing:4) {
                    if !part.after.isEmpty {Text(part.after).font(.caption).foregroundStyle(muted)}
                    if !alone || part.text != command.trimmingCharacters(in:.whitespacesAndNewlines) {
                        Text(verbatim:ShownText.exact(part.text)).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                    Label(part.says.isEmpty ? "Quindeo doesn’t know this command. Read it before you allow it.":part.says,
                          systemImage:part.risk == .danger ? "exclamationmark.octagon.fill":part.risk == .care ? "exclamationmark.triangle":part.risk == .fine ? "checkmark":"questionmark.circle")
                        .font(.system(size:11.5)).foregroundStyle(tint).fixedSize(horizontal:false,vertical:true)
                }
                .padding(.leading,part.risk >= .care ? 9:0)
                .overlay(alignment:.leading) {if part.risk >= .care {Capsule().fill(tint).frame(width:2.5)}}
            }
            Text("Quindeo explains commands it knows and can miss a risk.").font(.caption).foregroundStyle(muted)
        }
    }
}
