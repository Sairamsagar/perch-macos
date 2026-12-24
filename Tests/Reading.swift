import AppKit
import SwiftUI

private final class LongPage: NSView {
    override var isFlipped: Bool { true }
}

func testReading() throws {
    testPrompts()
    MainActor.assumeIsolated {testPlace()}
    try testSteps()
    testSplit()
    testNotes()
    testSides()
    testHelperTree()
}

private func testPrompts() {
    let mine = [true,false,false,true,false,true]
    func to(_ from: Int?,_ inside: Bool,_ forward: Bool) -> Int? { PromptJump.target(mine,from:from,inside:inside,forward:forward) }
    check(to(4,true,false) == 3 && to(3,false,false) == 0 && to(3,true,false) == 3,"go back to the start of a long message first, then to the one before")
    check(to(0,false,true) == 3 && to(4,true,true) == 5 && to(5,false,true) == nil && to(0,false,false) == nil,"go forward, and stop at both ends")
    check(to(nil,false,false) == 5 && to(nil,false,true) == 0 && PromptJump.target([false,false],from:1,inside:true,forward:false) == nil,"start from an end when the place is unknown, and do nothing without own messages")
    let ids = ["a","b","c","d"]
    check(PromptJump.top(ids,["b":-300,"c":4,"d":90]).map { $0.index == 2 && !$0.inside } == true && PromptJump.top(ids,["b":-300,"c":60]).map { $0.index == 1 && $0.inside } == true,"read which message is at the top")
    check(PromptJump.top(ids,["c":40,"d":90])?.index == 2 && PromptJump.top(ids,["gone":0]) == nil,"ignore messages a search has hidden")
    check(PromptJump.key(126,[.option,.numericPad,.function],writing:false) == false && PromptJump.key(125,.option,writing:false) == true,"Option with an arrow jumps")
    check(PromptJump.key(126,.option,writing:true) == nil && PromptJump.key(126,[.option,.shift],writing:false) == nil && PromptJump.key(126,[],writing:false) == nil && PromptJump.key(0,.option,writing:false) == nil,"leave the keys to a text field, and other combinations alone")

    let first = TimelineStep(kind:.message,title:"Hi",detail:"Hi there"), reply = TimelineStep(kind:.reply,title:"Yes",detail:"Yes")
    let longer = TimelineStep(kind:.reply,title:"Yes",detail:"Yes, done")
    let before = ConversationMessage.index([first,reply]), after = ConversationMessage.index([first,longer])
    check(ConversationView.arrived(before,after,"") && !ConversationView.arrived(after,after,"") && !ConversationView.arrived(before,[before[0]],""),"notice a new or longer reply, not a repeat")
    check(ConversationView.arrived(before,after," DONE ") && !ConversationView.arrived(before,after,"there"),"during a search, only a match is new")
}

@MainActor private func testPlace() {
    let scroll = NSScrollView(frame:NSRect(x:0,y:0,width:300,height:200)), page = LongPage(frame:NSRect(x:0,y:0,width:300,height:1000))
    scroll.documentView = page
    let clip = scroll.contentView, high = clip.bounds.height
    let place = ScrollPlace()
    clip.scroll(to:NSPoint(x:0,y:1000-high));place.attach(scroll)
    check(place.atBottom && !place.fresh,"a list starts at its end")
    place.arrived()
    page.setFrameSize(NSSize(width:300,height:1600))
    clip.scroll(to:NSPoint(x:0,y:1600-high));place.settle()
    check(clip.bounds.origin.y == 1000-high && !place.atBottom && place.fresh,"new content doesn't move the list, and is announced")
    place.release()
    clip.scroll(to:NSPoint(x:0,y:1600-high));place.settle()
    check(place.atBottom && !place.fresh,"at the end nothing is new anymore")
    place.arrived();place.scrolling(true)
    clip.scroll(to:NSPoint(x:0,y:100));place.settle()
    check(clip.bounds.origin.y == 100,"scrolling by hand wins over keeping the place")
    place.scrolling(false);place.reset()
    place.tops = ["a":-50,"b":100]
    place.aim("b")
    check(place.reading(["a","b"]).map { $0.index == 1 && !$0.inside } == true,"continue from the message a jump went to, even when it can't reach the top")
    place.scrolling(true);place.scrolling(false)
    check(place.reading(["a","b"]).map { $0.index == 0 && $0.inside } == true,"after scrolling, continue from what is on screen")
    check(ScrollPlace.nearEnd(0,200,100) && ScrollPlace.nearEnd(790,200,1000) && !ScrollPlace.nearEnd(700,200,1000),"short lists are always at their end")
}

private func testSteps() throws {
    let time = Date(timeIntervalSince1970:1_782_000_000)
    func step(_ title: String,helper: String = "") -> TimelineStep {
        var step = TimelineStep(kind:.command,title:title,detail:title+" --all");step.time = time;step.helper = helper;return step
    }
    let old = StepFolds.keys([step("a"),step("b"),step("b")]), new = StepFolds.keys([step("x",helper:"Look around"),step("a"),step("b"),step("b"),step("c")])
    check(Set(old).count == 3 && Array(new[1...3]) == old,"a step keeps its key when others arrive before it, and repeats differ")
    let closed: Set<String> = [old[1]]
    check(new.map { StepFolds.open($0,all:true,toggled:closed) } == [true,true,false,true,true],"with every step open, later ones open too and a closed one stays closed")
    check(new.map { StepFolds.open($0,all:false,toggled:closed) } == [false,false,true,false,false],"otherwise only the chosen step is open")

    // How much text each step brought, from both kinds of logs.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quindeo-reading-"+UUID().uuidString)
    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
    defer {try? FileManager.default.removeItem(at:folder)}
    func log(_ name: String,_ events: [JSON]) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(try events.map { String(decoding:try JSONSerialization.data(withJSONObject:$0),as:UTF8.self) }.joined(separator:"\n").appending("\n").utf8).write(to:url)
        return url
    }
    func claude(_ type: String,_ content: Any) -> JSON { ["type":type,"timestamp":"2026-12-22T10:00:00.000Z","message":["role":type,"content":content] as JSON] }
    let long = String(repeating:"x",count:Timeline.longest+500)
    let steps = Timeline.read(.claude,try log("claude.jsonl",[
        claude("assistant",[["type":"tool_use","id":"1","name":"Bash","input":["command":long]],["type":"tool_use","id":"2","name":"Read","input":["file_path":"/x/a"]],["type":"tool_use","id":"3","name":"Edit","input":["file_path":"/x/a","old_string":"12","new_string":"345"]]] as [JSON]),
        claude("user",[["type":"tool_result","tool_use_id":"1","content":"12345"],["type":"tool_result","tool_use_id":"2","content":[["type":"text","text":"é"],["type":"image"]] as [JSON]]] as [JSON])])).steps
    check(steps.map(\.kind) == [.command,.read,.edit] && steps[0].detail.utf8.count+steps[0].unseen == long.utf8.count+5 && steps[1].unseen == 2 && steps[2].unseen == 5,"measure output, files and edits in a Claude log, and what the detail leaves out")
    func codex(_ type: String,_ payload: JSON) -> JSON { ["type":type,"timestamp":"2026-12-22T10:00:00.000Z","payload":payload] }
    let items = Timeline.read(.codex,try log("codex.jsonl",[codex("event_msg",["type":"item_completed","item":["type":"CommandExecution","command":["ls"],"exit_code":0,"aggregated_output":"123","stdout":"123"] as JSON])])).steps
    let calls = Timeline.read(.codex,try log("older.jsonl",[codex("response_item",["type":"function_call","name":"exec_command","arguments":"{\"cmd\":\"ls\"}","call_id":"1"]),codex("response_item",["type":"function_call_output","call_id":"1","output":"1234"])])).steps
    check(items.first?.unseen == 3 && calls.first?.unseen == 4,"measure output in both kinds of Codex logs, once")
}

private func testSplit() {
    func step(_ kind: TimelineStep.Kind,_ size: Int,unseen: Int = 0,helper: String = "") -> TimelineStep {
        var step = TimelineStep(kind:kind,title:"",detail:String(repeating:"a",count:size));step.unseen = unseen;step.helper = helper;return step
    }
    check(ContextShare.split([]).isEmpty && ContextShare.split([step(.message,0)]).isEmpty && ContextShare.split([step(.command,50,helper:"Look around")]).isEmpty,"no split without text of the session itself")
    let thirds = ContextShare.split([step(.edit,1),step(.reply,1),step(.message,1)])
    check(thirds.map(\.part) == [.messages,.replies,.edits] && thirds.map(\.percent) == [34,33,33],"rounded shares still add up to 100")
    let mixed = ContextShare.split([step(.command,10,unseen:890),step(.web,30),step(.tool,20),step(.helper,20),step(.search,29),step(.read,0,unseen:1)])
    check(mixed == [ContextShare(part:.commands,percent:90),ContextShare(part:.reads,percent:0),ContextShare(part:.other,percent:10)],"count output with its command, group the rest, and keep a tiny part")
    for seed in 1...40 {
        let shares = ContextShare.split(TimelineStep.Kind.allCases.enumerated().map { step($1,(seed*($0+3)*7919)%977+1) })
        if shares.reduce(0,{ $0+$1.percent }) != 100 || shares.contains(where:{ $0.percent < 0 }) {check(false,"shares for \(seed) add up to 100")}
    }
    check(true,"shares add up to 100 for many sizes")
}

private func testNotes() {
    let store = Store();store.local = LocalStateFile()
    let session = Session(id:"notes",agent:.claude,folder:"/Projects/First"), other = Session(id:"other",agent:.codex,folder:"/Projects/Second")
    let a = store.noteReply("The queue **retries** three\ntimes",in:session), b = store.noteReply("npm test",in:session)
    check(store.noteReply("npm test",in:session) == b && store.replyNotes["notes"]?.count == 2 && store.replyNotes["other"] == nil,"one comment for each part, in its own session")
    store.draft = "";store.insertReplyNotes(session)
    check(store.draft.isEmpty && store.replyNotes["notes"]?.count == 2,"empty comments add nothing and aren't lost")
    store.setReplyNote(a,"  Why three?\n",in:session)
    store.setReplyNote(b,"Never sent",in:other)
    check(ReplyNote.message(store.replyNotes["notes"] ?? []) == "About “The queue retries three times”: Why three?","quote a part without Markdown signs, and leave out empty comments")
    store.setReplyNote(b,"Use pnpm",in:session)
    store.draft = "Thanks.";store.insertReplyNotes(session)
    check(store.draft == "Thanks.\n\nAbout “The queue retries three times”: Why three?\n\nAbout “npm test”: Use pnpm" && store.replyNotes["notes"] == nil,"add every comment to what is already written, then clear them")
    let c = store.noteReply("x",in:session);store.removeReplyNote(c,in:other)
    check(store.replyNotes["notes"]?.count == 1,"another session can't remove a comment")
    store.removeReplyNote(c,in:session)
    check(store.replyNotes["notes"] == nil,"removing the last comment leaves nothing behind")
    let long = ReplyNote.short(String(repeating:"word ",count:60)), solid = ReplyNote.short(String(repeating:"x",count:300))
    check(long.count <= 90 && long.hasSuffix("word…") && solid.count == 90 && ReplyNote.short("a\u{7}b\t c") == "ab c","shorten a long quote after a word, without control characters")
    var asked = 0
    var tools = store.replyTools(session,"Reply") { _ in asked += 1 }
    tools.comment?("Part")
    check(asked == 1 && store.replyTools(session,"Reply") { _ in }.noted == ["Part"],"a part with a comment is marked")
    var closed = session;closed.resumable = false
    tools = store.replyTools(closed,"Reply") { _ in }
    check(tools.comment == nil,"no comments where no message can be sent")
    store.draft = "";store.replyNotes = [:]
}

private func testSides() {
    check(TextSide.rightToLeft("שלום world") == true && TextSide.rightToLeft("مرحبا") == true && TextSide.rightToLeft("Hello שלום") == false && TextSide.rightToLeft("你好 שלום") == false,"the first letter decides the side")
    check(TextSide.rightToLeft("12. **(שלום") == true && TextSide.rightToLeft("٣ - abc") == false && TextSide.rightToLeft("🙂 «سلام»") == true,"skip numbers, signs and emoji")
    check(TextSide.rightToLeft("") == nil && TextSide.rightToLeft("123 … ١٢") == nil && TextSide.rightToLeft("\u{200F}123") == true && TextSide.rightToLeft("\u{200E}שלום") == false,"text without letters has no side, unless a mark gives one")
    check(TextSide.rightToLeft("\u{2067}שלום\u{2069} hello") == false && TextSide.rightToLeft("\u{2066}abc") == nil,"an isolated part doesn't decide")
    let mixed = "1.\nHello\n\nשלום\n42\nWorld"
    let runs = TextSide.runs(mixed)
    check(runs == [.init(text:"1.\nHello\n",rightToLeft:false),.init(text:"שלום\n42",rightToLeft:true),.init(text:"World",rightToLeft:false)] && runs.map(\.text).joined(separator:"\n") == mixed,"split only where the side changes, without losing a line")
    check(TextSide.runs("one\ntwo\n").count == 1 && TextSide.runs("").count == 1,"ordinary text stays one piece")
    check(RichText.read("- שלום\n```\nשלום\n```\n# שלום").map(RichText.rightToLeft) == [true,false,true],"lists and headings turn, code never does")
    check(RichText.read("a\n\n- b\n---\n```\nc\n```").map(RichText.source) == ["a","b",nil,"c"],"every part but a line can be quoted")
}

private func testHelperTree() {
    func session(_ id: String,_ parent: String) -> Session {
        var session = Session(id:id,agent:.codex);session.parent = parent;return session
    }
    let all = [session("root",""),session("a","root"),session("a1","a"),session("a11","a1"),session("a111","a11"),session("a1111","a111"),session("b","root"),session("lost","gone")]
    let rows = HelperRow.tree(all,under:"root")
    check(rows.map(\.id) == ["a","a1","a11","b"] && rows.map(\.depth) == [0,1,2,0] && rows.map(\.below) == [4,3,2,0],"show three levels of helpers and count the ones below")
    check(rows.map(\.open) == [true,true,false,false],"the third level starts closed")
    check(HelperRow.tree(all,under:"root",toggled:["a11"]).map(\.id) == ["a","a1","a11","a111","b"] && HelperRow.tree(all,under:"root",toggled:["a"]).map(\.id) == ["a","b"],"open a deeper level, or close a higher one")
    check(HelperRow.tree(all,under:"").isEmpty && HelperRow.tree(all,under:"b").isEmpty,"no tree without helpers")
    let loop = [session("a","c"),session("b","a"),session("c","b"),session("self","self")]
    check(HelperRow.tree(loop,under:"a",deepest:9).map(\.id) == ["b","c"] && HelperRow.tree(loop,under:"self").isEmpty,"helpers that name each other as parents don't repeat")
    let chain = (1...20_000).map { session("\($0)","\($0-1)") }
    let deep = HelperRow.tree(chain,under:"0",deepest:.max)
    check(deep.count == 20_000 && deep.first?.below == 19_999 && deep.last?.below == 0,"a very long chain is safe")
}
