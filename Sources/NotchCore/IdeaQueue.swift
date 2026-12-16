import Foundation

struct IdeaQueue: Codable, Equatable {
    struct Entry:Codable,Equatable {
        let id:UUID
        var next:Date
        var attempts=0
        var conflict=false
        struct Award:Codable,Equatable {let source:UUID,title:String,category:String,day:String}
        var award:Award?
        var growth:GrowthPacket?
        var started:Bool?
    }
    let target:IdeaTarget
    let generation:UUID
    var pending=[Entry]()
    let milestones:String?
    var versions:[UUID:Int]?
    init(target:IdeaTarget,milestones:String?=nil) {
        self.target=target;generation=UUID();self.milestones=milestones
        versions=milestones==nil ? nil:[:]
    }
    mutating func finish(_ id:UUID,error:SyncFailure?,at now:Date) {
        guard let i=pending.firstIndex(where:{$0.id==id}) else{return}
        guard let error else {pending.remove(at:i);return}
        if case .conflict=error {pending[i].conflict=true;return}
        pending[i].attempts=min(8,pending[i].attempts+1)
        pending[i].next=now.addingTimeInterval(min(3600,15*pow(2,Double(pending[i].attempts))))
    }
}

struct IdeaTarget:Codable,Equatable {
    let base:String
    let table:String
    static let allowed=["课程","产品","技术","学习","生活","随想"]
    static func tags(_ text:String)->[String] {
        let pieces=text.components(separatedBy:CharacterSet(charactersIn:"，,、 #\n。"))
        return Array(allowed.filter{pieces.contains($0)}.prefix(3))
    }
    func send(_ idea:Idea,request:Outbox.Request)throws {
        let fields:[String:Any]=["灵感ID":idea.id.uuidString,"灵感原文":idea.body,"收录时间":Int64(idea.created.timeIntervalSince1970*1000),"标签":idea.tags]
        try send(idea.id,key:"灵感ID",fields:fields,request:request) { found in
            guard let tags=found["标签"] as? [String] else{return false}
            return found["灵感原文"] as? String==idea.body && Set(tags)==Set(idea.tags)
        }
    }
    func send(_ entry:IdeaQueue.Entry,request:Outbox.Request)throws {
        guard let award=entry.award else{throw SyncFailure.conflict}
        let fields=["成果ID":entry.id.uuidString,"成果名称":award.title,"分类":award.category,"完成日期":award.day]
        try send(entry.id,key:"成果ID",fields:fields,request:request){found in
            fields.allSatisfy{found[$0.key] as? String==$0.value}
        }
    }
    private func send(_ uuid:UUID,key:String,fields:[String:Any],request:Outbox.Request,matches:([String:Any])->Bool)throws {
        guard SyncSettings(base:base,table:table).valid else{throw SyncFailure.paused}
        let path="/open-apis/base/v3/bases/"+base+"/tables/"+table+"/records"
        let id=uuid.uuidString
        func call(_ suffix:String,_ body:[String:Any],_ token:String?=nil)throws->[String:Any] {
            try request(LarkCommand(method:"POST",path:path+suffix,body:try JSONSerialization.data(withJSONObject:body),token:token))
        }
        let result=try call("/search",["keyword":id,"search_fields":[key],"select_fields":Array(fields.keys),"limit":2])
        guard let names=result["fields"] as? [String],names.count==fields.count,Set(names)==Set(fields.keys),
              let records=result["record_id_list"] as? [String],let matrix=result["data"] as? [[Any]],
              records.count==matrix.count,records.count<=1,result["has_more"] as? Bool==false else{throw SyncFailure.conflict}
        if let row=matrix.first {
            guard row.count==names.count else{throw SyncFailure.conflict}
            let found=Dictionary(uniqueKeysWithValues:zip(names,row))
            guard found[key] as? String==id,matches(found) else{throw SyncFailure.conflict}
            return
        }
        let response=try call("",fields,id.lowercased())
        guard let ids=response["record_id_list"] as? [String],ids.count==1,ids[0].hasPrefix("rec") else{throw SyncFailure.offline}
    }
}
