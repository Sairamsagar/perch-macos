import SwiftUI
import ImageIO
import Darwin

struct ToolError: LocalizedError {
    let message:String
    init(_ message:String) { self.message = message }
    var errorDescription:String? { message }
}

struct Script:Identifiable,Equatable {
    var root:URL
    var manager:String
    var name:String
    var source:String
    var id:String { root.path+"#"+name }
    var command:String { manager+" run "+name }
    static func discover(_ root:URL) throws -> [Script] {
        let file = root.appendingPathComponent("package.json")
        guard let manifest = json(try Data(contentsOf:file)) else { throw ToolError("Cannot read package.json") }
        let locks = [("pnpm-lock.yaml","pnpm"),("yarn.lock","yarn"),("bun.lock","bun"),("bun.lockb","bun")]
        let declared = manifest.str("packageManager").components(separatedBy:"@")[0]
        let manager = ["npm","pnpm","yarn","bun"].contains(declared) ? declared : locks.first { FileManager.default.fileExists(atPath:root.appendingPathComponent($0.0).path) }?.1 ?? "npm"
        return manifest.obj("scripts").compactMap { k,v in
            guard let command = v as? String, !k.isEmpty, !k.hasPrefix("-") else { return nil }
            return Script(root:root,manager:manager,name:k,source:command)
        }.sorted { $0.name < $1.name }
    }
}
final class Server:ObservableObject,Identifiable {
    let script:Script
    var id:String {script.id}
    @Published var running = false
    @Published var status = "Ready"
    @Published var logs:[String] = []
    var process:Process?
    var restart = false
    init(_ script:Script){self.script = script}
    func append(_ chunk:String) {
        let text = chunk.replacingOccurrences(of:"\u{1B}\\[[0-9;]*[mK]",with:"",options:.regularExpression)
        let first = logs.popLast() ?? ""
        logs = Array((logs+(first+text).components(separatedBy:"\n")).suffix(500)).map{String($0.suffix(4000))}
    }
    func start(){
        guard !running else { return }
        guard (try? Script.discover(script.root).contains(script)) == true else {status = "Script changed. Reload the project.";return}
        guard let path = searchPaths.map({$0+"/"+script.manager}).first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else {status = "Install "+script.manager;return}
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:path);p.arguments = ["run",script.name]
        p.currentDirectoryURL = script.root
        p.environment = ProcessInfo.processInfo.environment.merging(["PATH":searchPaths.joined(separator:":"),"NO_COLOR":"1"]){_,new in new}
        p.standardInput = FileHandle.nullDevice;p.standardOutput = pipe;p.standardError = pipe
        do { try p.run() } catch {status = error.localizedDescription;return}
        process = p;running = true;status = "Running · PID \(p.processIdentifier)"
        append("\n$ "+script.command+"\n")
        DispatchQueue.global(qos:.utility).async {
            while true {
                let data = pipe.fileHandleForReading.availableData
                if data.isEmpty { break }
                let text = String(decoding:data,as:UTF8.self)
                DispatchQueue.main.async { self.append(text) }
            }
            p.waitUntilExit()
            DispatchQueue.main.async {
                self.running = false;self.process = nil;self.status = "Exited · \(p.terminationStatus)"
                if self.restart {self.restart = false;self.start()}
            }
        }
    }
    func stop(_ again:Bool = false) {
        restart = again
        guard let p = process,p.isRunning else {return}
        status = "Stopping…"
        let pid = p.processIdentifier
        // Only signal the group if this specific child is its leader.
        if pid > 1 && getpgid(pid) == pid {kill(-pid,SIGTERM)} else {p.terminate()}
    }
}
final class Servers:ObservableObject {
    @Published var all:[Server] = []
    @Published var error = ""
    func load(_ root:URL){
        do {
            let scripts = try Script.discover(root)
            all.removeAll { !$0.running && $0.script.root == root }
            for script in scripts where !all.contains(where:{$0.id == script.id}) { all.append(Server(script)) }
            error = scripts.isEmpty ? "No scripts in this package.":""
        } catch {self.error = "Choose a project containing package.json."}
    }
}
struct ServerRow:View {
    @ObservedObject var server:Server
    @LocalState private var detail = false
    @LocalState private var confirm = false
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                VStack(alignment:.leading){
                    Text(server.script.root.lastPathComponent+" · "+server.script.name).bold()
                    Text(server.status).font(.caption).foregroundStyle(server.running ? mint:muted)
                }
                Spacer()
                Glyph("text.alignleft","Logs"){ detail.toggle() }
                if server.running {
                    Glyph("arrow.clockwise","Restart"){ server.stop(true) }
                    Glyph("stop.fill","Stop",amber){ server.stop() }
                } else { Glyph("play.fill","Start",mint){ confirm.toggle() } }
            }
            if confirm {
                Text(server.script.root.path+"\n"+server.script.command+"\n"+server.script.source).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                Text("Run only trusted packages. Pre and post scripts may also run.").font(.caption)
                HStack { Button("Cancel"){confirm = false}; Button("Run script"){ confirm = false;server.start();detail = true } }.buttonStyle(Press())
            }
            if detail {
                ScrollView([.horizontal,.vertical]) {
                    Text(verbatim:server.logs.isEmpty ? "No output yet":server.logs.joined(separator:"\n")).font(.system(size:11,design:.monospaced)).textSelection(.enabled)
                }.frame(height:130)
            }
        }.padding(10).background(card,in:RoundedRectangle(cornerRadius:12))
    }
}

final class Simulator:ObservableObject {
    @Published var devices:[String:String] = [:]
    @Published var selected = ""
    @Published var frame:NSImage?
    @Published var status = "Checking Xcode…"
    @Published var recording = false
    @Published var saved:URL?
    private var capture:Process?
    private var live = false
    private var viewer: UUID?
    private var discovery = 0
    private var nextFrame: DispatchWorkItem?
    private var generation = 0
    private let queue = DispatchQueue(label:"quindeo.simulator",qos:.utility)
    static func execute(_ args:[String]) throws -> Data {
        let p = Process(),out = Pipe(),err = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/xcrun");p.arguments = ["simctl"]+args
        p.standardOutput = out;p.standardError = err
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let error = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw ToolError(String(decoding:error.prefix(200),as:UTF8.self)) }
        return data
    }
    static func booted(_ info:JSON)->[String:String] {
        var names = [String:String]()
        for (runtime,list) in info.obj("devices") where runtime.contains("iOS") {
            for row in list as? [JSON] ?? [] where row.str("state") == "Booted" && !row.str("udid").isEmpty {
                names[row.str("udid")] = row.str("name")
            }
        }
        return names
    }
    func resume(for viewer: UUID) {
        self.viewer = viewer
        if !live {start()}
    }

    func stop(for viewer: UUID) {
        guard self.viewer == viewer else {return}
        self.viewer = nil
        stop()
    }

    func start(){
        live = true
        discovery += 1
        let search = discovery
        queue.async {
            do {
                let found = Self.booted(json(try Self.execute(["list","devices","booted","--json"])) ?? [:])
                DispatchQueue.main.async {
                    guard self.live, self.discovery == search else {return}
                    self.devices = found
                    if found[self.selected] == nil { self.selected = found.keys.sorted().first ?? "" }
                    self.status = found.isEmpty ? "Boot an iPhone or iPad in Simulator, then refresh.":"Live"
                    self.stream()
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.live, self.discovery == search else { return }
                    self.status = "Full Xcode with an iOS Simulator runtime is required."
                }
            }
        }
    }
    func stop() {
        guard live else { return }
        live = false
        discovery += 1
        generation += 1
        nextFrame?.cancel()
        nextFrame = nil
        frame = nil
    }

    func stream() {
        generation += 1
        let token = generation
        let device = selected
        nextFrame?.cancel()
        nextFrame = nil
        guard !device.isEmpty, live else { return }
        queue.async { [self] in
            do {
                let image = try autoreleasepool {
                    let data = try Self.execute(["io",device,"screenshot","--type=png","-"])
                    let options: [CFString:Any] = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1000
                    ]
                    guard let source = CGImageSourceCreateWithData(data as CFData,nil),
                          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else {
                        throw ToolError("Could not decode simulator preview.")
                    }
                    return thumbnail
                }
                DispatchQueue.main.async {
                    guard self.generation == token, self.live else { return }
                    self.frame = NSImage(cgImage:image,size:NSSize(width:image.width,height:image.height))
                    let next = DispatchWorkItem { [weak self] in
                        guard let self, self.generation == token else { return }
                        self.stream()
                    }
                    self.nextFrame = next
                    let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                    DispatchQueue.main.asyncAfter(deadline:.now()+(lowPower ? 1.5:0.65),execute:next)
                }
            } catch {
                DispatchQueue.main.async {
                    guard self.generation == token, self.live else { return }
                    self.status = "Capture failed. Refresh the simulator."
                    self.frame = nil
                }
            }
        }
    }
    func appearance(_ mode:String) {
        let device = selected
        queue.async { do { _ = try Self.execute(["ui",device,"appearance",mode]) } catch {DispatchQueue.main.async {self.status = "Appearance change failed."}} }
    }
    func destination(_ ext:String)throws->URL {
        let dir = URL(fileURLWithPath:Bridge.directory).appendingPathComponent("Captures")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir.appendingPathComponent("Simulator-\(UUID().uuidString)."+ext)
    }
    func snapshot() {
        let device = selected
        queue.async {
            do {let file = try self.destination("png"); _ = try Self.execute(["io",device,"screenshot",file.path]);DispatchQueue.main.async {self.saved = file}}
            catch {DispatchQueue.main.async {self.status = "Screenshot failed."}}
        }
    }
    func record(){
        if let capture { if capture.isRunning {capture.interrupt()};return }
        guard !selected.isEmpty else {return}
        do {
            let file = try destination("mp4"), p = Process()
            p.executableURL = URL(fileURLWithPath:"/usr/bin/xcrun")
            p.arguments = ["simctl","io",selected,"recordVideo",file.path]
            p.terminationHandler = { result in DispatchQueue.main.async {
                self.recording = false;self.capture = nil
                if FileManager.default.fileExists(atPath:file.path){self.saved = file}
                else {self.status = "Recording failed."}
            }}
            try p.run();capture = p;recording = true
        } catch {status = error.localizedDescription}
    }
}
struct SimulatorView:View {
    @ObservedObject var sim:Simulator
    @LocalState private var viewer = UUID()
    var body:some View {
        VStack {
            HStack {
                if !sim.devices.isEmpty {
                    Picker("Device",selection:$sim.selected){ForEach(sim.devices.keys.sorted(),id:\.self){Text(sim.devices[$0] ?? "").tag($0)}}.labelsHidden().disabled(sim.recording).onChange(of:sim.selected){ _,_ in sim.stream() }
                }
                Spacer()
                if let file = sim.saved {Button("Reveal capture"){NSWorkspace.shared.activateFileViewerSelecting([file])}.buttonStyle(Press())}
                Glyph("arrow.clockwise","Refresh"){sim.start()}
            }
            if let image = sim.frame { Image(nsImage:image).resizable().scaledToFit() }
            else {Spacer(); Image(systemName:"iphone").font(.largeTitle).foregroundStyle(mint)}
            Text(sim.status).font(.caption).foregroundStyle(muted)
            if sim.frame == nil {Spacer()}
            if sim.frame != nil || sim.recording {
                HStack {
                    Button("Light"){sim.appearance("light")}
                    Button("Dark"){sim.appearance("dark")}
                    Button("Screenshot"){sim.snapshot()}
                    Button(sim.recording ? "Stop recording":"Record"){sim.record()}
                }.buttonStyle(Press())
            }
        }.onAppear{sim.resume(for:viewer)}.onDisappear{sim.stop(for:viewer)}
    }
}
