import Foundation
@main enum Integration {
    @MainActor static func main() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("island-"+UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:dir)}
        let w=WorkspaceModel(directory:dir,cliPath:{nil})
        try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:dir.path)
        w.setDiary{$0.mode = .fixed}
        precondition(!w.diaryError.isEmpty && w.diary.mode == .smart)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:dir.path)
        w.setDiary{$0.mode = .fixed}
        precondition(w.diaryError.isEmpty && w.diary.mode == .fixed)
        print("PASS preferences recover after transient write failure")
        let now=Date(), date=Calendar.current.date(byAdding:.day,value:-1,to:now)!
        let day=DayKey.key(date,timeZone:w.timeZone)
        let a=PendingItem(title:"PRIVATE_ITEM",status:.done,completedAt:date)
        let b=PendingItem(title:"SECOND",status:.done,completedAt:date)
        precondition(w.commit { state in
            state.items=[a,b]
            state.draft.title="DRAFT";state.draft.open=true
            state.notes=(0..<50).map { _ in QuickNote(body:"PRIVATE_NOTE",archived:true) }
        })
        var payloads=[String]()
        w.islandFetch={req in
            payloads.append(String(decoding:req.httpBody!,as:UTF8.self))
            try await Task.sleep(nanoseconds:60_000_000)
            return Data(#"{"choices":[{"message":{"content":"技术"}}]}"#.utf8)
        }
        let later=Calendar.current.date(byAdding:.day,value:2,to:now)!
        w.now={later}
        w.rollDay()
        guard w.unread && w.readyDay==day else {throw WorkspaceError.invalid("漏补历史")}
        w.now={now}
        w.rollDay()
        precondition(w.unread)
        w.openDaily()
        precondition(w.reportDay==day && !w.unread && w.book.groups.isEmpty)
        precondition(w.updateBook{try $0.collect(a,day:day)})
        let id=w.book.groups[0].id
        w.typePurpose(id,"PRIVATE_USE")
        precondition(w.updateBook{try $0.collect(b,day:day,into:id)})
        precondition(w.book.groups.count==1 && w.book.groups[0].sources.count==2)
        precondition(w.updateBook{$0.undo(b.id)})
        precondition(w.data.items==[a,b])
        w.typeIdea("课程");w.saveIdea()
        precondition(payloads.isEmpty && w.island.ideas.count==1)
        w.reviewConfig.model="fixture"
        w.reviewKey="fixture-key"
        w.toggleGreeting(true)
        precondition(!w.island.aiTags)
        w.prepareGreeting(day)
        try await Task.sleep(nanoseconds:200_000_000)
        precondition(payloads.count==1 && payloads[0].contains("完成任务数") && !payloads[0].contains("PRIVATE"))
        precondition(w.book.messages.values.contains("技术"))
        w.toggleGreeting(false)
        w.toggleTags(true)
        w.typeIdea("FIRST_IDEA");w.saveIdea()
        try await Task.sleep(nanoseconds:20_000_000)
        w.toggleTags(false)
        try await Task.sleep(nanoseconds:150_000_000)
        precondition(payloads.count==2 && payloads[1].contains("FIRST_IDEA") && !payloads[1].contains("PRIVATE"))
        precondition(w.island.ideas.first?.tags==["随想"])
        w.toggleTags(true)
        w.typeIdea("SECOND_IDEA");w.saveIdea()
        try await Task.sleep(nanoseconds:180_000_000)
        precondition(w.island.ideas.first?.tags==["技术"])
        w.typeIdea("课程")
        w.saveIdea()
        try await Task.sleep(nanoseconds:20_000_000)
        let initial=w.reviewConfig
        w.reviewConfig.model="changed"
        w.reviewConfig=initial
        try await Task.sleep(nanoseconds:170_000_000)
        guard w.island.ideas.first?.tags==["课程"] else {throw WorkspaceError.invalid("late response after A-B-A")}
        w.islandFetch={_ in throw URLError(.notConnectedToInternet)}
        w.typeIdea("产品");w.saveIdea()
        try await Task.sleep(nanoseconds:80_000_000)
        precondition(w.island.ideas.first?.tags==["产品"])
        w.islandFetch={ req in
            let body=String(decoding:req.httpBody!,as:UTF8.self)
            precondition(body.contains("PRIVATE_ITEM") && !body.contains("PRIVATE_USE") && !body.contains("PRIVATE_NOTE"))
            return Data(#"{"choices": [{"message": {"content": "[{\"index\": 1, \"reason\": \"测试交付\"}]"}}]}"#.utf8)
        }
        w.toggleRecognition(true)
        w.recognize(day)
        try await Task.sleep(nanoseconds:200_000_000)
        precondition(w.validSuggestions(day)?.selected.count==1 && w.book.groups.count==1)
        w.ignore(w.validSuggestions(day)!.selected[0].id,day)
        precondition(w.validSuggestions(day)?.selected.isEmpty==true)
        precondition(w.commit{try $0.setStatus(.pending,id:b.id)})
        precondition(w.validSuggestions(day)==nil)
        w.toggleRecognition(false)
        print("PASS candidates: no auto-collection, ignore, invalidate reopened, no notes or purpose")
        w.typeIdea("未完成草稿")
        w.close()
        let cold=WorkspaceModel(directory:dir,cliPath:{nil})
        cold.rollDay()
        precondition(!cold.unread && cold.book.groups.first?.purpose=="PRIVATE_USE")
        precondition(cold.book.groups.first?.sources.count==1 && cold.data.notes.count==50)
        precondition(cold.data.draft.title=="DRAFT" && cold.island.draft=="未完成草稿" && cold.reviewKey.isEmpty)
        cold.close()
        let fake=dir.appendingPathComponent("fixture-cli")
        let script="""
        #!/usr/bin/python3
        from pathlib import Path
        import json,sys
        base=Path(__file__).parent
        req=json.load(sys.stdin)
        assert "PRIVATE" not in str(req)
        if sys.argv[3].endswith("/search"):
            print(json.dumps(dict(fields=req["select_fields"],record_id_list=[],data=[],has_more=False)))
        elif "tblAwards" in sys.argv[3]:
            assert set(req)=={"成果ID","成果名称","完成日期","分类"} and req["成果名称"]=="课程交付"
            (base/"award").write_text("ok")
            print(json.dumps(dict(record_id_list=["recAward"])))
        else:
            assert req["灵感原文"]=="新产品" and req["标签"]==["产品"]
            assert set(req)=={"灵感原文","标签","灵感ID","收录时间"}
            (base/"sent").write_text("ok")
            print(json.dumps(dict(record_id_list=["recDemo"])))
        """
        try script.write(to:fake,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:fake.path)
        let sync=WorkspaceModel(directory:dir,cliPath:{fake.path})
        try sync.saveSync(SyncSettings(base:"baseFake",table:"tblTasks"))
        sync.toggleTags(false)
        sync.setIdeaTarget("tblIdeas")
        sync.setIdeaTarget("tblIdeas",awards:true)
        precondition(sync.island.awardSync==nil)
        sync.setIdeaTarget("tblAwards",awards:true)
        precondition(sync.island.awardSync?.pending.isEmpty==true)
        let delivery=PendingItem(title:"课程交付",status:.done,completedAt:date)
        precondition(sync.commit{$0.items.append(delivery)})
        precondition(sync.updateBook{try $0.collect(delivery,day:day)})
        sync.typeLine(day,"PRIVATE_LINE")
        sync.typeIdea("新产品")
        sync.saveIdea()
        precondition(sync.island.ideaSync?.pending.count==1)
        sync.close()
        let resumed=WorkspaceModel(directory:dir,cliPath:{fake.path})
        try await Task.sleep(nanoseconds:6_000_000_000)
        precondition(resumed.island.ideaSync?.pending.isEmpty==true && FileManager.default.fileExists(atPath:dir.appendingPathComponent("sent").path))
        precondition(resumed.island.awardSync?.pending.isEmpty==true && FileManager.default.fileExists(atPath:dir.appendingPathComponent("award").path))
        print("PASS separate tables, concurrent queues, no diary or purpose and no historical backfill")
        resumed.close()
        print("PASS capture -> SQLite -> cold restart -> async CLI fixture -> ack")
        print("PASS SQLite full notes + two drafts, catch-up, read, collect, purpose, merge, undo, cold restart, isolated request payloads, switch-off race, offline fallback")
    }
}
