import Foundation

/// The site a project's remote is on. GitHub goes through gh, GitLab through glab and Azure DevOps through az,
/// each with the sign-in the user already has there.
struct Forge: Equatable {
    enum Kind: String { case github = "GitHub", gitlab = "GitLab", azure = "Azure DevOps" }
    var kind: Kind
    var host: String
    /// "owner/name", "group/sub/name" or "organization/project/repository".
    var path: String
    var name: String { kind.rawValue }
    var noun: String { kind == .gitlab ? "merge request":"pull request" }
    var mark: String { kind == .gitlab ? "!":"#" }

    static let programs: [Kind:String] = [.github:"gh",.gitlab:"glab",.azure:"az"]
    /// Tests put stand-ins here.
    static var tools: [Kind:String] = programs.compactMapValues { name in searchPaths.map { $0+"/"+name }.first(where:FileManager.default.isExecutableFile) }
    var tool: String? { kind == .github ? Ship.tool:Self.tools[kind] }
    var signIn: String {
        switch kind {
        case .github: return Ship.signIn
        case .gitlab: return "Sign in to GitLab’s command line tool first. Run glab auth login in Terminal."
        case .azure: return "Sign in to Azure’s command line tool first. Run az login in Terminal, and az extension add --name azure-devops once."
        }
    }

    /// Accepts the usual HTTPS and SSH forms. A GitLab of one's own is recognized by a name that starts with "gitlab.".
    static func read(_ remote: String) -> Forge? {
        if let path = Ship.repository(remote) {return Forge(kind:.github,host:"github.com",path:path)}
        guard let match = remote.range(of:"^(?:https://(?:[^/@]+@)?|ssh://git@|git@)",options:.regularExpression) else {return nil}
        let short = remote[match] == "git@"
        var rest = String(remote[match.upperBound...])
        guard let cut = rest.firstIndex(of:short ? ":":"/") else {return nil}
        let host = String(rest[..<cut]).lowercased()
        rest = String(rest[rest.index(after:cut)...])
        while rest.hasSuffix("/") {rest.removeLast()}
        if rest.hasSuffix(".git") {rest.removeLast(4)}
        guard host.range(of:"^[a-z0-9.-]+(:[0-9]+)?$",options:.regularExpression) != nil else {return nil}
        var parts = rest.components(separatedBy:"/")
        func plain(_ part: String) -> Bool { !part.isEmpty && part != "." && part != ".." && !part.unicodeScalars.contains(where:Remote.control) }
        if host == "gitlab.com" || host.hasPrefix("gitlab.") {
            guard parts.count >= 2,parts.allSatisfy({ plain($0) && $0.range(of:"^[A-Za-z0-9_.+-]+$",options:.regularExpression) != nil }) else {return nil}
            // An SSH port says nothing about the web address.
            return Forge(kind:.gitlab,host:remote.hasPrefix("ssh://") ? String(host.split(separator:":")[0]):host,path:rest)
        }
        parts = parts.map { $0.removingPercentEncoding ?? $0 }
        if host == "ssh.dev.azure.com",parts.count == 4,parts[0] == "v3" {parts.removeFirst()}
        else if host == "dev.azure.com",parts.count == 4,parts[2] == "_git" {parts.remove(at:2)}
        else if host.hasSuffix(".visualstudio.com"),host.split(separator:".").count == 3 {
            if parts.first?.lowercased() == "defaultcollection" {parts.removeFirst()}
            guard parts.count == 3,parts[1] == "_git" else {return nil}
            parts = [String(host.split(separator:".")[0]),parts[0],parts[2]]
        } else {return nil}
        guard parts.count == 3,parts.allSatisfy({ plain($0) && !$0.hasPrefix("-") && !$0.contains("/") && !$0.contains("@") }) else {return nil}
        return Forge(kind:.azure,host:"dev.azure.com",path:parts.joined(separator:"/"))
    }
    static func of(_ folder: String) -> Forge? { Git.text(Git.read(folder,["config","--get","remote.origin.url"])).flatMap(read) }

    /// A token in the environment is for one server. glab would send it to any, so another server uses its own sign-in.
    static func environment(_ kind: Kind,_ host: String,_ now: [String:String] = ProcessInfo.processInfo.environment) -> [String:String] {
        if kind == .azure {return ["AZURE_CORE_ONLY_SHOW_ERRORS":"true","AZURE_CORE_NO_COLOR":"true"]}
        let named = ["GITLAB_HOST","GITLAB_URI","GL_HOST"].compactMap { now[$0] }.first { !$0.isEmpty } ?? "gitlab.com"
        let own = (named.contains("://") ? URLComponents(string:named).flatMap { parts in parts.host.map { $0+(parts.port.map { ":\($0)" } ?? "") } }:named)?.lowercased()
        return kind == .gitlab && own != host ? ["GITLAB_TOKEN":"","GITLAB_ACCESS_TOKEN":"","OAUTH_TOKEN":""]:[:]
    }
    func run(_ folder: String,_ arguments: [String],limit: Int = 4_000_000) -> Command.Output? {
        guard let tool else {return nil}
        return Command.run(tool,arguments,environment:Tool.environment.merging(Self.environment(kind,host)) { $1 },errors:false,folder:folder,seconds:60,limit:limit)
    }
    /// The same with what the tool says when it refuses.
    func tell(_ folder: String,_ arguments: [String]) -> Command.Output? {
        guard let tool else {return nil}
        return Command.run(tool,arguments,environment:Tool.environment.merging(Self.environment(kind,host)) { $1 },errors:true,folder:folder,seconds:60,limit:1_000_000)
    }
    func reason(_ output: Command.Output?,_ text: String) -> ChangeFailure {
        let said = String(decoding:output?.output ?? Data(),as:UTF8.self).lowercased()
        return ["auth login","az login","401 unauthorized","requires the extension","azure-devops extension"].contains(where:said.contains) ? ChangeFailure(message:text+" "+signIn):Git.reason(output,text)
    }

    // GitLab

    var project: String { "projects/"+(path.addingPercentEncoding(withAllowedCharacters:.alphanumerics.union(CharacterSet(charactersIn:"-_."))) ?? path) }
    private func gitlab(_ method: String,_ place: String,_ fields: [(String,String)] = []) -> [String] {
        ["api","--hostname",host,"--method",method]+fields.flatMap { ["--raw-field",$0.0+"="+$0.1] }+[project+place]
    }
    private static func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? "" }
    private func read(_ folder: String,_ arguments: [String]) -> Any? {
        guard let output = run(folder,arguments),output.status == 0 else {return nil}
        return try? JSONSerialization.jsonObject(with:output.output)
    }
    static func bucket(gitlab status: String,optional: Bool) -> String {
        switch status {
        case "success": return "pass"
        case "failed": return optional ? "skipping":"fail"
        case "canceled","canceling": return "cancel"
        case "manual","skipped": return "skipping"
        default: return "pending"
        }
    }

    // Azure DevOps

    var parts: [String] { path.components(separatedBy:"/") }
    var organization: String { "https://dev.azure.com/"+(parts[0].addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? parts[0]) }
    var web: String { kind == .azure ? organization+"/"+parts[1...].enumerated().map { ($0.offset == 1 ? "_git/":"")+($0.element.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? "") }.joined(separator:"/"):"https://"+host+"/"+path }
    /// az reads a file when a value starts with "@" or has "=@" at its first "@". Text from the user must stay text.
    static func safe(_ text: String) -> String {
        guard let at = text.firstIndex(of:"@"),at == text.startIndex || text[text.index(before:at)] == "=" else {return text}
        return text[..<at]+" "+text[at...]
    }

    // Reading and changing a request

    func pull(_ folder: String,_ number: Int?) -> PullRequest? {
        let branch = Git.text(Git.read(folder,["symbolic-ref","--short","--quiet","HEAD"])) ?? ""
        guard number != nil || !branch.isEmpty else {return nil}
        if kind == .gitlab {
            var number = number
            if number == nil {
                let rows = read(folder,gitlab("GET","/merge_requests?order_by=updated_at&per_page=20&source_branch="+Self.encode(branch))) as? [JSON] ?? []
                number = (rows.first { $0.str("state") == "opened" } ?? rows.first)?["iid"] as? Int
            }
            guard let number,let info = read(folder,gitlab("GET","/merge_requests/\(number)")) as? JSON,info["iid"] as? Int == number,info.str("web_url").hasPrefix("https://"+host+"/") else {return nil}
            let merge = info.str("detailed_merge_status")
            var pull = PullRequest(number:number,url:info.str("web_url"),title:info.str("title"),state:info.str("state") == "opened" ? "OPEN":info.str("state") == "merged" ? "MERGED":"CLOSED",
                                   draft:info["draft"] as? Bool ?? false,base:info.str("target_branch"),head:info.str("sha"),mergeable:info["has_conflicts"] as? Bool == true || merge == "conflict" ? "CONFLICTING":merge == "mergeable" ? "MERGEABLE":"UNKNOWN")
            let pipeline = info.obj("head_pipeline").isEmpty ? info.obj("pipeline"):info.obj("head_pipeline")
            if let id = pipeline["id"] as? Int {
                let rows = read(folder,gitlab("GET","/pipelines/\(id)/jobs?per_page=100")) as? [JSON] ?? []
                pull.checks = rows.map { PullCheck(name:$0.str("name"),bucket:Self.bucket(gitlab:$0.str("status"),optional:$0["allow_failure"] as? Bool ?? false),link:$0.str("web_url")) }
                if pull.checks.isEmpty {pull.checks = [PullCheck(name:"Pipeline",bucket:Self.bucket(gitlab:pipeline.str("status"),optional:false),link:pipeline.str("web_url"))]}
            }
            return pull
        }
        guard kind == .azure else {return nil}
        guard number != nil || Self.safe(branch) == branch else {return nil}
        var info: JSON?
        if let number {info = read(folder,["repos","pr","show","--id",String(number),"--org",organization,"--output","json"]) as? JSON}
        else {
            let rows = read(folder,["repos","pr","list","--org",organization,"--project",parts[1],"--repository",parts[2],"--source-branch="+branch,"--status","all","--top","20","--output","json"]) as? [JSON] ?? []
            info = rows.first { $0.str("status") == "active" } ?? rows.first
        }
        guard let info,let id = info["pullRequestId"] as? Int else {return nil}
        let state = info.str("status")
        var pull = PullRequest(number:id,url:web+"/pullrequest/\(id)",title:info.str("title"),state:state == "active" ? "OPEN":state == "completed" ? "MERGED":"CLOSED",draft:info["isDraft"] as? Bool ?? false,
                               base:info.str("targetRefName").replacingOccurrences(of:"refs/heads/",with:""),head:info.obj("lastMergeSourceCommit").str("commitId"),
                               mergeable:info.str("mergeStatus") == "conflicts" ? "CONFLICTING":info.str("mergeStatus") == "succeeded" ? "MERGEABLE":"UNKNOWN")
        let rows = read(folder,["repos","pr","policy","list","--id",String(id),"--org",organization,"--output","json"]) as? [JSON] ?? []
        // Reviewer policies wait for people. Only builds and status checks end by themselves.
        pull.checks = rows.compactMap { row in
            let rule = row.obj("configuration"), type = rule.obj("type").str("displayName")
            guard ["Build","Status"].contains(type),rule["isEnabled"] as? Bool != false else {return nil}
            let name = rule.obj("settings").str("displayName")
            let bucket = ["approved":"pass","rejected":"fail","broken":"fail","notApplicable":"skipping"][row.str("status")] ?? "pending"
            return PullCheck(name:name.isEmpty ? type:name,bucket:bucket,link:pull.url)
        }
        return pull
    }
    func methods(_ folder: String) -> [String] {
        // GitLab itself decides between a merge commit and a fast forward.
        if kind == .gitlab {
            let rule = (read(folder,gitlab("GET","")) as? JSON)?.str("squash_option") ?? ""
            return rule == "never" ? ["merge"]:rule == "always" ? ["squash"]:["squash","merge"]
        }
        return ["squash","merge"]
    }
    func open(_ folder: String,_ plan: Ship.Plan) -> Result<String,ChangeFailure> {
        let made: Command.Output?
        if kind == .gitlab {
            made = tell(folder,gitlab("POST","/merge_requests",[("source_branch",plan.branch),("target_branch",plan.base),("title",(plan.draft ? "Draft: ":"")+plan.title),("description",plan.body)]))
        } else {
            guard Self.safe(plan.branch) == plan.branch,Self.safe(plan.base) == plan.base else {return .failure(ChangeFailure(message:"The branch is pushed, but its name can’t be given to Azure’s tool. Open the pull request on the site."))}
            made = tell(folder,["repos","pr","create","--org",organization,"--project",parts[1],"--repository",parts[2],"--source-branch="+plan.branch,"--target-branch="+plan.base,
                                "--title="+Self.safe(plan.title),"--description="+Self.safe(plan.body),"--draft",plan.draft ? "true":"false","--output","json"])
        }
        let text = String(decoding:made?.output ?? Data(),as:UTF8.self)
        guard made?.status == 0,let start = text.firstIndex(of:"{"),let info = json(Data(text[start...].utf8)) else {return .failure(reason(made,"The branch is pushed, but \(name) did not open a \(noun)."))}
        if kind == .gitlab,info.str("web_url").hasPrefix("https://"+host+"/") {return .success(info.str("web_url"))}
        if kind == .azure,let id = info["pullRequestId"] as? Int {return .success(web+"/pullrequest/\(id)")}
        return .failure(ChangeFailure(message:"The branch is pushed, but \(name) gave no link to the \(noun)."))
    }
    /// The site's own form, for a Mac without its command line tool.
    func form(_ plan: Ship.Plan) -> String {
        if kind == .github {return Ship.compare(path,plan)}
        var link = URLComponents(string:web+(kind == .gitlab ? "/-/merge_requests/new":"/pullrequestcreate"))
        link?.queryItems = kind == .gitlab ? [URLQueryItem(name:"merge_request[source_branch]",value:plan.branch),URLQueryItem(name:"merge_request[target_branch]",value:plan.base)]:
            [URLQueryItem(name:"sourceRef",value:plan.branch),URLQueryItem(name:"targetRef",value:plan.base)]
        return link?.string ?? web
    }
    static func isForm(_ link: String) -> Bool { ["/compare/","/-/merge_requests/new?","/pullrequestcreate?"].contains(where:link.contains) }
    func ready(_ folder: String,_ pull: PullRequest) -> ChangeFailure? {
        let done = kind == .gitlab ? tell(folder,["mr","update",String(pull.number),"--ready","--repo",web]):
            tell(folder,["repos","pr","update","--id",String(pull.number),"--org",organization,"--draft","false","--output","json"])
        return done?.status == 0 ? nil:reason(done,"\(name) did not mark it ready.")
    }
    func merge(_ folder: String,_ pull: PullRequest,_ method: String) -> ChangeFailure? {
        guard ["squash","merge"].contains(method),!pull.head.isEmpty else {return ChangeFailure(message:"Choose how to merge.")}
        let squash = method == "squash" ? "true":"false"
        if kind == .gitlab {
            let done = tell(folder,gitlab("PUT","/merge_requests/\(pull.number)/merge",[("sha",pull.head),("squash",squash)]))
            return done?.status == 0 ? nil:reason(done,"GitLab did not merge it.")
        }
        // az can't name the commit to merge, so look once more right before.
        guard self.pull(folder,pull.number)?.head == pull.head else {return ChangeFailure(message:"The branch changed since you looked. Read it again first.")}
        let done = tell(folder,["repos","pr","update","--id",String(pull.number),"--org",organization,"--status","completed","--squash",squash,"--output","json"])
        return done?.status == 0 ? nil:reason(done,"Azure DevOps did not complete it.")
    }
    func log(_ folder: String,_ check: PullCheck) -> String {
        guard kind == .gitlab,let job = check.link.range(of:"/-/jobs/[0-9]+$",options:.regularExpression) else {return ""}
        let read = run(folder,gitlab("GET","/jobs/"+check.link[job].dropFirst(8)+"/trace"),limit:20_000_000)
        return read.map { Tool.plain(String(decoding:$0.output,as:UTF8.self)).replacingOccurrences(of:"(?m)^section_(start|end):.*$",with:"",options:.regularExpression) } ?? ""
    }
    func issues(_ folder: String,_ search: String) -> Result<[Issue],ChangeFailure> {
        guard kind == .gitlab else {return .failure(ChangeFailure(message:"Quindeo can’t list Azure Boards work items yet. Paste the work item’s text into your message instead."))}
        guard tool != nil else {return .failure(ChangeFailure(message:"Install GitLab’s command line tool, glab, to list issues."))}
        let place = "/issues?state=opened&per_page=50"+(search.isEmpty ? "":"&search="+Self.encode(search))
        guard let rows = read(folder,gitlab("GET",place)) as? [JSON] else {return .failure(reason(tell(folder,gitlab("GET","/issues?per_page=1")),"GitLab did not list this project’s issues."))}
        return .success(rows.compactMap { row in
            guard let number = row["iid"] as? Int,row.str("web_url").hasPrefix("https://"+host+"/") else {return nil}
            return Issue(source:.gitlab,key:String(number),title:row.str("title"),body:row.str("description"),url:row.str("web_url"),author:row.obj("author").str("username"))
        })
    }
}
