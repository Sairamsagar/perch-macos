import SwiftUI

/// Which side a paragraph starts on, from its first letter that has a direction.
enum TextSide {
    struct Run: Equatable {
        let text: String
        let rightToLeft: Bool
    }
    /// Nil for text without letters, such as numbers and signs.
    static func rightToLeft(_ text: some StringProtocol) -> Bool? {
        var isolated = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            // An isolated part doesn't decide for the text around it.
            case 0x2066...0x2068: isolated += 1;continue
            case 0x2069: isolated = max(0,isolated-1);continue
            case _ where isolated > 0: continue
            case 0x200E: return false
            case 0x200F,0x061C: return true
            default: break
            }
            switch scalar.properties.generalCategory {
            case .uppercaseLetter,.lowercaseLetter,.titlecaseLetter,.modifierLetter,.otherLetter: return written(scalar.value)
            default: continue
            }
        }
        return nil
    }
    /// Hebrew, Arabic, Syriac, Thaana, NKo and the other scripts written from the right.
    private static func written(_ code: UInt32) -> Bool {
        switch code {
        case 0x0590...0x08FF,0xFB1D...0xFDFF,0xFE70...0xFEFF,0x10800...0x10FFF,0x1E800...0x1EFFF: true
        default: false
        }
    }
    /// Neighbouring lines that start on the same side stay one text, so they can be selected together.
    static func runs(_ text: String) -> [Run] {
        var out = [Run](), lines = [Substring](), side: Bool?
        for line in text.split(separator:"\n",omittingEmptySubsequences:false) {
            if let next = rightToLeft(line) {
                if let side,side != next {out.append(Run(text:lines.joined(separator:"\n"),rightToLeft:side));lines = []}
                side = next
            }
            lines.append(line)
        }
        return out+[Run(text:lines.joined(separator:"\n"),rightToLeft:side ?? false)]
    }
}

extension View {
    /// Lays a paragraph out from the right when it is written that way.
    @ViewBuilder func side(_ rightToLeft: Bool) -> some View {
        if rightToLeft {multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading).environment(\.layoutDirection,.rightToLeft)} else {self}
    }
}

/// Text whose lines each start on their own side.
struct SidedText: View {
    let text: String
    var markdown = false
    @ViewBuilder private func piece(_ run: TextSide.Run) -> some View {
        if markdown {Text(RichText.inline(run.text)).side(run.rightToLeft)} else {Text(verbatim:run.text).side(run.rightToLeft)}
    }
    var body: some View {
        let runs = TextSide.runs(text)
        if runs.count == 1 {piece(runs[0])} else {
            VStack(alignment:.leading,spacing:3) {ForEach(runs.indices,id:\.self) {piece(runs[$0])}}
        }
    }
}
