import SwiftUI

extension WorkspaceModel {
    var book:DailyBook { island.daily ?? DailyBook() }
    var unread:Bool { !readyDay.isEmpty && readyDay != book.seen }
    @discardableResult func updateBook(_ action:(inout DailyBook)throws->Void)->Bool {
        let ok=updateIsland { state in
            var next=state.daily ?? DailyBook()
            try action(&next)
            state.replaceBook(next,now:now())
        }
        if ok && island.awardSync != nil {scheduleDelivery()}
        return ok
    }
    func journalPage(_ day:String,rows:[PendingItem],weekly:Int)->DailyBook.Page {
        let count=rows.count
        var prefs=diary
        let context=DiaryContext(scope:"day/"+day,completed:count,cleared:false,kept:0)
        let scene=prefs.pick(context,day:day,hour:21,sunday:false)
        let greeting=book.provider==islandProvider ? book.messages[day+book.facts(count)]:nil
        return .init(count:count,high:rows.filter{$0.level == .high}.count,weekly:weekly,
                     names:rows.prefix(2).map{String($0.title.prefix(45))}.joined(separator:"」、「"),
                     scene:scene,greeting:greeting ?? (book.tone == .warm ? scene.line:book.local(count)))
    }
    func archiveDays(through yesterday:String) {
        let dates=data.items.filter{$0.status == .done && $0.completedAt != nil}
        let rows=Dictionary(grouping:dates){DayKey.key($0.completedAt!,timeZone:timeZone)}
        var days=Set(rows.keys)
        days.formUnion((book.lines ?? [:]).keys)
        var pages=book.archive ?? [:]
        let oldCount=pages.count
        var calendar=Calendar(identifier:.iso8601)
        calendar.timeZone=timeZone
        var week="",total=0
        for day in days.union(pages.keys).sorted() where day<=yesterday {
            let parts=day.split(separator:"-").compactMap{Int($0)}
            guard parts.count==3,let stamp=calendar.date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2])) else{continue}
            let end=DayKey.weekEnd(stamp,timeZone:timeZone)
            if week != end {week=end;total=0}
            total+=pages[day]?.count ?? rows[day]?.count ?? 0
            if pages[day]==nil {
                let items=(rows[day] ?? []).sorted{$0.completedAt! > $1.completedAt!}
                pages[day]=journalPage(day,rows:items,weekly:total)
            }
        }
        readyDay=pages.keys.filter{$0<=yesterday}.max() ?? ""
        if oldCount != pages.count || (!readyDay.isEmpty && readyDay != book.lastDay) {
            updateBook{$0.archive=pages;$0.lastDay=readyDay}
        }
    }
    func rollDay() {
        guard !readOnly else{return}
        let stamp=now()
        let yesterday=DayKey.addingDays(-1,to:stamp,timeZone:timeZone)
        archiveDays(through:yesterday)
        if !readyDay.isEmpty && unread {prepareGreeting(readyDay)}
    }
    func refreshDailyWork() {
        rollDay()
        guard !readOnly,book.recognizer != nil,let latest=data.items.compactMap(\.completedAt).filter({$0<now() && DayKey.key($0,timeZone:timeZone)<DayKey.key(now(),timeZone:timeZone)}).max() else{return}
        recognize(DayKey.key(latest,timeZone:timeZone))
    }
    func openDaily() {
        openPage(.daily)
        guard page == .daily else{return}
        selectDay(unread ? readyDay : reportDay.isEmpty ? DayKey.key(now(),timeZone:timeZone):reportDay)
    }
    func selectDay(_ day:String) {
        reportDay=day
        if day==readyDay && unread { updateBook{$0.seen=day} }
        if book.archive?[day]==nil {prepareGreeting(day)}
    }
    var pendingAwardDay:String? {
        guard let suggestions=book.suggestions,book.recognizer==islandProvider else{return nil}
        return suggestions.keys.sorted(by:>).first { day in
            guard suggestions[day]?.selected.contains(where:{book.parent($0.id)==nil})==true else{return false}
            return validSuggestions(day) != nil
        }
    }
    func openAwards(_ candidate:String?=nil) {
        openPage(.awards)
        guard page == .awards else{return}
        let latest=data.items.compactMap(\.completedAt).max() ?? now()
        selectAwardDay(candidate ?? (awardDay.isEmpty ? DayKey.key(latest,timeZone:timeZone):awardDay))
    }
    func selectAwardDay(_ day:String) {
        awardDay=day
        recognize(day)
    }
    func toggleGreeting(_ enable:Bool) {
        let config=islandProvider
        guard !enable || authorizeProvider() else{return}
        if updateBook({$0.provider=enable ? config:nil;$0.messages.removeAll()}) {
            messageJob?.cancel()
            islandMessage=""
        }
    }
    func prepareGreeting(_ day:String) {
        let n=book.archive?[day]?.count ?? book.rows(data.items,day,timeZone).count
        let facts=book.facts(n)
        let key=day+facts
        guard n>0,let config=book.provider,config==islandProvider,book.messages[key]==nil else{return}
        messageJob?.cancel()
        let secret=config.local ? "":reviewKey
        messageJob=Task { @MainActor in
            do {
                try Task.checkCancellation()
                guard config==islandProvider,config==book.provider else{return}
                let req=try config.request(facts:facts,key:secret,instruction:ReviewConfig.greetingInstruction)
                let reply=try await config.decode(islandFetch(req))
                guard !Task.isCancelled,config==islandProvider,config==book.provider else{return}
                updateBook { book in
                    let line=String(reply.prefix(60))
                    book.messages[key]=line
                    if day==readyDay && day != book.seen {book.archive?[day]?.greeting=line}
                }
            } catch {
                if !Task.isCancelled {islandMessage="AI 寄语不可用，使用本地文案"}
            }
        }
    }
}

struct DailyGlow:View {
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var moving=false
    var body:some View {
        Capsule().strokeBorder(AngularGradient(colors:[.mint.opacity(0.3),.yellow,.white,.cyan,.mint.opacity(0.3)],
             center:.center,angle:.degrees(moving ? 360:0)),lineWidth:2)
            .onAppear {if !reduced {withAnimation(.linear(duration:9).repeatForever(autoreverses:false)){moving=true}}}
    }
}

struct DailyView:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    var awards:Bool {w.page == .awards}
    var day:String {awards ? w.awardDay:w.reportDay}
    @State private var category="全部"
    @State private var query=""
    private var matches:[Keepsake] {
        w.book.groups.filter { group in
            if let selected {return group.id==selected}
            guard category=="全部" || group.category==category else{return false}
            return query.isEmpty || ([group.displayName,group.project ?? "",group.purpose]+group.sources.map(\.title)+(group.tags ?? []))
                .contains{$0.localizedCaseInsensitiveContains(query)}
        }
    }
    private func field(_ group:Keepsake,_ key:WritableKeyPath<Keepsake,String?>)->Binding<String> {
        Binding(get:{group[keyPath:key] ?? ""},set:{w.editAward(group.id,key,$0)})
    }
    @State private var section=0
    @State private var selected:UUID?
    @State private var creating=false
    @State private var growing:Keepsake?
    @State private var library=false
    @State private var merging:PendingItem?
    var today:String {DayKey.key(w.now(),timeZone:w.timeZone)}
    var yesterday:String {DayKey.addingDays(-1,to:w.now(),timeZone:w.timeZone)}
    var days:[String] {
        var keys=Set(w.data.items.compactMap { $0.completedAt.map{DayKey.key($0,timeZone:w.timeZone)} })
        keys.formUnion([today,yesterday,day])
        if !awards {
            keys.formUnion((w.book.archive ?? [:]).keys)
            keys.formUnion((w.book.lines ?? [:]).keys)
        }
        return keys.sorted(by:>)
    }
    var rows:[PendingItem] {w.book.rows(w.data.items,day,w.timeZone)}
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if awards && !creating && growing==nil && !library && merging==nil {
                HStack {
                    ForEach(0..<3,id:\.self){i in
                        Button(["展柜","时间轴","待确认"][i]){section=i}
                            .padding(.horizontal,12).padding(.vertical,6)
                            .background(.white.opacity(section==i ? 0.85:0),in:Capsule())
                            .uiAnchor("growth-tab-"+String(i),model:panel)
                    }
                    Spacer()
                    Button("＋记录成果"){selected=nil;creating=true}.foregroundStyle(.blue).uiAnchor("new-award",model:panel)
                }
            }
            if awards && section==0 && !creating && growing==nil && !library {
                Cabinet(w:w,panel:panel){id in selected=id;library=true}
            } else if awards && section==1 && !creating && growing==nil && !library {
                GrowthHistory(book:w.book,today:today){selected=$0;library=true}
            } else if awards && (creating || growing != nil) {
                GrowthForm(w:w,panel:panel,target:growing){creating=false;growing=nil;library=true}
            } else if awards && library {
                HStack {
                    Text("成果库 · "+String(w.book.groups.count)).font(.headline)
                    Picker("",selection:$category) {
                        ForEach(["全部"]+IdeaTarget.allowed,id:\.self){Text($0)}
                    }.labelsHidden().frame(width:82)
                    if selected != nil {Button("全部成果"){selected=nil}}
                    else {TextField("搜索名称、项目、用途或标签",text:$query).textFieldStyle(.roundedBorder)}
                    Spacer()
                    Button("＋记录成果"){selected=nil;query="";category="全部";creating=true}
                    Button("返回"){selected=nil;library=false}.uiAnchor("day-back",model:panel)
                }
                ScrollView {
                    LazyVStack {
                        ForEach(matches){group in
                            VStack(alignment:.leading,spacing:8) {
                                TextField("成果名称",text:Binding(get:{group.name ?? group.displayName},set:{w.editAward(group.id,\.name,$0)}))
                                    .textFieldStyle(.roundedBorder).uiAnchor("award-title",model:panel)
                                HStack {
                                    Picker("",selection:Binding(get:{group.category},set:{w.editAward(group.id,\.classification,$0)})) {
                                        ForEach(IdeaTarget.allowed,id:\.self){Text($0)}
                                    }.labelsHidden().frame(width:88)
                                    TextField("所属项目",text:field(group,\.project))
                                    TextField("资料地址 · 可选",text:field(group,\.link))
                                }.textFieldStyle(.roundedBorder)
                                BadgeEditor(w:w,group:group)
                                GrowthInfo(w:w,group:group,panel:panel){growing=group}
                                ForEach(group.sources){ source in
                                    HStack {
                                        Text(source.day).font(.caption)
                                        Text(source.title)
                                        Spacer()
                                        Button("撤销收录"){w.updateBook{$0.undo(source.id)}}
                                    }
                                }
                                TextField("补充用途，例如给谁解决了什么问题",text:Binding(get:{
                                    w.book.groups.first{$0.id==group.id}?.purpose ?? ""
                                },set:{value in
                                    w.typePurpose(group.id,value)
                                })).textFieldStyle(.roundedBorder).uiAnchor("purpose-"+group.id.uuidString,model:panel)
                            }.padding(12).background(.white.opacity(0.55),in:RoundedRectangle(cornerRadius:14))
                        }
                    }
                    if w.book.groups.isEmpty {Text("在候选里选择真正产生价值的交付。")}
                }
            } else if let item=merging {
                Text("将「"+item.title+"」并入").font(.headline)
                Button("取消"){merging=nil}
                ScrollView {
                    ForEach(w.book.groups){ group in
                        HStack {
                            Text(group.displayName)
                            Text(group.firstDay ?? "").foregroundStyle(.secondary)
                            Text(String(group.id.uuidString.prefix(6))).font(.caption)
                            Spacer()
                            Button("合并来源"){
                                if w.updateBook({try $0.collect(item,day:day,into:group.id)}) {merging=nil}
                            }.uiAnchor("merge-"+group.id.uuidString,model:panel)
                            Button("记为成长"){
                                if w.updateBook({
                                    try $0.advance(group.id,item.id,item.title,day,nil)
                                    try $0.collect(item,day:day,into:group.id)
                                }) {merging=nil}
                            }.foregroundStyle(.blue)
                        }.padding(6)
                    }
                }
            } else {
                HStack {
                    Picker(awards ? "成果候选":"日记",selection:Binding(get:{day},set:awards ? w.selectAwardDay:w.selectDay)) {
                        ForEach(days,id:\.self){ day in
                            Text(day==today ? "今天":day==yesterday ? "昨天":day).tag(day)
                        }
                    }.frame(width:190)
                    Text(day).foregroundStyle(.secondary)
                    Spacer()
                    if awards {Button("我的成果库"){library=true}.uiAnchor("library",model:panel)}
                }
                if !awards {
                    ScrollView {
                        journal
                        TextField("给这一天留一句话 · 仅本机",text:Binding(get:{w.book.lines?[day] ?? ""},set:{w.typeLine(day,$0)}))
                            .textFieldStyle(.roundedBorder).uiAnchor("day-line",model:panel).id(day)
                    }
                } else {
                summary
                CandidateStatus(w:w)
                let recommendations=w.validSuggestions(day)?.selected ?? []
                ScrollView {
                    LazyVStack {
                        ForEach(rows.sorted { a,b in recommendations.contains{$0.id==a.id} && !recommendations.contains{$0.id==b.id} }){item in
                            HStack {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(.teal)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(item.title).lineLimit(2)
                                    if w.book.parent(item.id)==nil,let pick=recommendations.first(where:{$0.id==item.id}) {
                                        HStack {
                                            Text("AI 建议 · "+pick.reason).foregroundStyle(.teal).lineLimit(2)
                                            Button {w.ignore(item.id,day)} label:{Text("忽略").padding(.horizontal,6).frame(minHeight:26).contentShape(Rectangle())}.foregroundStyle(.secondary).uiAnchor("ignore-suggestion",model:panel)
                                        }.font(.caption)
                                    }
                                }
                                Spacer()
                                if w.book.parent(item.id) != nil {
                                    Button {w.updateBook{$0.undo(item.id)}} label:{Text("撤销收录").padding(.horizontal,6).frame(minHeight:26).contentShape(Rectangle())}.uiAnchor("undo-"+item.id.uuidString,model:panel)
                                } else {
                                    if !w.book.groups.isEmpty {
                                        Button {merging=item} label:{Text("合并 / 成长").padding(.horizontal,6).frame(minHeight:26).contentShape(Rectangle())}.uiAnchor("merge-"+item.id.uuidString,model:panel)
                                    }
                                    Button {w.updateBook{try $0.collect(item,day:day)}} label:{
                                        Text("收录").padding(.horizontal,12).padding(.vertical,5).background(.mint.opacity(0.18),in:Capsule())
                                    }
                                        .buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("collect-"+item.id.uuidString,model:panel)
                                }
                            }.padding(12).background(.white.opacity(0.55),in:RoundedRectangle(cornerRadius:14))
                        }
                    }
                    if rows.isEmpty {Text("这一天没有已完成的记录").foregroundStyle(.secondary).padding()}
                }
            }
            }
        }.buttonStyle(.plain).tint(.blue)
    }
    private var journal:some View {
        let items=rows
        let frozen=w.book.archive?[day]
        let count=frozen?.count ?? items.count
        let high=frozen?.high ?? items.filter{$0.level == .high}.count
        var calendar=Calendar(identifier:.iso8601)
        calendar.timeZone=w.timeZone
        let parts=day.split(separator:"-").compactMap{Int($0)}
        let stamp=parts.count==3 ? calendar.date(from:DateComponents(year:parts[0],month:parts[1],day:parts[2])):nil
        let week=stamp.flatMap{calendar.dateInterval(of:.weekOfYear,for:$0)}
        let pages=w.book.archive ?? [:]
        let weekStart=week.map{DayKey.key($0.start,timeZone:w.timeZone)} ?? day
        let earlier=pages.filter{$0.key>=weekStart && $0.key<day}.values.reduce(0){$0+$1.count}
        let weekly=frozen?.weekly ?? (earlier+w.data.items.filter{item in
            guard let date=item.completedAt,let week else{return false}
            return item.status == .done && date>=week.start && date<week.end && DayKey.key(date,timeZone:w.timeZone)<=day && pages[DayKey.key(date,timeZone:w.timeZone)]==nil
        }.count)
        let cleared=day==today && high>0 && !w.data.items.contains {
            $0.level == .high && $0.status == .pending && ($0.dueDay ?? "9999-12-31")<=today
        }
        let c=DiaryContext(scope:"day/"+day,completed:count,cleared:cleared,kept:0)
        let names=frozen?.names ?? items.prefix(2).map {String($0.title.prefix(45))}.joined(separator:"」、「")
        let message=w.book.provider != nil && w.book.provider==w.islandProvider ?
            w.book.messages[day+w.book.facts(count)]:nil
        return DiaryCard(w:w,panel:panel,context:c,caption:day+"   ·   每日小记",
            title:count==0 ? "留一点空白":(cleared ? "要紧的事，有了着落":"这一天的收获"),
            metrics:[("完成",count),("完成 P0",high),("本周完成",weekly)],
            prose:count==0 ? "这一天还没有完成记录。":"完成了「"+names+"」。",
            greeting:frozen?.greeting ?? message,frozen:frozen?.scene)
    }
    var summary:some View {
        let n=rows.count
        return Text("完成 "+String(n)+" 项   ·   已收录 "+String(w.book.count(day))+" 份成果")
            .font(.headline).foregroundStyle(.secondary)
    }
}
