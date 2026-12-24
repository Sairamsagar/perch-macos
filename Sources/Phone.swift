import CoreImage.CIFilterBuiltins
import CryptoKit
import Network
import SwiftUI

/// Answers agents from a phone. The page is served on this Mac only, and Tailscale's
/// `serve` carries it to the user's own devices. Nothing goes through a Quindeo server.
struct PhoneFile: Codable {
    struct Device: Codable, Identifiable {
        var id = UUID().uuidString
        var name: String
        /// SHA-256 of the cookie, so this file can't be used to sign in.
        var key: String
        var added = Date()
        var seen = Date()
        var push: WebPush.Target?
    }
    var enabled = false
    var port = 0
    /// Every local port Quindeo asked Tailscale to serve and hasn't seen taken back.
    var routes: [Int]?
    var devices = [Device]()
    /// Signs alerts, so a phone's alert service knows they come from this Mac.
    var signing = P256.Signing.PrivateKey().rawRepresentation
    var alertFinished = false
    /// Stays quiet while the user is at this Mac.
    var quiet = true

    static var file: URL { URL(fileURLWithPath:Bridge.directory+"/Phone.json") }
    static func load() -> PhoneFile {
        (try? Data(contentsOf:file)).flatMap { try? JSONDecoder().decode(PhoneFile.self,from:$0) } ?? PhoneFile()
    }
    func save() {
        guard let bytes = try? JSONEncoder().encode(self) else {return}
        try? FileManager.default.createDirectory(atPath:Bridge.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try? bytes.write(to:Self.file,options:.atomic)
        try? FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:Self.file.path)
    }
}

/// The user's own Tailscale app or CLI.
enum Tailnet {
    #if QUINDEO_TEST
    static var program: String?
    #else
    static let program: String? = nil
    #endif
    /// Not 443, which the user may already serve something on.
    static let port = 8443
    struct Me: Equatable { let host: String;let login: String }
    struct Failure: Error, Equatable { let message: String;var link: URL? }

    static var path: String? {
        ([program].compactMap { $0 }+(program == nil ? ["/usr/local/bin/tailscale","/opt/homebrew/bin/tailscale","/Applications/Tailscale.app/Contents/MacOS/Tailscale"]:[]))
            .first(where:FileManager.default.isExecutableFile)
    }
    private static func run(_ arguments: [String],seconds: Double = 10) -> Command.Output? {
        // Without this the app's own program opens its window.
        path.flatMap { Command.run($0,arguments,environment:["TAILSCALE_BE_CLI":"1"],errors:true,seconds:seconds,limit:4_000_000) }
    }
    private static func json(_ arguments: [String]) -> JSON? { run(arguments).flatMap(json) }
    private static func json(_ result: Command.Output) -> JSON? {
        guard result.status == 0 else {return nil}
        // A warning about versions can come first.
        guard let start = result.output.firstIndex(of:UInt8(ascii:"{")) else {return nil}
        return (try? JSONSerialization.jsonObject(with:result.output[start...])) as? JSON
    }
    static func me() -> Result<Me,Failure> {
        guard path != nil else {return .failure(Failure(message:"Install Tailscale on this Mac and your phone, and sign in to both with the same account.",link:URL(string:"https://tailscale.com/download")))}
        guard let status = json(["status","--json"]) else {return .failure(Failure(message:"Tailscale gave no answer. Open it and check that it is running."))}
        guard status.str("BackendState") == "Running" else {return .failure(Failure(message:"Open Tailscale on this Mac, sign in and connect."))}
        let mine = status.obj("Self"), host = mine.str("DNSName").trimmingCharacters(in:CharacterSet(charactersIn:".")).lowercased()
        guard host.range(of:#"^[a-z0-9-]+(\.[a-z0-9-]+)+$"#,options:.regularExpression) != nil else {return .failure(Failure(message:"Turn on MagicDNS in Tailscale first.",link:URL(string:"https://login.tailscale.com/admin/dns")))}
        let login = (mine["UserID"] as? NSNumber).map { status.obj("User").obj($0.stringValue).str("LoginName") } ?? ""
        guard login.contains("@") else {return .failure(Failure(message:"This Mac must be signed in to Tailscale as you, not with a tag."))}
        return .success(Me(host:host,login:login.lowercased()))
    }
    /// One at a time, so turning off always comes after the turning on it follows.
    static let queue = DispatchQueue(label:"quindeo.tailscale",qos:.userInitiated)
    private static func ours(_ config: JSON,_ locals: [Int]) -> Bool? {
        let sites = config.obj("Web").filter { $0.key.hasSuffix(":\(port)") }
        guard !sites.isEmpty else {return nil}
        return sites.values.allSatisfy { value in
            let handlers = (value as? JSON)?.obj("Handlers") ?? [:], target = handlers.obj("/").str("Proxy")
            return handlers.count == 1 && locals.contains { $0 > 0 && target == "http://127.0.0.1:\($0)" }
        }
    }
    /// `before` holds the ports of pages an earlier run may have left behind.
    static func serve(_ local: Int,before: [Int] = []) -> Failure? {
        guard let status = run(["serve","status","--json"]),status.status == 0 else {return Failure(message:"Tailscale gave no answer. Open it and check that it is running.")}
        if let config = json(status) {
            if ours(config,[local]+before) == false {return Failure(message:"Tailscale already serves something else on port \(port). Turn that off first.")}
            if config.obj("AllowFunnel").contains(where:{ $0.key.hasSuffix(":\(port)") && $0.value as? Bool == true }) {
                return Failure(message:"Tailscale Funnel makes port \(port) public. Turn Funnel off for it first.")
            }
        }
        let result = run(["serve","--bg","--https=\(port)","http://127.0.0.1:\(local)"],seconds:25)
        if let result,result.status == 0,!result.truncated {return nil}
        let said = result.map { String(decoding:$0.output,as:UTF8.self) } ?? ""
        // Tailscale answers with a page when HTTPS or Serve is still off for the account.
        let link = said.split(whereSeparator:\.isWhitespace).first { $0.hasPrefix("https://login.tailscale.com/") }.flatMap { URL(string:String($0)) }
        if link != nil {return Failure(message:"Tailscale asks you to turn on Serve and HTTPS for your account once. Then turn this on again.",link:link)}
        let last = said.components(separatedBy:"\n").last { !$0.trimmingCharacters(in:.whitespaces).isEmpty } ?? ""
        return Failure(message:last.isEmpty ? "Tailscale did not start serving the page.":String(last.prefix(220)))
    }
    /// Takes back only a page that leads to one of these ports. True once none does.
    static func stop(_ locals: [Int],seconds: Double = 10) -> Bool {
        guard let status = run(["serve","status","--json"],seconds:seconds),status.status == 0 else {return false}
        guard let config = json(status),ours(config,locals) == true else {return true}
        return run(["serve","--https=\(port)","off"],seconds:seconds)?.status == 0
    }
}

/// Alerts through the phone's own browser service, encrypted so only that phone can read them.
enum WebPush {
    struct Target: Codable, Equatable { var endpoint: String;var key: String;var auth: String }
    #if QUINDEO_TEST
    static var deliver: (URLRequest,@escaping (Int)->Void)->Void = send
    #else
    static let deliver: (URLRequest,@escaping (Int)->Void)->Void = send
    #endif
    private static func send(_ request: URLRequest,_ done: @escaping (Int)->Void) {
        URLSession(configuration:.ephemeral).dataTask(with:request) { _,response,_ in done((response as? HTTPURLResponse)?.statusCode ?? 0) }.resume()
    }
    /// Only the services browsers use, so a page can't make this Mac call other addresses.
    static func trusted(_ endpoint: String) -> URL? {
        guard endpoint.count < 1500,let url = URL(string:endpoint),url.scheme == "https",url.user == nil,url.port == nil,let host = url.host?.lowercased() else {return nil}
        let whole = ["fcm.googleapis.com","updates.push.services.mozilla.com"], ends = [".push.apple.com",".notify.windows.com",".push.services.mozilla.com"]
        return whole.contains(host) || ends.contains(where:host.hasSuffix) ? url:nil
    }
    static func encrypt(_ text: Data,for target: Target,key: P256.KeyAgreement.PrivateKey = .init(),salt: Data = Phone.random(16)) throws -> Data {
        guard let theirs = Data(web64:target.key),let auth = Data(web64:target.auth),auth.count == 16 else {throw CocoaError(.coderInvalidValue)}
        let mine = key.publicKey.x963Representation
        let shared = try key.sharedSecretFromKeyAgreement(with:P256.KeyAgreement.PublicKey(x963Representation:theirs))
        let secret = shared.hkdfDerivedSymmetricKey(using:SHA256.self,salt:auth,sharedInfo:Data("WebPush: info\0".utf8)+theirs+mine,outputByteCount:32)
        func derive(_ name: String,_ count: Int) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial:secret,salt:salt,info:Data("Content-Encoding: \(name)\0".utf8),outputByteCount:count)
        }
        let nonce = try AES.GCM.Nonce(data:derive("nonce",12).withUnsafeBytes { Data($0) })
        let box = try AES.GCM.seal(text+Data([2]),using:derive("aes128gcm",16),nonce:nonce)
        return salt+Data([0,0,16,0,65])+mine+box.ciphertext+box.tag
    }
    static func request(_ message: JSON,to target: Target,signing: Data) -> URLRequest? {
        guard let url = trusted(target.endpoint),let host = url.host,let key = try? P256.Signing.PrivateKey(rawRepresentation:signing),
              let text = try? JSONSerialization.data(withJSONObject:message),text.count < 3000,let body = try? encrypt(text,for:target) else {return nil}
        let head = Data(#"{"typ":"JWT","alg":"ES256"}"#.utf8).web64
        let claims: JSON = ["aud":"https://"+host,"exp":Int(Date().timeIntervalSince1970)+12*3600,"sub":"https://github.com/Sairamsagar/quindeo"]
        guard let claim = try? JSONSerialization.data(withJSONObject:claims,options:.withoutEscapingSlashes),
              let signature = try? key.signature(for:Data((head+"."+claim.web64).utf8)) else {return nil}
        var request = URLRequest(url:url,timeoutInterval:20)
        request.httpMethod = "POST";request.httpBody = body
        request.setValue("vapid t=\(head).\(claim.web64).\(signature.rawRepresentation.web64), k=\(key.publicKey.x963Representation.web64)",forHTTPHeaderField:"Authorization")
        for (name,value) in ["Content-Encoding":"aes128gcm","Content-Type":"application/octet-stream","TTL":"3600","Urgency":"high"] {request.setValue(value,forHTTPHeaderField:name)}
        return request
    }
}

extension Data {
    var web64: String { base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"") }
    init?(web64 text: String) {
        let plain = text.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        self.init(base64Encoded:plain+String(repeating:"=",count:(4-plain.count%4)%4))
    }
}

/// A small HTTP server that only programs on this Mac can reach. One answer per connection.
final class PhoneServer {
    struct Call { var method = "";var path = "";var headers = [String:String]();var body = Data() }
    struct Answer {
        var status = 200;var type = "application/json";var body = Data();var headers = [String:String]()
        static func json(_ value: JSON,_ status: Int = 200) -> Answer { Answer(status:status,body:(try? JSONSerialization.data(withJSONObject:value)) ?? Data()) }
        static func error(_ status: Int,_ text: String) -> Answer { json(["error":text],status) }
    }
    static let largest = 64*1024, busiest = 24
    private let queue = DispatchQueue(label:"quindeo.phone")
    private var listener: NWListener?
    private var open = [ObjectIdentifier:NWConnection]()
    /// Runs on the main thread.
    var answer: (Call)->Answer = { _ in .error(404,"Not found") }

    func start(_ port: Int,ready: @escaping (Int?)->Void) {
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:NWEndpoint.Port(rawValue:UInt16(clamping:port)) ?? .any)
        guard let listener = try? NWListener(using:options) else {ready(nil);return}
        self.listener = listener
        var told = false
        listener.stateUpdateHandler = { [weak listener] state in
            guard !told else {return}
            switch state {
            case .ready: told = true;let port = listener?.port.map { Int($0.rawValue) };DispatchQueue.main.async {ready(port)}
            case .failed,.waiting: told = true;listener?.cancel();DispatchQueue.main.async {ready(nil)}
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue:queue)
    }
    func stop() {
        listener?.cancel();listener = nil
        queue.async { [self] in for connection in open.values {connection.cancel()};open = [:] }
    }
    private func accept(_ connection: NWConnection) {
        guard open.count < Self.busiest else {connection.cancel();return}
        let id = ObjectIdentifier(connection)
        open[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {case .cancelled: self?.open[id] = nil;case .failed: connection.cancel();default: break}
        }
        connection.start(queue:queue)
        queue.asyncAfter(deadline:.now()+20) { [weak connection] in connection?.cancel() }
        read(connection,Data())
    }
    private func read(_ connection: NWConnection,_ before: Data) {
        connection.receive(minimumIncompleteLength:1,maximumLength:16384) { [weak self] data,_,ended,error in
            guard let self,error == nil else {connection.cancel();return}
            let all = before+(data ?? Data())
            switch Self.parse(all) {
            case .call(let call):
                DispatchQueue.main.async {let result = self.answer(call);self.queue.async {self.write(connection,result,head:call.method == "HEAD")}}
            case .bad(let status): self.write(connection,.error(status,"Bad request"),head:false)
            case .more: if ended {connection.cancel()} else {self.read(connection,all)}
            }
        }
    }
    enum Parsed { case more, bad(Int), call(Call) }
    static func parse(_ data: Data) -> Parsed {
        guard let end = data.range(of:Data("\r\n\r\n".utf8)) else {return data.count > 16384 ? .bad(431):.more}
        guard let text = String(data:data[..<end.lowerBound],encoding:.utf8) else {return .bad(400)}
        let lines = text.components(separatedBy:"\r\n"), first = lines[0].components(separatedBy:" ")
        guard first.count == 3,first[2].hasPrefix("HTTP/1."),["GET","HEAD","POST"].contains(first[0]),first[1].hasPrefix("/") else {return .bad(400)}
        var call = Call(method:first[0],path:first[1])
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of:":") else {return .bad(400)}
            let name = line[..<colon].lowercased(), value = line[line.index(after:colon)...].trimmingCharacters(in:.whitespaces)
            // Two different identities in one request is an attack, not a mistake.
            guard call.headers.updateValue(value,forKey:name) == nil || !["content-length","cookie","origin","tailscale-user-login","transfer-encoding"].contains(name) else {return .bad(400)}
        }
        guard call.headers["transfer-encoding"] == nil else {return .bad(411)}
        let length = call.headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard length >= 0 else {return .bad(400)}
        guard length <= largest else {return .bad(413)}
        let body = data[end.upperBound...]
        guard body.count >= length else {return .more}
        call.body = Data(body.prefix(length))
        return .call(call)
    }
    private func write(_ connection: NWConnection,_ answer: Answer,head: Bool) {
        let words = [200:"OK",204:"No Content",400:"Bad Request",401:"Unauthorized",403:"Forbidden",404:"Not Found",409:"Conflict",411:"Length Required",413:"Too Large",429:"Too Many Requests",431:"Too Large"]
        var text = "HTTP/1.1 \(answer.status) \(words[answer.status] ?? "Error")\r\nContent-Type: \(answer.type)\r\nContent-Length: \(answer.body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n"
        text += "X-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nCross-Origin-Resource-Policy: same-origin\r\n"
        text += "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n"
        for (name,value) in answer.headers {text += "\(name): \(value)\r\n"}
        connection.send(content:Data((text+"\r\n").utf8)+(head ? Data():answer.body),contentContext:.finalMessage,isComplete:true,completion:.contentProcessed { _ in connection.cancel() })
    }
}

@Observable final class Phone {
    enum State: Equatable { case off, starting, on(String), problem(String,URL?) }
    private(set) var state = State.off
    private(set) var file = PhoneFile.load()
    /// Shown as a QR code. Works once, for five minutes.
    private(set) var code = ""
    @ObservationIgnored private var expires = Date.distantPast
    @ObservationIgnored private var wrong = 0
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var me: Tailnet.Me?
    @ObservationIgnored private var server: PhoneServer?
    @ObservationIgnored weak var store: Store?
    @ObservationIgnored private var waiting = [UUID]()
    @ObservationIgnored private var retry: Timer?
    #if QUINDEO_TEST
    @ObservationIgnored var idle: ()->TimeInterval = { 0 }
    #else
    @ObservationIgnored let idle: ()->TimeInterval = { CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:CGEventType(rawValue:~0)!) }
    #endif
    static let away: TimeInterval = 60, longest = 60_000, most = 8, pairing: TimeInterval = 90*86400

    static func random(_ count: Int) -> Data { SymmetricKey(size:SymmetricKeySize(bitCount:count*8)).withUnsafeBytes { Data($0) } }
    static func hash(_ text: String) -> String { SHA256.hash(data:Data(text.utf8)).map { String(format:"%02x",$0) }.joined() }
    var origin: String { me.map { "https://\($0.host):\(Tailnet.port)" } ?? "" }
    /// The part after # never leaves the phone's browser on its own.
    var link: String { origin+"/#"+code }

    #if QUINDEO_PREVIEW
    func show(_ on: Bool) {
        me = on ? Tailnet.Me(host:"mac.tail1234.ts.net",login:""):nil;code = on ? "8PNQEH6D":""
        state = on ? .on(origin):.off
        file = PhoneFile();file.enabled = on
        if on {file.devices = [.init(name:"iPhone",key:"",seen:Date(timeIntervalSinceNow:-240),push:.init(endpoint:"",key:"",auth:""))]}
    }
    #endif

    // MARK: On and off

    func resume(_ store: Store) {
        self.store = store
        // An earlier run may have ended before it could take its page back.
        if file.enabled {start()} else if file.routes != nil {takeBack()}
    }
    func turn(on: Bool) {
        file.enabled = on;file.save()
        if on {start()} else {shut();takeBack()}
    }
    private func takeBack() {
        guard let ports = file.routes else {return}
        Tailnet.queue.async {
            guard Tailnet.stop(ports) else {return}
            DispatchQueue.main.async { [weak self] in
                guard let self,self.server == nil,self.file.routes == ports else {return}
                self.file.routes = nil;self.file.save()
            }
        }
    }
    func start() {
        guard state != .starting,server == nil else {return}
        guard !PhonePage.files.isEmpty else {state = .problem("The phone page is missing from this copy of Quindeo. Install Quindeo again.",nil);takeBack();return}
        state = .starting;attempt += 1
        let attempt = attempt
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let found = Tailnet.me()
            DispatchQueue.main.async {
                guard let self,self.file.enabled,self.attempt == attempt else {return}
                switch found {
                case .failure(let failure):
                    self.state = .problem(failure.message,failure.link)
                    self.takeBack()
                case .success(let me): self.listen(me,self.file.port)
                }
            }
        }
    }
    private func listen(_ me: Tailnet.Me,_ port: Int) {
        let server = PhoneServer()
        server.answer = { [weak self] in self?.answer($0) ?? .error(503,"Quindeo is closing") }
        self.server = server
        server.start(port) { [weak self] found in
            guard let self,self.server === server else {return}
            guard let found else {
                self.server = nil
                // Something else took the port since last time. If a page still led there, it may have seen a phone's key.
                if port != 0,self.file.routes?.contains(port) == true,!self.file.devices.isEmpty {
                    self.file.devices = [];self.file.save()
                    self.store?.card("Pair your phone again","Quindeo closed unexpectedly and another program took the phone page’s port. Quindeo removed your paired phones to be safe.",expand:false)
                }
                if port != 0 {self.listen(me,0)} else {self.state = .problem("Quindeo could not open a port on this Mac.",nil)}
                return
            }
            self.me = me
            let before = (self.file.routes ?? []).filter { $0 != found }
            self.file.port = found;self.file.routes = before+[found];self.file.save()
            Tailnet.queue.async {
                // The old port may belong to another program by now, so its page goes first.
                if !before.isEmpty {_ = Tailnet.stop(before)}
                let failure = Tailnet.serve(found,before:before)
                DispatchQueue.main.async {
                    guard self.server === server else {return}
                    if let failure {self.shut();self.state = .problem(failure.message,failure.link);self.takeBack();return}
                    // Serving replaced whatever was there before.
                    self.file.routes = [found];self.file.save()
                    self.state = .on(self.origin)
                    if self.file.devices.isEmpty {self.newCode()}
                }
            }
        }
    }
    private func shut() {
        attempt += 1
        server?.stop();server = nil;me = nil;code = "";state = .off
        waiting = [];retry?.invalidate();retry = nil
    }
    /// Takes the page away with the app, so the address never leads to another program.
    func quit() {
        let ports = file.routes
        shut()
        guard let ports else {return}
        let done = DispatchSemaphore(value:0)
        // Waits for a change that is still on its way. The next start takes back what is left after that.
        var gone = false
        Tailnet.queue.async {gone = Tailnet.stop(ports,seconds:2);done.signal()}
        // Read only after the signal, so the two never touch it at once.
        if done.wait(timeout:.now()+5) == .success,gone {file.routes = nil;file.save()}
    }
    func newCode() {
        // No letters or digits that look alike.
        let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        code = String((0..<8).map { _ in letters.randomElement()! });expires = Date(timeIntervalSinceNow:300);wrong = 0
        DispatchQueue.main.asyncAfter(deadline:.now()+300) { [weak self] in if let self,self.expires <= .now {self.code = ""} }
    }
    func hideCode() {code = ""}
    func forget(_ device: PhoneFile.Device) {file.devices.removeAll { $0.id == device.id };file.save()}
    func set(finished: Bool? = nil,quiet: Bool? = nil) {
        if let finished {file.alertFinished = finished}
        if let quiet {file.quiet = quiet}
        file.save()
    }

    // MARK: The page

    func answer(_ call: PhoneServer.Call) -> PhoneServer.Answer {
        let path = call.path.components(separatedBy:"?")[0]
        if call.method != "POST",let page = PhonePage.files[path] {return .init(type:page.type,body:Data(page.text.utf8))}
        if call.method != "POST",path == "/icon.png" {return .init(type:"image/png",body:PhonePage.icon)}
        guard path.hasPrefix("/api/") else {return .error(404,"Not found")}
        // Tailscale adds the name of whoever opens the page and removes one a visitor sends.
        // It is missing for the public internet and for shared or tagged devices.
        guard let me,let login = call.headers["tailscale-user-login"]?.lowercased(),login == me.login else {return .error(403,"Open this page on a device signed in to your own Tailscale account.")}
        if call.method == "POST" {
            guard call.headers["origin"]?.lowercased() == origin,call.headers["content-type"]?.hasPrefix("application/json") == true else {return .error(403,"This request did not come from the Quindeo page.")}
        }
        let body = call.method == "POST" ? ((try? JSONSerialization.jsonObject(with:call.body)) as? JSON) ?? [:]:[:]
        if call.method == "POST",path == "/api/pair" {return pair(body)}
        guard let index = device(call) else {return .error(401,"Pair this phone first.")}
        if Date().timeIntervalSince(file.devices[index].seen) > 300 {file.devices[index].seen = .now;file.save()}
        switch (call.method,path) {
        case ("GET","/api/state"):
            let state = current(index), bytes = (try? JSONSerialization.data(withJSONObject:state,options:.sortedKeys)) ?? Data()
            let mark = String(Self.hash(String(decoding:bytes,as:UTF8.self)).prefix(16))
            if call.path.hasSuffix("?v="+mark) {return .init(status:204)}
            return .init(body:bytes,headers:["X-Version":mark])
        case ("POST","/api/answer"): return decide(body)
        case ("POST","/api/reply"): return reply(body)
        case ("POST","/api/alerts"): return alerts(index,body)
        case ("POST","/api/unpair"):
            file.devices.remove(at:index);file.save()
            return .init(body:Data("{}".utf8),headers:["Set-Cookie":Self.cookie("",0)])
        default: return .error(404,"Not found")
        }
    }
    static func cookie(_ value: String,_ age: Int) -> String { "__Host-quindeo=\(value); Path=/; Max-Age=\(age); Secure; HttpOnly; SameSite=Strict" }
    private func device(_ call: PhoneServer.Call) -> Int? {
        let cookies = (call.headers["cookie"] ?? "").components(separatedBy:";").map { $0.trimmingCharacters(in:.whitespaces) }
        guard let value = cookies.first(where:{ $0.hasPrefix("__Host-quindeo=") })?.dropFirst("__Host-quindeo=".count),value.count > 30 else {return nil}
        let key = Self.hash(String(value))
        return file.devices.firstIndex { $0.key == key && Date().timeIntervalSince($0.added) < Self.pairing }
    }
    private func pair(_ body: JSON) -> PhoneServer.Answer {
        guard !code.isEmpty,expires > .now else {return .error(403,"Show a new code in Quindeo’s settings on your Mac.")}
        guard body.str("code").uppercased().filter({ $0.isLetter || $0.isNumber }) == code else {
            wrong += 1
            if wrong >= 5 {code = ""}
            return .error(403,code.isEmpty ? "Too many wrong codes. Show a new one on your Mac.":"That code is not right.")
        }
        code = ""
        let key = Self.random(32).web64, name = String(body.str("name").filter { $0.isLetter || $0.isNumber || $0 == " " }.prefix(24))
        file.devices.append(.init(name:name.isEmpty ? "Phone":name,key:Self.hash(key)))
        if file.devices.count > Self.most {file.devices.removeFirst()}
        file.save()
        store?.card("Phone paired","\(name.isEmpty ? "A phone":name) can now answer your agents. If this wasn’t you, remove it in Settings.")
        return .init(body:Data("{}".utf8),headers:["Set-Cookie":Self.cookie(key,Int(Self.pairing))])
    }

    /// Too long to read in full means it can't be allowed from the phone.
    static func whole(_ request: Request) -> Bool {
        request.details.count+request.edits.reduce(0) { $0+$1.lines.reduce(0) { $0+$1.text.count } } <= longest && request.edits.allSatisfy { $0.note.isEmpty && !$0.cut }
    }
    private func current(_ index: Int) -> JSON {
        guard let store else {return [:]}
        let requests: [JSON] = store.requests.map { request in
            let whole = Self.whole(request)
            var row: JSON = ["id":request.id.uuidString,"agent":request.agent.rawValue,"folder":request.folder,"name":request.name,"canNote":request.canNote,
                             "details":String(request.details.prefix(Self.longest)),"whole":whole,"allow":request.agent == .grok ? "Proceed":"Allow once"]
            row["questions"] = request.questions.map { ["id":$0.id,"text":$0.text,"options":$0.options] as JSON }
            row["edits"] = whole ? request.edits.map { file in
                ["path":file.path,"added":file.added,"removed":file.removed,"lines":file.lines.map { line in
                    [line.kind == .added ? "+":line.kind == .removed ? "-":line.kind == .gap ? "~":" ",line.text] }] as JSON }:[JSON]()
            return row
        }
        let sessions: [JSON] = store.sessions.filter { $0.parent.isEmpty }.prefix(20).map { session in
            let waits = store.requests.contains { $0.sessionID == session.id }
            return ["id":session.id,"agent":session.agent.rawValue,"project":session.project,"host":session.host.map { Machine(host:$0).title } ?? "",
                    "title":String(session.summary.prefix(300)),"last":String(session.last.suffix(6000)),"status":waits ? "Needs you":session.status.rawValue,
                    "time":Int(session.time.timeIntervalSince1970),"reply":store.canAnswer(session),"queued":store.local.queue.filter { $0.session.id == session.id }.count]
        }
        let signing = (try? P256.Signing.PrivateKey(rawRepresentation:file.signing))?.publicKey.x963Representation.web64 ?? ""
        return ["requests":requests,"sessions":sessions,"alerts":file.devices[index].push != nil,"key":signing]
    }
    private func decide(_ body: JSON) -> PhoneServer.Answer {
        guard let store,let request = store.requests.first(where:{ $0.id.uuidString == body.str("id") }) else {return .error(409,"This was already answered.")}
        guard let yes = body["yes"] as? Bool else {return .error(400,"Bad request")}
        var values = [String:String]()
        if yes {
            guard Self.whole(request) else {return .error(403,"This is too long for the phone. Read it on your Mac.")}
            let given = body.obj("values")
            for question in request.questions {
                let text = String(given.str(question.id).prefix(4000))
                guard !text.isEmpty else {return .error(400,"Answer every question first.")}
                values[question.id] = text
            }
        } else if request.canNote,!body.str("note").isEmpty {values["__denial"] = String(body.str("note").prefix(4000))}
        request.decide(yes,values);store.remove(request.id)
        return .json([:])
    }
    private func reply(_ body: JSON) -> PhoneServer.Answer {
        let text = body.str("text").trimmingCharacters(in:.whitespacesAndNewlines)
        guard let store,let session = store.sessions.first(where:{ $0.id == body.str("session") }) else {return .error(409,"This session is gone.")}
        guard !text.isEmpty,text.count <= 20_000 else {return .error(400,"Write a message first.")}
        guard let queued = store.answer(session,text) else {return .error(409,"This session can’t take a reply right now.")}
        return .json(["queued":queued])
    }
    private func alerts(_ index: Int,_ body: JSON) -> PhoneServer.Answer {
        if body["endpoint"] == nil {file.devices[index].push = nil;file.save();return .json([:])}
        let target = WebPush.Target(endpoint:body.str("endpoint"),key:body.str("key"),auth:body.str("auth"))
        guard WebPush.trusted(target.endpoint) != nil,Data(web64:target.key)?.count == 65,Data(web64:target.auth)?.count == 16 else {return .error(400,"This browser’s alerts aren’t supported.")}
        file.devices[index].push = target;file.save()
        push("Alerts are on","Quindeo tells this phone when an agent needs you.",tag:"quindeo",only:file.devices[index].id)
        return .json([:])
    }

    // MARK: Alerts

    private var alerting: Bool { server != nil && file.devices.contains { $0.push != nil } }
    /// At the Mac the request is already on screen, so the phone waits until the user has left.
    func asked(_ request: Request) {
        guard alerting else {return}
        waiting.append(request.id);check()
    }
    private func check() {
        retry?.invalidate();retry = nil
        waiting.removeAll { id in store?.requests.contains { $0.id == id } != true }
        guard alerting,!waiting.isEmpty else {return}
        if !file.quiet || idle() >= Self.away {
            for request in store?.requests ?? [] where waiting.contains(request.id) {
                let project = Session(agent:request.agent,folder:request.folder).project
                // The command itself stays off the lock screen.
                push(project+" needs you",request.agent.rawValue+(request.questions.isEmpty ? " asks for permission.":" has a question."),tag:request.id.uuidString)
            }
            waiting = [];return
        }
        let timer = Timer(timeInterval:max(2,Self.away-idle()+1),repeats:false) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer,forMode:.common);retry = timer
    }
    func finished(_ session: Session) {
        guard alerting,file.alertFinished,!file.quiet || idle() >= Self.away else {return}
        push(session.project+" · "+(session.limited == true ? "Stopped at a plan limit":session.phase.rawValue),session.agent.rawValue+(session.phase == .failed ? " stopped with an error.":" is done."),tag:session.id)
    }
    private func push(_ title: String,_ text: String,tag: String,only: String? = nil) {
        for device in file.devices where only == nil || only == device.id {
            guard let target = device.push,let request = WebPush.request(["title":String(title.prefix(120)),"body":text,"tag":tag],to:target,signing:file.signing) else {continue}
            WebPush.deliver(request) { [weak self] status in
                // The phone turned alerts off or removed the page.
                guard status == 404 || status == 410 else {return}
                DispatchQueue.main.async {
                    guard let self,let index = self.file.devices.firstIndex(where:{ $0.id == device.id && $0.push == target }) else {return}
                    self.file.devices[index].push = nil;self.file.save()
                }
            }
        }
    }
}

extension Store {
    func canAnswer(_ session: Session) -> Bool {
        session.agent.canReply && session.resumable && reachable(session.agent,session.host) && !quitting
    }
    /// Sends a message without changing what the Mac shows. True when it waits for the current turn.
    func answer(_ session: Session,_ text: String) -> Bool? {
        guard canAnswer(session) else {return nil}
        if session.phase == .working || session.status == .working || runs.values.contains(where:{ $0.session.id == session.id }) {
            local.queue.append(Turn(session:session,text:text,image:nil))
            local.save();scheduleQueueCheck()
            return true
        }
        return launch(session.agent,session.folder,text,nil,session,foreground:false) == nil ? nil:false
    }
}

/// The section in Settings.
struct PhoneSettings: View {
    let store: Store
    private var phone: Phone { store.phone }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                VStack(alignment:.leading,spacing:2) {
                    Text("Phone").font(.headline)
                    Text("Allow, deny and reply from your phone, over your own Tailscale network").font(.caption).foregroundStyle(muted)
                }
                Spacer(minLength:4)
                Toggle("Phone",isOn:Binding(get:{phone.file.enabled},set:phone.turn)).labelsHidden()
            }
            switch phone.state {
            case .off: EmptyView()
            case .starting: Text("Starting…").font(.caption).foregroundStyle(muted)
            case .problem(let message,let link):
                Text(message).font(.caption).foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:8) {
                    if let link {Button("Open Tailscale’s page") {NSWorkspace.shared.open(link)}.buttonStyle(Press())}
                    Button("Try again",action:phone.start).buttonStyle(Press())
                }
            case .on(let address): running(address)
            }
            if !phone.file.enabled {
                Text("Tailscale’s Personal plan is free for personal, non-commercial use. Turning on HTTPS there puts this Mac’s Tailscale name in a public list of certificates.")
                    .font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    @ViewBuilder private func running(_ address: String) -> some View {
        ForEach(phone.file.devices) { device in
            HStack(spacing:8) {
                Image(systemName:"iphone").foregroundStyle(mint).frame(width:18)
                VStack(alignment:.leading,spacing:2) {
                    Text(device.name).fontWeight(.medium)
                    Text("Used "+device.seen.formatted(.relative(presentation:.named))+(device.push == nil ? " · Alerts off":" · Alerts on")).font(.caption).foregroundStyle(muted)
                }
                Spacer(minLength:4)
                Glyph("xmark","Remove this phone") {phone.forget(device)}
            }
        }
        if phone.code.isEmpty {
            Button(phone.file.devices.isEmpty ? "Show the pairing code":"Pair another phone",action:phone.newCode).buttonStyle(Press())
        } else {
            HStack(alignment:.top,spacing:12) {
                if let image = Self.square(phone.link) {
                    Image(nsImage:image).interpolation(.none).resizable().frame(width:132,height:132).padding(8).background(.white,in:RoundedRectangle(cornerRadius:10)).accessibilityLabel("Pairing code")
                }
                VStack(alignment:.leading,spacing:6) {
                    Text("Scan this with your phone").bold()
                    Text("Or open").font(.caption).foregroundStyle(muted)
                    Text(address).font(.system(size:11,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                    Text("and type").font(.caption).foregroundStyle(muted)
                    Text(phone.code.prefix(4)+" "+phone.code.suffix(4)).font(.system(size:17,weight:.semibold,design:.monospaced)).textSelection(.enabled)
                    Text("Works once, for 5 minutes.").font(.caption).foregroundStyle(muted)
                }
            }
        }
        HStack {Text("Stay quiet while I use this Mac");Spacer();Toggle("Stay quiet while I use this Mac",isOn:Binding(get:{phone.file.quiet},set:{phone.set(quiet:$0)})).labelsHidden()}
        HStack {Text("Also alert when a session finishes");Spacer();Toggle("Also alert when a session finishes",isOn:Binding(get:{phone.file.alertFinished},set:{phone.set(finished:$0)})).labelsHidden()}
        Text("Your Mac must be awake. A paired phone can allow what your agents ask, so remove one you lose.").font(.caption).foregroundStyle(muted).fixedSize(horizontal:false,vertical:true)
    }
    static func square(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8);filter.correctionLevel = "M"
        guard let output = filter.outputImage,let image = CIContext().createCGImage(output,from:output.extent) else {return nil}
        return NSImage(cgImage:image,size:output.extent.size)
    }
}
