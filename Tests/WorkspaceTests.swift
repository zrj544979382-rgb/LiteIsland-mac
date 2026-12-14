import Foundation
import Darwin

@main struct WorkspaceTests {
 static func main() {
    if CommandLine.arguments.count>2 && CommandLine.arguments[1]=="--lock-probe" {
        do {let repo=try LocalRepository(directory:URL(fileURLWithPath:CommandLine.arguments[2]));withExtendedLifetime(repo){print("CHILD_OPENED")};exit(0)}
        catch WorkspaceError.alreadyRunning {print("CHILD_LOCKED");exit(3)}
        catch {fputs("CHILD_SETUP_ERROR\n",stderr);exit(2)}
    }
    var count=0, failures=0
    func check(_ condition:Bool,_ name:String){count+=1;if condition{print("PASS \(name)")}else{failures+=1;print("FAIL \(name)")}}
    func rejects(_ name:String,_ action:()throws->Void){do{try action();check(false,name)}catch{check(true,name)}}
    func valid(_ d:WorkspaceData)->Bool {(try? d.validate()) != nil}
    let iso=ISO8601DateFormatter(), cn=TimeZone(identifier:"Asia/Shanghai")!,ny=TimeZone(identifier:"America/New_York")!
    let now=iso.date(from:"2026-12-13T16:30:00Z")!
    for (instant,choice,expected) in [
        ("2024-02-01","month","2024-02-29"),("2024-02-29","quarter","2024-03-31"),
        ("2026-04-01","quarter","2026-06-30"),("2026-08-31","quarter","2026-09-30"),
        ("2026-12-31","tomorrow","2027-01-01"),("2026-12-19","week","2026-12-19"),
        ("2026-12-20","week","2026-12-20"),("2026-12-20","weekend","2026-12-20"),
        ("2026-12-31","weekend","2027-01-03"),("2026-01-01","year","2026-12-31")
    ] {
        let date=iso.date(from:instant+"T02:00:00Z")!
        check(DayKey.shortcut(choice,at:date,zone:cn)==expected,"P26 "+instant+" "+choice)
    }
    check(DayKey.key(now,timeZone:cn)=="2026-12-14","day key respects Shanghai Monday")
    check(DayKey.key(now,timeZone:ny)=="2026-12-13","same instant New York Sunday")
    check(DayKey.weekEnd(now,timeZone:cn)=="2026-12-20","Monday week ends following Sunday")
    check(DayKey.weekEnd(now,timeZone:ny)=="2026-12-13","Sunday remains current week")
    check(DayKey.weekEnd(iso.date(from:"2026-03-08T07:30:00Z")!,timeZone:ny)=="2026-03-08","DST week end uses calendar day not 86400 seconds")
    check(DayKey.weekEnd(iso.date(from:"2026-12-31T08:00:00Z")!,timeZone:cn)=="2027-01-03","week spans year boundary")
    check(DayKey.valid("2028-02-29"),"leap day valid")
    check(!DayKey.valid("2027-02-29") && !DayKey.valid("2026-2-1") && !DayKey.valid("2026-13-01"),"invalid dates refused")
    check(DayKey.addingDays(1,to:iso.date(from:"2026-03-08T05:00:00Z")!,timeZone:ny)=="2026-03-09","adding calendar day across DST")
    // P24: decode a future workspace as a black box, including with a pre-P24 build.
    do {
        var source=WorkspaceData()
        source.items=["A","B","C"].enumerated().map {
            PendingItem(title:$0.element,dueDay:$0.offset==2 ? "2026-12-14":"2026-12-12",createdAt:Date(timeIntervalSince1970:Double($0.offset)))
        }
        var json=try JSONSerialization.jsonObject(with:JSONEncoder().encode(source)) as! [String:Any]
        json["manualOrder"]=["dated1":[2,0,1].map{source.items[$0].id.uuidString}]
        let restored=try JSONDecoder().decode(WorkspaceData.self,from:JSONSerialization.data(withJSONObject:json))
        let order=restored.filtered(.today,now:now,timeZone:cn).map(\.title)
        check(order==["C","A","B"],"P24 T01 manual order beats overdue sort. Actual: \(order)")
    } catch {check(false,"P24 metadata: \(error)")}
    do {
        var w=WorkspaceData()
        let base=["A","B","C","X"].enumerated().map { index,title in
            PendingItem(title:title,dueDay:["2026-12-12","2026-12-12","2026-12-14","2026-12-15"][index],createdAt:Date(timeIntervalSince1970:Double(index)))
        }
        w.items=base+[PendingItem(title:"H",dueDay:"2026-12-14",priority:.high)]
        let ids=w.items.map(\.id)
        func order(_ range:ItemRange)->String { w.filtered(range,now:now,timeZone:cn).map(\.title).joined() }
        func move(_ i:Int,_ j:Int,_ after:Bool=false)->MoveResult {
            guard let drag=w.startMove(ids[i],now:now,zone:cn) else{return .rejected}
            return w.move(drag,to:ids[j],after:after,now:now,zone:cn)
        }
        check(move(2,4) == .rejected && w.manualOrder == nil,"P24 T02 reject cross-priority")
        check(move(2,1,true) == .unchanged && w.manualOrder == nil,"P24 T02 no-op")
        check(move(2,0) == .moved && order(.today)=="HCAB","P24 T01 overdue insertion")
        check(move(2,1,true) == .moved && order(.today)=="HABC","P24 T01 move down")
        w.selectedRange = .week
        check(move(3,0,true) == .moved && order(.week)=="HAXBC","P24 T04 setup week")
        w.selectedRange = .today
        check(move(2,0) == .moved && order(.week)=="HCXAB" && order(.today)=="HCAB","P24 T04 hidden stays fixed")
        check(w.items.prefix(4).elementsEqual(base),"P24 T07 task payload/position unchanged")
        let snap=w.startMove(ids[2],now:now,zone:cn)!
        check(w.move(snap,to:ids[0],after:true,now:now.addingTimeInterval(86400),zone:cn) == .stale,"P24 T08 midnight")
        w.items.append(PendingItem(title:"D",dueDay:"2026-12-10"))
        check(w.move(snap,to:ids[0],after:true,now:now,zone:cn) == .stale && order(.today)=="HDCAB","P24 T06/08 new item")
        w.items[2].title="Y";w.items[2].dueDay="2026-12-13"
        check(order(.today)=="HDYAB","P24 T06 rename and same-group reschedule")
        try? w.setStatus(.done,id:ids[2],now:now)
        try? w.setStatus(.pending,id:ids[2],now:now)
        check(order(.week)=="HDXAYB" && order(.today)=="HDAYB","P24 T06 reopen takes default slot, preserves X A B")
        for priority in Priority.allCases {
            var pair=WorkspaceData()
            pair.selectedRange = .inbox
            pair.items=[PendingItem(title:"same",dueDay:nil,createdAt:now,priority:priority),PendingItem(title:"same",dueDay:nil,createdAt:now.addingTimeInterval(1),priority:priority)]
            let pairIDs=pair.items.map(\.id)
            let start=pair.startMove(pairIDs[1],now:now,zone:cn)!
            check(pair.move(start,to:pairIDs[0],after:false,now:now,zone:cn) == .moved &&
                  pair.filtered(.inbox,now:now,timeZone:cn).map(\.id)==Array(pairIDs.reversed()),"P24 T03 duplicate names inbox \(priority)")
            check(pair.move(start,to:pairIDs[0],after:false,now:now,zone:cn) == .stale,"P24 repeated drop stale")
        }
        w.manualOrder=["dated1":[ids[0],ids[0]],"dated0":[ids[4],ids[1]]]
        check(w.sanitizeOrder() && w.manualOrder==nil,"P24 T09 invalid ranks rejected")
    }
    do {
        var cases=0, valid=true
        for count in 2...5 {
            for mask in 0..<(1<<count) where mask.nonzeroBitCount>=2 {
                var sample=WorkspaceData()
                sample.items=(0..<count).map { i in
                    PendingItem(title:String(i),dueDay:mask & (1<<i) == 0 ? "2026-12-15":"2026-12-14",createdAt:now.addingTimeInterval(Double(i)))
                }
                let all=sample.items.map(\.id)
                sample.manualOrder=["dated1":all]
                let active=sample.items.filter{$0.dueDay=="2026-12-14"}.map(\.id)
                for source in active {
                    let drag=sample.startMove(source,now:now,zone:cn)!
                    for target in active where target != source {
                        for after in [false,true] {
                            var copy=sample
                            let outcome=copy.move(drag,to:target,after:after,now:now,zone:cn)
                            let week=copy.filtered(.week,now:now,timeZone:cn).map(\.id)
                            let today=copy.filtered(.today,now:now,timeZone:cn).map(\.id)
                            valid = valid && Set(week)==Set(all) && week.count==all.count &&
                                all.indices.allSatisfy{active.contains(all[$0]) || week[$0]==all[$0]} &&
                                today.filter{$0 != source}==active.filter{$0 != source} &&
                                today.firstIndex(of:source)!-today.firstIndex(of:target)! == (after ? 1 : -1) &&
                                outcome == (today==active ? .unchanged:.moved)
                            cases+=1
                        }
                    }
                }
            }
        }
        check(valid && cases>0,"P24 all 2-5 slot masks and placements \(cases)")
    }
    var d=WorkspaceData()
    d.items=[PendingItem(title:"逾期",dueDay:"2026-12-10"),PendingItem(title:"今天",dueDay:"2026-12-14"),PendingItem(title:"本周",dueDay:"2026-12-20"),PendingItem(title:"下周",dueDay:"2026-12-21"),PendingItem(title:"收件",dueDay:nil),PendingItem(title:"已处理",dueDay:"2026-12-14",status:.done)]
    check(d.filtered(.today,now:now,timeZone:cn).map(\.title)==["逾期","今天"],"today includes overdue only and same identities")
    check(Set(d.filtered(.week,now:now,timeZone:cn).map(\.id))==Set(d.items.prefix(3).map(\.id)),"week includes overdue through Sunday, excludes next Monday")
    check(d.filtered(.inbox,now:now,timeZone:cn).map(\.title)==["收件"],"undated inbox separate")
    check(d.filtered(.completed,now:now,timeZone:cn).map(\.title)==["已处理"],"completed items separate")
    do {
        var task=WorkspaceData();task.draft=TaskDraft(title:"  确认测试范围  ",context:"原始背景中文",kind:.reply,dueDay:"2026-12-14",open:true)
        let id=try task.commitDraft(now:now)
        check(task.items.count==1 && task.items.first?.id==id && task.items.first?.title=="确认测试范围","commit draft exactly one normalized item")
        check(task.draft.title.isEmpty && !task.draft.open,"successful commit clears new-item draft")
        rejects("double submit of same cleared draft refused"){_ = try task.commitDraft(now:now)}
        try task.setStatus(.done,id:id,now:now);check(task.items.first?.status == .done && task.items.first?.id==id,"local complete preserves identity")
        try task.setStatus(.pending,id:id,now:now);check(task.items.first?.status == .pending,"local reopen preserves record")
        let first=try task.addNote(now:now);try task.editNote(id:first,title:"A速记",body:"A 的独立原文",now:now)
        let second=try task.addNote(now:now);try task.editNote(id:second,title:"B速记",body:"B 的独立原文",now:now)
        check(task.notes.first(where:{$0.id==first})?.body=="A 的独立原文" && task.notes.first(where:{$0.id==second})?.body=="B 的独立原文","notes A/B do not share edits")
        try task.archiveNote(id:second);check(task.selectedNoteID==first && task.notes.first(where:{$0.id==second})?.body=="B 的独立原文","archive selected preserves text and selects first open note")
        try task.reopenNote(id:second);check(task.selectedNoteID==second && task.notes.first(where:{$0.id==second})?.archived==false,"history reopen preserves note identity")
        let converted=try task.convertNote(id:second,now:now,timeZone:cn);let repeated=try task.convertNote(id:second,now:now,timeZone:cn)
        check(converted==repeated && task.items.count==2,"same note revision conversion idempotent")
        check(task.items.first(where:{$0.id==converted})?.context=="B 的独立原文","conversion preserves original context")
        try task.setStatus(.done,id:converted,now:now)
        check(try task.convertNote(id:second,now:now,timeZone:cn)==converted,"conversion dedup covers completed items")
        try task.editNote(id:second,body:"B 修改过的原文",now:now)
        let revised=try task.convertNote(id:second,now:now,timeZone:cn)
        check(revised != converted && task.items.count==3,"new revision may create distinct item")
        try task.editNote(id:second,body:String(repeating:"长",count:5001),now:now)
        let before=task.items
        rejects("overlong conversion refused without truncation"){_ = try task.convertNote(id:second,now:now,timeZone:cn)}
        check(task.items==before && task.notes.first(where:{$0.id==second})?.body.count==5001,"conversion failure retains original note and item array")
    }catch{check(false,"domain operations unexpectedly threw \(error)")}

    do {
        var w=WorkspaceData()
        let a=PendingItem(title:"outstanding",dueDay:"2026-12-12",priority:.high)
        let b=PendingItem(title:"due",dueDay:"2026-12-14")
        w.items=[b,a,PendingItem(title:"future",dueDay:"2026-12-15"),PendingItem(title:"undated",dueDay:nil),PendingItem(title:"legacy",dueDay:"2026-12-14",status:.done)]
        func day() -> DayProgress {w.progress(at:now,timeZone:cn)}
        check(day().total==2 && day().done==0 && day().urgency == .high,"overdue and due only, legacy completion excluded")
        try w.setStatus(.done,id:b.id,now:now)
        check(day().done==1 && day().urgency == .high && !day().complete,"remaining overdue stays red")
        try w.setStatus(.done,id:a.id,now:now)
        check(day().done==2 && day().complete && day().urgency==nil,"all due done today")
        try w.setStatus(.pending,id:a.id,now:now)
        check(day().done==1 && !day().complete && w.items[1].completedAt==nil,"reopen reverses completion")
        let tomorrow=w.progress(at:now.addingTimeInterval(86400),timeZone:cn)
        check(tomorrow.done==0 && tomorrow.total==2,"midnight carries open work only")
        check(!WorkspaceData().progress(at:now,timeZone:cn).complete,"empty day never celebrates")
        w.draft.title="independent"
        try w.beginEdit(a.id)
        w.edit?.fields.title="revised";w.edit?.fields.priority = .low
        try w.saveEdit(at:now)
        check(w.items[1].id==a.id && w.items[1].title=="revised" && w.items[1].level == .low && w.draft.title=="independent","edit preserves identity and other draft")
        try w.beginEdit(a.id);w.edit?.fields.title="  "
        rejects("blank edit refused"){try w.saveEdit(at:now)}
        w.edit?.fields.title="valid";w.edit?.fields.dueDay="2027-02-29"
        rejects("invalid edit day refused"){try w.saveEdit(at:now)}
        check([0,11,12,17,18,23].map{SceneChoice.automatic.resolve(hour:$0)} == [.flower,.flower,.star,.star,.kitten,.kitten],"default time boundaries")
        check(SceneChoice.kitten.resolve(hour:9) == .kitten,"manual scene ignores hour")
    }catch{check(false,"daily fixture "+error.localizedDescription)}
    var ordering=WorkspaceData()
    ordering.items=[PendingItem(title:"无日期最后",dueDay:nil,status:.done,createdAt:Date(timeIntervalSince1970:0)),PendingItem(title:"合法最大日期先",dueDay:"9999-12-31",status:.done,createdAt:Date(timeIntervalSince1970:1)),PendingItem(title:"合法最大日期后",dueDay:"9999-12-31",status:.done,createdAt:Date(timeIntervalSince1970:2))]
    check(ordering.filtered(.completed,now:now,timeZone:cn).map(\.title)==["合法最大日期先","合法最大日期后","无日期最后"],"real max date is distinct from nil and ordered consistently")
    var boundary=WorkspaceData();boundary.items=[PendingItem(title:String(repeating:"字",count:200),context:String(repeating:"文",count:5000),dueDay:"2028-02-29")]
    check(valid(boundary),"title/context allowed limits")
    boundary.items[0].title += "字";check(!valid(boundary),"title limit plus one refused")
    boundary.items[0].title="ok";boundary.items[0].context += "文";check(!valid(boundary),"context limit plus one refused")
    boundary=WorkspaceData();boundary.notes=[QuickNote(title:String(repeating:"字",count:80),body:String(repeating:"文",count:100000))]
    check(valid(boundary),"note title/body allowed limits")
    boundary.notes[0].title += "字";check(!valid(boundary),"note title plus one refused")
    boundary.notes[0].title="";boundary.notes[0].body += "文";check(!valid(boundary),"note body plus one refused")
    boundary=WorkspaceData();boundary.items=(0..<500).map{PendingItem(title:"事项\($0)",dueDay:nil)};check(valid(boundary),"500 items allowed")
    boundary.items.append(PendingItem(title:"多一项",dueDay:nil));check(valid(boundary),"501 items allowed")
    boundary=WorkspaceData();boundary.notes=(0..<50).map{QuickNote(title:"N\($0)",archived:true)};check(valid(boundary),"50 archived notes allowed")
    boundary.notes.append(QuickNote(archived:true));check(!valid(boundary),"51 notes refused")
    boundary=WorkspaceData();boundary.notes=(0..<20).map{QuickNote(title:"打开\($0)")};check(valid(boundary),"20 open notes allowed")
    boundary.notes.append(QuickNote());check(!valid(boundary),"21 open notes refused")
    boundary=WorkspaceData();boundary.notes=[QuickNote()];boundary.notes.append(boundary.notes[0]);check(!valid(boundary),"duplicate note UUID refused")
    boundary=WorkspaceData();boundary.items=[PendingItem(title:"one",dueDay:nil)];boundary.items.append(boundary.items[0]);check(!valid(boundary),"duplicate task UUID refused")
    boundary=WorkspaceData();boundary.selectedNoteID=UUID();check(!valid(boundary),"selected note must exist")
    boundary=WorkspaceData();boundary.draft.dueDay="2027-02-29";check(!valid(boundary),"invalid draft date refused")
    boundary=WorkspaceData();boundary.schemaVersion=2;check(!valid(boundary),"unknown schema version refused")
    var archive=WorkspaceData()
    let savedItem=PendingItem(title:"旧版 Ｃｏｄｅｘ",context:"客户报价 90%_ A+B",dueDay:"2020-01-01",status:.done,updatedAt:now)
    let undated=PendingItem(title:"Codex",context:"另一个客户",dueDay:nil,updatedAt:now.addingTimeInterval(1))
    archive.items=[savedItem,undated]
    archive.notes=[QuickNote(body:"速记机密")]
    let untouched=archive
    check(archive.searchTasks("客户 cOdEx").map(\.id)==[undated.id,savedItem.id],"search multi-field, width, case, newest")
    check(archive.searchTasks("报价 Codex")==[savedItem],"completed and overdue across ranges")
    check(archive.searchTasks("%_ A+B")==[savedItem],"literal symbols")
    check(archive.searchTasks("  \n ").isEmpty && archive.searchTasks("速记机密").isEmpty,"empty and private notes excluded")
    check(archive.searchTasks("客户 不存在").isEmpty && archive==untouched,"AND matching without mutation")
    let root=URL(fileURLWithPath:NSTemporaryDirectory()).appendingPathComponent("007-workspace-tests-"+UUID().uuidString)
    do {
        defer { try? FileManager.default.removeItem(at:root) }
        let repo=try LocalRepository(directory:root)
        var stored=WorkspaceData();let note=QuickNote(title:"保存原文",body:"真实中文\n第二行");stored.notes=[note];stored.selectedNoteID=note.id;stored.selectedSection = .notes;stored.draft=TaskDraft(title:"未提交草稿",context:"不能变成已提交事项",kind:.decide,dueDay:nil,open:true)
        try repo.save(stored);check(try repo.load()==stored,"real file readback preserves all IDs and draft fields")
        check(FileManager.default.fileExists(atPath:repo.fileURL.path),"atomic save creates declared state file")
        if let attrs=try? FileManager.default.attributesOfItem(atPath:repo.fileURL.path){check((attrs[.posixPermissions] as? NSNumber)?.intValue==0o600,"state file mode 600")}else{check(false,"state file mode 600")}
        let child=Process();child.executableURL=URL(fileURLWithPath:CommandLine.arguments[0]);child.arguments=["--lock-probe",root.path];let pipe=Pipe();child.standardOutput=pipe;child.standardError=pipe;try child.run();child.waitUntilExit();check(child.terminationStatus==3,"actual concurrent second process refused by flock")
        repo.close();let reopened=try LocalRepository(directory:root);check(try reopened.load()==stored,"cold repository reopen same root retains same objects")
        rejects("closed repository cannot save"){try repo.save(stored)}
        var oldBytes=try Data(contentsOf:reopened.fileURL)
        func legacy(_ bytes:Data)throws->LocalRepository{
            let sample=try LocalRepository(directory:root.appendingPathComponent(UUID().uuidString))
            try bytes.write(to:sample.legacyURL)
            return sample
        }
        for (name,bytes) in [("malformed JSON",Data("{bad".utf8)),("future schema",try JSONEncoder().encode(WorkspaceData(schemaVersion:2)))] {
            let broken=try legacy(bytes);rejects("load rejects "+name){_ = try broken.load()};check(try Data(contentsOf:broken.legacyURL)==bytes,"failed load preserves "+name+" original bytes")
        }
        var invalid=stored;invalid.notes[0].revision = -1;let invalidBytes=try JSONEncoder().encode(invalid);let broken=try legacy(invalidBytes);rejects("v1 invalid fields rejected on load"){_ = try broken.load()};check(try Data(contentsOf:broken.legacyURL)==invalidBytes,"field validation failure does not overwrite")

        try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:root.path)
        var changed=stored;changed.notes[0].body="失败时不能覆盖旧文件"
        rejects("actual readonly directory save rejected"){try reopened.save(changed)}
        check(try Data(contentsOf:reopened.fileURL)==oldBytes,"failed atomic save leaves previous bytes intact")
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:root.path)
        try reopened.save(changed);check(try reopened.load()==changed,"retry after write permission restored succeeds")
        let base=try JSONEncoder().encode(WorkspaceData());var exact=base;exact.append(Data(repeating:32,count:WorkspaceLimits.fileBytes-base.count));let big=try legacy(exact);check(try big.load()==WorkspaceData(),"16MiB valid JSON with whitespace allowed")
        exact.append(32);let tooBig=try legacy(exact);rejects("16MiB plus one read refused"){_ = try tooBig.load()}
        oldBytes=try Data(contentsOf:reopened.fileURL)
        var oversized=WorkspaceData();oversized.notes=(0..<50).map{QuickNote(title:"大\($0)",body:String(repeating:"🟢",count:100000),archived:true)}
        rejects("encoded file exceeding 16MiB rejected"){try reopened.save(oversized)};check(try Data(contentsOf:reopened.fileURL)==oldBytes,"over-limit save preserves prior file")
        var representative=WorkspaceData();representative.notes=[QuickNote(title:"日常代表样本",body:String(repeating:"文",count:5000))];representative.items=(0..<50).map{PendingItem(title:"事项\($0)",context:String(repeating:"文",count:100),dueDay:nil)}
        let start=Date();for _ in 0..<10{try reopened.save(representative)};print("SAVE_PROFILE records=50 note_chars=5000 iterations=10 mean_ms=\(Date().timeIntervalSince(start)*100)")
        reopened.close()
    }catch{try? FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:root.path);check(false,"storage operation expected success \(error)")}
    print("WORKSPACE_RESULT executed=\(count) failed=\(failures)")
    exit(count>0 && failures==0 ? 0:1)
 }
}
