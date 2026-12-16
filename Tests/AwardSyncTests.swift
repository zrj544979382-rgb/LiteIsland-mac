import Foundation
@main enum AwardSyncTests {
    static func main()throws {
        let id=UUID(),date=Date()
        let target=IdeaTarget(base:"baseTest",table:"tblParent")
        var s=Island(awardSync:IdeaQueue(target:target))
        var b=DailyBook()
        try b.record(id,"私有历史","2025-12-31",.A)
        s.replaceBook(b,now:date)
        precondition(s.awardSync?.pending.isEmpty==true)
        s.awardSync=IdeaQueue(target:target,milestones:"tblChild")
        let fresh=UUID()
        try b.record(fresh,"首版","2025-12-31",.B)
        s.replaceBook(b,now:date)
        b.groups[1].name="私有旧条目"
        b.groups[0].purpose="私人用途"
        b.groups[0].link="私人网址"
        b.groups[0].tags=["私人标签"]
        s.replaceBook(b,now:date)
        precondition(s.awardSync?.pending.count==1)
        let first=s.awardSync!.pending[0]
        s.awardSync!.pending[0].started=true
        try b.advance(fresh,UUID(),"正式发布","2026-01-02",.A)
        s.replaceBook(b,now:date)
        b.groups[0].name="第二版"
        s.replaceBook(b,now:date)
        precondition(s.awardSync?.pending.count==2)
        s.awardSync?.finish(first.id,error:nil,at:date)
        let bytes=try JSONEncoder().encode(s.awardSync)
        precondition(!String(decoding:bytes,as:UTF8.self).contains("私"))
        let q=try JSONDecoder().decode(IdeaQueue.self,from:bytes)
        precondition(q.pending.count==1 && q.pending[0].growth?.version==2)
        b.groups.removeFirst()
        s.replaceBook(b,now:date)
        precondition(s.awardSync?.pending.last?.growth?.archived==true)
        print("PASS explicit scope, privacy, durable version, stale ACK, edit coalescing and archive")
    }
}
