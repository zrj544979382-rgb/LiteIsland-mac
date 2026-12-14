import Foundation
@main enum IslandTests {
 static func main() throws {
    let old = try JSONDecoder().decode(WorkspaceData.self,from:JSONEncoder().encode(WorkspaceData()))
    var s = old.island ?? Island()
    let now=Date(), zone=TimeZone.current
    precondition(!s.aiTags && s.reunion(now,zone)==nil)
    s.draft=" \n"
    do { _ = try s.capture(now); fatalError("blank") } catch {}
    s.draft=" 课程设计\n做产品 "
    let item=try s.capture(now)
    precondition(s.draft.isEmpty && item.body==" 课程设计\n做产品 " && item.tags.contains("课程"))
    precondition(s.reunion(now,zone)==nil)
    let tomorrow=now.addingTimeInterval(90000)
    precondition(s.reunion(tomorrow,zone)==item)
    var data=old
    data.island=s
    let copy=try JSONDecoder().decode(WorkspaceData.self,from:JSONEncoder().encode(data))
    precondition(copy==data && copy.notes==old.notes)
    print("P27 PASS")
    var book=DailyBook()
    let utc=TimeZone(secondsFromGMT:0)!
    let midnight=Date(timeIntervalSince1970:1767225600)
    var a=PendingItem(title:"课程交付",status:.done,completedAt:midnight.addingTimeInterval(-1))
    let b=PendingItem(title:"作品",status:.done,completedAt:midnight)
    let day=DayKey.addingDays(-1,to:midnight,timeZone:utc)
    precondition(day=="2025-12-31")
    precondition(book.rows([a,b],day,utc).map(\.id)==[a.id])
    precondition(book.groups.isEmpty && book.provider==nil)
    try book.collect(a,day:day)
    do {try book.collect(a,day:day);fatalError("duplicate")} catch {}
    try book.collect(b,day:"2026-01-01",into:book.groups[0].id)
    precondition(book.groups.count==1 && book.groups[0].sources.count==2)
    a.status = .pending
    a.completedAt=nil
    precondition(book.rows([a],day,utc).isEmpty && book.groups[0].sources.first?.title=="课程交付")
    book.undo(b.id)
    precondition(book.groups[0].sources.count==1)
    book.undo(a.id)
    precondition(book.groups.isEmpty)
    print("P28 PASS")
 }
}
