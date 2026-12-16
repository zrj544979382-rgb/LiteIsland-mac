import AppKit
import Foundation
import Carbon

@MainActor enum NativeUITests {
    static func run(_ controller:PanelController){Task {await execute(controller)}}
    static func execute(_ c:PanelController) async {
        let output=URL(fileURLWithPath:ProcessInfo.processInfo.environment["NOTCHTODO_TEST_OUTPUT"] ?? NSTemporaryDirectory()+"NotchTodo-UI")
        do{try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)}catch{fputs("TEST SETUP FAILED \(error)\n",stderr);c.close();exit(2)}
        var rows:[[String:Any]]=[]
        func check(_ ok:Bool,_ name:String,_ detail:String="") {rows.append(["name":name,"pass":ok,"detail":detail]);print("\(ok ? "PASS":"FAIL") \(name) \(detail)")}
        func settle(_ seconds:Double=0.15) async {try? await Task.sleep(nanoseconds:UInt64(seconds*1_000_000_000))}
        var eventNumber=0
        func mouse(_ type:NSEvent.EventType,_ point:NSPoint,_ window:NSWindow) {
            eventNumber += 1
            if let event=NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,eventNumber:eventNumber,clickCount:1,pressure:type == .leftMouseDown ? 1:0){
                NSApp.postEvent(event,atStart:false)
            }
        }
        func click(_ point:NSPoint,_ window:NSWindow) async {mouse(.leftMouseDown,point,window);mouse(.leftMouseUp,point,window);await settle()}
        func escape() async {for type:NSEvent.EventType in [.keyDown,.keyUp]{if let e=NSEvent.keyEvent(with:type,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:c.panel.windowNumber,context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53){NSApp.postEvent(e,atStart:false)}};await settle()}
        func clickID(_ id:String,input:Bool=false) async {
            guard let frame=c.model.controlFrames[id],!frame.isEmpty else{check(false,"actual laid-out control exists "+id);return}
            check(true,"actual laid-out control frame "+id,String(describing:frame))
            let point=NSPoint(x:frame.midX,y:c.panel.frame.height-frame.midY)
            if !NSApp.isActive,let down=NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:c.panel.windowNumber,context:nil,eventNumber:eventNumber,clickCount:1,pressure:1) {
                // Text fields track synchronously. Inactive windows need direct button events.
                if input {mouse(.leftMouseUp,point,c.panel)}
                c.panel.sendEvent(down)
                if !input,let up=NSEvent.mouseEvent(with:.leftMouseUp,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:c.panel.windowNumber,context:nil,eventNumber:eventNumber,clickCount:1,pressure:0) {
                    c.panel.sendEvent(up)
                }
                await settle()
            } else {await click(point,c.panel)}
        }
        func snapshot(_ name:String,_ window:NSWindow?=nil) {
            guard let view=(window ?? c.panel).contentView else{check(false,"snapshot "+name);return}
            (window ?? c.panel).displayIfNeeded();view.layoutSubtreeIfNeeded()
            guard let bitmap=view.bitmapImageRepForCachingDisplay(in:view.bounds) else{check(false,"snapshot "+name);return}
            view.cacheDisplay(in:view.bounds,to:bitmap)
            do{guard let data=bitmap.representation(using:.png,properties:[:]) else{throw CocoaError(.fileWriteUnknown)};try data.write(to:output.appendingPathComponent(name+".png"));check(bitmap.pixelsWide > 0 && bitmap.pixelsHigh > 0,"native snapshot "+name,"\(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")}catch{check(false,"snapshot "+name,String(describing:error))}
        }

        func finish()->Never {
            c.close()
            if CommandLine.arguments.contains("--force-ui-failure"){check(false,"UI runner controlled failure")}
            let failures=rows.filter{($0["pass"] as? Bool) != true}.count
            let result:[String:Any]=["run_id":ProcessInfo.processInfo.environment["NOTCHTODO_TEST_RUN_ID"] ?? "direct","scope":(CommandLine.arguments.contains("--model-contract") || CommandLine.arguments.contains("--progress-model") || CommandLine.arguments.contains("--progress-cold")) ? "workspace model integration only - not GUI clicks":"native NSWindow/NSEvent/NSMenu/Carbon callback; focus-dependent failures retained","desktop_gate":"NOT_RUN","executed":rows.count,"failed":failures,"cases":rows]
            do{try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("native-ui-results.json"))}catch{fputs("RESULT WRITE FAILED\n",stderr);exit(2)}
            print("UI_RESULT executed=\(rows.count) failed=\(failures) desktop=NOT_RUN")
            exit(failures==0 && rows.count>0 ? 0:1)
        }
        func nativeText(_ id:String,_ text:String) async {
            await clickID(id,input:true)
            guard let frame=c.model.controlFrames[id],let root=c.panel.contentView else{check(false,"native input layout exists "+id);return}
            let point=NSPoint(x:frame.midX,y:c.panel.frame.height-frame.midY)
            func inputViews(_ view:NSView)->[NSView]{var result:[NSView]=[];if (view is NSTextField || view is NSTextView) && view.convert(view.bounds,to:nil).contains(point){result.append(view)};for child in view.subviews{result += inputViews(child)};return result}
            let targets=inputViews(root)
            let focused=targets.contains{view in
                if let field=view as? NSTextField{return field.currentEditor() === c.panel.firstResponder}
                return view === c.panel.firstResponder
            }
            guard focused,let client=c.panel.firstResponder as? NSTextInputClient else{check(false,"native mouse focus reaches intended input "+id,"key=\(c.panel.isKeyWindow) active=\(NSApp.isActive); first=\(String(describing:type(of:c.panel.firstResponder as AnyObject))) targets=\(targets.count); no text injected into wrong field");return}
            if let editor=c.panel.firstResponder as? NSTextView {editor.selectAll(nil)}
            client.insertText(text,replacementRange:NSRange(location:NSNotFound,length:0));await settle(0.2)
        }
        func disk()->WorkspaceData? {
            return try? LocalRepository.read(Database(c.workspace.directory.appendingPathComponent("workspace.sqlite"),readOnly:true))
        }
        #if DIARY_PREVIEW
        if CommandLine.arguments.contains("--cabinet-check") {
            let w=c.workspace
            guard w.book.groups.isEmpty else{check(false,"isolated fixture");finish()}
            if let url=Bundle.main.url(forResource:"GoldCrest",withExtension:"png"),
               let bytes=try? Data(contentsOf:url),let frame=NSBitmapImageRep(data:bytes) {
                let center=frame.colorAt(x:frame.pixelsWide/2,y:frame.pixelsHigh/2)
                check(frame.hasAlpha && (center?.alphaComponent ?? 1)<0.05,"S crest leaves cover visible")
            } else {check(false,"S crest packaged")}
            check(w.updateBook{book in
                try book.seedCabinet()
            },"seed five isolated awards")
            c.send(.click);await settle(0.5)
            await clickID("awards");await settle(0.5);snapshot("cabinet")
            await clickID("cabinet-edit")
            await clickID("seat-1");await settle()
            await clickID("unpin")
            check(w.book.seats?[1]==nil && w.book.groups.count==5,"remove from cabinet only")
            await clickID("cabinet-edit")
            await clickID("growth-tab-1");await settle(0.4);snapshot("timeline")
            await clickID("new-award");await settle()
            await nativeText("new-name","测试作品")
            await clickID("new-save");await settle(0.4)
            check(disk()?.island?.daily?.groups.first?.displayName=="测试作品","create award from native form")
            snapshot("details")
            if let id=w.book.groups.first?.id {
                await clickID("advance-"+id.uuidString);await settle()
                await nativeText("new-name","开放试用")
                await clickID("new-save");await settle(0.4)
                check(disk()?.island?.daily?.groups.first?.events?.first?.title=="开放试用","native milestone persisted")
            }
            do {
                let key=UUID().uuidString
                c.panel.makeFirstResponder(nil)
                for _ in 1...2 {
                    let nonce=UUID().uuidString
                    let req:[String:Any]=["nonce":nonce,"issued":Date().timeIntervalSince1970,"command":["action":"award.add","id":key,"name":"桥接作品","day":"2025-01-01"]]
                    try JSONSerialization.data(withJSONObject:req).write(to:w.directory.appendingPathComponent("request.json"))
                    TaskBridge().poll(w,panel:c.panel)
                    let result=try Data(contentsOf:w.directory.appendingPathComponent("result.json"))
                    let reply=try JSONSerialization.jsonObject(with:result) as? [String:Any]
                    check(reply?["ok"] as? Bool==true && reply?["nonce"] as? String==nonce,"bridge reply")
                }
                check(disk()?.island?.daily?.groups.filter{$0.id.uuidString==key}.count==1,"bridge retry once")
                let photo=w.directory.appendingPathComponent("cover.png")
                try FileManager.default.copyItem(at:Bundle.main.url(forResource:"Badges",withExtension:"png")!,to:photo)
                let data=try RewardPreferences.imported(photo,badge:true)
                let id=w.book.groups[0].id
                check(w.updateBook{try $0.cover(id,1,data)},"save thumbnail")
                try FileManager.default.removeItem(at:photo)
                check(disk()?.island?.daily?.groups.first?.photo.flatMap{NSImage(data:$0)} != nil,"image after moving original")
                check((try? RewardPreferences.imported(w.directory.appendingPathComponent("result.json"),badge:true))==nil,"reject malformed image")
            }catch{check(false,"bridge/photo",error.localizedDescription)}
            finish()
        }
        if CommandLine.arguments.contains("--growth-check") {
            let demo=DiaryPreview(testDirectory:c.workspace.directory.appendingPathComponent("demo"))
            await settle(0.6)
            check(demo.w.page == .daily && demo.w.data.items.count==3,"independent sample")
            let tabs=["tab-待我处理","ideas","daily","awards","stats","tab-剪贴板"]
            check(tabs.allSatisfy{demo.panel.controlFrames[$0] != nil},"preview six pages")
            snapshot("sample",demo.window)
            check(demo.w.updateBook{try $0.seedCabinet()},"sample awards")
            for id in ["awards","stats","ideas","daily"] {
                guard let frame=demo.panel.controlFrames[id] else {check(false,id);continue}
                let pos=NSPoint(x:frame.midX,y:560-frame.midY)
                for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                    if let e=NSEvent.mouseEvent(with:type,location:pos,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:demo.window.windowNumber,context:nil,eventNumber:eventNumber,clickCount:1,pressure:1) {demo.window.sendEvent(e)}
                }
                await settle()
                let actual=demo.w.showingStats ? "stats":demo.w.page == .awards ? "awards":demo.w.page == .ideas ? "ideas":"daily"
                check(actual==id,"sample window "+id)
                if id=="awards" {await settle(0.4);snapshot("showcase",demo.window)}
            }
            demo.w.close()
            finish()
        }
        #endif
        if CommandLine.arguments.contains("--diary-cold") {
            let w=c.workspace
            check(w.diary.mode == .fixed && w.diary.fixed == .leaf,"fixed preference on restart")
            c.send(.click);await settle()
            await clickID("daily")
            check(w.diaryScene == .leaf,"cold leaf rendered")
            finish()
        }
        if CommandLine.arguments.contains("--diary-check") {
            let w=c.workspace
            guard w.data.items.isEmpty,!w.hasSavedKey else{finish()}
            let yesterday=Calendar.current.date(byAdding:.day,value:-1,to:w.now())!
            let a=PendingItem(title:"梳理课程主题",status:.done,priority:.high,completedAt:yesterday)
            let b=PendingItem(title:"整理演示素材",status:.done,completedAt:yesterday)
            check(w.commit{data in
                data.items=[a,b].map{var item=$0;item.status = .pending;item.completedAt=nil;return item}
            },"synthetic additions")
            check(w.commit{$0.items=[a,b]},"two synthetic completions")
            w.setDiary{$0.mode = .clock;$0.reset()}
            c.send(.click);await settle(0.4)
            await clickID("daily")
            var themes=Set<DiaryScene>()
            for _ in 0..<6 {
                themes.insert(w.diaryScene)
                snapshot("scene-"+String(w.diaryScene.rawValue))
                await clickID("diary-next")
            }
            check(themes.count==6,"six distinct images")
            await clickID("diary-options")
            await clickID("mode-固定主题")
            await clickID("theme-2")
            snapshot("options")
            await clickID("diary-options")
            check(w.diaryScene == .leaf && c.model.controlFrames["diary-next"]==nil,"fixed selected")
            await clickID("stats")
            await clickID("review-start")
            await clickID("local-review")
            check(w.stats?.unique("完成")==2,"weekly distinct completions")
            check(w.stats?.repeatDelays==0,"no invented recurring delays")
            snapshot("week")
            await clickID("review-facts")
            check(c.model.controlFrames["diary-options"]==nil,"evidence expanded")
            await clickID("review-facts")
            check(c.model.controlFrames["insights"] != nil && c.model.controlFrames["diary-options"] == nil,"independent analysis")
            await clickID("review-back")
            for span in HistorySpan.allCases {
                await clickID("stats-"+span.rawValue)
                check(w.span==span && w.stats?.unique("完成")==2 && c.model.controlFrames["growth-counts"] != nil,"summary "+span.label)
                if span == .quarter || span == .month {
                    await clickID("stats-prev");check(w.stats?.events.isEmpty==true,"previous period")
                    await clickID("stats-now");snapshot(span.rawValue)
                }
            }
            await clickID("stats-year")
            await clickID("review-start")
            await clickID("local-review")
            snapshot("year")
            await clickID("review-reset")
            if let value=ProcessInfo.processInfo.environment["DIARY_TEST_PORT"],let port=UInt16(value) {
                w.reviewConfig.base="http://127.0.0.1:"+String(port)+"/v1"
                w.reviewConfig.model="fixture"
                await settle()
                await clickID("review-submit")
                for _ in 0..<50 {
                    if c.model.controlFrames["review-facts"] != nil {break}
                    await settle(0.1)
                }
                check(c.model.controlFrames["review-facts"] != nil,"API result rendered")
                snapshot("api")
            }
            await escape()
            check(c.machine.state == .compact,"escape closes review")
            finish()
        }
        if CommandLine.arguments.contains("--ai-settings-check") {
            let w=c.workspace
            guard w.directory.lastPathComponent.hasPrefix("test-ai-"),!w.hasSavedKey,w.data.items.isEmpty else {finish()}
            w.reviewConfig.base="https://example.invalid/v1"
            w.reviewConfig.model="demo"
            c.send(.click);await settle(0.4)
            await clickID("settings")
            await clickID("island-prefs")
            snapshot("ai-settings")
            await nativeText("ai-key","synthetic")
            await clickID("ai-save")
            check(w.hasSavedKey && w.reviewKey=="synthetic","save shared key")
            await clickID("ai-forget")
            check(!w.hasSavedKey && w.reviewKey.isEmpty,"forget shared key")
            finish()
        }
        if CommandLine.arguments.contains("--automation-check") {
            let w=c.workspace
            guard w.data.items.isEmpty,w.island.ideas.isEmpty,!w.syncStatus.enabled else{finish()}
            w.reviewConfig.local=true
            w.islandFetch={req in
                let raw=String(decoding:req.httpBody!,as:UTF8.self)
                let message=raw.contains("index") ? #"[{"index":1,"reason":"已完成交付"}]"# : "产品"
                return try JSONSerialization.data(withJSONObject:["message":["content":message]])
            }
            w.toggleTags(true)
            w.toggleRecognition(true)
            w.toggleGreeting(true)
            let date=Calendar.current.date(byAdding:.day,value:-1,to:w.now())!
            let item=PendingItem(title:"示例网站已交付使用",status:.done,completedAt:date)
            check(w.commit{$0.items=[item]},"seed simulated delivery")
            c.send(.click)
            await settle(0.55)
            await clickID("awards")
            await settle(0.4)
            check(w.pendingAwardDay==w.awardDay && w.validSuggestions(w.awardDay)?.selected.first?.id==item.id && w.book.groups.isEmpty,"suggestion not auto-collected")
            await clickID("awards")
            await clickID("growth-tab-2")
            snapshot("candidate")
            await clickID("ignore-suggestion")
            check(w.pendingAwardDay==nil && w.validSuggestions(w.awardDay)?.selected.isEmpty==true,"ignore candidate")
            await clickID("settings")
            await clickID("island-prefs")
            snapshot("settings")
            check(w.page == .preferences,"open automation settings")
            finish()
        }
        if CommandLine.arguments.contains("--nav-check") {
            c.send(.click)
            await settle(0.45)
            let w=c.workspace
            let ids=["tab-待我处理","ideas","daily","awards","stats","tab-剪贴板"]
            let frames=ids.compactMap{c.model.controlFrames[$0]}
            check(frames.count==6 && c.model.controlFrames["tab-速记"]==nil && frames.allSatisfy{$0.height>=34 && abs($0.height-frames[0].height)<1},"consistent top tabs")
            for id in ids {
                await clickID(id)
                let selected=w.page == .ideas ? "ideas" : w.page == .daily ? "daily" : w.page == .awards ? "awards" : w.showingStats ? "stats" : "tab-"+w.data.selectedSection.label
                check(selected==id,"selected "+id)
                if id=="ideas" {await clickID("tab-速记");check(w.data.selectedSection == .notes,"nested notes");await clickID("ideas")}
                if id=="ideas" || id=="daily" {snapshot("navigation-"+id)}
            }
            await clickID("settings")
            await clickID("island-prefs")
            check(w.page == .preferences,"preferences")
            await clickID("general-tab")
            check(w.page == nil && !w.showingSync && !w.showingUpdates,"general")
            finish()
        }
        if CommandLine.arguments.contains("--archive-cold") {
            let w=c.workspace
            w.rollDay()
            check(w.book.archive?.count==1 && w.book.archive?.values.first?.count==1 && w.book.lines?.values.first=="本地一句话","cold frozen journal")
            finish()
        }
        if CommandLine.arguments.contains("--archive-check") {
            let w=c.workspace
            let date=Calendar.current.date(byAdding:.day,value:-2,to:w.now())!
            let day=DayKey.key(date,timeZone:w.timeZone)
            let a=PendingItem(title:"旧标题",status:.done,priority:.high,completedAt:date)
            check(w.commit{$0.items=[a]},"seed")
            w.rollDay()
            c.send(.click);await settle(0.45)
            await clickID("daily");w.selectDay(day);await settle()
            await nativeText("day-line","本地一句话")
            let first=w.book.archive?[day]
            check(first?.high==1 && first?.names=="旧标题","archive")
            check(w.commit{$0.items[0].status = .pending;$0.items[0].completedAt=nil},"reopen")
            w.rollDay()
            check(first != nil && w.book.archive?[day]==first && w.book.groups.isEmpty,"no rewrite or collect")
            snapshot("archive")
            finish()
        }
        if CommandLine.arguments.contains("--daily-cold") {
            let book=c.workspace.book
            check(book.groups.first?.sources.count==1 && book.groups.first?.purpose=="已用于授课","cold purpose & undo")
            check(book.groups.first?.name=="课程第一版","custom title persisted")
            check(!c.workspace.unread,"cold read state")
            finish()
        }
        if CommandLine.arguments.contains("--daily-check") {
            let w=c.workspace
            let yesterday=Calendar.current.date(byAdding:.day,value:-1,to:w.now())!
            let a=PendingItem(title:"课程首次交付",status:.done,completedAt:yesterday)
            let b=PendingItem(title:"测试课件",status:.done,completedAt:yesterday.addingTimeInterval(-1))
            check(w.commit{$0.items=[a,b]},"seed isolated")
            w.rollDay()
            check(w.unread,"unread on catch-up")
            w.openAwards();check(w.unread && w.reportDay.isEmpty,"independent unread");w.selectSection(.tasks)
            c.send(.click)
            await settle(0.45)
            check(w.page == nil && w.unread && w.data.selectedSection == .tasks,"main keeps unread")
            c.send(.dismiss);w.selectSection(.notes);c.toggleFromKey(at:NSEvent.mouseLocation)
            check(w.unread && w.data.selectedSection == .tasks,"shortcut keeps unread")
            c.send(.dismiss);c.send(.hoverEntered);await settle(0.4)
            await clickID("preview-diary");await settle(0.4)
            check(w.page == .daily && !w.unread,"open unread recap")
            await clickID("awards")
            await clickID("growth-tab-2")
            await clickID("collect-"+a.id.uuidString)
            check(w.book.groups.count==1,"collect","key=\(c.panel.isKeyWindow) active=\(NSApp.isActive) page=\(String(describing:w.page)) error=\(w.error)")
            snapshot("daily")
            await clickID("library");await settle(0.4)
            await nativeText("award-title","课程第一版");snapshot("library")
            await nativeText("purpose-"+(w.book.groups.first?.id.uuidString ?? ""),"已用于授课")
            await clickID("day-back")
            await clickID("merge-"+b.id.uuidString)
            await clickID("merge-"+(w.book.groups.first?.id.uuidString ?? ""))
            check(w.book.groups.first?.sources.count==2,"merge")
            await clickID("undo-"+b.id.uuidString)
            check(w.book.groups.first?.sources.count==1 && w.data.items==[a,b],"undo preserves tasks")
            finish()
        }
        if CommandLine.arguments.contains("--ideas-check") {
            c.openIdeas()
            await settle(0.5)
            check(c.panel.firstResponder is NSTextView,"idea autofocus")
            await nativeText("idea-body","课程产品测试")
            await escape()
            check(disk()?.island?.draft=="课程产品测试","Esc preserved input")
            c.openIdeas()
            await settle()
            await clickID("idea-save")
            check(disk()?.island?.ideas.first?.body=="课程产品测试","captured")
            snapshot("ideas")
            finish()
        }
        if CommandLine.arguments.contains("--ideas-cold") {
            check(c.workspace.data.island?.ideas.first?.body=="课程产品测试","idea cold start")
            finish()
        }
        if CommandLine.arguments.contains("--date-check") || CommandLine.arguments.contains("--date-cold") {
            let w=c.workspace
            var local=Calendar(identifier:.gregorian)
            local.timeZone=w.timeZone
            let stamp=local.date(from:DateComponents(year:2026,month:12,day:14,hour:12))!
            w.now={stamp}
            if CommandLine.arguments.contains("--date-cold") {
                check(w.data.items.count==1 && w.data.items.first?.dueDay=="2027-01-08" &&
                      w.data.items.first?.context=="保留背景" && w.data.edit?.id==w.data.items.first?.id &&
                      w.data.form.dueDay=="2026-12-20","P26 cold saved and separate edit restored")
                finish()
            }
            c.performMenuOpenForTest();await settle(0.35)
            await clickID("new-task")
            w.editDraftTitle("调整授课计划");w.editDraftContext("保留背景")
            for (key,expected) in [("none",nil),("tomorrow","2026-12-15"),("week","2026-12-18"),
                ("weekend","2026-12-20"),("month","2026-12-31"),("quarter","2026-12-31"),
                ("year","2026-12-31"),("today","2026-12-14")] as [(String,String?)] {
                await clickID("draft-due-"+key)
                check(w.data.form.dueDay==expected,"P26 "+key)
            }
            snapshot("shortcuts")
            if let button=c.model.controlFrames["date-open"] {
                for x in [button.minX+3,button.maxX-3] {
                    await click(NSPoint(x:x,y:c.panel.frame.height-button.midY),c.panel)
                    check(c.model.controlFrames["day-2026-12-14"] != nil,"P26 full width target")
                    await clickID("date-cancel")
                }
            } else {check(false,"P26 new calendar button")}
            await clickID("draft-due-none");await clickID("date-open");await clickID("day-2026-12-14")
            check(w.data.form.dueDay=="2026-12-14","P26 pick today from no date")
            await clickID("commit-task")
            guard let id=w.data.items.first?.id else{check(false,"P26 created");finish()}
            w.selectItem(id);await settle();await clickID("detail-edit")
            await clickID("date-open")
            guard c.model.controlFrames["date-next"] != nil else{check(false,"P26 calendar opens");finish()}
            await clickID("date-next");await clickID("date-cancel")
            check(w.data.form.dueDay=="2026-12-14","P26 dismiss unchanged")
            await clickID("date-open")
            check(c.model.controlFrames["day-2026-12-14"] != nil,"P26 reopen at original month")
            await clickID("date-next-year");await clickID("date-prev-year")
            await clickID("date-next");snapshot("calendar")
            await clickID("day-2027-01-08")
            check(w.data.form.dueDay=="2027-01-08" && w.data.items.first?.dueDay=="2026-12-14","P26 draft only")
            await clickID("commit-task")
            check(w.data.items.first?.id==id && w.data.items.first?.dueDay=="2027-01-08","P26 save same item")
            w.editItem(id);await settle();await clickID("draft-due-none");await clickID("hide-draft")
            check(w.data.items.first?.dueDay=="2027-01-08" && w.data.edit==nil,"P26 cancel edit")
            w.editItem(id);await settle();await clickID("draft-due-weekend")
            check(w.data.form.dueDay=="2026-12-20","P26 staged edit")
            finish()
        }
        if CommandLine.arguments.contains("--preview-check") {
            let w=c.workspace
            guard w.data.items.isEmpty else {check(false,"empty fixture required");finish()}
            let now=Date()
            w.now={now}
            func row(_ title:String,_ level:Priority,_ delta:Int=0)->PendingItem {
                PendingItem(title:title,dueDay:DayKey.addingDays(delta,to:now,timeZone:w.timeZone),createdAt:now,priority:level)
            }
            let a=row("确认授课主题",.high,-1), b=row("安排本周计划",.high), d=row("整理课程材料",.high)
            let normal=row("安排讨论",.normal),low=row("阅读文章",.low,-1)
            var done=row("完成",.high);done.status = .done;done.completedAt=now
            var inbox=row("收件",.high);inbox.dueDay=nil
            let other=[normal,low,row("明天",.high,1),done,inbox]
            func show(_ items:[PendingItem],order:[UUID]=[]) async {
                c.send(.dismiss)
                guard w.commit({data in
                    data.items=items
                    data.manualOrder=order.isEmpty ? nil : ["dated0":order]
                }) else {check(false,"fixture commit",w.error);return}
                c.send(.hoverEntered)
                await settle(0.28)
            }
            func displayed()->[UUID] {
                c.model.controlFrames.filter{$0.key.hasPrefix("peek-")}.sorted{$0.value.minY<$1.value.minY}
                    .compactMap{UUID(uuidString:String($0.key.dropFirst(5)))}
            }
            await show([a,b,d]+other,order:[d.id,a.id,b.id])
            let tall=c.panel.frame.height
            check(tall>260,"P25 grows for three P0",String(describing:tall))
            check(displayed()==[d.id,a.id,b.id],"P25 all and only P0")
            snapshot("three")
            await show([a]+other)
            check(displayed()==[a.id],"P25 one P0 alone")
            await show(other)
            check(displayed()==[normal.id,low.id],"P25 fallback P1 then P2")
            snapshot("fallback")
            await show([low])
            check(displayed()==[low.id],"P25 single fallback")
            await show([])
            check(displayed().isEmpty && !w.progress.complete,"P25 empty")
            await show([done])
            check(displayed().isEmpty && w.progress.complete,"P25 complete")
            await show((0..<40).map {row("事项 \($0)",.high)})
            check(displayed().count==40 && c.panel.frame.height<=c.screen.frame.height &&
                  c.panel.frame.maxY==c.screen.frame.maxY,"P25 large list bounded")
            if let r=c.model.controlFrames["expand-all"] {
                check(r.maxY<c.panel.frame.height,"P25 footer visible")
            }
            await clickID("expand-all")
            check(c.machine.state == .expanded && w.visibleItems.count==40,"P25 opens full list")
            finish()
        }
        if CommandLine.arguments.contains("--order-check") || CommandLine.arguments.contains("--order-cold") {
            let w=c.workspace
            let anchor=ISO8601DateFormatter().date(from:"2026-12-14T03:00:00Z")!
            w.now={anchor}
            func titles()->String { w.visibleItems.map(\.title).joined() }
            c.performMenuOpenForTest();await settle(0.35)
            if CommandLine.arguments.contains("--order-cold") {
                check(titles()=="HCAB","T07 relaunch order",titles())
                let old=w.data
                let item=old.items[1]
                let key="reorder-"+item.id.uuidString
                func center(_ frame:CGRect)->CGPoint { CGPoint(x:frame.midX,y:c.panel.frame.height-frame.midY) }
                guard let handle=c.model.controlFrames[key], let second=c.model.controlFrames["reorder-"+old.items[3].id.uuidString] else {
                    check(false,"cold layout"); finish()
                }
                var target=center(second);target.y+=10
                func press() async {
                    mouse(.leftMouseDown,center(handle),c.panel)
                    mouse(.leftMouseDragged,target,c.panel)
                    await settle()
                }
                do {
                    let db=try Database(w.directory.appendingPathComponent("workspace.sqlite"))
                    try db.run("CREATE TRIGGER reject_sort AFTER INSERT ON workspace BEGIN SELECT RAISE(ABORT,'blocked'); END")
                    await press()
                    mouse(.leftMouseUp,target,c.panel);await settle()
                    check(w.error.contains("顺序未保存") && w.data==old && disk()==old,"T09 failed drop keeps prior order",w.error)
                    try db.run("DROP TRIGGER reject_sort")
                    w.clearMessage();await settle()
                    await press()
                    let req:[String:Any]=["nonce":UUID().uuidString,"issued":Date().timeIntervalSince1970,
                        "command":["action":"edit","id":item.id.uuidString,"version":String(item.updatedAt.timeIntervalSinceReferenceDate),"title":"Changed"]]
                    try JSONSerialization.data(withJSONObject:req).write(to:w.directory.appendingPathComponent("request.json"))
                    TaskBridge().poll(w,panel:c.panel)
                    mouse(.leftMouseUp,target,c.panel);await settle()
                    check(w.error.contains("清单已变化") && titles()=="HCChangedB" && disk()?.manualOrder==old.manualOrder,"T08 real P4 change during drag",w.error)
                    w.clearMessage();await settle()
                    await press();mouse(.leftMouseUp,target,c.panel);await settle()
                    check(titles()=="HChangedCB","T08 retry after conflict",titles())
                    await press();c.panel.resignKey();await settle()
                    check(!c.model.reorder.active,"T02 focus loss cancels drag")
                    mouse(.leftMouseUp,target,c.panel)
                    c.panel.makeKeyAndOrderFront(nil);await settle()
                    await press();w.selectRange(.week);await settle()
                    check(!c.model.reorder.active,"T02 range change cancels drag")
                    mouse(.leftMouseUp,target,c.panel);w.selectRange(.today);await settle()
                    await clickID("priority-"+item.id.uuidString)
                    check(w.data.items[1].level == .low,"T03 explicit priority button")
                    await clickID("item-toggle-"+old.items[3].id.uuidString)
                    check(w.data.items[3].status == .done,"T03 explicit completion button")
                    await clickID("range-completed")
                    check(c.model.controlFrames.keys.allSatisfy{!$0.hasPrefix("reorder-")},"T05 completed list no handles")
                    await clickID("item-toggle-"+old.items[3].id.uuidString)
                    check(w.data.items[3].status == .pending,"T03 explicit reopen")
                    w.selectRange(.inbox)
                    let many=(0..<501).map{ PendingItem(title:"N\($0)",dueDay:nil,createdAt:anchor.addingTimeInterval(Double($0))) }
                    check(w.commit{$0.items.append(contentsOf:many)},"T10 seed 501")
                    await settle(0.65)
                    let grip="reorder-"+many[0].id.uuidString
                    guard let view=c.model.controlFrames["sort-viewport"],let first=c.model.controlFrames[grip] else {
                        check(false,"T10 long layout");finish()
                    }
                    let initiallyVisible=Set(many.filter { row in
                        c.model.controlFrames["sort-row-"+row.id.uuidString].map { view.intersects($0) } ?? false
                    }.map(\.id))
                    let edge=CGPoint(x:view.midX,y:c.panel.frame.height-view.maxY+10)
                    mouse(.leftMouseDown,center(first),c.panel)
                    mouse(.leftMouseDragged,edge,c.panel)
                    await settle(1.5)
                    let distance=c.model.reorder.offset
                    check(distance>70,"T10 edge scroll",String(describing:distance))
                    let mid=center(view)
                    mouse(.leftMouseDragged,mid,c.panel)
                    await settle(0.45)
                    let stopped=c.model.reorder.offset
                    await settle(0.3)
                    check(abs(stopped-c.model.reorder.offset)<1,"T10 away from edge stops")
                    let options=many.enumerated().filter { i,row in
                        guard let r=c.model.controlFrames["sort-row-"+row.id.uuidString] else{return false}
                        return !initiallyVisible.contains(row.id) && view.contains(r)
                    }
                    guard let (idx,row)=options.first,let rect=c.model.controlFrames["sort-row-"+row.id.uuidString] else{
                        check(false,"T10 offscreen target visible");finish()
                    }
                    var end=center(rect);end.y-=12
                    mouse(.leftMouseDragged,end,c.panel);await settle()
                    check(c.model.reorder.line?.id==row.id,"T10 line follows scroll")
                    mouse(.leftMouseUp,end,c.panel);await settle(0.5)
                    var expected=many.map(\.id);let firstID=expected.removeFirst();expected.insert(firstID,at:idx)
                    check(w.visibleItems.map(\.id)==expected && !c.model.reorder.active,"T10 offscreen move and IDs",String(idx))
                } catch { check(false,"T08-T10 setup",String(describing:error)) }
                finish()
            }
            let tasks=["H","A","B","C","X"].enumerated().map { i,name in
                PendingItem(title:name,dueDay:["2026-12-14","2026-12-12","2026-12-12","2026-12-14","2026-12-15"][i],
                            createdAt:anchor.addingTimeInterval(Double(i)),priority:i==0 ? .high:.normal)
            }
            guard w.data.items.isEmpty else{check(false,"requires empty test data");finish()}
            check(w.commit{$0.items=tasks},"seed isolated sample")
            await settle(0.35)
            check(titles()=="HABC","baseline",titles())
            let handles=tasks.map{"reorder-"+$0.id.uuidString}
            func pt(_ i:Int,_ offset:CGFloat=0)->NSPoint {
                let r=c.model.controlFrames[handles[i]] ?? .zero
                return NSPoint(x:r.midX,y:c.panel.frame.height-r.midY+offset)
            }
            check(c.model.controlFrames[handles[0]]==nil,"T03 singleton hidden")
            guard c.model.controlFrames[handles[3]] != nil else{check(false,"T01 missing reorder handle");finish()}
            snapshot("before")
            func begin(_ from:Int,_ to:Int,_ offset:CGFloat=10) async {
                mouse(.leftMouseDown,pt(from),c.panel);await settle(0.04)
                mouse(.leftMouseDragged,pt(to,offset),c.panel);await settle()
            }
            func drop(_ i:Int,_ offset:CGFloat=10) async {mouse(.leftMouseUp,pt(i,offset),c.panel);await settle(0.25)}
            await begin(3,1)
            snapshot("insert")
            await drop(1)
            check(titles()=="HCAB","T01 C before A",titles())
            snapshot("after")
            await begin(3,2,-10);await drop(2,-10)
            check(titles()=="HABC","T01 C after B",titles())
            await click(pt(1),c.panel)
            check(titles()=="HABC" && !w.data.form.open,"T03 handle click")
            let h=c.model.controlFrames["item-edit-"+tasks[0].id.uuidString]!
            let highPoint=NSPoint(x:h.midX,y:c.panel.frame.height-h.midY)
            mouse(.leftMouseDown,pt(1),c.panel);mouse(.leftMouseDragged,highPoint,c.panel)
            await settle();snapshot("cross")
            mouse(.leftMouseUp,highPoint,c.panel);await settle()
            check(titles()=="HABC" && w.data.items==tasks,"T02 no cross-grade")
            await begin(2,1);await escape();await drop(1)
            check(titles()=="HABC" && c.model.state == .expanded,"T02 Escape cancels only drag")
            await begin(2,1)
            mouse(.leftMouseUp,NSPoint(x:-15,y:-15),c.panel);await settle()
            check(titles()=="HABC","T02 outside release")
            await clickID("range-week")
            check(titles()=="HABCX","week baseline",titles())
            await begin(4,1,-10);await drop(1,-10)
            check(titles()=="HAXBC","T04 week X after A",titles())
            await clickID("range-today")
            await begin(3,1);await drop(1)
            check(titles()=="HCAB","T04 today C first",titles())
            await clickID("range-week")
            check(titles()=="HCXAB","T04 X position preserved",titles())
            await clickID("range-today")
            check(w.previewItems.map(\.title)==["H"] && w.progress.total==4 && w.progress.done==0,"T05 preview and progress")
            check(disk()?.items==tasks,"T07 unchanged task array")
            await clickID("item-view-"+tasks[1].id.uuidString)
            check(w.selectedItem?.title=="A" && c.model.controlFrames[handles[1]]==nil,"T03 detail")
            w.selectItem(nil);await settle()
            await clickID("item-edit-"+tasks[1].id.uuidString)
            check(w.data.edit?.id==tasks[1].id && c.model.controlFrames[handles[1]]==nil,"T03 edit")
            w.cancelEdit();await settle()
            await clickID("search-open")
            check(w.searching && c.model.controlFrames[handles[1]]==nil,"T05 no handle in search")
            await escape()
            await clickID("collapse")
            c.performMenuOpenForTest();await settle()
            check(titles()=="HCAB","T07 collapse and reopen")
            finish()
        }
        if CommandLine.arguments.contains("--restore-check") {
            do {
                guard let path=ProcessInfo.processInfo.environment["NOTCHTODO_EXPECTED_SNAPSHOT"] else{throw WorkspaceError.invalid("missing restore fixture")}
                let expected=try JSONDecoder().decode(WorkspaceData.self,from:Data(contentsOf:URL(fileURLWithPath:path)))
                check(!expected.items.isEmpty && expected.notes.count>=2 && !expected.draft.title.isEmpty,"cold baseline has distinguishable actual records")
                check(c.workspace.data==expected,"new process exact IDs fields selections drafts restored")
                check(!c.workspace.dirty && !c.workspace.readOnly,"cold restore starts saved and writable")
                c.performMenuOpenForTest();await settle()
                check(c.machine.state == .expanded && c.workspace.data.selectedSection == expected.selectedSection,"menu restores saved section in same native panel")
                await clickID("tab-待我处理")
                check(c.model.controlFrames["draft-title"] != nil && c.workspace.data.draft==expected.draft,"cold native composer displays saved unfinished draft")
                await clickID("ideas");await clickID("tab-速记")
                check(c.workspace.selectedNote?.id==expected.selectedNoteID && c.workspace.selectedNote?.body==expected.notes.first(where:{$0.id==expected.selectedNoteID})?.body,"cold native note editor bound to original note identity")
            }catch{check(false,"cold restore setup or result "+error.localizedDescription)}
            finish()
        }
        if CommandLine.arguments.contains("--expect-read-only") {
            let before=try? Data(contentsOf:c.workspace.directory.appendingPathComponent("state.json"))
            check(c.workspace.readOnly && !c.workspace.error.isEmpty,"corrupt store starts visible read-only error")
            c.performMenuOpenForTest();await settle();await clickID("new-task")
            check(c.workspace.data.items.isEmpty && !c.workspace.data.draft.open,"read-only native controls do not create fake records")
            let after=try? Data(contentsOf:c.workspace.directory.appendingPathComponent("state.json"))
            check(before != nil && before==after,"read-only app startup preserves corrupt original bytes")
            finish()
        }

        if CommandLine.arguments.contains("--model-contract") {
            let duplicate=Process();duplicate.executableURL=URL(fileURLWithPath:CommandLine.arguments[0]);duplicate.arguments=["--self-test","--expect-duplicate"];let duplicatePipe=Pipe();duplicate.standardOutput=duplicatePipe;duplicate.standardError=duplicatePipe
            do{try duplicate.run();duplicate.waitUntilExit();try? duplicatePipe.fileHandleForWriting.close();let text=String(data:duplicatePipe.fileHandleForReading.readDataToEndOfFile(),encoding:.utf8) ?? "";check(duplicate.terminationStatus==2 && text.contains("DUPLICATE_NO_HOOKS"),"rejected duplicate app installs no menu monitor or global key")}catch{check(false,"duplicate native model probe")}
            let w=c.workspace
            for kind in ItemKind.allCases {w.showDraft();w.editDraftTitle("模型-"+kind.label);w.editDraftContext("原始背景-"+kind.label);w.setDraftKind(kind);w.setDraftDue("today");w.commitDraft()}
            check(w.data.items.count==3 && disk()?.items==w.data.items,"model three kinds commit real same-root file")
            w.commitDraft();check(w.data.items.count==3,"model repeat empty draft creates no duplicate")
            w.selectRange(.week);check(w.visibleItems.count==3,"model today week share source array")
            w.newNote();let a=w.data.selectedNoteID
            if let a{w.editNote(id:a,title:"模型A",body:"A 原文\n第二行")}
            w.newNote();let b=w.data.selectedNoteID
            if let a,let b {
                w.editNote(id:b,title:"模型B",body:"B 原文")
                w.archiveNote(a);check(w.data.selectedNoteID==b && w.data.notes.first{$0.id==a}?.body=="A 原文\n第二行","model close neighbor preserves selected ID and original")
                w.reopenNote(a);w.selectNote(b);w.convertNote(b);let count=w.data.items.count;w.convertNote(b)
                check(w.data.items.count==count && w.data.items.first{$0.sourceNoteID==b}?.context=="B 原文","model conversion persists original once")
                w.selectSection(.notes);w.selectNote(b)
                c.performMenuOpenForTest();await settle()
                let previous=disk()
                do {
                    try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:w.directory.path)
                    w.editNote(id:b,body:"保存失败仍在内存的原文")
                    check(w.dirty && !w.error.isEmpty && w.selectedNote?.body=="保存失败仍在内存的原文","model actual IO failure keeps dirty input and error")
                    check(disk()==previous,"model IO failure preserves all previous disk fields")
                    c.send(.dismiss);check(c.machine.state == .expanded,"controller refuses collapse of unsaved model")
                    c.performMenuQuitForTest();await settle();check(c.panel.isVisible && w.dirty,"actual quit action is canceled while model save fails")
                    try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:w.directory.path)
                    check(w.flush() && !w.dirty && disk()==w.data,"model retry commits all preserved fields")
                }catch{try? FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:w.directory.path);check(false,"model IO fixture "+error.localizedDescription)}

                w.selectSection(.notes);w.selectNote(a);await settle(0.2)
                func editors(_ view:NSView)->[NSTextView]{var values:[NSTextView]=[];if let text=view as? NSTextView,!text.isFieldEditor{values.append(text)};for child in view.subviews{values += editors(child)};return values}
                if let root=c.panel.contentView,let oldEditor=editors(root).first {
                    check(c.panel.makeFirstResponder(oldEditor),"native source editor A can receive input")
                    oldEditor.setMarkedText("A组合输入",selectedRange:NSRange(location:0,length:0),replacementRange:NSRange(location:NSNotFound,length:0));check(oldEditor.hasMarkedText() && oldEditor.string.contains("A组合输入"),"native A composition fixture actually started");await settle(0.1)
                    let bBefore=w.data.notes.first{$0.id==b}?.body
                    check(bBefore != nil && !(bBefore?.isEmpty ?? true),"destination B has independent committed text");w.selectNote(b);await settle(0.2)
                    check(w.data.notes.first{$0.id==a}?.body.contains("A组合输入") == true && disk()?.notes.first{$0.id==a}?.body.contains("A组合输入") == true,"switch preserves A marked input in original note and real file")
                    let newEditor=editors(root).first
                    print("NOTE_EDITOR_REUSED_ACROSS_IDS",oldEditor === newEditor)
                    oldEditor.insertText("A迟到提交",replacementRange:NSRange(location:NSNotFound,length:0));await settle(0.2)
                    check(w.data.notes.first{$0.id==b}?.body==bBefore,"late old note input never overwrites newly selected note")
                }else{check(false,"isolation probe has actual native text editor")}
                w.selectNote(a);await settle(0.2)
                if let root=c.panel.contentView,let historyEditor=editors(root).first {
                    _ = c.panel.makeFirstResponder(historyEditor)
                    historyEditor.setMarkedText("历史组合输入",selectedRange:NSRange(location:0,length:0),replacementRange:NSRange(location:NSNotFound,length:0));check(historyEditor.hasMarkedText(),"history fixture actually has pending composition")
                    w.toggleNoteHistory();await settle(0.1)
                    check(w.showingHistory && !w.dirty && w.data.notes.first{$0.id==a}?.body.contains("历史组合输入") == true && disk()?.notes.first{$0.id==a}?.body.contains("历史组合输入") == true,"history callback preserves composed note in real file")
                    if w.showingHistory {w.toggleNoteHistory()};await settle(0.2)
                    if let failedEditor=editors(root).first {
                        _ = c.panel.makeFirstResponder(failedEditor)
                        failedEditor.setMarkedText("历史失败保留",selectedRange:NSRange(location:0,length:0),replacementRange:NSRange(location:NSNotFound,length:0));check(failedEditor.hasMarkedText(),"failed history fixture actually has pending composition")
                        let savedBefore=disk()
                        do {
                            try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:w.directory.path)
                            w.toggleNoteHistory();await settle(0.1)
                            check(!w.showingHistory && w.dirty && !w.error.isEmpty && w.data.notes.first{$0.id==a}?.body.contains("历史失败保留") == true && disk()==savedBefore,"failed history save retains editor context and original file")
                            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:w.directory.path)
                            check(w.flush() && !w.dirty,"history save retry preserves pending original")
                        }catch{try? FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:w.directory.path);check(false,"history save fixture "+error.localizedDescription)}
                    }else{check(false,"failed history fixture has native editor")}
                }else{check(false,"history fixture has native editor")}
                w.selectSection(.tasks);w.showDraft();w.editDraftTitle("未提交的恢复草稿");w.editDraftContext("精确恢复此背景");w.setDraftKind(.decide);w.setDraftDue("tomorrow");w.selectSection(.notes);w.selectNote(b)
                check(w.data.draft.open && !w.dirty && disk()==w.data,"model draft and active note both committed")
                do{try JSONEncoder().encode(w.data).write(to:output.appendingPathComponent("workspace-expected.json"))}catch{check(false,"model snapshot write")}
                await settle();snapshot("model-backed-note-layout")
                let edge=WorkspaceModel(directory:w.directory.appendingPathComponent("history-edge"));edge.newNote()
                if let archived=edge.data.selectedNoteID {
                    edge.archiveNote(archived);for _ in 0..<WorkspaceLimits.openNotes{edge.newNote()};edge.showingHistory=true
                    let selected=edge.data.selectedNoteID;edge.reopenNote(archived)
                    check(edge.showingHistory && edge.data.selectedNoteID==selected && edge.data.notes.first{$0.id==archived}?.archived==true,"failed reopen at tab limit keeps history context")
                    edge.showingHistory=true;edge.newNote();check(edge.showingHistory,"failed new note keeps history context")
                }else{check(false,"history boundary fixture")}
                if let different=edge.data.notes.first(where:{!$0.archived && $0.id != edge.data.selectedNoteID})?.id {
                    edge.showingHistory=true
                    do{try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:edge.directory.path);edge.selectNote(different);check(edge.showingHistory && edge.dirty,"failed selection save keeps history context");try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:edge.directory.path);_ = edge.flush()}catch{try? FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:edge.directory.path);check(false,"selection save failure fixture")}
                }
                edge.close()

            }else{check(false,"model notes created with two IDs")}
            finish()
        }
        if CommandLine.arguments.contains("--utility-restore") {
            let u=c.utilities
            check(u.isolated && !u.clips.enabled,"restart retains off")
            check(u.clips.entries.count==1 && u.clips.entries.first?.text=="保留新版" && u.clips.entries.first?.pinned==true,"cold fixed survives clean")
            c.performMenuOpenForTest();await settle()
            await clickID("tab-剪贴板")
            if let id=u.clips.entries.first?.id {
                await clickID("clip-delete-"+id.uuidString)
                check(u.clips.entries.count==1,"first click does not delete")
                await clickID("clip-delete-"+id.uuidString)
                check(u.clips.entries.isEmpty,"delete confirmed")
            }
            finish()
        }
        if CommandLine.arguments.contains("--utility-check") {
            let u=c.utilities
            guard u.isolated,u.board.name != .general else {check(false,"must isolate");finish()}
            let board=u.board
            func put(_ text:String) {board.clearContents();check(board.setString(text,forType:.string),"named fixture written")}
            c.performMenuOpenForTest();await settle()
            await clickID("tab-剪贴板")
            put("历史不回填");u.tick(force:true)
            check(!u.clips.enabled && u.clips.entries.isEmpty,"default off")
            await clickID("clip-switch");u.tick(force:true)
            check(u.clips.enabled && u.clips.entries.isEmpty,"skip prior contents")
            let secret=NSPasteboardItem()
            secret.setString("不要采集",forType:.string)
            secret.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
            board.clearContents();check(board.writeObjects([secret]),"secret fixture written")
            u.tick(force:true);check(u.clips.entries.isEmpty,"skip concealed")
            put("需要保留");u.tick(force:true);await settle()
            guard let id=u.clips.entries.first?.id else{check(false,"capture named text",String(describing:board.types));finish()}
            await clickID("clip-pin-"+id.uuidString)
            check(u.clips.entries.first?.pinned==true,"pin via button")
            put("普通内容");u.tick(force:true);await settle()
            await nativeText("clip-search","保留")
            check(u.clips.entries.count==2 && !c.model.controlFrames.keys.contains("clip-copy-"+(u.clips.entries.first?.id.uuidString ?? "")),"filter removes ordinary result")
            await clickID("clip-copy-"+id.uuidString)
            check(board.string(forType:.string)=="需要保留" && u.message=="已复制","copy reads back actual text")
            await clickID("clip-edit-"+id.uuidString)
            await nativeText("clip-text","保留新版")
            await clickID("ideas");await clickID("tab-速记");await clickID("tab-剪贴板")
            check(u.editing?.id==id && u.text=="保留新版","edit survives tab change")
            await clickID("clip-save")
            check(u.clips.entries.contains{$0.text=="保留新版"},"edited fixed saved")
            await clickID("clip-clear");check(u.clips.entries.count==2,"first click does not clear")
            await clickID("clip-clear");check(u.clips.entries.count==1 && u.clips.entries.first?.pinned==true,"clear leaves fixed")
            await clickID("clip-switch")
            put("关闭后");u.tick(force:true)
            check(!u.clips.enabled && u.clips.entries.count==1,"off stops capture")
            snapshot("clipboard")
            await clickID("settings")
            check(UtilityModel.loginText(.enabled)=="已开启" && UtilityModel.loginText(.requiresApproval)=="待系统批准" &&
                  UtilityModel.loginText(.notRegistered)=="未开启" && UtilityModel.loginText(.notFound)=="系统未找到应用","login branches")
            check(UtilityModel.loginAction(.notFound)=="前往系统设置" && UtilityModel.loginAction(.requiresApproval)=="前往系统设置","fallback for unavailable service")
            check(UtilityModel.loginAction(.enabled)=="关闭" && UtilityModel.loginAction(.notRegistered)=="开启","direct login options")
            snapshot("login")
            await clickID("update-tab")
            check(c.workspace.showingUpdates,"update settings open")
            await clickID("auto-update")
            check(!UpdatePreferences.load(c.workspace.directory).automatic,"disable automatic checks saved")
            await clickID("auto-update")
            check(UpdatePreferences.load(c.workspace.directory).automatic,"enable automatic checks saved")
            await clickID("check-update")
            check(c.workspace.updates.message=="隔离模式未联网","isolated check offline")
            snapshot("update")
            await clickID("sync-tab")
            check(c.workspace.showingSync && c.workspace.syncSettings==SyncSettings(),"offline settings opens with defaults")
            snapshot("sync")
            await clickID("general-tab")
            check(!c.workspace.showingSync,"general settings accessible")
            do {
                try c.workspace.saveSync(SyncSettings(base:"DemoBase",table:"tblDemo"))
                await clickID("sync-tab")
                await clickID("sync-on")
                check(!c.workspace.syncStatus.enabled,"first click does not authorize")
                await clickID("sync-on")
                check(c.workspace.syncStatus.enabled,"second click enables isolated outbox")
                await clickID("sync-off")
                check(!c.workspace.syncStatus.enabled,"opt out immediately")
                await clickID("general-tab")
            } catch {check(false,"isolated settings fixture")}
            u.toggle()
            check(u.clips.enabled,"prepare fail-stop")
            let beforeOff=try? Data(contentsOf:u.file)
            check(chmod(u.file.deletingLastPathComponent().path,0o500)==0,"block off persistence")
            u.toggle()
            check(!u.clips.enabled && u.message.contains("重启") && (try? Data(contentsOf:u.file))==beforeOff,"failed off stops current collection and warns")
            check(chmod(u.file.deletingLastPathComponent().path,0o700)==0,"allow off retry")
            u.toggle();u.toggle()
            let before=try? Data(contentsOf:u.file)
            check(chmod(u.file.deletingLastPathComponent().path,0o500)==0,"fail writes")
            u.toggle()
            check(!u.clips.enabled && !u.message.isEmpty && before != nil && (try? Data(contentsOf:u.file))==before,"failed enable remains off")
            check(chmod(u.file.deletingLastPathComponent().path,0o700)==0,"restore permission")
            finish()
        }
        if CommandLine.arguments.contains("--progress-cold") {
            let w=c.workspace
            check(w.rewards.choice == .custom && w.rewards.photo.flatMap{NSImage(data:$0)} != nil,"cold restores private image")
            check(w.progress.done==1 && w.progress.total==2 && disk()==w.data,"cold exact day state")
            check(w.data.edit?.fields.title=="重启保留" && w.data.draft.title=="独立新建稿","cold separate drafts")
            w.cancelEdit()
            check(w.data.edit==nil && w.data.items.contains{$0.title=="确认方案范围"},"cancel preserves original")
            w.applyScene(.automatic)
            check((try? RewardPreferences.load(in:w.directory))?.choice == .automatic,"reset persisted")
            finish()
        }
        let progressModel=CommandLine.arguments.contains("--progress-model")
        if progressModel || CommandLine.arguments.contains("--progress-check") {
            let w=c.workspace
            func action(_ id:String,_ direct:()->Void) async {
                if progressModel {direct();await settle()} else {await clickID(id)}
            }
            func title(_ value:String) async {
                if progressModel {w.editDraftTitle(value)} else {await nativeText("draft-title",value)}
            }
            func art()->Bool {c.model.controlFrames["all-done-art"] != nil}
            c.performMenuOpenForTest();await settle()
            check(!art() && !w.progress.complete,"empty not rewarded")
            for (index,name) in ["确认安排","回复课程反馈"].enumerated() {
                await action("new-task"){w.showDraft()}
                await title(name)
                if index==0 {w.setDay(Calendar.current.date(byAdding:.day,value:-1,to:w.now())!)}
                else {await action("draft-due-today"){w.setDraftDue("today")}}
                await action("commit-task"){w.commitDraft()}
            }
            guard w.data.items.count==2 else {check(false,"two tasks created");finish()}
            let a=w.data.items[0].id,b=w.data.items[1].id
            check(w.progress.total==2 && w.progress.done==0,"overdue and today included")
            if !progressModel {
                let before=disk()
                await clickID("search-open")
                check(w.searching,"search opened")
                await nativeText("search-query","未命中")
                check(c.model.controlFrames["search-empty"] != nil,"search empty feedback")
                await nativeText("search-query","课程反馈")
                await clickID("search-result-"+b.uuidString)
                check(c.model.controlFrames["search-detail"] != nil,"expand original task without editing")
                await clickID("search-clear")
                await clickID("search-close")
                check(!w.searching && w.data==before && disk()==before,"search leaves range, draft and disk unchanged")
                for type:NSEvent.EventType in [.keyDown,.keyUp] {
                    if let key=NSEvent.keyEvent(with:type,location:.zero,modifierFlags:[.command],timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:c.panel.windowNumber,context:nil,characters:"f",charactersIgnoringModifiers:"f",isARepeat:false,keyCode:3){NSApp.postEvent(key,atStart:false)}
                }
                await settle()
                check(w.searching,"command F opens search")
                if w.searching {await escape()}
                check(!w.searching && c.machine.state == .expanded,"escape dismisses only search")
            }
            w.showDraft();w.editDraftTitle("独立新建稿");w.hideDraft();await settle()
            await action("priority-"+a.uuidString){w.cyclePriority(a)}
            check(disk()?.items.first?.level == .low,"P1 to P2")
            await action("item-edit-"+a.uuidString){w.editItem(a)}
            await title("确认方案范围")
            await action("draft-P0"){w.setPriority(.high)}
            check(disk()?.edit?.fields.title=="确认方案范围" && disk()?.draft.title=="独立新建稿","independent drafts")
            snapshot("editor")
            let state=w.directory.appendingPathComponent("workspace.sqlite")
            func bytes()->Data? {try? Data(contentsOf:state)}
            let before=bytes()
            check(chmod(w.directory.path,0o500)==0,"edit failure fixture")
            await action("commit-task"){w.commitDraft()}
            check(bytes()==before && w.data.edit != nil && !w.error.isEmpty && w.data.items[0].title=="确认安排","failed save retains edit")
            check(chmod(w.directory.path,0o700)==0,"restore edit permission")
            await action("commit-task"){w.commitDraft()}
            check(disk()?.items.first?.id==a && w.data.items[0].title=="确认方案范围" && w.progress.urgency == .high,"retry same ID P0")
            await settle(0.55);snapshot("today")
            if !progressModel {
                await clickID("stats")
                check(w.showingStats && w.stats?.count("新增")==2,"stats reads two live tasks")
                snapshot("stats")
                await clickID("review-start")
                check(w.reviewing && !w.reviewConfig.local,"review opt-in API preview")
                snapshot("review")
                await clickID("review-submit")
                check(!FileManager.default.fileExists(atPath:w.directory.appendingPathComponent("review.json").path),"empty model rejected before save")
                await clickID("review-local")
                check(w.reviewConfig.local,"manual Ollama choice")
                if ProcessInfo.processInfo.environment["LITEISLAND_TEST_OLLAMA"]=="1" {
                    await clickID("review-submit")
                    for _ in 0..<100 {
                        if c.model.controlFrames["review-facts"] != nil {break}
                        await settle(0.2)
                    }
                    check(c.model.controlFrames["review-facts"] != nil,"local inference rendered")
                    snapshot("review-result")
                    await clickID("review-facts")
                    await clickID("review-back")
                    await clickID("review-start")
                }
                await clickID("review-api")
                await clickID("review-back")
                check(!w.reviewing && w.showingStats,"return to statistics")
                await clickID("stats-year")
                check(w.annual && w.stats?.events.isEmpty==false,"annual breakdown")
                await clickID("stats-prev")
                check(w.offset == -1 && w.stats?.events.isEmpty==true,"previous year empty")
                await clickID("stats-next")
                check(w.offset==0,"next period")
                await clickID("stats-week")
                check(!w.annual && w.stats?.count("新增")==2,"week again")
                await clickID("tab-待我处理")
                check(!w.showingStats,"tasks restored after stats")
            }
            if progressModel {
                c.send(.dismiss);await settle()
                c.send(.hoverEntered);await settle()
                snapshot("hover")
                check(c.machine.state == .preview && c.model.controlFrames["expand-all"]?.maxY ?? .infinity <= c.panel.frame.height,"two rows leave room for preview action")
                c.send(.click);await settle()
            }
            await action("item-toggle-"+b.uuidString){w.toggleItem(b)}
            await settle(0.55);snapshot("half")
            check(w.progress.done==1 && !art() && w.progress.urgency == .high,"overdue blocks reward")
            await action("item-view-"+a.uuidString){w.selectItem(a)}
            let half=bytes()
            check(chmod(w.directory.path,0o500)==0,"last completion failure fixture")
            await action("detail-toggle"){w.toggleItem(a)}
            check(half != nil && bytes()==half && w.progress.done==1 && !art() && !w.error.isEmpty,"no false completion on write failure")
            check(chmod(w.directory.path,0o700)==0,"restore directory permission")
            await action("detail-toggle"){w.toggleItem(a)}
            await settle(0.6)
            check(w.progress.complete && w.progress.done==2 && art() && disk()==w.data,"last detail completion immediately shows reward")
            snapshot("complete")
            func checkArt(_ name:String) {
                let url=output.appendingPathComponent(name+".png")
                guard let data=try? Data(contentsOf:url),let image=NSBitmapImageRep(data:data) else {
                    check(false,"art snapshot exists "+name);return
                }
                let y = Int(Double(image.pixelsHigh) * (name=="complete" ? 0.64:0.55))
                let center=image.pixelsWide/2
                let samples=stride(from:center-65,to:center+65,by:5).compactMap{image.colorAt(x:$0,y:y)}
                check(samples.filter{$0.alphaComponent > 0.9}.count>18 && Set(samples).count>5,"actual image pixels "+name)
            }
            checkArt("complete")
            await action("settings"){w.toggleSettings()}
            for choice in [SceneChoice.flower,.star,.kitten] {
                await action("scene-"+choice.rawValue){w.applyScene(choice)}
                check(w.settingsOpen && w.scene==choice && w.rewards.choice==choice,"fixed choice "+choice.rawValue)
                snapshot(choice.rawValue);checkArt(choice.rawValue)
            }
            await action("reset-scene"){w.applyScene(.automatic)}
            check(w.rewards.choice == .automatic,"reset to timed")
            let realClock=w.now
            for (hour,choice) in [(11,SceneChoice.flower),(12,.star),(17,.star),(18,.kitten)] {
                let sample=Calendar.current.date(bySettingHour:hour,minute:0,second:0,of:realClock())!
                w.now={sample}
                check(w.scene==choice,"automatic scene hour "+String(hour))
            }
            w.now=realClock
            let artwork=Bundle.main.url(forResource:"Completion",withExtension:"png") ?? output.appendingPathComponent("flower.png")
            if FileManager.default.fileExists(atPath:artwork.path) {
                let url=artwork
                let input=output.appendingPathComponent("import.png")
                do {
                    let data=try Data(contentsOf:url)
                    try data.write(to:input)
                    w.applyScene(.custom,url:input)
                    try FileManager.default.removeItem(at:input)
                }catch{check(false,"movable input fixture")}
                check(!FileManager.default.fileExists(atPath:input.path),"original removed before restart")
                if let photo=w.rewards.photo, let bitmap=NSBitmapImageRep(data:photo),
                   let jpeg=bitmap.representation(using:.jpeg,properties:[:]) {
                    do {
                        try jpeg.write(to:input)
                        let normalized=try RewardPreferences.imported(input)
                        check(NSImage(data:normalized) != nil,"JPEG content accepted and normalized")
                        try Data(count:10*1024*1024+1).write(to:input)
                        check((try? RewardPreferences.imported(input))==nil,"reject oversize input")
                        try FileManager.default.removeItem(at:input)
                    } catch {check(false,"JPEG fixture "+error.localizedDescription)}
                }else{check(false,"JPEG fixture available")}
                let saved=w.rewards.photo
                check(saved != nil && w.scene == .custom,"import PNG and persist")
                let prefs=w.directory.appendingPathComponent("reward.plist")
                let valid=try? Data(contentsOf:prefs)
                check(chmod(w.directory.path,0o500)==0,"preferences failure fixture")
                w.applyScene(.star)
                check(w.rewards.choice == .custom && !w.rewardError.isEmpty && valid != nil && valid==(try? Data(contentsOf:prefs)),"failed settings save keeps custom")
                check(chmod(w.directory.path,0o700)==0,"restore preferences permission")
                w.applyScene(.custom,url:state)
                check(!w.rewardError.isEmpty && saved==w.rewards.photo && w.scene == .custom,"reject bad image keep last")
            }else{check(false,"builtin asset present")}
            await settle()
            await action("settings"){w.toggleSettings()}
            await action("see-completed"){w.selectRange(.completed)}
            await action("item-toggle-"+a.uuidString){w.toggleItem(a)}
            await action("range-today"){w.selectRange(.today)}
            check(!art() && w.progress.done==1 && w.progress.total==2 && w.data.items.first?.completedAt==nil,"reopen removes reward")
            w.editItem(a);w.editDraftTitle("重启保留")
            finish()
        }
        if CommandLine.arguments.contains("--input-smoke") {
            c.performMenuOpenForTest();await settle();await clickID("new-task")
            await nativeText("draft-title","原生输入测试");await nativeText("draft-context","原始背景")
            await clickID("commit-task")
            check(c.workspace.data.items.count==1 && c.workspace.data.items.first?.context=="原始背景","strict native input smoke creates task with correct context")
            do {
                try JSONEncoder().encode(c.workspace.data).write(to:output.appendingPathComponent("input-state.json"))
                let context:[String:Any]=["application_active":NSApp.isActive,"window_key":c.panel.isKeyWindow,"can_become_key":c.panel.canBecomeKey,"source":"actual input attempt, before cleanup"]
                try JSONSerialization.data(withJSONObject:context,options:[.prettyPrinted,.sortedKeys]).write(to:output.appendingPathComponent("input-context.json"))
            }catch{check(false,"strict input evidence write")}
            finish()
        }
        check(c.machine.state == .compact && c.panel.isVisible,"native initial compact")
        check(c.panel.frame.maxY == c.screen.frame.maxY,"native top anchored")
        snapshot("01-compact")
        let frontBefore=NSWorkspace.shared.frontmostApplication?.processIdentifier
        mouse(.mouseMoved,NSPoint(x:25,y:c.panel.frame.height-14),c.panel);await settle()
        check(c.machine.state == .preview,"native hover opens preview")
        check(NSWorkspace.shared.frontmostApplication?.processIdentifier==frontBefore && !c.panel.isKeyWindow,"frontmost snapshot unchanged and panel not key (cross-app focus NOT_RUN)")
        snapshot("02-preview")
        mouse(.mouseMoved,NSPoint(x:-10,y:-10),c.panel);await settle(0.1)
        check(c.machine.state == .preview,"native leave grace period")
        mouse(.mouseMoved,NSPoint(x:20,y:80),c.panel);await settle(0.4)
        check(c.machine.state == .preview,"native reenter cancels pending close")
        mouse(.mouseMoved,NSPoint(x:-10,y:-10),c.panel);await settle(0.45)
        check(c.machine.state == .compact,"native leave closes preview")
        await click(NSPoint(x:25,y:c.panel.frame.height-16),c.panel)
        check(c.machine.state == .expanded,"native compact click expands")
        snapshot("03-expanded")
        mouse(.mouseMoved,NSPoint(x:-10,y:-10),c.panel);await settle(0.45)
        check(c.machine.state == .expanded,"native expanded persists on leave")
        await clickID("ideas");await clickID("tab-速记");check(c.workspace.data.selectedSection == .notes,"native notes tab")
        await clickID("tab-剪贴板");check(c.workspace.data.selectedSection == .clipboard,"native clipboard tab")
        await clickID("tab-待我处理");check(c.workspace.data.selectedSection == .tasks,"native tasks tab")
        await clickID("collapse");check(c.machine.state == .compact,"native collapse button")
        mouse(.mouseMoved,NSPoint(x:25,y:18),c.panel);await settle();await clickID("expand-all")
        check(c.machine.state == .expanded,"native expand-all button")
        await escape();check(c.machine.state == .compact,"native Escape closes")
        c.performMenuOpenForTest();await settle();check(c.machine.state == .expanded,"real NSMenu action opens")
        let other=NSPanel(contentRect:NSRect(x:50,y:100,width:220,height:100),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        let button=NSButton(title:"隔离测试窗口",target:nil,action:nil);button.frame=NSRect(x:0,y:0,width:220,height:100);other.contentView=button;other.orderFrontRegardless()
        await click(NSPoint(x:50,y:50),other)
        check(c.machine.state == .compact,"native other-window click closes via local monitor")
        other.orderOut(nil)
        check(c.model.notice.isEmpty,"global key registration succeeds",c.model.notice)
        check(c.dispatchNativeHotKeyForTest()==noErr,"real Carbon event handler dispatch")
        await settle();check(c.machine.state == .expanded,"Carbon callback opens same panel")
        _=c.dispatchNativeHotKeyForTest();await settle();check(c.machine.state == .compact,"Carbon callback toggles closed")
        for (index,screen) in NSScreen.screens.enumerated(){
            c.performMenuScreenForTest(index);await settle()
            check(c.screen.localizedName==screen.localizedName && c.panel.frame.maxY==screen.frame.maxY,"native screen menu anchor "+screen.localizedName)
            check(!c.interactive(NSPoint(x:c.panel.frame.minX-1,y:c.panel.frame.midY)),"native outside frame excluded "+screen.localizedName)
            if !screen.notchMetrics.hasPhysicalNotch {
                let f=c.panel.frame
                check(c.model.notchWidth == 0 && f.width == 128 && abs(f.midX-screen.frame.midX)<1,"flat centered compact")
                check(!c.interactive(NSPoint(x:f.minX+1,y:f.maxY-1)),"flat transparent top corner")
                check([12,f.width/2,f.width-12].allSatisfy{c.interactive(NSPoint(x:f.minX+$0,y:f.midY))},"flat ring text count hit")
                let original=c.workspace.data
                let now=Date(), today=DayKey.key(now,timeZone:.autoupdatingCurrent)
                for done in [0,2,4,6,8] {
                    c.workspace.data.items=(0..<8).map { i in
                        PendingItem(title:"事项 "+String(i+1),dueDay:today,status:i<done ? .done : .pending,
                                    priority:i<4 ? .high : (i<6 ? .normal : .low),completedAt:i<done ? now : nil)
                    }
                    await settle(0.35)
                    check(c.workspace.progress.done==done && c.workspace.pendingCount==8-done,"flat data "+String(done))
                    snapshot("flat-"+String(done))
                }
                c.workspace.data.items=(0..<500).map {PendingItem(title:String($0))}
                await settle(0.35);snapshot("flat-500")
                c.workspace.data.items=(0..<500).map {PendingItem(title:String($0),dueDay:today,status:.done,completedAt:now)}
                await settle(0.35);snapshot("flat-done-500")
                c.workspace.data=original
                c.setHover(true)
                c.pollPointer(at:NSPoint(x:f.minX-500,y:f.midY))
                await settle(0.5)
                check(c.machine.state == .compact,"flat fast exit between poll ticks")
                c.send(.dismiss)
                let wasActive=NSApp.isActive
                c.pollPointer(at:NSPoint(x:f.midX,y:f.midY));await settle()
                check(c.machine.state == .preview && c.panel.frame.width==380 && NSApp.isActive==wasActive,"flat hover preview without activation")
                snapshot("flat-preview")
                await clickID("expand-all")
                check(c.machine.state == .expanded && c.panel.frame.width==640,"flat preview button opens")
                snapshot("flat-expanded")
                c.pollPointer(at:NSPoint(x:f.minX-500,y:f.midY))
                await escape();check(c.machine.state == .compact,"flat escape restores compact")
            }
            let sameWindow=c.panel.windowNumber
            await click(NSPoint(x:25,y:c.panel.frame.height-16),c.panel)
            check(c.machine.state == .expanded && c.panel.windowNumber == sameWindow && c.panel.frame.maxY == screen.frame.maxY,"native actual click on screen "+screen.localizedName)
            if screen.notchMetrics.hasPhysicalNotch {check(!c.interactive(NSPoint(x:screen.notchMetrics.frameInScreen.midX,y:screen.frame.maxY-10)),"physical camera excluded from mouse interaction")}
            let frame=c.panel.frame
            let points:[(NSPoint,Bool,String)]=[(NSPoint(x:frame.minX+40,y:frame.midY),true,"inside"),(NSPoint(x:frame.minX+1,y:frame.minY+1),false,"transparent corner"),(NSPoint(x:frame.minX-1,y:frame.midY),false,"outside")]
            for (point,inside,label) in points{c.pollPointer(at:point);check(c.panel.ignoresMouseEvents == !inside,"native pointer-to-click-through "+label+" "+screen.localizedName)}
            if screen.notchMetrics.hasPhysicalNotch{c.pollPointer(at:NSPoint(x:screen.notchMetrics.frameInScreen.midX,y:screen.frame.maxY-10));check(c.panel.ignoresMouseEvents,"native camera pointer ignores mouse")}
            c.send(.dismiss)
        }
        if let flat=NSScreen.screens.first(where:{!$0.notchMetrics.hasPhysicalNotch}),
           let built=NSScreen.screens.first(where:{$0.notchMetrics.hasPhysicalNotch}) {
            let all=NSScreen.screens
            func select(_ s:NSScreen) {
                if let i=all.firstIndex(where:{$0.stableDisplayID==s.stableDisplayID}) {c.performMenuScreenForTest(i)}
            }
            func visit(_ s:NSScreen,_ start:Double) {
                for tick in 0...14 {
                    c.pollPointer(at:NSPoint(x:s.frame.midX,y:s.frame.maxY-3),now:start+Double(tick)/10)
                }
            }
            let identity=c.panel.windowNumber
            select(built)
            check(!c.interactive(NSPoint(x:built.frame.midX,y:built.frame.maxY)),"P8 camera excludes absolute top")
            select(flat)
            check(c.interactive(NSPoint(x:flat.frame.midX,y:flat.frame.maxY)),"P8 flat accepts absolute top")
            select(built)
            c.workspace.choosingImage=true
            visit(flat,0)
            c.workspace.choosingImage=false
            check(c.screen==built,"P8 image chooser inhibits following")
            visit(flat,2)
            check(c.screen==flat && c.panel.windowNumber==identity && !c.panel.isKeyWindow,"P8 dwell single panel")
            c.send(.dismiss)
            c.togglePin()
            check(c.pinnedID != nil && DisplayPin(directory:c.workspace.directory).load()==flat.displayUUID,"P8 saved external pin")
            visit(built,4)
            check(c.screen==flat,"P8 pin inhibits dwell")
            c.toggleFromKey(at:NSPoint(x:built.frame.midX,y:built.frame.midY))
            check(c.screen==flat && c.machine.state == .expanded,"P8 pinned shortcut stays")
            c.send(.dismiss)
            c.screenProvider={ [built] }
            c.updateScreen()
            check(c.screen==built && c.pinnedID==flat.displayUUID,"P8 simulated disconnect keeps pin")
            c.screenProvider={ all }
            c.updateScreen()
            check(c.screen==flat,"P8 simulated reconnect restores pin")
            c.togglePin()
            check(c.pinnedID==nil && DisplayPin(directory:c.workspace.directory).load()==nil,"P8 unpin")
            c.toggleFromKey(at:NSPoint(x:built.frame.midX,y:built.frame.midY))
            check(c.screen==built && c.machine.state == .expanded,"P8 automatic key follows pointer")
            c.workspace.showDraft()
            await settle()
            await clickID("draft-title")
            if let input=c.panel.firstResponder as? NSTextView {
                input.setMarkedText("组合输入",selectedRange:NSRange(location:0,length:0),
                                    replacementRange:NSRange(location:NSNotFound,length:0))
                check(input.hasMarkedText(),"P8 native marked input started")
                visit(flat,5)
                c.toggleFromKey(at:NSPoint(x:flat.frame.midX,y:flat.frame.midY))
                check(input.hasMarkedText() && c.screen==built && c.machine.state == .expanded &&
                      c.panel.firstResponder === input,"P8 composition survives hover and shortcut")
                input.unmarkText()
                await settle()
            } else { check(false,"P8 native marked input requires focused editor") }
            c.workspace.editDraftTitle("切屏草稿")
            let draft=c.workspace.data.draft
            visit(flat,6)
            select(flat)
            check(c.screen==built && c.workspace.data.draft==draft,"P8 editing blocks dwell and manual relocation")
            c.screenProvider={ [flat] }
            c.updateScreen()
            check(c.screen==flat && c.workspace.data.draft==draft && c.panel.windowNumber==identity,"P8 removed display retains editor")
            c.screenProvider={ all }
            c.workspace.data.draft=TaskDraft()
            c.send(.dismiss)
            c.updateScreen()
            select(built)
            for notification in [NSWorkspace.didWakeNotification,NSWorkspace.activeSpaceDidChangeNotification] {
                for i in 0...9 { c.pollPointer(at:NSPoint(x:flat.frame.midX,y:flat.frame.maxY-4),now:10+Double(i)/10) }
                NSWorkspace.shared.notificationCenter.post(name:notification,object:nil)
                await settle()
                for i in 10...14 { c.pollPointer(at:NSPoint(x:flat.frame.midX,y:flat.frame.maxY-4),now:10+Double(i)/10) }
                check(c.screen==built,"P8 simulated workspace event resets dwell "+notification.rawValue)
            }
            c.updateScreen()
            let down=NSPoint(x:26,y:16)
            mouse(.leftMouseDown,down,c.panel)
            mouse(.leftMouseDragged,NSPoint(x:down.x+3,y:down.y+1),c.panel)
            mouse(.leftMouseUp,NSPoint(x:down.x+3,y:down.y+1),c.panel)
            await settle()
            check(c.machine.state == .expanded,"P8 tiny pointer jitter remains a click")
            await escape()
            mouse(.leftMouseDown,down,c.panel)
            mouse(.leftMouseDragged,NSPoint(x:down.x+56,y:down.y-80),c.panel)
            await settle()
            check(c.panel.frame.maxY < built.frame.maxY,"P8 drag follows movement")
            await escape()
            mouse(.leftMouseUp,down,c.panel)
            await settle()
            check(c.screen==built && c.panel.frame.maxY==built.frame.maxY && c.machine.state == .compact,
                  "P8 cancel restores original anchor without click")
        }
        let retained=c.screenMenuItemForTest(0);let originalFirst=NSScreen.screens.first?.stableDisplayID
        let reversed=Array(NSScreen.screens.reversed());c.screenProvider={reversed}
        NotificationCenter.default.post(name:NSApplication.didChangeScreenParametersNotification,object:nil);await settle()
        check(c.screenMenuTitlesForTest() == reversed.map{"显示在："+$0.localizedName},"native topology notification rebuilds screen menu")
        c.performMenuScreenForTest(0);await settle();check(c.screen.stableDisplayID==reversed.first?.stableDisplayID,"reordered menu selects stable display identity")
        if let retained{c.chooseScreen(retained);check(c.screen.stableDisplayID==originalFirst,"retained screen menu item uses identity not stale index")}
        c.screenProvider={NSScreen.screens};NotificationCenter.default.post(name:NSApplication.didChangeScreenParametersNotification,object:nil);await settle()

        c.performMenuOpenForTest();await settle()
        let duplicate=Process();duplicate.executableURL=URL(fileURLWithPath:CommandLine.arguments[0]);duplicate.arguments=["--self-test","--expect-duplicate"];let duplicatePipe=Pipe();duplicate.standardOutput=duplicatePipe;duplicate.standardError=duplicatePipe
        do{try duplicate.run();duplicate.waitUntilExit();check(duplicate.terminationStatus==2,"actual second native app instance refuses same data root")}catch{check(false,"second native process probe "+error.localizedDescription)}
        for kind in ItemKind.allCases {
            await clickID("new-task");await nativeText("draft-title","界面-"+kind.label);await nativeText("draft-context","这是"+kind.label+"的原始背景")
            await clickID("draft-kind-"+kind.rawValue);await clickID("draft-due-today");await clickID("commit-task")
            check(c.workspace.data.items.contains{$0.title=="界面-"+kind.label && $0.kind==kind && $0.context=="这是"+kind.label+"的原始背景"},"native add "+kind.label)
        }
        check(c.workspace.data.items.count==3 && disk()?.items==c.workspace.data.items,"three kinds committed to real file once each")
        await clickID("new-task");await clickID("commit-task")
        check(c.workspace.data.items.count==3 && c.workspace.data.draft.open,"empty native submit creates no item")
        await clickID("hide-draft");await clickID("range-week")
        check(c.workspace.visibleItems.count==3,"native week uses same three source records")
        await clickID("range-inbox");check(c.workspace.visibleItems.isEmpty,"native inbox excludes dated items")
        await clickID("new-task");await nativeText("draft-title","无日期事项");await clickID("draft-due-none");await clickID("commit-task")
        check(c.workspace.visibleItems.count==1 && c.workspace.visibleItems.first?.dueDay==nil,"native undated item appears only in inbox")
        await clickID("range-today")
        if let first=c.workspace.visibleItems.first {
            await clickID("item-view-"+first.id.uuidString);check(c.workspace.selectedItem?.id==first.id && c.workspace.selectedItem?.context==first.context,"native detail shows original background and identity")
            await clickID("detail-toggle");check(c.workspace.data.items.first{$0.id==first.id}?.status == .done,"native detail marks local done")
            await clickID("back-to-list");await clickID("range-completed");check(c.workspace.visibleItems.map(\.id)==[first.id],"native completed view shares original identity")
            await clickID("item-toggle-"+first.id.uuidString);check(c.workspace.data.items.first{$0.id==first.id}?.status == .pending,"native row reopens same record")
        }else{check(false,"native created task baseline exists")}
        await clickID("range-today");snapshot("04-populated-tasks")
        await clickID("ideas");await clickID("tab-速记");await clickID("new-note")
        let noteA=c.workspace.data.selectedNoteID
        await nativeText("note-title","速记A");await nativeText("note-body","A 的独立原文\n第二行保留")
        await clickID("new-note");let noteB=c.workspace.data.selectedNoteID
        await nativeText("note-title","速记B");await nativeText("note-body","B 的独立原文")
        if let noteA,let noteB {
            check(noteA != noteB && c.workspace.data.notes.first{$0.id==noteA}?.body=="A 的独立原文\n第二行保留" && c.workspace.selectedNote?.body=="B 的独立原文","native A B note edits isolated")
            await clickID("note-tab-"+noteA.uuidString);await clickID("collapse");c.performMenuOpenForTest();await settle()
            check(c.workspace.selectedNote?.id==noteA && c.workspace.selectedNote?.body=="A 的独立原文\n第二行保留","native collapse reopen retains note editor content")
            await clickID("note-tab-"+noteB.uuidString);await clickID("note-close-"+noteA.uuidString)
            check(c.workspace.data.selectedNoteID==noteB && c.workspace.data.notes.first{$0.id==noteA}?.archived==true,"closing neighboring tab keeps selected UUID")
            await clickID("note-history");await clickID("note-reopen-"+noteA.uuidString)
            check(c.workspace.selectedNote?.id==noteA && c.workspace.selectedNote?.body=="A 的独立原文\n第二行保留","native history restores archived original note")
            await clickID("note-tab-"+noteB.uuidString);await clickID("note-convert")
            let linked=c.workspace.data.items.first{$0.sourceNoteID==noteB};let linkedCount=c.workspace.data.items.count
            check(linked?.context=="B 的独立原文" && c.workspace.data.selectedSection == .tasks,"native note conversion preserves source and opens task")
            await clickID("ideas");await clickID("tab-速记");await clickID("note-convert")
            check(c.workspace.data.items.count==linkedCount,"native repeat note conversion creates no duplicate")
            await clickID("ideas");await clickID("tab-速记");await nativeText("note-body","B 修改后的独立原文");await clickID("note-convert")
            check(c.workspace.data.items.count==linkedCount+1 && c.workspace.data.items.filter{$0.sourceNoteID==noteB}.count==2,"native modified note revision converts separately")
            await clickID("ideas");await clickID("tab-速记");await nativeText("note-body",String(repeating:"长",count:5001));let beforeLong=c.workspace.data.items.count;await clickID("note-convert")
            check(c.workspace.data.items.count==beforeLong && c.workspace.selectedNote?.body.count==5001 && !c.workspace.error.isEmpty,"native overlong conversion rejects without losing note")
            await nativeText("note-body","B 写失败前的已保存内容")
            let oldDisk=disk()
            do {
                try FileManager.default.setAttributes([.posixPermissions:0o500],ofItemAtPath:c.workspace.directory.path)
                await nativeText("note-body","B 写失败时必须保留的新内容")
                check(c.workspace.dirty && !c.workspace.error.isEmpty && c.workspace.selectedNote?.body=="B 写失败时必须保留的新内容","native failed save keeps exact visible input and error")
                check(disk()==oldDisk,"native failed save preserves prior complete disk state")
                await clickID("collapse");check(c.machine.state == .expanded,"native unsaved input blocks collapse")
                c.performMenuQuitForTest();await settle();check(c.workspace.dirty && c.panel.isVisible,"actual NSMenu quit refused while save fails")
                try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:c.workspace.directory.path)
                await clickID("retry-save")
                check(!c.workspace.dirty && c.workspace.error.isEmpty && disk()?.notes.first{$0.id==noteB}?.body=="B 写失败时必须保留的新内容","native retry commits preserved input after recovery")
            }catch{try? FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:c.workspace.directory.path);check(false,"native write-failure fixture "+error.localizedDescription)}
            snapshot("05-populated-notes")
            await clickID("tab-待我处理");await clickID("new-task");await nativeText("draft-title","恢复用的未提交草稿");await nativeText("draft-context","这段背景应在新进程中继续存在");await clickID("draft-kind-decide");await clickID("draft-due-tomorrow")
            await clickID("ideas");await clickID("tab-速记")
            check(c.workspace.data.draft.open && c.workspace.data.draft.title=="恢复用的未提交草稿" && c.workspace.data.selectedNoteID==noteB,"native unfinished draft and selected note retained together")
            do{try JSONEncoder().encode(c.workspace.data).write(to:output.appendingPathComponent("workspace-expected.json"));check(!c.workspace.dirty && disk()==c.workspace.data,"native final snapshot equals committed store")}
            catch{check(false,"native restore fixture write "+error.localizedDescription)}
        }else{check(false,"native note creation produced two identities")}
        c.close();check(!c.panel.isVisible,"native close removes panel")
        var replacement:EventHotKeyRef?
        let released=RegisterEventHotKey(UInt32(kVK_Space),UInt32(controlKey|optionKey),EventHotKeyID(signature:0x54535430,id:8),GetApplicationEventTarget(),0,&replacement)
        check(released==noErr,"native close releases global key",String(released));if let replacement{UnregisterEventHotKey(replacement)}
        finish()
    }
}
