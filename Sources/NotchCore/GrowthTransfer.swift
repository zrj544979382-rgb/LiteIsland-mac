import Foundation

/// Allowlisted projection. P43 snapshot permissions never opt in to this schema.
struct GrowthTransfer {
    struct Parent:Equatable,Codable {
        let id:UUID
        let name:String
        let category:String
        let grade:Keepsake.Grade?
        let first:String?
        let last:String?
        let count:Int
    }
    struct Child:Equatable {
        let owner:UUID
        let event:Keepsake.Event
    }
    let parents:[Parent]
    let children:[Child]
    init(_ book:DailyBook)throws {
        parents=book.groups.map(Self.project)
        children=book.groups.flatMap{ g in (g.events ?? []).map{Child(owner:g.id,event:$0)} }
        let keys=parents.map(\.id)+children.map{$0.event.id}
        guard Set(keys).count==keys.count,
              parents.allSatisfy({!$0.name.isEmpty && ($0.first.map(DayKey.valid) ?? true)}),
              children.allSatisfy({DayKey.valid($0.event.day)}) else{throw SyncFailure.conflict}
    }
    static func project(_ group:Keepsake)->Parent {

        let events=group.events ?? []
        return Parent(id:group.id,name:group.displayName,category:group.category,grade:group.grade,
                  first:group.firstDay,last:events.map(\.day).max(),count:events.count)
    }
}

struct GrowthPacket:Codable,Equatable {
    let parent:GrowthTransfer.Parent
    let previous:GrowthTransfer.Parent?
    let version:Int
    let archived:Bool
    let events:[Keepsake.Event]
}

extension IdeaQueue {
    mutating func stage(from old:DailyBook,to new:DailyBook,now:Date) {
        let before=Dictionary(old.groups.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        let after=Dictionary(new.groups.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        for id in Set(before.keys).union(after.keys) {
            let prior=before[id], next=after[id]
            guard let value=next ?? prior,prior != next,prior==nil || versions?[id] != nil else{continue}
            let parent=GrowthTransfer.project(value)
            let oldParent=prior.map(GrowthTransfer.project)
            if next != nil && oldParent==parent && prior?.events==next?.events {continue}
            let waiting=pending.lastIndex{$0.growth?.parent.id==id && $0.started != true}
            let staging=waiting.flatMap{pending.remove(at:$0).growth}
            let version=staging?.version ?? ((versions?[id] ?? 0)+1)
            if next==nil && version==1 {versions?[id]=nil;continue}
            let previous=version==1 ? nil:staging?.previous ?? oldParent
            let events=Array((value.events ?? []).dropFirst(next==nil ? 0:previous?.count ?? 0))
            let packet=GrowthPacket(parent:parent,previous:previous,version:version,archived:next==nil,events:events)
            versions?[id]=version
            pending.append(.init(id:UUID(),next:now.addingTimeInterval(4),growth:packet))
        }
    }
}
