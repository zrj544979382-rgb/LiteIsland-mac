import Foundation

enum HistorySpan:String,CaseIterable {
    case day,week,month,quarter,year,all
    var label:String {
        switch self {
        case .day:return "今日"
        case .week:return "本周"
        case .month:return "本月"
        case .quarter:return "本季度"
        case .year:return "本年"
        case .all:return "全部"
        }
    }
    func anchor(_ date:Date,_ offset:Int,_ zone:TimeZone)->Date? {
        guard offset<=0,offset >= -10000 else{return nil}
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=zone
        switch self {
        case .all:return offset==0 ? date:nil
        case .quarter:return cal.date(byAdding:.month,value:offset*3,to:date)
        case .day:return cal.date(byAdding:.day,value:offset,to:date)
        case .week:return cal.date(byAdding:.weekOfYear,value:offset,to:date)
        case .month:return cal.date(byAdding:.month,value:offset,to:date)
        case .year:return cal.date(byAdding:.year,value:offset,to:date)
        }
    }
    func interval(_ date:Date,_ zone:TimeZone)->DateInterval? {
        var cal=Calendar(identifier:.iso8601)
        cal.timeZone=zone
        switch self {
        case .all:return DateInterval(start:.distantPast,end:.distantFuture)
        case .quarter:
            let month=cal.component(.month,from:date)
            guard let first=cal.dateInterval(of:.month,for:date)?.start,
                  let start=cal.date(byAdding:.month,value:-((month-1)%3),to:first),
                  let end=cal.date(byAdding:.month,value:3,to:start) else{return nil}
            return DateInterval(start:start,end:end)
        case .day:return cal.dateInterval(of:.day,for:date)
        case .week:return cal.dateInterval(of:.weekOfYear,for:date)
        case .month:return cal.dateInterval(of:.month,for:date)
        case .year:return cal.dateInterval(of:.year,for:date)
        }
    }
}

struct HistorySummary {
    struct Event:Identifiable {
        let id:String,taskID:String,action:String,time:Date,from:String,to:String
    }
    let interval:DateInterval,baseline:Date?,events:[Event]
    var repeatDelays:Int {
        Dictionary(grouping:events.filter{$0.action=="延期"},by:\.taskID).values.filter{$0.count>1}.count
    }
    func count(_ action:String)->Int {events.filter{$0.action==action}.count}
    func unique(_ action:String)->Int {Set(events.filter{$0.action==action}.map(\.taskID)).count}

    static func read(_ db:Database,annual:Bool,anchor:Date,zone:TimeZone)throws->Self {
        try read(db,span:annual ? .year:.week,anchor:anchor,zone:zone)
    }
    static func read(_ db:Database,span:HistorySpan,anchor:Date,zone:TimeZone)throws->Self {
        try db.check()
        guard let period=span.interval(anchor,zone) else{throw WorkspaceError.invalid("无法确定时间范围")}
        let first=try db.run("SELECT min(at) FROM events WHERE kind='baseline'").first?.first
        let baseline=first.flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
        let rows=try db.run("""
            SELECT seq,task_id,kind,at,old_day,day FROM events
            WHERE at>=? AND at<? AND kind<>'baseline' ORDER BY at DESC,seq DESC
            """,[String(period.start.timeIntervalSince1970),String(period.end.timeIntervalSince1970)])
        let events=try rows.map{row -> Event in
            guard let stamp=Double(row[3]),stamp.isFinite else{throw WorkspaceError.invalid("事件时间无效")}
            let action:String
            switch row[2]{
            case "added":action="新增"
            case "completed":action="完成"
            case "reopened":action="重开"
            case "rescheduled":action = !row[4].isEmpty && row[5]>row[4] ? "延期":"改期"
            default:action="编辑"
            }
            return Event(id:row[0],taskID:row[1],action:action,time:Date(timeIntervalSince1970:stamp),from:row[4],to:row[5])
        }
        return Self(interval:period,baseline:baseline,events:events)
    }
}
