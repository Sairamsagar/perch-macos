import Foundation

/// Finds what changed inside a line, so a small edit in a long line stands out.
enum LineMarks {
    /// Runs longer than this are rewrites, where matching lines up says little.
    static let longestRun = 60
    private static let reach = 6

    /// The changed characters of each line, by its place in the list. Lines without a counterpart have none.
    static func marks(_ lines: [DiffLine],limit: Int = 500) -> [Int:Range<Int>] {
        var out = [Int:Range<Int>](), index = 0
        let end = min(lines.count,limit)
        while index < end {
            guard lines[index].kind == .removed else {index += 1;continue}
            let first = index
            while index < end,lines[index].kind == .removed {index += 1}
            let middle = index
            while index < end,lines[index].kind == .added {index += 1}
            let old = first..<middle, new = middle..<index
            guard !new.isEmpty,old.count <= longestRun,new.count <= longestRun else {continue}
            func text(_ place: Int) -> [Character] { lines[place].cut ? []:Array(lines[place].text) }
            let before = old.map(text), after = new.map(text)
            var next = 0
            for (offset,line) in before.enumerated() {
                // As many lines out as in: each replaces the one in the same place.
                let candidates = before.count == after.count ? offset..<offset+1:next..<min(after.count,next+reach)
                let best = candidates.compactMap { place in change(line,after[place]).map { (place,$0) } }.max { $0.1.shared < $1.1.shared }
                guard let (place,found) = best else {continue}
                next = place+1
                if !found.old.isEmpty {out[old.lowerBound+offset] = found.old}
                if !found.new.isEmpty {out[new.lowerBound+place] = found.new}
            }
        }
        return out
    }

    /// The differing middle of two lines, widened to whole words. Nil when they have too little in common.
    static func change(_ a: [Character],_ b: [Character]) -> (old: Range<Int>,new: Range<Int>,shared: Int)? {
        guard !a.isEmpty,!b.isEmpty,a != b,max(a.count,b.count) <= Diff.longestLine else {return nil}
        func word(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
        let short = min(a.count,b.count)
        var head = 0, tail = 0
        while head < short,a[head] == b[head] {head += 1}
        if head > 0,word(a[head-1]),head < a.count && word(a[head]) || head < b.count && word(b[head]) {
            while head > 0,word(a[head-1]) {head -= 1}
        }
        while tail < short-head,a[a.count-1-tail] == b[b.count-1-tail] {tail += 1}
        if tail > 0,word(a[a.count-tail]),a.count-tail > head && word(a[a.count-tail-1]) || b.count-tail > head && word(b[b.count-tail-1]) {
            while tail > 0,word(a[a.count-tail]) {tail -= 1}
        }
        func size(_ text: some Sequence<Character>) -> Int { text.reduce(0) { $0+($1.isWhitespace ? 0:1) } }
        let shared = size(a[..<head])+size(a[(a.count-tail)...])
        guard shared > 0,shared*3 >= max(size(a),size(b)) else {return nil}
        return (head..<a.count-tail,head..<b.count-tail,shared)
    }
}
