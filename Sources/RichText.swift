import SwiftUI

/// An agent's text with its headings, lists and code laid out.
struct RichText: View {
    enum Block: Equatable {
        case text(String), heading(String,Int), item(String,String,Int), code(String), quote(String), rule
    }
    let blocks: [Block]
    var size: CGFloat = 12.5
    /// What can be done with each part. Nil shows the text alone.
    var tools: BlockTools?
    init(_ text: String,size: CGFloat = 12.5,tools: BlockTools? = nil) {blocks = Self.read(text);self.size = size;self.tools = tools}
    /// The text a comment on this part would quote.
    static func source(_ block: Block) -> String? {
        switch block {
        case .text(let text),.heading(let text,_),.item(_,let text,_),.code(let text),.quote(let text): text.isEmpty ? nil:text
        case .rule: nil
        }
    }
    static func rightToLeft(_ block: Block) -> Bool {
        if case .code = block {return false}
        return source(block).flatMap(TextSide.rightToLeft) == true
    }

    static func read(_ text: String) -> [Block] {
        var out = [Block](), prose = [String](), code: [String]?, fence = ""
        func flush() {
            let joined = prose.joined(separator:"\n").trimmingCharacters(in:.newlines)
            if !joined.isEmpty {out.append(.text(joined))}
            prose = []
        }
        for line in text.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n") {
            let bare = line.trimmingCharacters(in:.whitespaces)
            if let lines = code {
                if bare.hasPrefix(fence) && bare.allSatisfy({ $0 == fence.first }) {out.append(.code(lines.joined(separator:"\n")));code = nil} else {code = lines+[line]}
                continue
            }
            if let mark = ["```","~~~"].first(where:bare.hasPrefix) {
                flush();code = []
                fence = String(bare.prefix { $0 == mark.first })
                continue
            }
            let hashes = bare.prefix { $0 == "#" }.count
            if (1...6).contains(hashes),bare.dropFirst(hashes).hasPrefix(" ") {flush();out.append(.heading(bare.dropFirst(hashes+1).trimmingCharacters(in:.whitespaces),hashes));continue}
            if bare.count >= 3,["-","*","_"].contains(where:{ mark in bare.allSatisfy { String($0) == mark } }) {flush();out.append(.rule);continue}
            let depth = min(4,line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0+($1 == "\t" ? 4:1) }/2)
            if let mark = ["- ","* ","+ "].first(where:bare.hasPrefix) {flush();out.append(.item("•",String(bare.dropFirst(mark.count)),depth));continue}
            let digits = bare.prefix { $0.isNumber && $0.isASCII }
            if !digits.isEmpty,digits.count < 4,bare.dropFirst(digits.count).hasPrefix(". ") {flush();out.append(.item(digits+".",String(bare.dropFirst(digits.count+2)),depth));continue}
            if bare.hasPrefix("> ") {flush();out.append(.quote(String(bare.dropFirst(2))));continue}
            if bare.isEmpty {flush()} else {prose.append(line)}
        }
        if let code {out.append(.code(code.joined(separator:"\n")))}
        flush()
        return out
    }
    /// Bold, italics and code within a line. Links stay as text, so nothing an agent writes can open by a click.
    static func inline(_ text: String) -> AttributedString {
        var made = (try? AttributedString(markdown:text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace,failurePolicy:.returnPartiallyParsedIfPossible))) ?? AttributedString(text)
        // From the end, so what is added doesn't move the parts still to come.
        for (range,link) in made.runs.compactMap({ run in run.link.map { (run.range,$0) } }).reversed() {
            made[range].link = nil
            if String(made[range].characters) != link.absoluteString {made.insert(AttributedString(" ("+link.absoluteString+")"),at:range.upperBound)}
        }
        return made
    }
    var body: some View {
        LazyVStack(alignment:.leading,spacing:8) {
            ForEach(blocks.indices,id:\.self) { index in
                let block = blocks[index]
                if let tools,let source = Self.source(block) {
                    BlockRow(tools:tools,source:source,rightToLeft:Self.rightToLeft(block)) {piece(block,first:index == 0)}
                } else {piece(block,first:index == 0)}
            }
        }.font(.system(size:size)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            .environment(\.openURL,OpenURLAction { _ in .discarded })
    }
    @ViewBuilder private func piece(_ block: Block,first: Bool) -> some View {
        let turned = Self.rightToLeft(block)
        switch block {
        case .text(let text): SidedText(text:text,markdown:true).lineSpacing(3)
        case .heading(let text,let level): Text(Self.inline(text)).font(.system(size:level < 2 ? size+4:level < 3 ? size+2:size+0.5,weight:.bold)).padding(.top,first ? 0:4).side(turned)
        case .item(let mark,let text,let depth):
            HStack(alignment:.firstTextBaseline,spacing:7) {
                Text(mark).foregroundStyle(mint).monospacedDigit().frame(minWidth:12,alignment:.trailing)
                Text(Self.inline(text)).lineSpacing(3)
            }.padding(.leading,CGFloat(depth)*14).padding(.top,-3).side(turned)
        case .code(let text):
            ScrollView(.horizontal,showsIndicators:false) {
                Text(verbatim:text).font(.system(size:size-1.5,design:.monospaced)).fixedSize(horizontal:true,vertical:false).padding(10)
            }.frame(maxWidth:.infinity,alignment:.leading).background(canvas,in:RoundedRectangle(cornerRadius:9)).overlay(RoundedRectangle(cornerRadius:9).strokeBorder(hairline))
                .environment(\.layoutDirection,.leftToRight)
        case .quote(let text): Text(Self.inline(text)).foregroundStyle(muted).padding(.leading,10).overlay(alignment:.leading) {Rectangle().fill(hairline).frame(width:2)}.side(turned)
        case .rule: Rectangle().fill(hairline).frame(height:1)
        }
    }
}
