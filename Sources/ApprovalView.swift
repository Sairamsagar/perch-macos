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
                Text("Needs you").foregroundStyle(amber).bold()
            }
            Text(request.name).font(.title3.bold())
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
                        DisclosureGroup("Request details"){Text(verbatim:request.details).textSelection(.enabled)}
                    } else {
                        Text(verbatim:request.details).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }.background(card,in:RoundedRectangle(cornerRadius:12))
            if mode == "deny" {TextField("Note to the agent",text:$denial)}
            if mode == "rule" {
                Text("Future matching commands in this folder will run without asking. End a prefix with :* to match additional arguments.").foregroundStyle(amber).font(.caption)
                TextField("Command pattern",text:$pattern)
            }
            HStack {
                if !mode.isEmpty {
                    Button("Cancel"){mode = ""}.buttonStyle(Press())
                    Spacer()
                    if mode == "deny" {Button("Deny with note"){values["__denial"] = denial;decide(false)}.buttonStyle(Press())}
                    else {
                        let rule = Rule(agent:request.agent,folder:request.folder,pattern:pattern)
                        Button("Save and allow"){store.local.rules.append(rule);store.local.save();decide(true)}.buttonStyle(Press(primary:true)).disabled(!rule.matches(request))
                    }
                } else {
                    if request.canNote { Button("Deny with note"){mode = "deny"}.buttonStyle(Press()) }
                    if let command = Rule.suggested(request) {Button("Always allow…"){mode = "rule";pattern = command}.buttonStyle(Press())}
                    Spacer()
                    Button("Deny"){decide(false)}.buttonStyle(Press())
                    if qs.isEmpty {
                        Button(request.agent == .grok ? "Proceed":"Allow once"){decide(true)}.buttonStyle(Press(primary:true))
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
