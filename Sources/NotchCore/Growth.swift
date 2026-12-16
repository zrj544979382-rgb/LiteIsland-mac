import Foundation

extension DailyBook {
    mutating func place(_ id:UUID?,_ slot:Int)throws {
        var next=seats ?? Array<UUID?>(repeating:nil,count:5)
        guard next.indices.contains(slot),id==nil || groups.contains(where:{$0.id==id}) else{throw WorkspaceError.invalid("展位或成果无效")}
        if let id,let old=next.firstIndex(of:id){next.swapAt(old,slot)}
        else {next[slot]=id}
        seats=next
    }

    mutating func cover(_ id:UUID,_ index:Int,_ photo:Data?)throws {
        guard let i=groups.firstIndex(where:{$0.id==id}),(0...8).contains(index),(photo?.count ?? 0)<=100_000 else{throw WorkspaceError.invalid("请检查封面或切换较小图片")}
        groups[i].art=index
        groups[i].photo=photo
    }

    mutating func revise(_ id:UUID,day:String,tags:String)throws {
        guard let i=groups.firstIndex(where:{$0.id==id}),DayKey.valid(day),
              (groups[i].events ?? []).allSatisfy({$0.day>=day}) else{
            throw WorkspaceError.invalid("首次达成不能晚于已有里程碑")
        }
        let values=Set(tags.split(whereSeparator:{"，, ".contains($0)}).map(String.init))
        guard values.count<=20,values.allSatisfy({$0.count<=30}) else{throw WorkspaceError.invalid("最多 20 个标签，每个限 30 字")}
        groups[i].achieved=day
        groups[i].tags=values.sorted()
    }

    private func checked(_ input:String,_ day:String)throws->String {
        let name=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard (1...120).contains(name.count),DayKey.valid(day) else{throw WorkspaceError.invalid("请填写 1–120 字名称及有效日期")}
        return name
    }

    mutating func record(_ id:UUID,_ name:String,_ day:String,_ grade:Keepsake.Grade?)throws {
        guard !groups.contains(where:{$0.events?.contains(where:{$0.id==id})==true}) else{throw SyncFailure.conflict}
        let value=Keepsake(id:id,sources:[],achieved:day,grade:grade,name:try checked(name,day))
        if let existing=groups.first(where:{$0.id==id}) {
            guard existing==value else{throw WorkspaceError.invalid("成果编号已使用，请核对记录")}
            return
        }
        groups.insert(value,at:0)
    }

    mutating func advance(_ id:UUID,_ key:UUID,_ title:String,_ day:String,_ grade:Keepsake.Grade?)throws {
        guard !groups.contains(where:{$0.id==key}) else{throw SyncFailure.conflict}
        let text=try checked(title,day)
        guard let i=groups.firstIndex(where:{$0.id==id}),let start=groups[i].firstDay,day>=start else{
            throw WorkspaceError.invalid("请核对成果与首次达成日期")
        }
        for group in groups {
            if let saved=group.events?.first(where:{$0.id==key}) {
                guard group.id==id,saved.day==day,saved.title==text,saved.after==grade else{throw WorkspaceError.invalid("里程碑编号已使用")}
                return
            }
        }
        let old=groups[i].grade
        var events=groups[i].events ?? []
        if let grade {
            guard grade != old,day >= (events.last(where:{$0.after != nil})?.day ?? start) else{
                throw WorkspaceError.invalid("调级需选择新等级，且不能早于上次调级")
            }
            groups[i].grade=grade
        }
        events.append(.init(id:key,title:text,day:day,before:grade==nil ? nil:old,after:grade))
        groups[i].achieved=start
        groups[i].events=events
    }
}

extension DailyBook {
    struct Moment:Identifiable {
        let id:UUID
        let owner:UUID
        let day:String
        let label:String
    }
    var history:[Moment] {
        var rows=[Moment]()
        for g in groups {
            for e in (g.events ?? []).reversed() {
                rows.append(.init(id:e.id,owner:g.id,day:e.day,label:e.title+" · "+g.displayName))
            }
            rows.append(.init(id:g.id,owner:g.id,day:g.firstDay ?? "",label:g.displayName+" · 首次达成"))
        }
        return rows.sorted{$0.day>$1.day}
    }
}

extension DailyBook {
    mutating func command(_ fields:[String:String],today:String)throws->[[String:String]] {
        let bad=WorkspaceError.invalid("请检查操作、稳定编号、名称、日期和等级")
        let action=fields["action"]
        var filter:UUID?
        if action=="award.list" {
            guard Set(fields.keys).isSubset(of:["action","name"]) else{throw bad}
        } else {
            let add=action=="award.add"
            var keys:Set<String>=["action","id","name","day","grade"]
            if !add {keys.insert("owner")}
            guard add || action=="award.advance",Set(fields.keys).isSubset(of:keys),
                  let key=UUID(uuidString:fields["id"] ?? ""),let name=fields["name"],
                  let day=fields["day"],day<=today else{throw bad}
            let grade=fields["grade"].flatMap(Keepsake.Grade.init(rawValue:))
            guard grade != nil || fields["grade"]==nil else{throw bad}
            if add {try record(key,name,day,grade);filter=key}
            else {
                guard let owner=UUID(uuidString:fields["owner"] ?? "") else{throw bad}
                try advance(owner,key,name,day,grade)
                filter=owner
            }
        }
        return groups.compactMap{ g -> [String:String]? in
            if let filter,g.id != filter{return nil}
            if filter==nil,let name=fields["name"],name != g.displayName{return nil}
            return ["id":g.id.uuidString,"name":g.displayName,"day":g.firstDay ?? "",
                    "grade":g.grade?.rawValue ?? "","count":String(g.events?.count ?? 0)]
        }
    }
}
