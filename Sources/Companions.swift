import SwiftUI
let pixels = [
"      aa       ",
"     aaaa aa   ",
"    aaaaaaa    ",
"   aaaaaaaaa   ",
"   aaaaaawka   ",
"   aaaaaakkabb ",
"a  assaawwwwbbb",
"aassssswwwww   ",
" aassswwwwww   ",
"  aasswwwww    ",
"    aaaaaa     ",
"     b  b      ",
"    bb  bb     "]
let names = ["Pip","Miso","Rocket","Mochi","Orbit","Bloom","Sunny","Pixel","Frost","Pebble","Sprout","Coral","Luna"]
let inks:[Color] = [mint,.orange,.red,.pink,.cyan,.purple,.yellow,.green,.blue,.brown,.green,.orange,.indigo]
let sprites = [pixels,
["aa       aa","aaa     aaa","aaaaa aaaaa","aaaaaaaaaaa","assaaaaassa","awkka aakkw".replacingOccurrences(of:" ",with:"a"),"aaaaawaaaaa"," aaaakaaaa ","  aaaaaaa  ","  aa   aa  "],
["     b     ","    bbb    ","   bbbbb   ","   wwwww   ","  wwwwwww  ","  wsswssw  ","  wkkwkkw  ","  wwwwwww  "," aawwwwwaa ","aa aaaaa aa","   b b b   ","     b     "],
["  aa   aa  ","  aa   aa  ","  aa   aa  "," aaaaaaaaa ","aaaaaaaaaaa","aakwaaaakwa","aakkaaaakka","assaawwaass"," aaaaaaaa  ","  ww   ww  "],
["     b     ","     w     ","  aaaaaaa  "," aaaaaaaaa "," akkkkkkka ","saawwawwaas","saakkakkaas"," aaaaaaaab ","  sssssss  ","  aa   aa  "],
["    aaa    "," aa aaa aa ","aaaaaaaaaaa"," aawwwwwaa "," aawkakw aa".replacingOccurrences(of:" ",with:"a")," aaawwWaaa ".lowercased(),"    sss    "," ss  s  ss ","  sssssss  ","     s     "],
[" b   b   b ","  b aaa b  ","   aaaaa   ","  aaaaaaa  ","baaakwkaaab","  aawwwaa  ","   aaaaa   ","  b aaa b  "," b   b   b "],
["  aa   aa  ","  aa   aa  "," aaaaaaaaa ","awwawwwawwa","awkawwwakwa","aaaaaaaaaaa"," aaaakkkaa ","  aaaaaaa  ","  aa   aa  "],
["    www    ","   wwwww   ","  aaaaaaa  "," aawwwwwaa "," awwkwkwwa "," awwbbbwwa "," awwwwwwwa ","aawwwwwwwaa","  aaaaaaa  ","  bb   bb  "],
[" aaa   aaa ","awwwaaawwwa","aaaaaaaaaaa","aaawaaawaaa","aakkaaakkaa","aaawwwwwaaa"," aawkkkwaa ","  aawwwaa  ","   aaaaa   "],
[" aaa   aaa ","  aaa aaa  ","    aaa    ","     a     ","  aaaaaaa  "," aaaaaaaaa "," aakwakw aa".replacingOccurrences(of:" ",with:"a")," aaaaaaaa  ","  aaaaaaa  ","   a   a   "],
[" a       a "," aa     aa ","a a aaaa aa","aaaaaaa aaa".replacingOccurrences(of:" ",with:"a"),"  aaaaaaa  "," aawka kwa ".replacingOccurrences(of:" ",with:"a")," aaaawaaaa "," aaaaaaaa  ","a a a a a a","  a  a  a  "],
["    aaa    ","  aaaaaaa  "," aaaaaaaaa ","aaaaaaaaaaa","awwkaaa kwwa".replacingOccurrences(of:" ",with:""),"aakkaaakkaa","aaaaaaaaaaa","aawwwwwwwaa"," aaa a aaa ","  a     a  "]]
enum Mood {case idle,working,waiting,finished}
struct Companion:View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    var index:Int
    var mood:Mood
    var animated = true
    var body:some View {
        let n = sprites.indices.contains(index) ? index:0
        TimelineView(.animation(minimumInterval:0.25,paused:reduced || !animated)){clock in
            let tick = reduced || !animated ? 2 : Int(clock.date.timeIntervalSince1970*4)
            Canvas { c,size in
                let rows = sprites[n]
                let width = rows.map(\.count).max() ?? 1
                let s = min(size.width/CGFloat(width+2),size.height/CGFloat(rows.count+2))
                var y = (size.height-CGFloat(rows.count)*s)/2
                if mood == .working && tick%3 == 0 || mood == .finished && tick%4 < 2 { y -= s }
                let x = (size.width-CGFloat(width)*s)/2
                for (i,row) in rows.enumerated() {
                    for (j,ch) in row.enumerated() where ch != " " {
                        let col:Color
                        switch ch {
                        case "b":col = amber
                        case "k":col = tick%19 == 0 && mood == .idle ? inks[n]:.black
                        case "w":col = .white
                        case "s":col = inks[n].opacity(0.6)
                        default:col = inks[n]
                        }
                        c.fill(Path(CGRect(x:x+CGFloat(j)*s,y:y+CGFloat(i)*s,width:s+0.12,height:s+0.12)),with:.color(col))
                    }
                }
                if mood == .waiting || mood == .finished {
                    c.draw(Text(mood == .waiting ? "!":"✦").font(.system(size:size.height*0.43,weight:.heavy)).foregroundColor(mood == .waiting ? amber:mint),at:CGPoint(x:size.width*0.87,y:size.height*0.24))
                }
            }
        }.accessibilityLabel(names[n])
    }
}
