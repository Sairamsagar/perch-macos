import AVFoundation
import SwiftUI

/// Text without the marks and stray spaces that get in the way when it is pasted or read aloud.
enum CleanText {
    /// Commands and code from a reply, in order.
    static func blocks(_ text: String) -> [String] {
        var out = [String](), current: [Substring]?, fence = ""
        for line in text.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline) {
            let trimmed = line.drop { $0 == " " || $0 == "\t" }
            if let lines = current {
                if trimmed.hasPrefix(fence),trimmed.drop(while:{ $0 == fence.first }).allSatisfy(\.isWhitespace) {out.append(tidy(lines.joined(separator:"\n")));current = nil} else {current = lines+[line]}
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix { $0 == trimmed.first });current = []
            }
        }
        return out.filter { !$0.isEmpty }
    }
    /// Removes spaces at line ends, a shared indent, a prompt sign and empty lines around the text.
    static func tidy(_ text: String) -> String {
        var lines = text.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline).map { line -> String in
            var line = String(line).replacingOccurrences(of:"\u{a0}",with:" ")
            while line.last?.isWhitespace == true {line.removeLast()}
            return line
        }
        while lines.first?.isEmpty == true {lines.removeFirst()}
        while lines.last?.isEmpty == true {lines.removeLast()}
        let full = lines.filter { !$0.isEmpty }
        let indent = full.map { $0.prefix { $0 == " " || $0 == "\t" } }.min { $0.count < $1.count } ?? ""
        if !indent.isEmpty,full.allSatisfy({ $0.hasPrefix(indent) }) {lines = lines.map { String($0.dropFirst($0.isEmpty ? 0:indent.count)) }}
        // "$ npm test" is how documents show a command, not part of it.
        if !full.isEmpty,full.allSatisfy({ $0.drop { $0 == " " }.hasPrefix("$ ") }) {lines = lines.map { $0.isEmpty ? $0:String($0.drop { $0 == " " }.dropFirst(2)) }}
        return lines.joined(separator:"\n")
    }
    /// Words only. Code is named instead of being read out letter by letter.
    static func spoken(_ text: String) -> String {
        var out = [String](), fence: String?
        for line in text.split(omittingEmptySubsequences:false,whereSeparator:\.isNewline) {
            var line = line.trimmingCharacters(in:.whitespaces)
            if let open = fence {if line.hasPrefix(open) {fence = nil};continue}
            if line.hasPrefix("```") || line.hasPrefix("~~~") {fence = String(line.prefix(3));out.append("There is some code here.");continue}
            if line.range(of:"^[|:\\- ]+$",options:.regularExpression) != nil {continue}
            for (pattern,with) in [("!?\\[([^\\]]*)\\]\\([^)]*\\)","$1"),("https?://([^/\\s]+)\\S*","a link to $1"),("^#{1,6} +",""),("^> ?",""),("^[-*+] +",""),("(\\*\\*|__|`)",""),("\\s*\\|\\s*",", ")] {
                line = line.replacingOccurrences(of:pattern,with:with,options:.regularExpression)
            }
            line = line.trimmingCharacters(in:CharacterSet(charactersIn:", "))
            if line.isEmpty {continue}
            out.append(".!?:;".contains(line.last!) ? line:line+".")
        }
        return out.joined(separator:"\n")
    }
}

/// Reads with the voice chosen in System Settings. Nothing leaves the Mac.
@Observable final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var reading = ""
    @ObservationIgnored private lazy var voice: AVSpeechSynthesizer = {let voice = AVSpeechSynthesizer();voice.delegate = self;return voice}()
    func toggle(_ id: String,_ text: String) {
        if reading == id {return stop()}
        stop()
        let words = CleanText.spoken(text)
        guard !words.isEmpty else {return}
        reading = id
        let utterance = AVSpeechUtterance(string:words)
        utterance.prefersAssistiveTechnologySettings = true
        voice.speak(utterance)
    }
    func stop() {
        guard !reading.isEmpty else {return}
        reading = ""
        voice.stopSpeaking(at:.immediate)
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { if !synthesizer.isSpeaking {self.reading = ""} }
    }
}

struct CopyMenu: View {
    let store: Store
    let session: Session
    var body: some View {
        let blocks = CleanText.blocks(session.last)
        Menu {
            Button("Copy reply") {store.copy(CleanText.tidy(session.last))}
            Button("Copy reply as plain words") {store.copy(CleanText.spoken(session.last))}
            if !blocks.isEmpty {
                Divider()
                if blocks.count > 1 {Button("Copy all code") {store.copy(blocks.joined(separator:"\n\n"))}}
                ForEach(blocks.prefix(8).indices,id:\.self) { index in
                    Button("Copy “"+(blocks[index].split(whereSeparator:\.isNewline).first.map { String($0.prefix(44)) } ?? "")+"”") {store.copy(blocks[index])}
                }
            }
        } label:{Image(systemName:"doc.on.doc").frame(width:28,height:28).contentShape(Rectangle())}
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().tint(muted).help("Copy latest reply").accessibilityLabel("Copy latest reply")
        Glyph(store.speaker.reading == session.id ? "stop.fill":"speaker.wave.2",store.speaker.reading == session.id ? "Stop reading":"Read the latest reply aloud") {store.speaker.toggle(session.id,session.last)}
    }
}
