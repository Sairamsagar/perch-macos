import AppKit
import SwiftUI

func testDiffs() throws {
    let top = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-diffs-"+UUID().uuidString)
    try FileManager.default.createDirectory(at:top,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:top)}
    diffLineMarks()
    diffOpenFiles()
    diffGuides()
    try diffCheckouts(top.path)
    try diffCopies(top.path)
    diffOwnParsing()
    try diffOwnCommand(top.path)
    try diffRepositories(top.path)
}

@discardableResult private func diffShell(_ folder: String,_ command: String) -> String {
    let who = ["GIT_AUTHOR_NAME":"T","GIT_AUTHOR_EMAIL":"t@example.com","GIT_COMMITTER_NAME":"T","GIT_COMMITTER_EMAIL":"t@example.com","GIT_CONFIG_GLOBAL":"/dev/null"]
    guard let result = Command.run("/bin/sh",["-c",command],environment:who,errors:true,folder:folder,seconds:60,limit:1_000_000),result.status == 0 else {fatalError(command)}
    return String(decoding:result.output,as:UTF8.self).trimmingCharacters(in:.newlines)
}
private func newRepository(_ path: String) throws {
    try FileManager.default.createDirectory(atPath:path+"/sub",withIntermediateDirectories:true)
    diffShell(path,"git init -q -b main && echo one > a.txt && echo two > sub/b.txt && git add . && git commit -qm first")
}
/// Enough of a repository for a search, without starting Git.
private func hollowRepository(_ path: String) throws {
    try FileManager.default.createDirectory(atPath:path+"/.git",withIntermediateDirectories:true)
    try "ref: refs/heads/main\n".write(toFile:path+"/.git/HEAD",atomically:true,encoding:.utf8)
}
private func last(_ path: String) -> String { URL(fileURLWithPath:path).lastPathComponent }

private func diffLineMarks() {
    func change(_ a: String,_ b: String) -> [Range<Int>]? { LineMarks.change(Array(a),Array(b)).map { [$0.old,$0.new] } }
    check(change("let count = 1","let count = 2") == [12..<13,12..<13],"mark one changed character")
    check(change("let count = 1","let counter = 1") == [4..<9,4..<11],"mark a whole word, not half of it")
    check(change("foo bar","foo big bar") == [4..<4,4..<8],"mark only what was put in")
    check(change("x = 1","    x = 1") == [0..<0,0..<4],"mark new indentation")
    check(change("say 👩‍👩‍👧 hi","say 👍 hi") == [4..<5,4..<5],"count an emoji as one character")
    check(change("alpha()","return nil") == nil && change("same","same") == nil && change("","x") == nil,"mark nothing in lines with little in common")
    let long = String(repeating:"a ",count:300)
    check(change(long+"1",long+"2") == nil,"leave very long lines alone")

    func line(_ kind: DiffLine.Kind,_ text: String,cut: Bool = false) -> DiffLine { DiffLine(kind:kind,text:text,cut:cut) }
    let pairs = LineMarks.marks([line(.context,"{"),line(.removed,"let a = 1"),line(.removed,"let b = 1"),line(.added,"let a = 2"),line(.added,"let b = 2"),line(.context,"}")])
    check(pairs == [1:8..<9,2:8..<9,3:8..<9,4:8..<9],"pair removed and added lines in order")
    check(LineMarks.marks([line(.removed,"call(one)"),line(.added,"// a remark that is new"),line(.added,"call(two)")]) == [0:5..<8,2:5..<8],"skip a new line between a pair")
    check(LineMarks.marks([line(.removed,"let a = 1"),line(.gap,""),line(.added,"let a = 2")]).isEmpty,"never pair lines from two blocks")
    check(LineMarks.marks([line(.removed,"let a = 1",cut:true),line(.added,"let a = 2")]).isEmpty,"never compare a shortened line")
    let many = (0..<61).map { line(.removed,"let a = \($0)") }+(0..<61).map { line(.added,"let b = \($0)") }
    check(LineMarks.marks(many).isEmpty && LineMarks.marks([line(.removed,"let a = 1"),line(.added,"let a = 2")],limit:1).isEmpty,"leave rewrites and hidden lines alone")
}

private func diffOpenFiles() {
    func file(_ name: String,_ count: Int) -> ChangedFile { ChangedFile(path:name,lines:Array(repeating:DiffLine(kind:.added,text:"x"),count:count)) }
    let ten = (0..<10).map { file("\($0)",20) }
    check(OpenFiles.start(ten,all:false) == [0] && OpenFiles.start(Array(ten.prefix(6)),all:false).count == 6,"open few files by themselves")
    check(OpenFiles.start(ten,all:true).count == 10,"open every file when asked to")
    let huge = (0..<100).map { file("\($0)",1000) }, open = OpenFiles.start(huge,all:true)
    check(open.contains(0) && open.count*OpenFiles.shownLines <= OpenFiles.mostLines,"a huge change set opens only in part")
    let three = Array(ten.prefix(3))
    check(OpenFiles.again(three,opened:["1"],known:["0","1"],all:true) == ["1","2"],"after a refresh a new file opens and a closed one stays closed")
    check(OpenFiles.again(three,opened:["1"],known:["0","1"],all:false) == ["1"],"a refresh opens nothing by default")
}

private func diffGuides() {
    let files = [ChangedFile(path:"a.swift",lines:[DiffLine(kind:.added,number:1,text:"let a = 1")])]
    let plain = Reviewer.prompt(files,task:"Add a")
    check(plain == Reviewer.prompt(files,task:"Add a",guide:" \n ") && !plain.contains("asks reviewers"),"no review instructions leave the prompt as it was")
    let guided = Reviewer.prompt(files,task:"Add a",guide:"  Check every query.\n")
    guard let wish = guided.range(of:"look for\nCheck every query.\n=== End"),let changes = guided.range(of:"=== a.swift") else {return check(false,"review instructions have their own section")}
    check(wish.upperBound < changes.lowerBound && guided.contains("Don't change any file") && guided.contains("never allows you to change a file"),"review instructions have their own section, and the reviewer still only reads")
    check(Reviewer.guide(String(repeating:"x",count:3000)).count == 2000,"review instructions have a limit")

    let store = Store();store.local = LocalStateFile()
    store.local.workspaces = [Workspace(project:"/p/shop",source:"/p/shop",path:"/c/shop/task",folder:"/c/shop/task",branch:"quindeo/task",base:"0")]
    store.setReviewGuide(" Look at money. ",for:"/c/shop/task")
    check(store.local.reviewGuides == ["/p/shop":"Look at money."] && store.reviewGuide(for:"/p/shop") == "Look at money." && store.reviewGuide(for:"/p/other").isEmpty,"a copy shares its project's review instructions")
    store.setReviewGuide("",for:"/p/shop");check(store.local.reviewGuides == nil,"remove review instructions")
    store.setDiffCommand(" git diff --staged\n",for:"/c/shop/task")
    check(store.local.diffCommands == ["/p/shop":"git diff --staged"] && store.diffCommand(for:"/p/shop") == "git diff --staged" && store.diffCommand(for:"/p/other") == nil,"keep a diff command for each project")
    store.setDiffCommand(" ",for:"/p/shop");check(store.diffCommand(for:"/p/shop") == nil && store.local.diffCommands == nil,"remove a diff command")
}

private func diffCheckouts(_ top: String) throws {
    let repo = top+"/repo", files = FileManager.default
    try newRepository(repo)
    diffShell(repo,"git worktree add -q -b topic/login ../linked && git worktree add -q --detach ../loose && git worktree add -q -b lost ../lost && git worktree lock ../loose && rm -rf ../lost ../loose/sub")
    check(CheckoutLabel.read(repo+"/sub") == "main" && CheckoutLabel.read(top+"/linked/sub") == "topic/login","read the branch from any folder in a checkout")
    check(CheckoutLabel.read(top+"/loose") == String(diffShell(repo,"git rev-parse HEAD").prefix(7)),"a checkout without a branch shows its commit")
    check(CheckoutLabel.isWorktree(top+"/linked/sub") && !CheckoutLabel.isWorktree(repo) && !CheckoutLabel.isWorktree(top),"tell a linked worktree from the main checkout")
    check(CheckoutLabel.read(top) == nil && CheckoutLabel.read("") == nil && CheckoutLabel.read("relative") == nil && !CheckoutLabel.covers(top),"no branch outside Git")
    try files.createDirectory(atPath:top+"/part",withIntermediateDirectories:true)
    try "gitdir: ../repo/.git\n".write(toFile:top+"/part/.git",atomically:true,encoding:.utf8)
    check(CheckoutLabel.read(top+"/part") == "main" && !CheckoutLabel.isWorktree(top+"/part"),"follow a relative link, and a submodule is no worktree")
    try hollowRepository(top+"/odd")
    try String(repeating:"x",count:5000).write(toFile:top+"/odd/.git/HEAD",atomically:true,encoding:.utf8)
    check(CheckoutLabel.read(top+"/odd") == nil && CheckoutLabel.label("ref: refs/heads/.invalid") == nil && CheckoutLabel.label("not a commit") == nil,"ignore a damaged or oversized HEAD")

    let sample = ["worktree /p/main","HEAD 1111111111111111111111111111111111111111","branch refs/heads/main","","worktree /p/two words","HEAD 2222222222222222222222222222222222222222","detached","locked on a disk","",
                  "worktree /p/store","bare","","worktree /p/gone","HEAD 3","branch refs/heads/feature/x","prunable gitdir file points to non-existent location","",""].joined(separator:"\0")
    let parsed = Worktree.parse(Data(sample.utf8))
    check(parsed.map(\.path) == ["/p/main","/p/two words","/p/store","/p/gone"] && parsed.map(\.branch) == ["main",nil,nil,"feature/x"],"read Git's list of worktrees")
    check(parsed[1].locked && parsed[1].title == "No branch, 2222222 · two words (locked)" && parsed[2].bare && parsed[3].missing && !parsed[0].missing,"read the state of each worktree")
    check(Worktree.parse(Data()).isEmpty,"no worktrees in an empty list")

    let others = Worktree.others(repo+"/sub")
    check(Set(others.map { last($0.path) }) == ["linked","loose"] && others.first { last($0.path) == "linked" }?.branch == "topic/login","offer other worktrees that still exist")
    check(Set(Worktree.others(top+"/linked").map { last($0.path) }) == ["repo","loose"] && Worktree.others(top).isEmpty && Worktree.others("").isEmpty,"offer the main checkout from a worktree, and nothing outside Git")
    guard let linked = others.first(where:{ last($0.path) == "linked" }),let loose = others.first(where:{ last($0.path) == "loose" }) else {return check(false,"both worktrees")}
    check(Worktree.place(repo+"/sub",in:linked) == linked.path+"/sub" && Worktree.place(repo+"/sub",in:loose) == loose.path && Worktree.place(repo,in:linked) == linked.path,"stay in the same folder of a project when the worktree has it")
    let store = Store();store.local = LocalStateFile();store.trust(repo)
    store.folder = repo;store.also = [linked.path];store.use(linked.path)
    check(store.folder == linked.path && !store.separate && store.also.isEmpty && !store.trusts(linked.path),"work in a chosen worktree itself, and still ask about trust")
}

private func diffCopies(_ top: String) throws {
    let refs = ["refs/heads/main","refs/heads/fix-login","refs/heads/area/one","refs/heads/Me/Task","refs/tags/v2","refs/stash"]
    func free(_ slug: String,_ prefix: String) -> String? { Workspaces.free(slug,prefix:prefix,refs:refs,taken:{ _ in false })?.branch }
    check(free("task","team/") == "team/task" && free("task","jo-") == "jo-task" && free("task","") == "task","a branch starts with the chosen prefix, or with none")
    check(free("fix-login","") == "fix-login-2" && free("area","") == "area-2" && free("task","me/") == "me/task-2","find a free branch name")
    check(free("v2","") == "v2-2" && free("head","") == "head-2" && free("stash","") == "stash-2","never take a name that Git reads as something else")
    check(free("task","main/") == "main-task","a branch in the way of the prefix still leaves a name")
    check(Workspaces.free("task",prefix:"",refs:[],taken:{ $0 != "task-3" })?.label == "task-3" && Workspaces.free("task",prefix:"",refs:[],taken:{ _ in true }) == nil,"skip folders that exist")

    let repo = top+"/branches", copies = top+"/copies"
    try newRepository(repo)
    diffShell(repo,"git branch team && git branch fix-login")
    func make(_ prefix: String) throws -> Workspace { try Workspaces.create(repo,name:"Fix login",prefix:prefix,in:copies).get().workspace }
    let bare = try make(""), team = try make("team/"), own = try make("jo/"), odd = try make("--force")
    check([bare,team,own,odd].map(\.branch) == ["fix-login-2","team-fix-login","jo/fix-login-3","quindeo/fix-login-4"],"make copies with each prefix")
    check(diffShell(bare.path,"git branch --show-current") == "fix-login-2" && CheckoutLabel.read(own.path) == "jo/fix-login-3" && CheckoutLabel.isWorktree(own.path),"a copy is on its own branch")
}

private func diffOwnParsing() {
    func files(_ text: String) -> [ChangedFile] { Diff.parse(OwnDiff.normal(text)) }
    let git = "diff --git a/x.txt b/x.txt\nindex 1..2 100644\n--- a/x.txt\n+++ b/x.txt\n@@ -1 +1 @@\n-one\n+two\n"
    check(OwnDiff.normal(git) == git,"leave a Git diff as it is")
    let plain = files("--- old.txt\t2026-01-01 10:00\n+++ new.txt\t2026-01-02 10:00\n@@ -1 +1 @@\n-one\n+two\n--- b.txt\n+++ b.txt\n@@ -1 +1,2 @@\n one\n+two\n")
    check(plain.map(\.path) == ["new.txt","b.txt"] && plain.map(\.added) == [1,1] && plain.map(\.removed) == [1,0],"read a diff that Git didn't make")
    let sign = files("--- a.sql\n+++ a.sql\n@@ -1,2 +1,2 @@\n--- old\n+++ new\n same\n")
    check(sign.count == 1 && sign[0].lines.map(\.text) == ["-- old","++ new","same"],"a changed line is never taken for a file")
    check(files("--- /dev/null\n+++ b/new.txt\n@@ -0,0 +1 @@\n+hi\n").first.map { $0.path == "new.txt" && $0.state == .added } == true && files("--- a/old.txt\n+++ /dev/null\n@@ -1 +0,0 @@\n-hi\n").first.map { $0.path == "old.txt" && $0.state == .deleted } == true,"tell new and deleted files")
    check(files("diff --git src/x src/x\n--- src/x\n+++ src/x\n@@ -1 +1 @@\n-1\n+2\n").map(\.path) == ["src/x"] && files("diff --git i/x w/x\n--- i/x\n+++ w/x\n@@ -1 +1 @@\n-1\n+2\n").map(\.path) == ["x"] && files("--- a/x\n+++ a/x\n@@ -1 +1 @@\n-1\n+2\n").map(\.path) == ["a/x"],"read names with other prefixes or none")

    func outcome(_ text: String,_ end: DiffCommand.End,_ errors: String = "") -> OwnDiff.Outcome { OwnDiff.outcome(.init(output:Data(text.utf8),errors:Data(errors.utf8),end:end)) }
    let colored = outcome("\u{1B}[1mdiff --git a/x b/x\u{1B}[m\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n\u{1B}[31m-1\u{1B}[m\n\u{1B}[32m+2\u{1B}[m\n",.exited(0))
    check(colored.files.first?.lines.map(\.text) == ["1","2"] && !colored.failed,"read a diff in color")
    check(outcome(git,.exited(1)) == outcome(git,.exited(0)) && outcome(git,.exited(1)).message.isEmpty,"diff ends with 1 when files differ")
    let broken = outcome(git,.exited(2),"no such branch")
    check(broken.failed && broken.files.count == 1 && broken.message == "The command ended with status 2.\nno such branch","say how a command failed")
    check(!outcome("",.exited(0)).failed && outcome("",.exited(0)).message.contains("no differences") && outcome("hello",.exited(0)).failed && outcome("hello",.exited(0)).message.contains("hello"),"tell no differences from other output")
    check(outcome("",.late).failed && outcome(git,.full).truncated && outcome("",.stopped).failed,"say when a command was stopped")
}

private func diffOwnCommand(_ top: String) throws {
    let folder = top+"/own"
    try FileManager.default.createDirectory(atPath:folder,withIntermediateDirectories:true)
    try "--- a/x\n+++ b/x\n@@ -1 +1 @@\n-1\n+2\n".write(toFile:folder+"/change.diff",atomically:true,encoding:.utf8)
    let shown = OwnDiff.outcome(DiffCommand().run("cat change.diff",in:folder))
    check(shown.files.map(\.path) == ["x"] && !shown.failed,"run a diff command in its project")
    let failed = DiffCommand().run("print -u2 'no luck'; exit 3",in:folder)
    check(failed.end == .exited(3) && String(decoding:failed.errors,as:UTF8.self).contains("no luck") && !String(decoding:failed.output,as:UTF8.self).contains("no luck"),"keep errors apart from the diff")
    let full = DiffCommand().run("cat /dev/zero",in:folder,limit:100_000)
    check(full.end == .full && full.output.count == 100_000,"limit how much a diff command prints")
    var start = Date()
    check(DiffCommand().run("sleep 40",in:folder,seconds:1).end == .late && Date().timeIntervalSince(start) < 20,"limit how long a diff command takes")
    start = Date()
    let left = DiffCommand().run("sleep 40 & print done",in:folder)
    check(left.end == .exited(0) && String(decoding:left.output,as:UTF8.self).contains("done") && Date().timeIntervalSince(start) < 20,"don't wait for a program the command left behind")
    let stopped = DiffCommand()
    DispatchQueue.global().asyncAfter(deadline:.now()+0.5) {stopped.stop()}
    start = Date()
    check(stopped.run("sleep 40",in:folder).end == .stopped && Date().timeIntervalSince(start) < 20,"stop a diff command")
    check(DiffCommand().run("true",in:folder+"/missing").end == .unstarted,"say when a command can't start")
}

private func diffRepositories(_ top: String) throws {
    let many = top+"/many", files = FileManager.default
    try newRepository(many+"/app");try newRepository(many+"/group/api")
    for name in ["group/deep/far","node_modules/tool",".hidden","Thing.app"] {try hollowRepository(many+"/"+name)}
    try files.createSymbolicLink(atPath:many+"/link",withDestinationPath:many+"/app")
    diffShell(many+"/group/api","echo more >> a.txt; echo new > c.txt; echo new > 'd e.txt'")
    let scan = RepoScan.read([many]) { last($0) }
    check(scan.places.map(\.name) == ["many","app","group/api"],"find repositories up to two levels down")
    check(scan.places.map(\.changed) == [nil,0,3] && scan.first == scan.places[2].folder,"count changed files and pick the first repository with some")
    check(RepoScan.changed(many+"/group/api") == (try? GitReader.read(many+"/group/api").get().files.count),"the count matches the list")
    let both = RepoScan.read([many+"/app",many+"/group/api"]) { last($0) }
    check(both.places.map(\.name) == ["app","api"] && both.first == many+"/group/api","list the folders a chat was given")
    let one = RepoScan.read([many+"/app"]) { last($0) }
    check(one.places.map(\.name) == ["app"] && one.first == nil && RepoScan.inside(many+"/app/sub").isEmpty && RepoScan.inside("/").isEmpty,"a repository is never searched")
    for index in 0..<15 {try hollowRepository(top+"/lots/r\(index)")}
    check(RepoScan.inside(top+"/lots").count == RepoScan.most && RepoScan.inside(top+"/lots").prefix(3).map(last) == ["r0","r1","r2"],"stop after twelve repositories")
    let house = top+"/house"
    try hollowRepository(house+"/code");try hollowRepository(house+"/Documents")
    check(RepoScan.inside(house,home:house).map(last) == ["code"] && RepoScan.inside(house).map(last) == ["code","Documents"],"leave personal folders in the home folder alone")
}
