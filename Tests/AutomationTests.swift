import Foundation
@main enum AutomationTests {
 static func main() async throws {
    var c=ReviewConfig()
    c.model="test"
    var bad=c
    bad.base="https://example.invalid"
    precondition((try? bad.request(facts:"x",key:""))==nil)
    let encoded=String(decoding:try JSONEncoder().encode(c),as:UTF8.self)
    precondition(!encoded.contains("apiKey") && !encoded.contains("Bearer"))
    print("P30 PASS endpoint binding and no credentials in config")
    var state=Island()
    state.draft="旧内容"
    _ = try state.capture(Date())
    let target=IdeaTarget(base:"baseTest",table:"tblIdeas")
    let done=PendingItem(title:"课程首次交付",status:.done,completedAt:Date())
    var daily=DailyBook()
    try daily.collect(done,day:"2026-12-15")
    let award=daily.groups[0]
    precondition(award.category=="课程")
    var scoped=Island()
    scoped.awardSync=IdeaQueue(target:IdeaTarget(base:"baseTest",table:"tblAwards"))
    scoped.replaceBook(daily,now:Date())
    scoped.replaceBook(daily,now:Date())
    precondition(scoped.awardSync?.pending.count==1)
    let entry=scoped.awardSync!.pending[0]
    let fields=["成果ID","成果名称","分类","完成日期"]
    var attempts=0
    try scoped.awardSync!.target.send(entry){ command in
        if command.path.hasSuffix("search") {
            return ["fields":fields,"data":[],"record_id_list":[],"has_more":false]
        }
        let body=try JSONSerialization.jsonObject(with:command.body) as! [String:String]
        precondition(Set(body.keys)==Set(fields) && body["成果名称"]==done.title)
        attempts+=1
        return ["record_id_list":["recOK"]]
    }
    try scoped.awardSync!.target.send(entry){ command in
        precondition(command.path.hasSuffix("search"))
        return ["fields":fields,"data":[[award.id.uuidString,done.title,"课程","2026-12-15"]],"record_id_list":["recOK"],"has_more":false]
    }
    let second=PendingItem(title:"合并来源",status:.done,completedAt:Date())
    try daily.collect(second,day:"2026-12-15",into:award.id)
    scoped.replaceBook(daily,now:Date())
    precondition(scoped.awardSync?.pending.count==1)
    daily.undo(done.id)
    scoped.replaceBook(daily,now:Date())
    precondition(scoped.awardSync?.pending.isEmpty==true && attempts==1)
    print("PASS award projection, deduplication, undo")
    state.ideaSync=IdeaQueue(target:target)
    state.draft="课程交付"
    let new=try state.capture(Date())
    let stored=try JSONDecoder().decode(Island.self,from:JSONEncoder().encode(state))
    precondition(stored.ideaSync?.pending.map(\.id)==[new.id])
    var queued=stored.ideaSync!
    queued.finish(new.id,error:.offline,at:Date())
    precondition(queued.pending[0].attempts==1 && queued.pending[0].next>Date())
    queued.finish(new.id,error:.conflict,at:Date())
    precondition(queued.pending[0].conflict)
    queued.finish(new.id,error:nil,at:Date())
    precondition(queued.pending.isEmpty)
    var remote=false
    var writes=0
    func request(_ command:LarkCommand)throws->[String:Any] {
        let raw=String(decoding:command.body,as:UTF8.self)
        precondition(!raw.contains("旧内容"))
        if command.path.hasSuffix("search") {
            let fields=["灵感ID","灵感原文","标签","收录时间"]
            let cells:[[Any]]=remote ? [[new.id.uuidString,new.body,new.tags,"time"]]:[]
            return ["fields":fields,"data":cells,"record_id_list":remote ? ["recFixture"]:[],"has_more":false]
        }
        remote=true
        writes+=1
        throw SyncFailure.offline
    }
    do {try target.send(new,request:request);fatalError("lost reply")} catch SyncFailure.offline {}
    try target.send(new,request:request)
    precondition(writes==1)
    state.ideaSync=nil
    state.draft="关闭期间"
    _ = try state.capture(Date())
    state.ideaSync=IdeaQueue(target:target)
    precondition(state.ideaSync?.pending.isEmpty==true)
    print("P31 PASS new only, durable, lost reply dedup, re-enable")
    let items=[PendingItem(title:"联系讲师商讨选题",context:"SECRET",status:.done,completedAt:Date()),
               PendingItem(title:"完成课程网站上线并已交付学员使用",status:.done,completedAt:Date()),
               PendingItem(title:"PRIVATE_PENDING")]
    let input=CandidateInput(items)
    precondition(!input.facts.contains("SECRET") && !input.facts.contains("PRIVATE") && !input.facts.contains(items[0].id.uuidString))
    let none=try input.decode("[]")
    precondition(none.isEmpty)
    precondition((try? input.decode(#"[{"index":3,"reason":"无效"}]"#))==nil)
    print("P32 PASS private projection, empty, index bounds")
 }
}
