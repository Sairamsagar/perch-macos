import Foundation
import Darwin

// Optional PermissionRequest command. No HTTP service, shell evaluation or on-disk queue.
enum Bridge {
    #if QUINDEO_TEST
    static let directory = ProcessInfo.processInfo.environment["QUINDEO_TEST_SOCKET_ROOT"] ??
        "/tmp/quindeo-tests-\(UUID().uuidString)"
    #else
    static let directory = home + "/Library/Application Support/Quindeo"
    #endif
    static let path = directory + "/events.sock"
    private static let maximumMessageSize = 2_000_000
    private static let maximumConnections = 32
    static func config(_ agent: Agent) -> String {
        var hooks = JSON()
        for event in agent.events {
            let timeout = agent == .gemini ? 5000 : (["PermissionRequest","PreToolUse"].contains(event) ? 125:5)
            let handler:JSON = ["type":"command","command":Connections().command(agent),"timeout":timeout]
            var group:JSON = ["hooks":[handler]]
            if event == "PostToolUse" {group["matcher"] = "^(Read|view_image|ViewImage)$"}
            hooks[event] = [group]
        }
        return pretty(["hooks":hooks])
    }
    static func socketFor(_ server: Bool) -> Int32? {
        let fm = FileManager.default
        if server { try? fm.createDirectory(atPath:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]) }
        guard let attr = try? fm.attributesOfItem(atPath:directory), attr[.type] as? FileAttributeType == .typeDirectory,
              attr[.ownerAccountID] as? UInt32 == getuid(), attr[.posixPermissions] as? Int == 0o700 else { return nil }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        guard path.utf8.count < MemoryLayout.size(ofValue:address.sun_path) else { return nil }
        withUnsafeMutableBytes(of:&address.sun_path) { dst in path.utf8CString.withUnsafeBytes { src in dst.copyMemory(from:src) } }
        let fd = socket(AF_UNIX,SOCK_STREAM,0)
        guard fd >= 0 else { return nil }
        if server { unlink(path) }
        let size = socklen_t(address.sun_len)
        let status = withUnsafePointer(to:&address) { ptr in
            ptr.withMemoryRebound(to:sockaddr.self,capacity:1) { server ? bind(fd,$0,size) : connect(fd,$0,size) }
        }
        guard status == 0, !server || listen(fd,8) == 0 else { close(fd); return nil }
        return fd
    }
    static func receive(_ fd:Int32,seconds:Int) -> Data? {
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(seconds)*1_000_000_000
        var data = Data()
        var buffer = [UInt8](repeating:0,count:8192)
        while data.count < maximumMessageSize {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else {return nil}
            let remaining = (deadline-now+999_999)/1_000_000
            var readEvent = pollfd(fd:fd,events:Int16(POLLIN),revents:0)
            let ready = poll(&readEvent,1,Int32(remaining))
            if ready < 0 && errno == EINTR {continue}
            guard ready > 0 else {return nil}
            let count = read(fd,&buffer,min(buffer.count,maximumMessageSize-data.count))
            if count < 0 && errno == EINTR {continue}
            guard count > 0 else {return nil}
            data.append(contentsOf:buffer.prefix(count))
            if data.last == 10 {return data}
        }
        return nil
    }
    static func writeMessage(_ fd:Int32, _ value:JSON) {
        var timeout = timeval(tv_sec:3,tv_usec:0)
        setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))
        guard var data = try? JSONSerialization.data(withJSONObject:value),
              data.count < maximumMessageSize else { return }
        data.append(10)
        try? FileHandle(fileDescriptor:fd,closeOnDealloc:false).write(contentsOf:data)
    }
    static func post(_ msg:JSON,wait:Int = 3)->JSON? {
        guard let fd = socketFor(false) else { return nil }
        defer { close(fd) }
        writeMessage(fd,msg)
        guard let data = receive(fd,seconds:wait) else { return nil }
        return json(data)
    }
    static func usage() {
        guard let event = json(FileHandle.standardInput.readDataToEndOfFile()) else {return}
        let info = event.obj("rate_limits")
        var session = Session(agent:.claude)
        session.setLimits(info)
        if !session.limits.isEmpty { _ = post(["kind":"usage","limits":info]) }
        print(session.limits.map { "\($0.label) · \(Int($0.used))% used" }.joined(separator:"   "))
    }
    static func hook(_ name:String) {
        guard let agent = Agent.resolve(name),let event = json(FileHandle.standardInput.readDataToEndOfFile()) else { return }
        let type = event.str("hook_event_name")
        guard agent.events.contains(type) else { return }
        let folder = event.str("cwd")
        let session = event.str("session_id")
        let input = event.obj("tool_input")
        if type == "PostToolUse" {
            let file = input.str("file_path").isEmpty ? input.str("path"):input.str("file_path")
            if ["png","jpg","jpeg","webp"].contains(URL(fileURLWithPath:file).pathExtension.lowercased()) {
                _ = post(["kind":"screenshot","path":file,"folder":folder,"session":session])
            }
            return
        }
        if ProcessInfo.processInfo.environment["QUINDEO_MANAGED_RUN"] == "1" && agent != .grok {return}
        if type == "PreToolUse" && agent == .grok && !["bash","Bash","write_file","edit_file"].contains(event.str("tool_name")) { return }
        if type == "PermissionRequest" || type == "PreToolUse" {
            guard let verdict = post(["kind":"ask","agent":name,"name":event.str("tool_name"),"input":input,"folder":folder,"session":session],wait:120),
                  ["allow","deny"].contains(verdict.str("behavior")) else { return }
            if type == "PreToolUse" {
                if verdict.str("behavior") == "deny" { print(pretty(["decision":"block","reason":verdict.str("message")])) }
            } else { print(pretty(["hookSpecificOutput":["hookEventName":type,"decision":verdict] as JSON])) }
            return
        }
        if ProcessInfo.processInfo.environment["QUINDEO_MANAGED_RUN"] == "1" { return }
        let completed = ["AfterAgent","Stop"].contains(type)
        let msg:JSON = ["kind":completed ? "finish":"start","agent":name,"session":session,"folder":folder,
                        "text":String((completed ? event.str("last_assistant_message")+event.str("prompt_response") : event.str("prompt")).prefix(64000))]
        if let answer = post(msg,wait:4),type == "Stop",!answer.str("reply").isEmpty {
            print(pretty(["decision":"block","reason":answer.str("reply")]))
        }
    }
    static func cli(_ args:[String]) -> Int32 {
        guard let cmd = args.first else { return 2 }
        let values = Array(args.dropFirst())
        let cwd = FileManager.default.currentDirectoryPath
        func publish(_ data:JSON)->Int32 {
            guard post(data)?["ok"] as? Bool == true else { fputs("Open Quindeo and check the arguments.\n",stderr);return 1 }
            return 0
        }
        if cmd == "proof" && values.count == 2 || cmd == "photos" && !values.isEmpty {
            let paths = values.map { URL(fileURLWithPath:$0).standardizedFileURL.path }
            return publish(["kind":cmd,"paths":paths,"folder":cwd])
        }
        if cmd == "notify" { return publish(["kind":"notify","text":values.joined(separator:" "),"folder":cwd]) }
        if cmd == "watch",let command = values.first {
            let task = Process()
            task.executableURL = URL(fileURLWithPath:"/usr/bin/env")
            task.arguments = values
            do { try task.run();task.waitUntilExit() } catch { fputs("Command failed to launch.\n",stderr);return 1 }
            _ = publish(["kind":"notify","text":"\(command) exited with status \(task.terminationStatus)","folder":cwd])
            return task.terminationStatus
        }
        if cmd == "usage" {
            guard let text = post(["kind":"report"],wait:30)?.str("text"),!text.isEmpty else {fputs("Open Quindeo first.\n",stderr);return 1}
            print(text);return 0
        }
        print("quindeo usage | notify MESSAGE | proof BEFORE AFTER | photos IMAGE… | watch PROGRAM [ARGS…]")
        return cmd == "--help" ? 0:2
    }
    static func listenForRequests(ask:@escaping(Request)->Void, expired:@escaping(UUID)->Void, event:@escaping(JSON)->JSON = { _ in [:] },
                                  report:@escaping(@escaping(String)->Void)->Void = { $0("") }) -> Bool {
        guard let listener = socketFor(true) else { return false }
        let slots = DispatchSemaphore(value:maximumConnections)
        DispatchQueue.global(qos:.utility).async {
            while true {
                let fd = accept(listener,nil,nil)
                if fd < 0 { break }
                guard slots.wait(timeout:.now()) == .success else {close(fd);continue}
                DispatchQueue.global(qos:.utility).async {
                    defer { close(fd); slots.signal() }
                    var uid:uid_t = 0, gid:gid_t = 0
                    guard getpeereid(fd,&uid,&gid) == 0,uid == getuid(),
                          let bytes = receive(fd,seconds:3),var msg = json(bytes) else { return }
                    msg["point"] = nil
                    // The agent waits for this answer, so the files are saved before it starts.
                    if msg.str("kind") == "start",RestorePoints.enabled,msg.str("folder").hasPrefix("/"),let agent = Agent.resolve(msg.str("agent")) {
                        msg["point"] = RestorePoints.queue.sync {
                            RestorePoints.capture(msg.str("folder"),session:msg.str("session"),agent:agent.rawValue,prompt:msg.str("text"))
                        }?.tree
                    }
                    if msg.str("kind") == "report" {
                        let gate = DispatchSemaphore(value:0), reply = Reply()
                        DispatchQueue.main.async { report { text in reply.value = ["ok":true,"text":text];gate.signal() } }
                        if gate.wait(timeout:.now()+25) == .success {writeMessage(fd,reply.value)}
                        return
                    }
                    if msg.str("kind") != "ask" {
                        let result = DispatchQueue.main.sync { event(msg) }
                        writeMessage(fd,result);return
                    }
                    let gate = DispatchSemaphore(value:0)
                    guard let agent = Agent.resolve(msg.str("agent")) else {return}
                    let input = msg.obj("input"), name = msg.str("name")
                    let qs = agent == .claude && name == "AskUserQuestion" ? questions(input) : []
                    let reply = Reply()
                    let r = Request(agent:agent,folder:msg.str("folder"),name:"Terminal · \(name)",details:pretty(input),questions:qs,sessionID:msg.str("session"),command:name == "Bash" ? input.str("command"):"",canNote:true,edits:agent == .claude ? Diff.edits(tool:name,input:input):[]) { yes,answers in
                        reply.value = ["behavior":yes ? "allow":"deny"]
                        if !yes { reply.value["message"] = answers["__denial"] ?? "Denied in Quindeo" }
                        if yes && !qs.isEmpty { var changed = input; changed["answers"] = answers; reply.value["updatedInput"] = changed }
                        gate.signal()
                    }
                    DispatchQueue.main.async { var r = r;r.expires = Date(timeIntervalSinceNow:115);ask(r) }
                    for _ in 0..<115 {
                        if gate.wait(timeout:.now()+1) == .success { writeMessage(fd,reply.value); break }
                        var byte:UInt8 = 0
                        if recv(fd,&byte,1,MSG_PEEK | MSG_DONTWAIT) == 0 { break }
                    }
                    DispatchQueue.main.async { expired(r.id) }
                }
            }
        }
        return true
    }
    private class Reply { var value = JSON() }
}
