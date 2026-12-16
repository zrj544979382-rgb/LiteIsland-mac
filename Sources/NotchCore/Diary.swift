import Foundation

enum DiaryScene:Int,Codable,CaseIterable {
    case sky,sunset,leaf,kitten,photo,letter
    var name:String {["晴空日记","落日归航","生命之书","云端小猫","时光相册","未来来信"][rawValue]}
    var line:String {
        ["把今天做过的事，慢慢看一遍。","让这一天，轻轻靠岸。","小小的起点，也值得好好照料。",
         "夜深了，留一点时间给自己。","有些片刻，值得多停留一会儿。","把这一页，寄给明天的自己。"][rawValue]
    }
}

enum DiaryMode:String,Codable,CaseIterable {
    case smart="智能推荐", clock="按时段", random="随机轮换", fixed="固定主题"
}

struct DiaryContext {
    let scope:String
    let completed:Int
    let cleared:Bool
    let kept:Int
}

struct DiaryPrefs:Codable,Equatable {
    var mode=DiaryMode.smart
    var fixed=DiaryScene.sky
    var allowed=Set(DiaryScene.allCases)
    var avoid=true
    private var date=""
    private var order=[String]()
    private var cache=[String:DiaryScene]()
    private var previous:DiaryScene?

    mutating func reset() {
        cache.removeAll()
        order.removeAll()
        previous=nil
    }
    func preferred(_ c:DiaryContext,hour:Int,sunday:Bool)->DiaryScene {
        if mode == .fixed {return fixed}
        if hour<5 || hour>=22 {return .kitten}
        if mode == .smart {
            if c.kept>0 {return .photo}
            if sunday {return .letter}
            if c.cleared {return .sky}
            if c.completed==0 {return .leaf}
        }
        if hour<9 {return .leaf}
        if hour<16 {return .sky}
        return hour<19 ? .sunset:.photo
    }
    mutating func pick(_ c:DiaryContext,day:String,hour:Int,sunday:Bool,change:Bool=false)->DiaryScene {
        if mode == .fixed {return fixed}
        if day != date {
            let last=order.last.flatMap{cache[$0]}
            reset()
            previous=last
            date=day
        }
        let current=cache[c.scope]
        if !change,let current,allowed.contains(current) {return current}
        var choices=DiaryScene.allCases.filter{allowed.contains($0)}
        let requested=preferred(c,hour:hour,sunday:sunday)
        let skip=change ? current:((avoid && mode != .clock) ? previous:nil)
        if choices.count>1 {choices.removeAll{$0==skip}}
        let selected:DiaryScene
        if mode == .random {selected=choices.randomElement() ?? requested}
        else if change,let current {
            selected=choices.first{$0.rawValue>current.rawValue} ?? choices.first ?? requested
        } else if choices.contains(requested) {selected=requested}
        else {
            let fallback:[DiaryScene]=hour>=22 || hour<5 ? [.letter,.sunset,.photo]:[.sky,.leaf,.sunset]
            selected=fallback.first(where:choices.contains) ?? choices.first ?? requested
        }
        order.removeAll{$0==c.scope}
        order.append(c.scope)
        if order.count>64 {cache.removeValue(forKey:order.removeFirst())}
        cache[c.scope]=selected
        return selected
    }
    static func load(_ dir:URL)throws->Self {
        let file=dir.appendingPathComponent("diary.json")
        guard FileManager.default.fileExists(atPath:file.path) else{return Self()}
        let p=try JSONDecoder().decode(Self.self,from:Data(contentsOf:file))
        guard !p.allowed.isEmpty,p.order.count<=64,Set(p.order)==Set(p.cache.keys) else {throw CocoaError(.fileReadCorruptFile)}
        return p
    }
    func save(_ dir:URL)throws {
        guard !allowed.isEmpty else{throw CocoaError(.fileWriteUnknown)}
        try JSONEncoder().encode(self).write(to:dir.appendingPathComponent("diary.json"),options:.atomic)
    }
}

enum DiaryCopy {
    static func clean(_ raw:String)->String {
        raw.replacing(#/\[[0-9]+\]/#,with:"")
            .replacingOccurrences(of:"**",with:"")
            .replacingOccurrences(of:"__",with:"")
            .replacingOccurrences(of:"`",with:"")
            .replacing(#/[ \t]+(?=[。，；、])/#,with:"")
            .split(separator:"\n").map {
                $0.trimmingCharacters(in:.whitespaces.union(CharacterSet(charactersIn:"#>-*")))
            }.filter{!$0.isEmpty}.joined(separator:"\n")
    }
}
