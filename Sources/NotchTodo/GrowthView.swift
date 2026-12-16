import SwiftUI

struct GrowthForm:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    let target:Keepsake?
    let done:()->Void
    @State private var id=UUID()
    @State private var text=""
    @State private var day=Date()
    @State private var grade:Keepsake.Grade?
    @State private var tags=""
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(target.map{"为「"+$0.displayName+"」记录成长"} ?? "记录一项值得留下的成果").font(.title3.bold())
            TextField(target==nil ? "成果名称":"这次有了什么进展？",text:$text).textFieldStyle(.roundedBorder).uiAnchor("new-name",model:panel)
            DatePicker(target==nil ? "首次达成":"发生日期",selection:$day,in:...w.now(),displayedComponents:.date)
            Picker("等级",selection:$grade){
                Text(target==nil ? "稍后定级":"保持原等级").tag(nil as Keepsake.Grade?)
                ForEach(Keepsake.Grade.allCases.filter{target?.grade != $0},id:\.self){Text($0.rawValue).tag(Optional($0))}
            }.pickerStyle(.segmented)
            if target==nil {TextField("标签，用逗号分隔",text:$tags).textFieldStyle(.roundedBorder)}
            if !w.error.isEmpty {Text(w.error).foregroundStyle(.red)}
            HStack {
                Button("取消",action:done)
                Spacer()
                Button("保存"){
                    let date=DayKey.key(day,timeZone:w.timeZone)
                    if w.updateBook({book in
                        if let target {try book.advance(target.id,id,text,date,grade)}
                        else {
                            try book.record(id,text,date,grade)
                            try book.revise(id,day:date,tags:tags)
                        }
                    }){done()}
                }.uiAnchor("new-save",model:panel).buttonStyle(.borderedProminent).disabled(text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding().background(.white.opacity(0.6),in:RoundedRectangle(cornerRadius:18))
    }
}

struct GrowthInfo:View {
    @ObservedObject var w:WorkspaceModel
    let group:Keepsake
    let panel:PanelModel
    @State private var editing=false
    @State private var date=""
    @State private var tags=""
    let add:()->Void
    var body:some View {
        HStack {
            Text("\(group.grade?.rawValue ?? "待定级") · \(group.firstDay ?? "待补日期")")
            Text((group.tags ?? []).joined(separator:" · ")).lineLimit(1)
            Spacer()
            Button("日期与标签"){
                date=group.firstDay ?? ""
                tags=(group.tags ?? []).joined(separator:"，")
                editing=true
            }
            Button("＋里程碑",action:add).foregroundStyle(.blue).uiAnchor("advance-"+group.id.uuidString,model:panel)
        }
        if editing {
            HStack {
                TextField("yyyy-MM-dd",text:$date).frame(width:116)
                TextField("标签，用逗号分隔",text:$tags)
                Button("取消"){editing=false}
                Button("确定"){
                    if w.updateBook({try $0.revise(group.id,day:date,tags:tags)}){editing=false}
                }.disabled(date>DayKey.key(w.now(),timeZone:w.timeZone))
            }.textFieldStyle(.roundedBorder)
            if !w.error.isEmpty {Text(w.error).foregroundStyle(.red)}
        }
        ForEach((group.events ?? []).reversed()){ event in
            Text("\(event.day)  \(event.title)  \(event.after?.rawValue ?? "")").font(.callout)
        }
    }
}

struct GrowthHistory:View {
    let book:DailyBook
    let today:String
    let open:(UUID)->Void
    @State private var year=""
    var body:some View {
        let rows=book.history
        let years=Set(rows.map{String($0.day.prefix(4))}).union([String(today.prefix(4))])
        let filtered=rows.filter{year.isEmpty || $0.day.hasPrefix(year)}
        let months=Dictionary(grouping:filtered){String($0.day.prefix(7))}
        Picker("成长时间轴",selection:$year){
            Text("全部年份").tag("")
            ForEach(years.sorted(by:>),id:\.self){y in if !y.isEmpty {Text(y).tag(y)}}
        }.frame(width:220)
        ScrollView {
            if filtered.isEmpty {Text("这一年还没有记录，可切换到全部年份。")}
            LazyVStack(alignment:.leading,spacing:10){
                ForEach(months.keys.sorted(by:>),id:\.self){month in
                    Text(month.isEmpty ? "待补日期":month).font(.headline)
                    ForEach(months[month] ?? []){row in
                        let main=months[month]?.first?.id==row.id
                        Button{open(row.owner)} label:{
                            HStack(spacing:16){
                                if let g=book.groups.first(where:{$0.id==row.owner}) {Badge(group:g,size:main ? 60:32)}
                                Text(row.label).font(main ? .headline:.body)
                                Spacer()
                                Text(row.day).foregroundStyle(.secondary)
                            }.padding(12).background(.white.opacity(main ? 0.66:0.36),in:RoundedRectangle(cornerRadius:16))
                        }
                    }
                }
            }
        }
    }
}
