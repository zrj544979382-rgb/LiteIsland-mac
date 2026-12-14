import SwiftUI

extension WorkspaceModel {
    var book:DailyBook { island.daily ?? DailyBook() }
    var unread:Bool { !readyDay.isEmpty && readyDay != book.seen }
    @discardableResult func updateBook(_ action:(inout DailyBook)throws->Void)->Bool {
        updateIsland { state in
            var next=state.daily ?? DailyBook()
            try action(&next)
            state.daily=next
        }
    }
    func rollDay() {
        guard !readOnly else{return}
        let stamp=now()
        let yesterday=DayKey.addingDays(-1,to:stamp,timeZone:timeZone)
        let candidates=data.items.compactMap { item -> String? in
            guard item.status == .done,let date=item.completedAt else{return nil}
            let day=DayKey.key(date,timeZone:timeZone)
            return day<=yesterday ? day:nil
        }
        readyDay=candidates.max() ?? ""
        if !readyDay.isEmpty && readyDay != book.lastDay {
            updateBook{$0.lastDay=readyDay}
        }
        if !readyDay.isEmpty && unread {prepareGreeting(readyDay);recognize(readyDay)}
    }
    func openDaily() {
        openPage(.daily)
        guard page == .daily else{return}
        let yesterday=DayKey.addingDays(-1,to:now(),timeZone:timeZone)
        selectDay(unread ? readyDay:yesterday)
    }
    func selectDay(_ day:String) {
        reportDay=day
        if day==readyDay && unread { updateBook{$0.seen=day} }
        prepareGreeting(day)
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
        let n=book.rows(data.items,day,timeZone).count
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
                updateBook { $0.messages[key]=String(reply.prefix(60)) }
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
    @State private var library=false
    @State private var merging:PendingItem?
    var today:String {DayKey.key(w.now(),timeZone:w.timeZone)}
    var yesterday:String {DayKey.addingDays(-1,to:w.now(),timeZone:w.timeZone)}
    var days:[String] {
        var keys=Set(w.data.items.compactMap { $0.completedAt.map{DayKey.key($0,timeZone:w.timeZone)} })
        keys.formUnion([today,yesterday,w.reportDay])
        return keys.sorted(by:>)
    }
    var rows:[PendingItem] {w.book.rows(w.data.items,w.reportDay,w.timeZone)}
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if library {
                HStack {
                    Text("我的成果 · "+String(w.book.groups.count)).font(.headline)
                    Spacer()
                    Button("返回回顾"){library=false}.uiAnchor("day-back",model:panel)
                }
                ScrollView {
                    LazyVStack {
                        ForEach(w.book.groups){group in
                            VStack(alignment:.leading,spacing:8) {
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
                    if w.book.groups.isEmpty {Text("在回顾里选择真正产生价值的交付。")}
                }
            } else if let item=merging {
                Text("将「"+item.title+"」并入").font(.headline)
                Button("取消"){merging=nil}
                ScrollView {
                    ForEach(w.book.groups){ group in
                        Button(group.sources.first?.title ?? "成果"){
                            if w.updateBook({try $0.collect(item,day:w.reportDay,into:group.id)}) {merging=nil}
                        }.uiAnchor("merge-"+group.id.uuidString,model:panel)
                    }
                }
            } else {
                HStack {
                    Picker("回顾",selection:Binding(get:{w.reportDay},set:w.selectDay)) {
                        ForEach(days,id:\.self){ day in
                            Text(day==today ? "今天":day==yesterday ? "昨天":day).tag(day)
                        }
                    }.frame(width:190)
                    Text(w.reportDay).foregroundStyle(.secondary)
                    Spacer()
                    Button("我的成果"){library=true}.uiAnchor("library",model:panel)
                }
                summary
                CandidateStatus(w:w)
                let recommendations=w.validSuggestions(w.reportDay)?.selected ?? []
                ScrollView {
                    LazyVStack {
                        ForEach(rows){item in
                            HStack {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(.teal)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(item.title).lineLimit(2)
                                    if w.book.parent(item.id)==nil,let pick=recommendations.first(where:{$0.id==item.id}) {
                                        HStack {
                                            Text("AI 建议 · "+pick.reason).foregroundStyle(.teal).lineLimit(2)
                                            Button {w.ignore(item.id,w.reportDay)} label:{Text("忽略").padding(.horizontal,6).frame(minHeight:26).contentShape(Rectangle())}.foregroundStyle(.secondary).uiAnchor("ignore-suggestion",model:panel)
                                        }.font(.caption)
                                    }
                                }
                                Spacer()
                                if w.book.parent(item.id) != nil {
                                    Button {w.updateBook{$0.undo(item.id)}} label:{Text("撤销收录").padding(.horizontal,6).frame(minHeight:26).contentShape(Rectangle())}.uiAnchor("undo-"+item.id.uuidString,model:panel)
                                } else {
                                    if !w.book.groups.isEmpty {
                                        Button {merging=item} label:{Text("合并").padding(.horizontal,6).frame(minHeight:26).contentShape(Rectangle())}.uiAnchor("merge-"+item.id.uuidString,model:panel)
                                    }
                                    Button {w.updateBook{try $0.collect(item,day:w.reportDay)}} label:{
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
        }.buttonStyle(.plain).tint(.blue)
    }
    var summary:some View {
        let n=rows.count
        let greeting=w.book.provider == w.islandProvider ? w.book.messages[w.reportDay+w.book.facts(n)] : nil
        return VStack(spacing:10) {
            HStack(spacing:35) {
                Text("完成  "+String(n))
                Image(systemName:"leaf.fill").foregroundStyle(.teal)
                Text("成果  "+String(w.book.count(w.reportDay)))
            }.font(.system(size:23,weight:.medium,design:.rounded))
            Text(greeting ?? w.book.local(n)).font(.callout)
        }.padding(18).frame(maxWidth:.infinity)
        .background(LinearGradient(colors:[.mint.opacity(0.23),.white.opacity(0.8),.yellow.opacity(0.22)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:20))
    }
}
