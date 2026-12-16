import SwiftUI

struct StatisticsView:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    private let tones:[Color]=[.blue,.teal,.orange,.indigo]
    private func day(_ date:Date)->String {DayKey.key(date,timeZone:w.timeZone)}
    var body:some View {
        if w.reviewing,let summary=w.stats {
            ReviewView(w:w,panel:panel,facts:ReviewConfig.facts(summary,tasks:w.data.items,zone:w.timeZone),summary:summary)
        } else { overview }
    }
    private func totals(_ result:HistorySummary)->some View {
        let interval=result.interval
        let start=day(interval.start),end=day(interval.end)
        let ids=Set(result.events.filter{$0.action=="完成"}.map(\.taskID))
        let tasks=w.data.items.filter{ids.contains($0.id.uuidString)}
        let ideas=w.island.ideas.filter{$0.created>=interval.start && $0.created<interval.end}.count
        let kept=w.book.groups.compactMap{$0.firstDay}.filter{$0>=start && $0<end}.count
        return HStack {
            Text("完成项 · 当前优先级")
            ForEach(Priority.allCases,id:\.rawValue){ level in
                Text("P\(level.rawValue)  \(tasks.filter{$0.level==level}.count)").foregroundStyle(level.ink)
            }
            if tasks.count<ids.count {Text("未知 \(ids.count-tasks.count)")}
            Spacer()
            Text("灵感  \(ideas)     成果  \(kept)").help("灵感按收录时间，成果按首个来源的完成日，每份只计一次")
        }.font(.system(size:13,weight:.medium)).uiAnchor("growth-counts",model:panel)
    }
    private var overview:some View {
        VStack(alignment:.leading,spacing:10){
            HStack(spacing:8){
                ForEach(HistorySpan.allCases,id:\.rawValue){span in
                    Button {w.openStats(span:span)} label:{
                        Text(span.label).frame(maxWidth:.infinity).frame(height:28)
                            .background(w.span==span ? Color.white.opacity(0.8):.clear,in:Capsule())
                            .contentShape(Rectangle())
                    }.uiAnchor("stats-"+span.rawValue,model:panel)
                }
            }.buttonStyle(.plain)
            if w.span != .all {
                HStack {
                    Button {w.openStats(span:w.span,offset:w.offset-1)} label:{Image(systemName:"chevron.left").padding(6)}
                        .uiAnchor("stats-prev",model:panel).accessibilityLabel("上一期")
                    if let result=w.stats {
                        Text(day(result.interval.start)+" – "+day(result.interval.end.addingTimeInterval(-1))).monospacedDigit()
                    }
                    Button {w.openStats(span:w.span,offset:w.offset+1)} label:{Image(systemName:"chevron.right").padding(6)}
                        .disabled(w.offset>=0).uiAnchor("stats-next",model:panel).accessibilityLabel("下一期")
                    Spacer()
                    Button("回到当前"){w.openStats(span:w.span)}.uiAnchor("stats-now",model:panel)
                }.buttonStyle(.plain).font(.system(size:14,weight:.medium))
            }
            if let result=w.stats {
                HStack(spacing:10){
                    ForEach(Array(["新增","完成","延期","重开"].enumerated()),id:\.offset){index,action in
                        VStack(alignment:.leading,spacing:6){
                            Text(action).fontWeight(.medium)
                            HStack(alignment:.firstTextBaseline,spacing:4){
                                Text(String(result.count(action))).font(.system(size:25,weight:.semibold,design:.rounded))
                                Text("次 · \(result.unique(action)) 项").font(.caption)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
                            .background(tones[index].opacity(0.12),in:RoundedRectangle(cornerRadius:15))
                    }
                }
                totals(result)
                HStack {
                    Text("任务记录  ·  \(result.events.count) 次变更").font(.headline)
                    Spacer()
                    Button {w.reviewing=true} label:{Label("AI 复盘",systemImage:"sparkles")}
                        .buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("review-start",model:panel)
                }
                if result.events.isEmpty {
                    Text("这个时段还没有记录").foregroundStyle(.secondary)
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing:8){
                            ForEach(result.events){event in
                                let title=w.statTitles[event.taskID] ?? "历史任务"
                                HStack(spacing:10){
                                    Text(event.action).fontWeight(.medium).foregroundStyle(.teal)
                                    VStack(alignment:.leading,spacing:4){
                                        Text(title).lineLimit(1).help(title)
                                        if event.from != event.to && ["延期","改期"].contains(event.action){
                                            Text((event.from.isEmpty ? "无日期":event.from)+" → "+(event.to.isEmpty ? "无日期":event.to))
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Text(event.taskID).font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                                    }
                                    Spacer()
                                    Text(event.time,format:.dateTime.month().day().hour().minute()).font(.caption)
                                }.padding(10).background(.white.opacity(0.46),in:RoundedRectangle(cornerRadius:12))
                            }
                        }
                    }.id(result.interval.start)
                }
                Text(result.baseline.map{"\(day($0)) 迁入，迁入前历史未知。次数按操作计，项数按任务去重。"} ?? "次数按操作计，项数按任务去重。延期只统计日期向后调整。")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("无法读取本机记录，请检查数据库后重试。").foregroundStyle(.red)
                Spacer()
            }
        }.padding(.horizontal,4)
    }
}
