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
    var purpose=""
}
struct DailyBook:Codable,Equatable {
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
        for i in groups.indices { groups[i].sources.removeAll{$0.id==id} }
        groups.removeAll{$0.sources.isEmpty}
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
