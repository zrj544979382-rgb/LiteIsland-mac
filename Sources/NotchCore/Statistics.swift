import Foundation

struct HistorySummary {
    struct Event:Identifiable {
        let id:String,taskID:String,action:String,time:Date,from:String,to:String
    }
    let interval:DateInterval,baseline:Date?,events:[Event]
    func count(_ action:String)->Int {events.filter{$0.action==action}.count}
    func unique(_ action:String)->Int {Set(events.filter{$0.action==action}.map(\.taskID)).count}

    static func read(_ db:Database,annual:Bool,anchor:Date,zone:TimeZone)throws->Self {
        try db.check()
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=zone
        calendar.firstWeekday=2
        calendar.minimumDaysInFirstWeek=4
        guard let period=calendar.dateInterval(of:annual ? .year:.weekOfYear,for:anchor) else{throw WorkspaceError.invalid("无法确定时间范围")}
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
