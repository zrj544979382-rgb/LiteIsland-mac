import Foundation
@main struct SettingsTests {
    static func main()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let repo=try LocalRepository(directory:root)
        _ = try repo.load()
        let db=try Database(repo.fileURL)
        var s=try SyncSettings.load(db)
        precondition(!s.includeExisting && !s.valid && SyncSettings.detect([])==nil)
        s.base="ExampleBase01"; s.table="tblDemo01"
        var task=PendingItem(title:"样例",context:"不可外发",dueDay:nil)
        task.priority = .high
        precondition(s.valid && s.fields(task).count==5 && !s.fields(task).values.contains("不可外发"))
        s.priority=s.title
        precondition(!s.valid)
        s.priority=""
        precondition(s.valid && s.fields(task).count==4)
        s.table="tbl/demo"
        precondition(!s.valid && (try? s.save(db))==nil)
        s.table="tblDemo02";s.includeExisting=true
        try s.save(db)
        let ro=try Database(repo.fileURL,readOnly:true)
        let persisted=try SyncSettings.load(ro)
        precondition(persisted==s && (try? s.save(ro))==nil)
        s.base="ExampleBase03"
        try s.save(db)
        let next=try SyncSettings.load(db)
        precondition(next==s)
        print("PASS settings default, missing CLI, field projection, duplicate, invalid IDs, privacy, read-only and changed target")
    }
}
