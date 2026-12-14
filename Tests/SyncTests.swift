import Foundation
#if !AUTO_SYNC
@main struct SyncTests {
    static func main()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let repo=try LocalRepository(directory:root)
        var w=try repo.load()
        let db=try Database(repo.fileURL)
        let t=Date().timeIntervalSince1970
        var settings=SyncSettings(base:"BaseDemo",table:"tblDemo")
        try settings.save(db)
        var calls=0, remote:[[String:String]]=[]
        func request(_ command:LarkCommand)throws->[String:Any] {
            calls += 1
            let body=try JSONSerialization.jsonObject(with:command.body) as! [String:Any]
            if command.path.hasSuffix("/search"){
                precondition(command.path.hasPrefix("/open-apis/base/v3/bases/"))
                precondition(body["search_fields"] as? [String]==["任务ID"] && body["keyword"] is String)
                let keys=(body["select_fields"] as! [String]).sorted()
                let matrix=remote.map{row in keys.map{row[$0] ?? ""}}
                return ["fields":keys,"record_id_list":remote.map{_ in "recDemo"},"data":matrix,"has_more":false]
            }
            precondition(command.method==(remote.isEmpty ? "POST":"PATCH"))
            remote=[body as! [String:String]]
            if calls==2 {throw SyncFailure.offline}
            return ["record_id_list":["recDemo"]]
        }
        func tick(_ seconds:Double)throws{try Outbox.drain(db,now:t+seconds,request:request)}
        w.items=[PendingItem(title:"历史",dueDay:nil)]
        try repo.save(w)
        try tick(1)
        precondition(calls==0)
        try Outbox.enable(db,settings)
        w.items[0].title="仍然排除"
        w.items.append(PendingItem(title:"新增",context:"本机内容",dueDay:nil))
        try repo.save(w)
        w.selectedRange = .inbox
        let pendingBefore=try db.run("SELECT * FROM outbox ORDER BY id")
        let drag=w.startMove(w.items[1].id,now:Date(),zone:.current)!
        let moved=w.move(drag,to:w.items[0].id,after:false,now:Date(),zone:.current)
        precondition(moved == .moved)
        try repo.save(w)
        let pendingAfter=try db.run("SELECT * FROM outbox ORDER BY id")
        precondition(pendingBefore.count==1 && pendingBefore==pendingAfter && calls==0)
        print("PASS P24 existing outbox unchanged")
        w.items[1].title="合并"
        try repo.save(w)
        try tick(2)
        precondition(calls==0)
        try tick(7)
        precondition(calls==2 && remote.first?["标题"]=="合并" && !remote[0].values.contains("本机内容"))
        try tick(8)
        precondition(calls==2)
        let restart=try Database(repo.fileURL)
        try Outbox.drain(restart,now:t+700,request:request)
        let synced=try Outbox.status(restart)
        precondition(calls==3 && synced.pending==0)
        try db.run("CREATE TRIGGER stop BEFORE UPDATE ON outbox BEGIN SELECT RAISE(ABORT,'stop'); END")
        w.items[1].title="修改"
        precondition((try? repo.save(w))==nil)
        let back=try repo.load()
        precondition(back.items[1].title=="合并")
        try db.run("DROP TRIGGER stop")
        try repo.save(w)
        try tick(710)
        precondition(calls==5 && remote[0]["标题"]=="修改")
        remote[0]["标题"]="远端变更"
        w.items[1].title="本机变化"
        try repo.save(w)
        try tick(720)
        let conflict=try Outbox.status(db)
        precondition(conflict.conflicts==1 && calls==6)
        try Outbox.disable(db)
        try tick(800)
        precondition(calls==6)
        settings.includeExisting=true
        try settings.save(db)
        try Outbox.enable(db,settings)
        let first=try Outbox.status(db)
        precondition(first.pending==2)
        try Outbox.drain(db,now:t+900){command in
            precondition(command.path.hasSuffix("/search"))
            return ["has_more":false,"fields":["标题"],"record_id_list":["recInvalid"],"data":[]]
        }
        let invalid=try Outbox.status(db)
        precondition(invalid.conflicts==2)
        try Outbox.disable(db)
        print("PASS malformed response fails closed")
        print("PASS off, new-only, coalescing, lost reply, backoff, restart, rollback, update, conflict, pause, existing")
        let file=root.appendingPathComponent("fixture")
        let cmd=LarkCommand(method:"POST",path:"/demo",body:Data("{}".utf8),token:nil)
        try Data("#!/bin/sh\ncat >/dev/null\necho '{\"code\":0,\"data\":{\"items\":[]}}'\n".utf8).write(to:file)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
        let result=try LarkTransport.call(cmd,executable:file.path,timeout:2)
        precondition(result["items"] != nil)
        try Data("#!/bin/sh\nexec /bin/sleep 5\n".utf8).write(to:file)
        let start=Date()
        let failed=try? LarkTransport.call(cmd,executable:file.path,timeout:0.15)
        precondition(failed==nil && Date().timeIntervalSince(start)<2)
        print("PASS isolated process JSON stdin and timeout")
    }
}
#else
@main struct AutoSync {
    @MainActor static func main()async throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let file=root.appendingPathComponent("fixture")
        let model=WorkspaceModel(directory:root,cliPath:{file.path})
        let shell="""
        #!/bin/sh
        set -eu
        cat > "$0.last"
        echo "$2" >> "$0.log"
        case "$3" in
        */search) echo '{"ok":true,"data":{"has_more":false,"fields":["任务ID","标题","优先级","状态","日期"],"record_id_list":[],"data":[]}}' ;;
        */records) echo '{"ok":true,"data":{"record_id_list":["recDemo"]}}' ;;
        *) exit 5;;
        esac
        """
        try Data(shell.utf8).write(to:file)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:file.path)
        try model.saveSync(SyncSettings(base:"ExampleA",table:"tblExample"))
        let log=file.appendingPathExtension("log")
        model.switchSync(true)
        precondition(model.syncStatus.enabled)
        let start=Date()
        precondition(model.commit{$0.items.append(PendingItem(title:"test",context:"never-upload",dueDay:nil))})
        precondition(Date().timeIntervalSince(start)<1 && !FileManager.default.fileExists(atPath:log.path))
        try await Task.sleep(nanoseconds:5_500_000_000)
        let actions=try String(contentsOf:log,encoding:.utf8)
        let sent=try String(contentsOf:file.appendingPathExtension("last"),encoding:.utf8)
        precondition(actions=="POST\nPOST\n" && sent.contains("test") && !sent.contains("never-upload"))
        precondition(model.syncStatus.pending==0)
        model.switchSync(false)
        precondition(model.commit{$0.items[0].title="private"})
        try await Task.sleep(nanoseconds:4_700_000_000)
        let same=try String(contentsOf:log,encoding:.utf8)
        precondition(same==actions)
        model.close()
        print("PASS real timer, local before process, automatic search and create, privacy, no call after off")
    }
}
#endif
