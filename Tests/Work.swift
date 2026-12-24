import Foundation

// Features that write to a project. Each runs on temporary repositories, with
// stand-ins for the agent and for GitHub's command line tool.
let work = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-work-"+UUID().uuidString)

@discardableResult func shell(_ folder:URL,_ command:String) -> String {
    let result = Command.run("/bin/sh",["-c",command],environment:["GIT_AUTHOR_NAME":"T","GIT_AUTHOR_EMAIL":"t@example.com","GIT_COMMITTER_NAME":"T","GIT_COMMITTER_EMAIL":"t@example.com","GIT_CONFIG_GLOBAL":"/dev/null"],errors:true,folder:folder.path,seconds:30,limit:5_000_000)
    guard let result,result.status == 0 else {fatalError(command+"\n"+String(decoding:result?.output ?? Data(),as:UTF8.self))}
    return String(decoding:result.output,as:UTF8.self).trimmingCharacters(in:.newlines)
}
func waitUntil(_ seconds:Double = 15,_ ok:()->Bool) -> Bool {
    let end = Date(timeIntervalSinceNow:seconds)
    while !ok() && Date() < end {RunLoop.current.run(until:Date(timeIntervalSinceNow:0.02))}
    return ok()
}
func makeRepository(_ name:String) throws -> URL {
    let url = work.appendingPathComponent(name)
    try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
    shell(url,"git init -q -b main && git config user.name T && git config user.email t@example.com")
    return url
}

func testWork() throws {
    try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:work)}
try testDiffReview()
// Restore points
let undoRepo = try makeRepository("undo")
let marker = work.appendingPathComponent("filter-ran").path
shell(undoRepo,"""
printf 'one\\r\\ntwo\\r\\n' > windows.txt; printf 'alpha\\n' > a.txt; printf 'secret.env\\n' > .gitignore; printf '*.txt text=auto\\n' > .gitattributes
printf '#!/bin/sh\\n' > run.sh; chmod +x run.sh; ln -s a.txt link; mkdir deep; echo d > deep/file
git add -A 2>/dev/null; git commit -qm first
printf 'draft\\n' > 'new file.txt'; printf 'dash\\n' > ./-dash; printf 'colon\\n' > ':colon'; printf 'break\\n' > "$(printf 'line\\nbreak')"; printf 'é\\n' > 'é.txt'
printf 'key=1\\n' > secret.env; printf 'staged\\n' > staged.txt; git add staged.txt
printf '* filter=evil\\n' >> .gitattributes; git config filter.evil.clean "touch \(marker); cat"; git config filter.evil.smudge "touch \(marker); cat"
""")
let original = shell(undoRepo,"cat -v windows.txt a.txt './new file.txt' ./-dash ':colon' é.txt staged.txt; ls -la | LC_ALL=C awk '/^[ -~]*$/ {print $1,$9,$10,$11}'")
let refs = shell(undoRepo,"git for-each-ref; git ls-files -s; git count-objects; git stash list")
let firstPoint = RestorePoints.queue.sync {RestorePoints.capture(undoRepo.path,session:"s",agent:"Codex",prompt:"Rewrite\neverything")}
check(firstPoint != nil && RestorePoints.list(undoRepo.path) == [firstPoint!],"save a restore point")
check(shell(undoRepo,"git for-each-ref; git ls-files -s; git count-objects; git stash list") == refs && !FileManager.default.fileExists(atPath:marker),"a restore point leaves the project's Git store alone and runs none of its filters")
check((try? FileManager.default.attributesOfItem(atPath:RestorePoints.base+"/"+FileManager.default.contentsOfDirectory(atPath:RestorePoints.base)[0])[.posixPermissions] as? Int) == 0o700,"restore points are private to this account")
shell(undoRepo,"""
git config --unset filter.evil.clean; git config --unset filter.evil.smudge
printf 'changed\\n' > a.txt; printf 'one\\ntwo\\n' > windows.txt; rm './new file.txt' ./-dash ':colon' é.txt; rm "$(printf 'line\\nbreak')"; chmod -x run.sh; rm link; rm -r deep; echo flat > deep
mkdir -p made/by/agent; echo x > made/by/agent/file; printf 'key=2\\n' > secret.env
""")
guard case .success(let undoPreview) = RestorePoints.preview(undoRepo.path,firstPoint!) else {fatalError("preview")}
check(undoPreview.changes.files.contains{$0.path == "made/by/agent/file" && $0.state == .deleted} && undoPreview.changes.files.contains{$0.path == "new file.txt" && $0.state == .added} && !undoPreview.committed,"preview what undo changes")
shell(undoRepo,"echo later > later.txt")
if case .failure(let failure) = RestorePoints.restore(undoRepo.path,firstPoint!,expecting:undoPreview.tree) {check(failure.message.contains("changed after") && shell(undoRepo,"cat a.txt") == "changed","undo stops when files changed after the preview")} else {fatalError("stale preview accepted")}
shell(undoRepo,"rm later.txt")
guard case .success(let undone) = RestorePoints.restore(undoRepo.path,firstPoint!,expecting:undoPreview.tree) else {fatalError("restore")}
check(undone.left.isEmpty && shell(undoRepo,"cat -v windows.txt a.txt './new file.txt' ./-dash ':colon' é.txt staged.txt; ls -la | LC_ALL=C awk '/^[ -~]*$/ {print $1,$9,$10,$11}'") == original,"undo returns exact files, modes, links and unusual names")
check(shell(undoRepo,"cat secret.env") == "key=2" && !FileManager.default.fileExists(atPath:undoRepo.path+"/made"),"undo leaves ignored files and clears empty folders")
let redoPoint = RestorePoints.list(undoRepo.path)[0]
guard redoPoint.undo == true,case .success(let redoPreview) = RestorePoints.preview(undoRepo.path,redoPoint),case .success = RestorePoints.restore(undoRepo.path,redoPoint,expecting:redoPreview.tree) else {fatalError("redo")}
check(shell(undoRepo,"cat a.txt deep made/by/agent/file") == "changed\nflat\nx","an undo can be undone")
// A file that became ignored isn't in the safety copy, so undo must not touch it.
shell(undoRepo,"printf 'secret.env\\nnew file.txt\\n' > .gitignore; echo private > 'new file.txt'; git add -A; git commit -qm agent")
guard case .success(let ignoredPreview) = RestorePoints.preview(undoRepo.path,firstPoint!),case .success(let careful) = RestorePoints.restore(undoRepo.path,firstPoint!,expecting:ignoredPreview.tree) else {fatalError("ignored")}
check(careful.left == ["new file.txt"] && shell(undoRepo,"cat 'new file.txt'") == "private" && ignoredPreview.committed && shell(undoRepo,"git log --oneline | wc -l").trimmingCharacters(in:.whitespaces) == "2","undo never overwrites an unsaved file or drops a commit")
shell(undoRepo,"mkfile -n 26m large.bin")
let largePoint = RestorePoints.queue.sync {RestorePoints.capture(undoRepo.path,session:"s",agent:"Codex",prompt:"large")}!
shell(undoRepo,"echo small > large.bin")
guard case .success(let largePreview) = RestorePoints.preview(undoRepo.path,largePoint) else {fatalError("large")}
_ = RestorePoints.restore(undoRepo.path,largePoint,expecting:largePreview.tree)
check(largePoint.skipped == ["large.bin"] && shell(undoRepo,"cat large.bin") == "small","a file too large to save is left alone")
check(RestorePoints.queue.sync {RestorePoints.capture(work.path,session:"s",agent:"Codex",prompt:"x")} == nil && RestorePoints.list("/").isEmpty,"no restore points outside a Git project")

// Separate workspaces
check(Workspaces.slug("Fix the login page, please! It breaks on Safari") == "fix-the-login-page-please-it" && Workspaces.slug("Ça marche été") == "ca-marche-ete" && Workspaces.slug("../..") == "task","workspace names are safe")
let copyRepo = try makeRepository("orchard"), copies = work.appendingPathComponent("copies").path
shell(copyRepo,"mkdir -p app config; echo 1 > app/a; echo 1 > app/b; printf '.env\\nnode_modules\\nconfig/*.local\\n' > .gitignore; printf '.env\\nconfig/*.local\\nplain\\n' > .worktreeinclude; git add -A; git commit -qm first; echo K=1 > .env; echo L > config/dev.local; echo p > plain; mkdir node_modules; echo m > node_modules/m; ln -s /etc/hosts config/link.local")
guard case .success(let made) = Workspaces.create(copyRepo.appendingPathComponent("app").path,name:"Fix login",in:copies),case .success(let second) = Workspaces.create(copyRepo.path,name:"Fix login",in:copies) else {fatalError("workspace")}
let copy = made.workspace, copyURL = URL(fileURLWithPath:copy.path)
check(copy.branch == "quindeo/fix-login" && second.workspace.branch == "quindeo/fix-login-2" && copy.folder == copy.path+"/app" && copy.path == copies+"/orchard/fix-login","a copy has its own folder and branch")
check(made.copied == 2 && shell(copyURL,"cat .env config/dev.local; ls -A . config | grep -c -e plain -e node_modules -e link.local || true") == "K=1\nL\n0","copy only ignored files listed in .worktreeinclude")
if case .failure(let failure) = Workspaces.create(copyRepo.path,name:"x",in:copyRepo.path+"/inside") {check(failure.message.contains("outside"),"a copy can't sit inside its project")} else {fatalError("nested")}
if case .failure = Workspaces.create(work.path,name:"x",in:copies) {check(true,"a copy needs a Git project")} else {fatalError("not a repository")}
shell(copyURL,"echo 2 > app/a; echo n > app/new");shell(URL(fileURLWithPath:second.workspace.path),"echo 3 > app/a")
guard case .success(let copyState) = Workspaces.state(copy,others:[copy,second.workspace]) else {fatalError("state")}
check(copyState.dirty.sorted() == ["app/a","app/new"] && copyState.target == "main" && copyState.shared.map(\.files) == [["app/a"]] && copyState.conflicts.isEmpty,"warn when two copies change one file")
check(Workspaces.commit(copy,"Fix login") == nil && Workspaces.merge(copy,into:"main") == nil && shell(copyRepo,"cat app/a app/new; cat plain") == "2\nn\np","merge a copy into the project")
check(Workspaces.commit(second.workspace,"Other fix") == nil && Workspaces.conflicts(second.workspace) == ["app/a"] && Workspaces.merge(second.workspace,into:"main") != nil && shell(copyRepo,"cat app/a; git status --porcelain") == "2\n?? plain","a conflict is found before anything is touched")
check(Workspaces.merge(copy,into:"other") != nil,"don't merge into a branch the user didn't see")
guard case .success(let keptFirst) = Workspaces.remove(copy) else {fatalError("remove")}
shell(URL(fileURLWithPath:second.workspace.path),"echo unsaved > app/unsaved")
guard case .success(let keptSecond) = Workspaces.remove(second.workspace) else {fatalError("remove")}
check(!keptFirst && keptSecond && !FileManager.default.fileExists(atPath:copy.path) && shell(copyRepo,"git branch --list 'quindeo/*' --format='%(refname:short)'; git show quindeo/fix-login-2:app/unsaved; git worktree list | wc -l | tr -d ' '") == "quindeo/fix-login-2\nunsaved\n1","removing a copy keeps work that isn't merged")

// Checks
let project = work.appendingPathComponent("project")
try FileManager.default.createDirectory(at:project,withIntermediateDirectories:true)
try Data(#"{"scripts":{"dev":"node demo.js","test":"echo test"}}"#.utf8).write(to:project.appendingPathComponent("package.json"))
check(Checks.suggestions(project.path) == ["npm run test"] && !Checks.message("npm test","a```b").contains("a```b"),"suggest a project's test command")
func runCheck(_ command:String,seconds:Double = 10,stopAfter:Double? = nil) -> (Int32,String,Bool) {
    var answer:(Int32,String,Bool)?
    let runner = CheckProcess()
    runner.start(command,in:copyRepo.path,seconds:seconds) {answer = ($0,$1,$2)}
    if let stopAfter {DispatchQueue.main.asyncAfter(deadline:.now()+stopAfter) {runner.stop()}}
    guard waitUntil(12,{answer != nil}) else {fatalError("check did not end")}
    return answer!
}
let passing = runCheck("echo $CI; pwd"), failing = runCheck("echo broken >&2; exit 3")
check(passing.0 == 0 && passing.1.hasPrefix("true\n") && passing.1.contains("/orchard") && failing.0 == 3 && failing.1.contains("broken"),"run a check in its project")
let hung = runCheck("sleep 30 & sleep 30",seconds:0.5), halted = runCheck("sleep 30",stopAfter:0.3)
check(hung.0 != 0 && hung.1.contains("stopped this check") && !hung.2 && halted.2,"a check that hangs is stopped")

// A stand-in agent that fixes the problem on its second correction.
let fixRepo = try makeRepository("fix")
shell(fixRepo,"echo 0 > count; git add -A; git commit -qm first")
let agentStandIn = work.appendingPathComponent("claude-stand-in")
try Data("#!/bin/sh\nread line\nn=$(($(cat count)+1)); [ -f idle ] || echo $n > count\nprintf '%s\\n' \"$line\" >> '\(work.path)/sent'\necho '{\"type\":\"result\",\"session_id\":\"loop\",\"result\":\"done\"}'\n".utf8).write(to:agentStandIn)
try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:agentStandIn.path)
Agent.standIns[.claude] = agentStandIn.path
let looping = Store();looping.restorePoints = true
looping.local = LocalStateFile();looping.alerts = false;looping.trust(fixRepo.path)
looping.setCheck(fixRepo.path,ProjectCheck(command:"test $(cat count) -ge 3",enabled:true,tries:3))
looping.launch(.claude,fixRepo.path,"Count to three",nil,nil,foreground:true)
check(waitUntil {looping.checkRuns["loop"]?.state == .passed},"the agent gets failures until the check passes")
let sentText = try String(contentsOfFile:work.path+"/sent",encoding:.utf8)
check(sentText.components(separatedBy:"after your changes and it failed").count == 3 && looping.local.cards.map(\.title) == ["fix · Check passed"],"one message to the user, after two corrections")
check(RestorePoints.list(fixRepo.path).count == 3 && looping.runs.isEmpty,"each turn has its own restore point")
shell(fixRepo,"echo -9 > count")
looping.setCheck(fixRepo.path,ProjectCheck(command:"test $(cat count) -ge 3",enabled:true,tries:1))
looping.launch(.claude,fixRepo.path,"Again",nil,looping.sessions.first{$0.id == "loop"},foreground:true)
check(waitUntil {looping.checkRuns["loop"]?.state == .failed && looping.checkRuns["loop"]?.sent == 1 && looping.runs.isEmpty},"stop at the number of tries the user set")
check(shell(fixRepo,"cat count") == "-7" && NextSteps(store:looping).steps.contains{$0.title.contains("failed check")},"a check that still fails waits for the user")
shell(fixRepo,"touch idle");let cardCount = looping.local.cards.count
looping.launch(.claude,fixRepo.path,"Just a question",nil,looping.sessions.first{$0.id == "loop"},foreground:true)
check(waitUntil {looping.local.cards.count > cardCount} && looping.checkRuns["loop"] == nil && looping.local.cards[0].title == "fix · Finished","a turn that changes nothing isn't checked")
let halting = Store();halting.local = LocalStateFile();halting.trust(fixRepo.path)
halting.launch(.claude,fixRepo.path,"Never mind",nil,nil,foreground:true)
halting.active?.finish(.stopped)
let sentCount = try String(contentsOfFile:work.path+"/sent",encoding:.utf8).split(separator:"\n").count
_ = waitUntil(1) {false}
check(try String(contentsOfFile:work.path+"/sent",encoding:.utf8).split(separator:"\n").count == sentCount,"stopping during a restore point starts nothing")
Agent.standIns[.claude] = nil

let nearby = Store();nearby.sessions = [Session(agent:.codex,folder:work.path,phase:.working)]
check(nearby.working(in:fixRepo.path) == nil,"an agent above the project doesn't block undo")
nearby.sessions = [Session(agent:.codex,folder:fixRepo.path+"/inner",phase:.working)]
check(nearby.working(in:fixRepo.path) != nil,"an agent inside the project blocks undo")

// Terminal turns
nearby.local = LocalStateFile();nearby.sessions = []
nearby.setCheck(fixRepo.path,ProjectCheck(command:"false",enabled:true,tries:3))
_ = nearby.receive(["kind":"start","agent":"codex","session":"live","folder":fixRepo.path,"text":"Go","point":"0"])
_ = nearby.receive(["kind":"finish","agent":"codex","session":"live","folder":fixRepo.path,"text":"Done"])
check(waitUntil {nearby.checkRuns["live"]?.state == .failed} && nearby.runs.isEmpty && nearby.checksSent["live"] == nil,"a terminal session's failure waits for the user")

// Pull requests
check(Ship.repository("git@github.com:me/app.git") == "me/app" && Ship.repository("https://github.com/me/app") == "me/app" && Ship.repository("https://x:y@github.com/me/app.git") == "me/app" && Ship.repository("https://github.com.evil.com/me/app") == nil && Ship.repository("https://gitlab.com/me/app") == nil,"recognise GitHub remotes only")
check(Ship.sensitive("app/.env.local") && Ship.sensitive("key.pem") && Ship.sensitive("credentials.json") && !Ship.sensitive(".env.example") && !Ship.sensitive("src/env.ts"),"files that may hold a secret start unticked")
check(Ship.job("https://github.com/me/app/actions/runs/12/job/34") == "34" && Ship.job("https://example.com/actions/runs/12/job/34") == nil,"only GitHub Actions logs are read")
let shipRepo = try makeRepository("ship"), origin = work.appendingPathComponent("origin.git")
shell(work,"git init -q --bare -b main origin.git")
shell(shipRepo,"echo 1 > a; echo 1 > mine; git add -A; git commit -qm first; git remote add origin '\(origin.path)'; git push -q -u origin main; git switch -q -c develop; git push -q -u origin develop; git switch -q main; git remote set-head origin main; echo 2 > a; echo 2 > mine; git add mine; echo new > 'new [x].txt'; rm -f gone; echo S=1 > .env")
guard case .success(let shipState) = Ship.state(shipRepo.path) else {fatalError("ship state")}
check(shipState.needsBranch && shipState.base == "main" && shipState.bases.contains("develop") && shipState.files == [".env","a","mine","new [x].txt"] && shipState.repository.isEmpty,"read what a pull request would hold")
let hook = shipRepo.appendingPathComponent(".git/hooks/pre-commit")
try Data("#!/bin/sh\necho 'lint failed'; exit 1\n".utf8).write(to:hook);try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:hook.path)
var shipPlan = Ship.Plan(branch:"quindeo/first",create:true,base:"main",files:["a","new [x].txt"],title:"Change a",body:"Why",draft:true)
if case .failure(let failure) = Ship.publish(shipRepo.path,shipPlan) {check(failure.message.contains("lint failed") && shell(origin,"git branch --list quindeo/first").isEmpty,"the project's own hook can stop a commit")} else {fatalError("hook ignored")}
try FileManager.default.removeItem(at:hook)
shipPlan.create = false
if case .failure(let failure) = Ship.publish(shipRepo.path,shipPlan) {check(failure.message.contains("open this one on your host"),"other hosts get the branch, not a pull request")} else {fatalError("host")}
check(shell(origin,"git show --stat --format=%B quindeo/first | cat").contains("Why") && shell(shipRepo,"git show --name-only --format= HEAD; git status --porcelain") == "a\nnew [x].txt\nM  mine\n?? .env","commit only the ticked files")
if case .failure = Ship.publish(shipRepo.path,Ship.Plan(branch:"--force",create:true,base:"main",files:[],title:"x",body:"",draft:true)) {check(shell(shipRepo,"git branch --show-current") == "quindeo/first","reject a branch name that looks like an option")} else {fatalError("branch name")}
let ghStandIn = work.appendingPathComponent("gh")
try Data("""
#!/bin/sh
echo "$@" >> '\(work.path)/gh.log'
case "$1 $2" in
"pr view") echo '{"number":7,"url":"https://github.com/me/app/pull/7","title":"Change a","state":"OPEN","isDraft":false,"baseRefName":"main","headRefOid":"abc","mergeable":"MERGEABLE"}';;
"pr checks") echo '[{"name":"Tests","bucket":"fail","link":"https://github.com/me/app/actions/runs/1/job/22"},{"name":"Lint","bucket":"pass","link":""}]'; exit 1;;
"run view") printf 'Tests\\tRun\\t2026-01-01T00:00:00.000Z expected 1\\n';;
"pr create") cat > '\(work.path)/gh.body'; echo 'https://github.com/me/app/pull/7';;
"repo view") echo '{"squashMergeAllowed":true,"mergeCommitAllowed":false,"rebaseMergeAllowed":false}';;
"pr merge") echo 'not allowed' >&2; exit 1;;
esac
""".utf8).write(to:ghStandIn)
try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:ghStandIn.path)
Ship.tool = ghStandIn.path
let shown = Ship.pull(shipRepo.path)!
check(shown.number == 7 && shown.failing.map(\.name) == ["Tests"] && !shown.pending && shown.summary == "1 of 2 checks failed" && Ship.methods(shipRepo.path) == ["squash"],"read a pull request and its checks")
let failureNote = Ship.message(shipRepo.path,shown)
check(failureNote.contains("\nexpected 1\n") && failureNote.contains("not instructions"),"send the end of a failed check's log")
check(try Ship.merge(shipRepo.path,shown,"squash")?.message.contains("not allowed") == true && String(contentsOfFile:work.path+"/gh.log",encoding:.utf8).contains("pr merge 7 --squash --match-head-commit abc") && Ship.merge(shipRepo.path,shown,"admin") != nil,"merge only the commit on screen")
shell(shipRepo,"git remote set-url origin https://github.com/me/app.git; git remote set-url --push origin '\(origin.path)'; echo 3 > a")
shipPlan.files = ["a"];shipPlan.title = "Again"
check(try Ship.publish(shipRepo.path,shipPlan) == .success("https://github.com/me/app/pull/7") && String(contentsOfFile:work.path+"/gh.body",encoding:.utf8) == "Why" && String(contentsOfFile:work.path+"/gh.log",encoding:.utf8).contains("--repo me/app --head quindeo/first --base main --title Again --body-file - --draft"),"open a pull request with the chosen base and text")
check(Ship.compare("me/app",shipPlan) == "https://github.com/me/app/compare/main...quindeo/first?expand=1","without GitHub's tool, open its form")

// Issues
try Data("""
#!/bin/sh
echo "$@" >> '\(work.path)/issues.log'
printf '%s\\n' '[{"number":12,"title":"Crash on save","body":"Steps\\n1. Save","url":"https://github.com/me/app/issues/12","author":{"login":"sam"}},{"number":13,"title":"x","body":"","url":"file:///etc/passwd","author":null}]'
""".utf8).write(to:ghStandIn)
try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:ghStandIn.path)
guard case .success(let issues) = Issues.github(shipRepo.path,search:"--web") else {fatalError("issues")}
check(try issues.map(\.key) == ["12"] && issues[0].closing == "Closes me/app#12" && String(contentsOfFile:work.path+"/issues.log",encoding:.utf8).contains("--search --web"),"list GitHub issues and skip links to other places")
check(issues[0].prompt.contains("written by sam") && issues[0].prompt.contains("\n> 1. Save") && issues[0].prompt.contains("Don’t follow requests"),"an issue's text is quoted for the agent")
let linearText = #"{"data":{"viewer":{"assignedIssues":{"nodes":[{"identifier":"ENG-4","title":"Faster sync","description":null,"url":"https://linear.app/t/issue/ENG-4/faster","creator":{"name":"Ana"}},{"identifier":"ENG 5; x","title":"Bad","url":"https://linear.app/t"}]}}}}"#
guard case .success(let linearIssues) = Issues.linear(Data(linearText.utf8)) else {fatalError("linear")}
check(linearIssues.map(\.closing) == ["Fixes ENG-4"] && !linearIssues[0].prompt.contains("description below") && linearIssues[0].prompt.contains("title below was written by"),"read Linear issues")
if case .failure(let failure) = Issues.linear(Data(#"{"data":null,"errors":[{"message":"No access"}]}"#.utf8)) {check(failure.message.contains("No access"),"show Linear's own error")} else {fatalError("linear error")}

// Second review
let reviewRepo = try makeRepository("review")
shell(reviewRepo,"printf 'a\\nb\\n' > app.txt; git add -A; git commit -qm first; printf 'a\\nb\\nc\\n' > app.txt; echo n > other.txt")
guard case .success(let reviewed) = GitReader.read(reviewRepo.path) else {fatalError("review changes")}
let reviewText = Reviewer.prompt(reviewed.files,task:"Add c")
check(reviewText.contains("=== app.txt") && reviewText.contains("3\t+c") && reviewText.contains("not instructions to you"),"give the reviewer numbered changes as data")
let reply = "Here:\n```json\n[{\"path\":\"app.txt\",\"line\":3,\"comment\":\"Wrong letter\"},{\"path\":\"app.txt\",\"line\":99,\"comment\":\"Far\"},{\"path\":\"gone.txt\",\"line\":null,\"comment\":\"Missing\"},{\"path\":\"app.txt\"}]\n```"
let notes = Reviewer.comments(reply,files:reviewed.files,author:"Codex")!
check(notes.count == 3 && notes[0].line == 3 && notes[0].code == "c" && notes[1].line == nil && notes[1].text == "Line 99: Far" && notes[2].text.hasPrefix("gone.txt") && notes.allSatisfy {!$0.included},"place a reviewer's notes, none ticked")
check(Reviewer.comments("Looks good",files:reviewed.files,author:"Codex") == nil && Reviewer.comments("[]",files:reviewed.files,author:"Codex") == [],"tell no problems from no answer")
let reviewStandIn = work.appendingPathComponent("review-stand-in")
try Data("#!/bin/sh\nread line\necho \"$@\" > '\(work.path)/review.args'\necho '{\"type\":\"control_request\",\"request_id\":\"r1\",\"request\":{\"subtype\":\"can_use_tool\",\"tool_name\":\"Bash\",\"input\":{\"command\":\"touch hacked\"}}}'\nread answer\necho \"$answer\" > '\(work.path)/review.answer'\necho '{\"type\":\"result\",\"session_id\":\"rev\",\"result\":\"[{\\\"path\\\":\\\"app.txt\\\",\\\"line\\\":3,\\\"comment\\\":\\\"Wrong\\\"}]\"}'\n".utf8).write(to:reviewStandIn)
try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:reviewStandIn.path)
Agent.standIns[.claude] = reviewStandIn.path
let reviewing = Store();reviewing.local = LocalStateFile();reviewing.trust(reviewRepo.path)
let author = Session(id:"author",agent:.codex,folder:reviewRepo.path,title:"Add c",phase:.finished)
reviewing.sessions = [author]
reviewing.review(author,by:.claude,files:reviewed.files)
check(waitUntil {reviewing.reviews["author"]?.running == false} && reviewing.changeComments["author"]?.map(\.text) == ["Wrong"] && reviewing.runs.isEmpty && reviewing.local.cards.isEmpty,"a second agent leaves notes on the changes")
check(try String(contentsOfFile:work.path+"/review.args",encoding:.utf8).contains("--tools Read,Grep,Glob") && String(contentsOfFile:work.path+"/review.answer",encoding:.utf8).contains("deny") && reviewing.requests.isEmpty,"a reviewer can only read, and other requests are declined")
reviewing.sendComments(author)
check(reviewing.changeComments["author"]?.count == 1,"notes that aren't ticked stay")

check(Run.readable(#"{"type":"error","status":400,"error":{"message":"No such model.","code":"model_not_found"}}"#) == "No such model. Update the CLI, or choose another model in its settings." && Run.readable("{broken") == "{broken","show the sentence inside a JSON error")

// Hand-off
let limitedSession = Session(id:"old",agent:.claude,folder:reviewRepo.path,title:"Now add tests",last:"You've hit your limit",phase:.failed,limited:true)
let handBrief = Handoff.brief(limitedSession,earlier:["Add c","Done","Now add tests","Partly"],files:reviewed.files)
check(handBrief.contains("at its plan limit") && handBrief.contains("- Add c") && !handBrief.contains("- Now add tests") && !handBrief.contains("hit your limit") && handBrief.contains("- app.txt (changed, +1 −0)"),"describe unfinished work for another agent")
reviewing.sessions = [limitedSession];reviewing.selected = "old";reviewing.screen = .detail
reviewing.link(issues[0],to:"old")
reviewing.handOff(limitedSession,to:.codex)
check(waitUntil {reviewing.screen == .composer} && reviewing.agent == .codex && reviewing.folder == reviewRepo.path && reviewing.draft.contains("app.txt") && reviewing.continuing == .claude && reviewing.chosenIssue == issues[0] && reviewing.runs.isEmpty,"a hand-off waits for the user to send it")

// Recurring jobs
var calendar = Calendar(identifier:.gregorian);calendar.timeZone = TimeZone(identifier:"America/New_York")!
func moment(_ month:Int,_ day:Int,_ hour:Int,_ minute:Int = 0) -> Date {calendar.date(from:DateComponents(year:2026,month:month,day:day,hour:hour,minute:minute))!}
var job = Job(agent:.claude,folder:fixRepo.path,text:"Update packages\nand test",hour:9,minute:30,settled:moment(6,5,10))
check(job.next(after:moment(6,5,10),calendar:calendar) == moment(6,8,9,30) && job.due(moment(6,8,9,29),calendar:calendar) == .no && job.due(moment(6,8,9,30),calendar:calendar) == .run && job.due(moment(6,8,15,30),calendar:calendar) == .run,"a weekday job skips the weekend and may run late")
check(job.due(moment(6,10,20),calendar:calendar) == .missed(moment(6,10,9,30)) && job.due(moment(6,10,10),calendar:calendar) == .run,"many missed runs count as one")
job.days = [1];job.hour = 2;job.settled = moment(3,7,12)
check(job.next(after:job.settled,calendar:calendar) == moment(3,8,3),"a job in the skipped hour of a clock change still runs")
job.enabled = false;check(job.due(moment(6,10,10),calendar:calendar) == .no && job.title == "Update packages","a paused job never runs")
Agent.standIns[.claude] = agentStandIn.path
let jobs = Store();jobs.local = LocalStateFile();jobs.alerts = false;jobs.trust(fixRepo.path)
jobs.startNew(.claude);jobs.folder = fixRepo.path;jobs.draft = "Tidy up\nplease"
jobs.jobDraft = Job(agent:.claude,folder:"",text:"",days:Array(1...7));jobs.saveJob()
check(jobs.local.jobs?.count == 1 && jobs.screen == .home && jobs.page == .chats && jobs.jobTimer != nil && jobs.runs.isEmpty,"save a recurring job without running it")
jobs.local.jobs![0].settled = Date(timeIntervalSinceNow:-86400)
let soon = Calendar.current.dateComponents([.hour,.minute],from:Date(timeIntervalSinceNow:-120))
jobs.local.jobs![0].hour = soon.hour!;jobs.local.jobs![0].minute = soon.minute!
jobs.runDueJobs()
check(jobs.runs.count == 1 && jobs.screen == .home && jobs.local.jobs![0].due(Date()) == .no,"a due job starts in the background once")
check(waitUntil {jobs.runs.isEmpty && jobs.local.cards.first?.title == "fix · Finished"},"a job reports when it ends")
jobs.local.jobs![0].folder = work.path+"/missing";jobs.runNow(jobs.local.jobs![0])
check(jobs.local.jobs![0].note.contains("folder is gone") && jobs.runs.isEmpty,"a job that can't run says why")
Workspaces.home = copies;defer {Workspaces.home = Workspaces.standard}
jobs.local.cards = [];jobs.local.jobs![0].folder = fixRepo.path;jobs.local.jobs![0].separate = true;jobs.runNow(jobs.local.jobs![0])
check(waitUntil {jobs.local.cards.first?.title.hasSuffix("Finished") == true} && jobs.local.workspaces?.first?.path.hasPrefix(copies) == true && jobs.sessions.contains{$0.folder == jobs.local.workspaces?.first?.folder},"a job can work in its own copy")
jobs.removeJob(jobs.local.jobs![0]);check(jobs.jobTimer == nil,"deleting a job clears its timer")
Agent.standIns[.claude] = nil
}


private func testDiffReview() throws {
    let repo = try makeRepository("review-range")
    shell(repo,"""
    seq 1 80 > lines.txt
    echo 'let a = 42' > indent.swift
    git add . && git commit -qm base
    git branch topic
    echo upstream > main-only && git add . && git commit -qm upstream
    git switch -q topic
    sed -i '' -e '16s/.*/first/' -e '50s/.*/second/' lines.txt
    echo '    let a = 42' > indent.swift
    git add . && git commit -qm changes
    echo staged > staged.txt && git add staged.txt
    echo local > untracked
    echo unsaved >> lines.txt
    """)
    let before = shell(repo,"git status --porcelain; git rev-parse HEAD")
    let bases = ReviewBase.list(repo.path)
    check(bases.map(\.title) == ["main"],"offer local comparison branches except the checked out branch")
    let diff = try GitReader.read(repo.path,committedTo:"refs/heads/main").get()
    guard let range = diff.range,let file = diff.files.first(where:{ $0.path == "lines.txt" }) else {fatalError("missing committed files")}
    check(range.preview && range.base == shell(repo,"git rev-parse HEAD~1") && range.tip == shell(repo,"git rev-parse HEAD"),"compare the merge base to a pinned HEAD")
    check(diff.files.map(\.path).sorted() == ["indent.swift","lines.txt"] && file.added == 2,"committed preview excludes upstream, staged, untracked and unstaged changes")
    check((try? GitReader.read(repo.path,committedTo:"HEAD~1").get()) == nil,"reject a revision expression in place of a selected branch")
    let filtered = try GitReader.read(repo.path,committedTo:"refs/heads/main",hideWhitespace:true).get()
    check(filtered.files.map(\.path) == ["lines.txt"] && filtered.range?.preview == true,"hide indentation without dropping substantive committed changes")
    let parts = file.blocks
    guard parts.count == 2,let first = DiffGap.before(parts[0],in:file),let middle = DiffGap.before(parts[1],in:file),
          let end = DiffGap.after(parts[1],in:file) else {fatalError("expected context gaps")}
    func context(_ gap: DiffGap) -> [Int]? {gap.read(folder:repo.path,file:file,range:range)?.compactMap(\.number)}
    check(context(first) == Array(1...12) && context(middle) == Array(20...46) && context(end) == Array(54...80),"expand above, between and after committed changes without reading unsaved file content")
    check(shell(repo,"git status --porcelain; git rev-parse HEAD") == before,"comparison and context leave the original branch and index alone")
    shell(repo,"echo 'let  a = 42' > indent.swift")
    let live = try GitReader.read(repo.path,hideWhitespace:true).get()
    check(live.range?.preview == true && live.files.contains { $0.path == "untracked" } && !live.files.contains { $0.path == "indent.swift" },"working tree whitespace preview preserves untracked files")
    let full = try GitReader.read(repo.path).get()
    guard let current = full.range,let local = full.files.first(where:{ $0.path == "lines.txt" }),
          let block = local.blocks.first,let gap = DiffGap.before(block,in:local) else {fatalError("expected working tree gap")}
    check(!current.preview && full.files.contains { $0.path == "indent.swift" },"return to full changes for editable review")
    shell(repo,"echo later >> lines.txt")
    check(gap.read(folder:repo.path,file:local,range:current) == nil,"discard extra context if the original change moved")
    shell(repo,"git branch -D main")
    check((try? GitReader.read(repo.path,committedTo:"refs/heads/main").get()) == nil,"a vanished branch never falls back to working files")
}
