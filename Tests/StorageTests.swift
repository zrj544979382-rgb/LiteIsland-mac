import Foundation
func expectFailure(_ block:() throws -> Void) {
    do {try block(); fatalError("unexpected success")} catch {}
}
@main struct StorageTests {
    static func main() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        do {
            let r=try LocalRepository(directory:root.appendingPathComponent("manual-order"))
            var w=try r.load()
            w.selectedRange = .inbox
            let now=Date(),zone=TimeZone.current
            w.items=(0..<501).map {PendingItem(title:"item \($0)",dueDay:nil,createdAt:Date(timeIntervalSince1970:Double($0)))}
            try r.save(w)
            let db=try Database(r.fileURL)
            let old=try db.run("SELECT * FROM tasks ORDER BY pos")
            let events=try db.run("SELECT * FROM events ORDER BY seq")
            let id=w.items.last!.id
            let gesture=w.startMove(id,now:now,zone:zone)!
            let result=w.move(gesture,to:w.items[0].id,after:false,now:now,zone:zone)
            precondition(result == .moved)
            try db.run("CREATE TRIGGER reject_order AFTER INSERT ON workspace BEGIN SELECT RAISE(ABORT,'stop'); END")
            expectFailure{try r.save(w)}
            let unchanged=try r.load()
            precondition(unchanged.manualOrder==nil)
            try db.run("DROP TRIGGER reject_order")
            try r.save(w)
            var huge=w
            huge.manualOrder=["dated1":Array(repeating:id,count:450000)]
            expectFailure{try r.save(huge)}
            let tasks=try db.run("SELECT * FROM tasks ORDER BY pos")
            let history=try db.run("SELECT * FROM events ORDER BY seq")
            precondition(tasks==old && events==history)
            r.close()
            let cold=try LocalRepository(directory:r.directory)
            let restored=try cold.load()
            precondition(restored==w && restored.filtered(.inbox,now:now,timeZone:zone).first?.id==id)
            cold.close()
            print("PASS P24 T07/T09 501 rollback, limit, reload and immutable tasks/events")
        }
        for count in 499...501 {
            let folder=root.appendingPathComponent("\(count)")
            let r=try LocalRepository(directory:folder)
            var w=WorkspaceData()
            w.items=(0..<count).map{PendingItem(title:"测试'\($0)",dueDay:nil)}
            w.selectedItemID=w.items.last!.id
            let bytes=try JSONEncoder().encode(w)
            try bytes.write(to:r.legacyURL)
            let actual=try r.load(), backup=try Data(contentsOf:folder.appendingPathComponent("legacy.backup"))
            precondition(actual==w && backup==bytes)
            let db=try Database(r.fileURL)
            try db.run("CREATE TRIGGER fail BEFORE INSERT ON events BEGIN SELECT RAISE(ABORT,'fail'); END")
            var changed=w
            changed.items[0].title="不同"
            expectFailure{try r.save(changed)}
            let same=try r.load()
            precondition(same==w)
            try db.run("DROP TRIGGER fail")
            try r.save(changed)
            let rows=try db.run("SELECT kind,count(*) FROM events GROUP BY kind ORDER BY kind")
            precondition(rows==[["baseline","\(count)"],["edited","1"]])
            r.close()
            let next=try LocalRepository(directory:folder)
            let persisted=try next.load()
            precondition(persisted==changed)
            try db.run("PRAGMA user_version=99")
            expectFailure{_ = try next.load()}
            try Data("broken".utf8).write(to:r.fileURL)
            expectFailure{_ = try next.load()}
            try FileManager.default.removeItem(at:r.fileURL)
            expectFailure{_ = try next.load()}
            print("PASS",count,"migration equality, backup, rollback, retry, reopen, future/corrupt/missing refused")
        }
    }
}
