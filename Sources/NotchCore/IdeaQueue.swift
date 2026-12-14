import Foundation

struct IdeaQueue: Codable, Equatable {
    struct Entry:Codable,Equatable {
        let id:UUID
        var next:Date
        var attempts=0
        var conflict=false
    }
    let target:IdeaTarget
    let generation:UUID
    var pending=[Entry]()
    init(target:IdeaTarget) {self.target=target;generation=UUID()}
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
        guard SyncSettings(base:base,table:table).valid else{throw SyncFailure.paused}
        let path="/open-apis/base/v3/bases/"+base+"/tables/"+table+"/records"
        let id=idea.id.uuidString
        let fields:[String:Any]=["灵感ID":id,"灵感原文":idea.body,"收录时间":Int64(idea.created.timeIntervalSince1970*1000),"标签":idea.tags]
        func call(_ suffix:String,_ body:[String:Any],_ token:String?=nil)throws->[String:Any] {
            try request(LarkCommand(method:"POST",path:path+suffix,body:try JSONSerialization.data(withJSONObject:body),token:token))
        }
        let result=try call("/search",["keyword":id,"search_fields":["灵感ID"],"select_fields":Array(fields.keys),"limit":2])
        guard let names=result["fields"] as? [String],names.count==fields.count,Set(names)==Set(fields.keys),
              let records=result["record_id_list"] as? [String],let matrix=result["data"] as? [[Any]],
              records.count==matrix.count,records.count<=1,result["has_more"] as? Bool==false else{throw SyncFailure.conflict}
        if let row=matrix.first {
            guard row.count==names.count else{throw SyncFailure.conflict}
            let found=Dictionary(uniqueKeysWithValues:zip(names,row))
            guard found["灵感ID"] as? String==id,found["灵感原文"] as? String==idea.body,
                  let tags=found["标签"] as? [String],Set(tags)==Set(idea.tags) else{throw SyncFailure.conflict}
            return
        }
        let response=try call("",fields,id.lowercased())
        guard let ids=response["record_id_list"] as? [String],ids.count==1,ids[0].hasPrefix("rec") else{throw SyncFailure.offline}
    }
}
