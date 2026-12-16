import Foundation

extension GrowthPacket {
    typealias Row=[String:Any]
    private func parentFields(_ p:GrowthTransfer.Parent,_ v:Int,_ archived:Bool)->Row {
        var row:Row=["成果ID":p.id.uuidString,"成果名称":p.name,"成长次数":p.count,
                     "同步版本":v,"归档状态":[archived ? "归档":"正常"],"分类":[p.category]]
        if let day=p.first {row["首次达成"]=day;row["达成年份"]=Int(day.prefix(4))}
        if let last=p.last {row["最近成长"]=last}
        if let grade=p.grade {row["当前等级"]=[grade.rawValue]}
        return row
    }
    private func eventFields(_ event:Keepsake.Event,_ owner:String,_ archived:Bool)->Row {
        var row:Row=["里程碑ID":event.id.uuidString,"里程碑名称":event.title,
                     "所属成果":[["id":owner]],"发生日期":event.day,"发生年份":Int(event.day.prefix(4))!,
                     "变化类型":[event.after==nil ? "进展":"进展并调级"],
                     "同步版本":archived ? 2:1,"归档状态":[archived ? "归档":"正常"]]
        if let grade=event.before {row["原等级"]=[grade.rawValue]}
        if let grade=event.after {row["新等级"]=[grade.rawValue]}
        return row
    }

    func deliver(_ target:IdeaTarget,child:String,request:Outbox.Request)throws {
        guard child != target.table,[child,target.table].allSatisfy({SyncSettings(base:target.base,table:$0).valid}),
              IdeaTarget.allowed.contains(parent.category),parent.first.map(DayKey.valid)==true,
              events.allSatisfy({DayKey.valid($0.day)}) else{throw SyncFailure.conflict}
        let prior=previous.map{parentFields($0,version-1,false)}
        let owner=try upsert(target,"成果ID",parent.id,parentFields(parent,version,archived),prior,request)
        for e in events {
            let old=archived ? eventFields(e,owner,false):nil
            _=try upsert(.init(base:target.base,table:child),"里程碑ID",e.id,eventFields(e,owner,archived),old,request)
        }
    }

    private func upsert(_ target:IdeaTarget,_ key:String,_ id:UUID,_ desired:Row,_ prior:Row?,_ request:Outbox.Request)throws->String {
        let path="/open-apis/base/v3/bases/"+target.base+"/tables/"+target.table+"/records"
        let columns=Set(desired.keys).union(key=="成果ID" ? ["当前等级","最近成长"]:["原等级","新等级"])
        func call(_ method:String,_ suffix:String,_ body:Row,_ token:String?=nil)throws->Row {
            try request(.init(method:method,path:path+suffix,body:try JSONSerialization.data(withJSONObject:body),token:token))
        }
        func find()throws->(String,Row)? {
            let data=try call("POST","/search",["keyword":id.uuidString,"search_fields":[key],"select_fields":columns.sorted(),"limit":2])
            guard data["has_more"] as? Bool==false,let names=data["fields"] as? [String],
                  names.count==columns.count,Set(names)==columns,let ids=data["record_id_list"] as? [String],
                  let rows=data["data"] as? [[Any]],rows.count==ids.count,ids.count<=1 else{throw SyncFailure.conflict}
            guard let record=ids.first,let values=rows.first else{return nil}
            guard record.hasPrefix("rec"),record.allSatisfy({$0.isLetter || $0.isNumber}),values.count==names.count else{throw SyncFailure.conflict}
            var row=Dictionary(uniqueKeysWithValues:zip(names,values)).filter{!($0.value is NSNull)}
            for name in ["首次达成","最近成长","发生日期"] {
                if let date=row[name] as? String {row[name]=String(date.prefix(10))}
            }
            guard row[key] as? String==id.uuidString else{throw SyncFailure.conflict}
            return (record,row)
        }
        if let (record,row)=try find() {
            if NSDictionary(dictionary:desired).isEqual(to:row){return record}
            guard let prior,NSDictionary(dictionary:prior).isEqual(to:row) else{throw SyncFailure.conflict}
            _=try call("PATCH","/"+record,desired)
        } else {
            guard prior==nil else{throw SyncFailure.offline}
            _=try call("POST","",desired,id.uuidString.lowercased())
        }
        // Feishu search can lag a successful write. Re-read only, never repeat the mutation here.
        for delay in [0.7,1.5,3.0] {
            Thread.sleep(forTimeInterval:delay)
            if let (saved,row)=try find(),NSDictionary(dictionary:desired).isEqual(to:row){return saved}
        }
        throw SyncFailure.offline
    }
}
