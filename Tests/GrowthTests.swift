import Foundation
@main struct GrowthTests {
 static func main() throws {
    let id=UUID(), source=UUID()
    let raw=#"{"id":"\#(id)","sources":[{"id":"\#(source)","title":"旧作","day":"2025-12-31"}],"purpose":"原文"}"#
    let decoder=JSONDecoder(), encoder=JSONEncoder()
    let old=try decoder.decode(Keepsake.self,from:Data(raw.utf8))
    var book=DailyBook()
    let own=Keepsake(id:UUID(),sources:[],name:"独立成果")
    book.groups=[old,own]
    for _ in 1...2 {book=try decoder.decode(DailyBook.self,from:encoder.encode(book))}
    precondition(book.groups==[old,own])
    book.undo(source)
    precondition(book.groups.last==own && book.groups.first?.purpose=="原文" && book.groups.first?.sources.isEmpty==true,"撤销误删独立成果")
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let repo=try LocalRepository(directory:dir)
    var data=try repo.load()
    data.island=Island(daily:DailyBook(groups:[old]))
    try repo.save(data)
    data.island?.daily=book
    try repo.save(data)
    try repo.save(data)
    repo.close()
    let files=try FileManager.default.contentsOfDirectory(atPath:dir.path).filter{$0.hasPrefix("before-growth-")}
    precondition(files.count==1)
    let backup=try LocalRepository.read(Database(dir.appendingPathComponent(files[0]),readOnly:true))
    precondition(backup.schemaVersion==1 && backup.island?.daily?.groups==[old])
    for _ in 1...2 {
        let reopened=try LocalRepository(directory:dir)
        let current=try reopened.load()
        precondition(current.schemaVersion==2 && current.island?.daily==book)
        reopened.close()
    }
    print("P46 PASS")
    let aid=UUID(),eid=UUID()
    try book.record(aid,"轻岛","2025-01-02",.B)
    try book.record(UUID(),"轻岛","2025-01-02",.A)
    for _ in 0...1 {try book.advance(aid,eid,"开源","2026-01-01",.A)}
    try book.advance(aid,UUID(),"补录","2025-03-01",nil)
    do {try book.advance(aid,UUID()," ","2025-01-04",nil);fatalError()} catch {}
    let award=book.groups.first{$0.id==aid}!
    precondition(award.grade == .A && award.events?.count==2 && award.events?.first?.before == .B)
    print("P47 PASS")
    try book.cover(aid,8,nil)
    do {try book.cover(aid,9,nil);fatalError()} catch {}
    let recovered=try decoder.decode(DailyBook.self,from:encoder.encode(book))
    precondition(recovered.groups.first{$0.id==aid}?.art==8)
    print("P48 PASS")
    try book.place(aid,1)
    try book.place(own.id,3)
    try book.place(aid,3)
    precondition(book.seats?[1]==own.id && book.seats?[3]==aid)
    try book.place(nil,1)
    do {try book.place(aid,5);fatalError()} catch {}
    precondition(book.seats?[1]==nil && book.groups.count==4)
    print("P49 PASS")
    let timeline=book.history
    precondition(timeline.filter{$0.owner==aid}.count==3 && timeline.first?.day=="2026-01-01")
    print("P50 PASS")
    let routine=PendingItem(title:"上传B站视频",status:.done,completedAt:Date())
    let launch=PendingItem(title:"个人网站 1.0 正式上线",status:.done,completedAt:Date())
    let input=CandidateInput([routine,launch])
    precondition(input.rows.map{$0.id}==[launch.id])
    print("P51 PASS")
    let plan=try GrowthTransfer(book)
    precondition(plan.parents.count==4 && plan.children.count==2)
    var remote=GrowthTransfer.Sandbox()
    do {try remote.apply(plan,interrupt:true);fatalError()} catch {}
    try remote.apply(plan)
    try remote.apply(plan)
    precondition(remote.parents.count==4 && remote.children.count==2 && remote.children[eid]?.owner==aid)
    print("P52 PASS")
    let key=UUID().uuidString
    let fields=["action":"award.add","id":key,"name":"新作","day":"2026-01-01","grade":"B"]
    for _ in 1...2 {_ = try book.command(fields,today:"2026-01-02")}
    precondition(book.groups.count==5)
    do {_ = try book.command(fields.merging(["name":"冲突"]){_,new in new},today:"2026-01-02");fatalError()} catch {}
    let target=UUID(uuidString:key)!
    let append=["action":"award.advance","owner":key,"id":UUID().uuidString,"day":"2026-01-02","name":"正式发布","grade":"A"]
    for _ in 1...2 {_ = try book.command(append,today:"2026-01-02")}
    do {try book.revise(target,day:"2026-01-03",tags:"产品");fatalError()} catch {}
    try book.revise(target,day:"2025-12-10",tags:"产品，学习,产品")
    precondition(book.groups.first?.tags?.count==2 && book.groups.first?.events?.count==1)
    print("P53 PASS")
    var pair=old
    pair.grade = .B
    pair.sources.append(.init(id:UUID(),title:"后续",day:"2026-02-11"))
    var pairBook=DailyBook(groups:[pair])
    pairBook.undo(source)
    precondition(pairBook.groups[0].firstDay=="2025-12-31" && pairBook.groups[0].displayName=="旧作")

 }
}

extension GrowthTransfer {
    struct Sandbox {
        var parents=[UUID:Parent]()
        var children=[UUID:Child]()
        mutating func apply(_ plan:GrowthTransfer,interrupt:Bool=false)throws {
            for row in plan.parents {parents[row.id]=row}
            for row in plan.children {
                guard parents[row.owner] != nil else{throw SyncFailure.conflict}
                if let existing=children[row.event.id],existing != row {throw SyncFailure.conflict}
                children[row.event.id]=row
                if interrupt {throw SyncFailure.conflict}
            }
        }
    }
}
