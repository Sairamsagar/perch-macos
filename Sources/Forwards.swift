import Darwin
import SwiftUI

/// Whether something on this Mac answers on a port, and which one to use instead.
enum LocalPort {
    static let range = 1024...65535
    /// Ports below 1024 need an administrator here, so 80 becomes 8080.
    static func usual(_ remote: Int) -> Int { remote < 1024 ? remote+8000:remote }
    /// Asks both addresses "localhost" can mean.
    static func busy(_ port: Int) -> Bool {
        guard let number = in_port_t(exactly:port) else {return true}
        var four = sockaddr_in();four.sin_family = sa_family_t(AF_INET);four.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        four.sin_port = number.bigEndian;four.sin_addr.s_addr = inet_addr("127.0.0.1")
        var six = sockaddr_in6();six.sin6_family = sa_family_t(AF_INET6);six.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        six.sin6_port = number.bigEndian;six.sin6_addr = in6addr_loopback
        return answers(&four,AF_INET) || answers(&six,AF_INET6)
    }
    private static func answers<Address>(_ address: inout Address,_ family: Int32) -> Bool {
        let file = socket(family,SOCK_STREAM,0)
        guard file >= 0 else {return false}
        defer {close(file)}
        _ = fcntl(file,F_SETFL,O_NONBLOCK)
        let size = socklen_t(MemoryLayout<Address>.size)
        let result = withUnsafePointer(to:&address) { $0.withMemoryRebound(to:sockaddr.self,capacity:1) { connect(file,$0,size) } }
        if result == 0 {return true}
        guard errno == EINPROGRESS else {return false}
        var event = pollfd(fd:file,events:Int16(POLLOUT),revents:0)
        // No answer at all still means that something holds the port.
        guard poll(&event,1,200) > 0 else {return true}
        var problem: Int32 = 0, length = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(file,SOL_SOCKET,SO_ERROR,&problem,&length) == 0 && problem == 0
    }
    /// The wanted port, or the next one that is free.
    static func free(_ wanted: Int,avoid: Set<Int> = [],busy: (Int)->Bool = busy) -> Int? {
        let start = min(max(wanted,range.lowerBound),range.upperBound)
        return (Array(start...min(start+60,range.upperBound))+Array(range.lowerBound...range.lowerBound+60)).first { !avoid.contains($0) && !busy($0) }
    }
}

extension PortForward {
    static let ready = "quindeo-open"
    var valid: Bool { Remote.valid(host:host) && (1...65535).contains(remote) && LocalPort.range.contains(local) }
    var link: URL? { URL(string:"http://localhost:\(local)") }
    /// ClearAllForwardings would drop this one too. An own connection ends with Quindeo's process, unlike a shared one,
    /// and the local command says when the port is open.
    var arguments: [String] {
        ["-N","-n"]+Remote.safety+["-o","ExitOnForwardFailure=yes","-o","GatewayPorts=no","-o","ControlMaster=no","-o","ControlPath=none","-o","RemoteCommand=none",
         "-o","PermitLocalCommand=yes","-o","LocalCommand=echo "+Self.ready,"-L","127.0.0.1:\(local):127.0.0.1:\(remote)","--",host]
    }
    /// What ssh said, without the lines about single requests.
    func problem(_ said: String,opened: Bool) -> String {
        let text = said.components(separatedBy:"\n").filter { !$0.contains(Self.ready) && !$0.hasPrefix("channel ") }.joined(separator:"\n"), low = text.lowercased()
        if ["address already in use","cannot listen to port","could not request local forwarding"].contains(where:low.contains) {return "Port \(local) is already in use on this Mac."}
        if opened && low.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {return "The connection to \(host) ended."}
        return Remote.reason(text,host)
    }
}

/// The ssh processes behind the open ports. They end with Quindeo.
@Observable final class Forwarder {
    enum State: Equatable {case off,connecting,open,failed(String)}
    static let shared = Forwarder()
    private(set) var states = [UUID:State]()
    /// Something worth knowing about a port that is open.
    private(set) var notes = [UUID:String]()
    @ObservationIgnored private var running = [UUID:Process]()
    @ObservationIgnored private var said = [UUID:String]()

    func state(_ id: UUID) -> State { states[id] ?? .off }
    func active(_ id: UUID) -> Bool { running[id] != nil }
    /// Process numbers, for tests.
    var pids: [pid_t] { running.values.map(\.processIdentifier) }

    func start(_ forward: PortForward,note: String = "") {
        let id = forward.id
        guard running[id] == nil else {return}
        guard forward.valid else {states[id] = .failed("This computer or port can’t be used.");return}
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:Remote.ssh)
        process.arguments = forward.arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe;process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self,weak process] handle in
            let data = handle.availableData
            guard !data.isEmpty else {handle.readabilityHandler = nil;return}
            DispatchQueue.main.async {if let process {self?.heard(String(decoding:data,as:UTF8.self),forward,process)}}
        }
        process.terminationHandler = { [weak self] process in
            // Its last words may still be on the way.
            DispatchQueue.main.asyncAfter(deadline:.now()+0.2) {
                pipe.fileHandleForReading.readabilityHandler = nil
                self?.ended(forward,process)
            }
        }
        states[id] = .connecting;notes[id] = note.isEmpty ? nil:note;said[id] = ""
        running[id] = process
        do {try process.run()} catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            running[id] = nil;states[id] = .failed("Couldn’t start ssh.")
        }
    }
    private func heard(_ text: String,_ forward: PortForward,_ process: Process) {
        let id = forward.id
        guard running[id] === process else {return}
        let all = String(((said[id] ?? "")+text).suffix(4000))
        said[id] = all
        if state(id) == .connecting,all.contains(PortForward.ready) {states[id] = .open}
        if text.contains("open failed") {notes[id] = "Nothing answered on port \(forward.remote) over there."}
    }
    private func ended(_ forward: PortForward,_ process: Process) {
        let id = forward.id
        guard running[id] === process else {return}
        states[id] = .failed(forward.problem(said[id] ?? "",opened:state(id) == .open))
        running[id] = nil;said[id] = nil;notes[id] = nil
    }
    func stop(_ id: UUID) {
        states[id] = nil;notes[id] = nil;said[id] = nil
        guard let process = running.removeValue(forKey:id),process.isRunning else {return}
        process.terminate()
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+2) {if process.isRunning {kill(process.processIdentifier,SIGKILL)}}
    }
    func stopAll() {for id in Array(running.keys) {stop(id)}}
}

extension Store {
    var forwards: [PortForward] { local.forwards ?? [] }
    private func keep(_ forwards: [PortForward]) {local.forwards = forwards.isEmpty ? nil:forwards;local.save()}

    /// Saves a port and opens it. Returns what went wrong.
    func addForward(_ host: String,remote: String,local: String) -> String? {
        let typed = local.trimmingCharacters(in:.whitespaces)
        guard machines.contains(where:{ $0.host == host }) else {return "Choose a computer."}
        guard let there = Int(remote.trimmingCharacters(in:.whitespaces)),(1...65535).contains(there) else {return "Type the port over there, from 1 to 65535."}
        guard !forwards.contains(where:{ $0.host == host && $0.remote == there }) else {return "This port is already in the list."}
        var here = LocalPort.usual(there)
        if !typed.isEmpty {
            guard let number = Int(typed),LocalPort.range.contains(number) else {return "The port on this Mac can be 1024 to 65535."}
            guard !forwards.contains(where:{ $0.local == number }) else {return "Another line already uses port \(number) on this Mac."}
            here = number
        }
        let forward = PortForward(host:host,remote:there,local:here)
        keep(forwards+[forward])
        startForward(forward.id)
        return nil
    }
    /// Takes another free port on this Mac when the usual one is taken.
    func startForward(_ id: UUID,busy: (Int)->Bool = LocalPort.busy) {
        guard var forward = forwards.first(where:{ $0.id == id }),!Forwarder.shared.active(id),machines.contains(where:{ $0.host == forward.host }) else {return}
        let others = Set(forwards.filter { $0.id != id }.map(\.local))
        guard let port = LocalPort.free(forward.local,avoid:others,busy:busy) else {notice = "No free port found on this Mac.";return}
        var note = ""
        if port != forward.local {
            note = "Port \(forward.local) is taken on this Mac, so this uses \(port)."
            forward.local = port
            keep(forwards.map { $0.id == id ? forward:$0 })
        }
        Forwarder.shared.start(forward,note:note)
    }
    func stopForward(_ id: UUID) {Forwarder.shared.stop(id)}
    func removeForward(_ id: UUID) {stopForward(id);keep(forwards.filter { $0.id != id })}
    /// For a computer that leaves the list.
    func dropForwards(_ host: String) {
        let gone = forwards.filter { $0.host == host }
        guard !gone.isEmpty else {return}
        for forward in gone {stopForward(forward.id)}
        keep(forwards.filter { $0.host != host })
    }
    /// Quindeo is about to quit.
    func stopForwards() {Forwarder.shared.stopAll()}
}

/// Ports of other computers, in Settings.
struct ForwardsView: View {
    let store: Store
    @LocalState private var adding = false
    @LocalState private var host = ""
    @LocalState private var remote = ""
    @LocalState private var here = ""
    @LocalState private var problem = ""
    var body: some View {
        if !store.machines.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    VStack(alignment:.leading,spacing:2) {
                        Text("Ports from other computers").fontWeight(.medium)
                        Text("Open a web server that runs there in your browser here").font(.caption).foregroundStyle(muted)
                    }
                    Spacer(minLength:4)
                    if !adding {Button("Add port…") {adding = true;problem = "";remote = "";here = "";host = store.machines.first?.host ?? ""}.buttonStyle(Press())}
                }
                ForEach(store.forwards) { row($0) }
                if adding {form}
            }
        }
    }
    private func field(_ hint: String,_ text: Binding<String>) -> some View {
        TextField(hint,text:text).textFieldStyle(.plain).monospacedDigit().onSubmit(add).padding(.horizontal,9).frame(width:86,height:30)
            .background(Color.black.opacity(0.25),in:RoundedRectangle(cornerRadius:8))
    }
    private var form: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:8) {
                if store.machines.count > 1 {
                    Menu {
                        ForEach(store.machines) { machine in Button(machine.host) {host = machine.host} }
                    } label:{
                        HStack(spacing:5) {Text(host.shortened(18)).lineLimit(1);Image(systemName:"chevron.up.chevron.down").font(.caption2).foregroundStyle(muted)}.contentShape(Rectangle())
                    }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Computer")
                }
                field("Port there",$remote).accessibilityLabel("Port on the other computer")
                Image(systemName:"arrow.right").font(.caption).foregroundStyle(muted).accessibilityHidden(true)
                field(Int(remote).map { (1...65535).contains($0) ? String(LocalPort.usual($0)):"Port here" } ?? "Port here",$here).accessibilityLabel("Port on this Mac")
                Spacer(minLength:0)
                Button("Cancel") {adding = false}.buttonStyle(Press())
                Button("Open",action:add).buttonStyle(Press(primary:true)).disabled(remote.trimmingCharacters(in:.whitespaces).isEmpty)
            }
            Text(problem.isEmpty ? "Only this Mac can reach the port. Quindeo closes it when you quit and never opens it by itself.":problem)
                .font(.caption).foregroundStyle(problem.isEmpty ? muted:amber).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func add() {
        if let message = store.addForward(host,remote:remote,local:here) {problem = message} else {adding = false}
    }
    @ViewBuilder private func row(_ forward: PortForward) -> some View {
        let state = Forwarder.shared.state(forward.id), active = state == .open || state == .connecting
        HStack(spacing:8) {
            Image(systemName:"point.3.connected.trianglepath.dotted").foregroundStyle(state == .open ? mint:muted).frame(width:18).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:2) {
                Text(verbatim:"\(forward.host):\(forward.remote) → localhost:\(forward.local)").fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(describe(state,Forwarder.shared.notes[forward.id])).font(.caption).foregroundStyle(failed(state) ? amber:muted).fixedSize(horizontal:false,vertical:true)
            }
            Spacer(minLength:4)
            if state == .open,let link = forward.link {Glyph("safari","Open localhost:\(forward.local) in the browser") {NSWorkspace.shared.open(link)}}
            Button(active ? "Stop":"Start") {active ? store.stopForward(forward.id):store.startForward(forward.id)}.buttonStyle(Press())
                .accessibilityLabel((active ? "Stop":"Start")+" port \(forward.remote) of \(forward.host)")
            Glyph("xmark","Remove this port") {store.removeForward(forward.id)}
        }
    }
    private func failed(_ state: Forwarder.State) -> Bool { if case .failed = state {return true};return false }
    private func describe(_ state: Forwarder.State,_ note: String?) -> String {
        switch state {
        case .off: return "Closed"
        case .connecting: return "Connecting…"
        case .open: return note.map { "Open. "+$0 } ?? "Open"
        case .failed(let message): return message
        }
    }
}
