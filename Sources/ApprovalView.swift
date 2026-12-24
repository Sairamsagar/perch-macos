import SwiftUI
struct ApprovalView:View {
    let store:Store
    let request:Request
    @LocalState private var values = [String:String]()
    @LocalState private var index = 0
    @LocalState private var denial = ""
    @LocalState private var pattern = ""
    @LocalState private var mode = ""
    var body:some View {
        let qs = request.questions
        VStack(alignment:.leading,spacing:10) {
            HStack {
                AgentIcon(agent:request.agent)
                VStack(alignment:.leading) {
                    Text(request.agent.rawValue).bold()
                    Text(request.folder).font(.caption).foregroundStyle(muted).textSelection(.enabled)
                }
                Spacer()
                if let session = store.sessions.first(where:{ $0.id == request.sessionID }) {
                    Glyph("macwindow","Go to the window running this session") {store.jump(session)}
                }
                if let expires = request.expires {Countdown(until:expires)} else {Text("Needs you").foregroundStyle(amber).bold()}
            }
            HStack {
                Text(request.name).font(.title3.bold())
                if !request.plan.isEmpty {
                    Spacer(minLength:4)
                    Button("Copy plan") {store.copy(request.plan)}.buttonStyle(Press())
                }
            }.onAppear {OfferedPlan.note(request,title:store.sessions.first { $0.id == request.sessionID }?.title ?? "")}
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    if !qs.isEmpty {
                        let q = qs[index]
                        Text("Question \(index+1) of \(qs.count)").foregroundStyle(muted).font(.caption)
                        Text(q.text).bold()
                        ForEach(q.options.indices,id:\.self) { i in
                            Button {values[q.id] = q.options[i]} label:{
                                Label("\(i+1)   "+q.options[i],systemImage:values[q.id] == q.options[i] ? "checkmark.circle.fill":"circle").foregroundStyle(mint)
                            }.buttonStyle(.plain).keyboardShortcut(KeyEquivalent(Character(String((i+1)%10))),modifiers:i < 9 ? []:[.control,.shift])
                        }
                        TextField("Your answer",text:Binding(get:{values[q.id] ?? ""},set:{values[q.id] = $0}))
                        DisclosureGroup("Request details"){Text(verbatim:ShownText.exact(request.details)).textSelection(.enabled)}
                    } else if !request.plan.isEmpty {
                        RichText(request.plan)
                    } else if !request.edits.isEmpty {
                        ForEach(request.edits) { file in
                            VStack(alignment:.leading,spacing:5) {
                                HStack(spacing:7) {
                                    Text(file.path).font(.system(size:12,weight:.semibold)).lineLimit(1).truncationMode(.head).help(file.path)
                                    Spacer(minLength:2)
                                    if file.added > 0 {Text("+\(file.added)").foregroundStyle(mint)}
                                    if file.removed > 0 {Text("−\(file.removed)").foregroundStyle(danger)}
                                }.font(.system(size:11)).monospacedDigit()
                                if !file.note.isEmpty {Text(file.note).font(.caption).foregroundStyle(amber)}
                                DiffLines(lines:file.lines)
                            }
                        }
                        DisclosureGroup("Full request"){Text(verbatim:ShownText.exact(request.details)).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}
                    } else if !request.command.isEmpty {
                        CommandPartsView(command:request.command,parts:CommandReader.parts(request.command,in:request.folder))
                        DisclosureGroup("Full request"){Text(verbatim:ShownText.exact(request.details)).font(.system(size:11,design:.monospaced)).textSelection(.enabled)}
                    } else {
                        Text(verbatim:ShownText.exact(request.details)).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }.background(card,in:RoundedRectangle(cornerRadius:12))
            if mode == "deny" {TextField(request.plan.isEmpty ? "Note to the agent":"What should the plan do differently?",text:$denial)}
            if mode == "rule" {
                Text("Future matching commands in this folder will run without asking. End a prefix with :* to match additional arguments.").foregroundStyle(amber).font(.caption)
                TextField("Command pattern",text:$pattern)
            }
            HStack {
                if !mode.isEmpty {
                    Button("Cancel"){mode = ""}.buttonStyle(Press())
                    Spacer()
                    if mode == "deny" {Button(request.plan.isEmpty ? "Deny with note":"Send"){values["__denial"] = denial;decide(false)}.buttonStyle(Press())}
                    else {
                        let rule = Rule(agent:request.agent,folder:request.folder,pattern:pattern)
                        Button("Save and allow"){store.local.rules.append(rule);store.local.save();decide(true)}.buttonStyle(Press(primary:true)).disabled(!rule.matches(request))
                    }
                } else {
                    if request.canNote { Button(request.plan.isEmpty ? "Deny with note":"Ask for changes"){mode = "deny"}.buttonStyle(Press()) }
                    if let command = Rule.suggested(request) {Button("Always allow…"){mode = "rule";pattern = command}.buttonStyle(Press())}
                    Spacer()
                    Button("Deny"){decide(false)}.buttonStyle(Press())
                    if qs.isEmpty {
                        Button(!request.plan.isEmpty ? "Carry out the plan":request.agent == .grok ? "Proceed":"Allow once"){decide(true)}.buttonStyle(Press(primary:true))
                    } else {
                        if index > 0 {Button("Back"){index -= 1}.buttonStyle(Press())}
                        Button(index+1 < qs.count ? "Next":"Send answer"){
                            if index+1 < qs.count {index += 1} else {decide(true)}
                        }.keyboardShortcut(.return,modifiers:[]).buttonStyle(Press(primary:true)).disabled((values[qs[index].id] ?? "").isEmpty)
                    }
                }
            }
        }
    }
    func decide(_ yes:Bool) { request.decide(yes,values);store.remove(request.id) }
}
