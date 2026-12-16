import Foundation

enum Tone:String,Codable,CaseIterable {case warm="温暖", clear="理性", minimal="极简"}
struct Keepsake: Codable, Equatable, Identifiable {
    struct Source:Codable,Equatable,Identifiable {
        let id:UUID
        let title:String
        let day:String
    }
    let id:UUID
    var sources:[Source]
    enum Grade:String,Codable,CaseIterable {case S,A,B}
    struct Event:Codable,Equatable,Identifiable {
        let id:UUID
        let title:String
        let day:String
        let before:Grade?
        let after:Grade?
    }
    var art:Int?
    var photo:Data?
    var achieved:String?
    var grade:Grade?
    var events:[Event]?
    var tags:[String]?
    var firstDay:String? {achieved ?? sources.first?.day}
    var maintained:Bool {art != nil || photo != nil || sources.isEmpty || achieved != nil || grade != nil || events != nil || tags != nil}
    var purpose=""
    var name:String?, project:String?, link:String?
    var classification:String?
    var category:String {classification ?? Idea.classify(displayName).first ?? "随想"}
    var displayName:String {name.flatMap{$0.isEmpty ? nil:$0} ?? sources.first?.title ?? "成果"}
}
struct DailyBook:Codable,Equatable {
    struct Page:Codable,Equatable {
        let count:Int, high:Int, weekly:Int, names:String, scene:DiaryScene
        var greeting:String
    }
    var archive:[String:Page]?
    var lines:[String:String]?
    var seats:[UUID?]?
    var groups=[Keepsake]()
    var tone=Tone.warm
    var provider:ReviewConfig?
    var recognizer:ReviewConfig?
    var suggestions:[String:DaySuggestions]?
    var seen:String?
    var lastDay:String?
    var messages=[String:String]()
    func rows(_ items:[PendingItem],_ day:String,_ zone:TimeZone)->[PendingItem] {
        items.filter { item in
            guard item.status == .done, let date=item.completedAt else{return false}
            return DayKey.key(date,timeZone:zone)==day
        }.sorted{($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast)}
    }
    func parent(_ id:UUID)->Keepsake? {
        groups.first { group in group.sources.contains{$0.id==id} }
    }
    mutating func collect(_ item:PendingItem,day:String,into id:UUID?=nil)throws {
        guard item.status == .done, item.completedAt != nil, DayKey.valid(day),
              parent(item.id)==nil else{throw WorkspaceError.invalid("事项已变更或已收录")}
        let source=Keepsake.Source(id:item.id,title:item.title,day:day)
        if let id {
            guard let i=groups.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("目标已变更")}
            groups[i].sources.append(source)
        } else { groups.insert(Keepsake(id:UUID(),sources:[source]),at:0) }
    }
    mutating func undo(_ id:UUID) {
        guard let i=groups.firstIndex(where:{$0.sources.contains{$0.id==id}}) else{return}
        var g=groups[i]
        if (g.maintained || g.name != nil || !g.purpose.isEmpty || g.project != nil || g.link != nil || g.classification != nil) {
            g.name=g.displayName
            g.achieved=g.firstDay
        }
        g.sources.removeAll{$0.id==id}
        if g.sources.isEmpty && g.achieved==nil {groups.remove(at:i);seats=seats?.map{$0==g.id ? nil:$0}} else {groups[i]=g}
    }
    func count(_ day:String)->Int {
        groups.filter{$0.sources.contains(where:{$0.day==day})}.count
    }
    func local(_ n:Int)->String {
        switch tone {
        case .warm:return n==0 ? "给自己留一点空白也很好。":"这一天的努力，值得好好收下。"
        case .clear:return "完成 \(n) 项，选择产生实际价值的交付留存。"
        case .minimal:return "完成 \(n) 项"
        }
    }
    func facts(_ n:Int)->String { "风格：\(tone.rawValue)，完成任务数：\(n)" }
}
