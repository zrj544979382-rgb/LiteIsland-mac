import Foundation
@main struct StatisticsTests {
    static func main()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        let repo=try LocalRepository(directory:root)
        _ = try repo.load()
        let db=try Database(repo.fileURL)
        let zone=TimeZone(secondsFromGMT:28800)!
        let utc=TimeZone(secondsFromGMT:0)!
        let stamp=ISO8601DateFormatter().date(from:"2026-12-31T16:00:00Z")!
        let id=UUID().uuidString
        let empty=try HistorySummary.read(db,annual:true,anchor:stamp,zone:zone)
        precondition(empty.events.isEmpty)
        func event(_ type:String,_ offset:Double,_ from:String="",_ to:String="")throws {
            try db.run("INSERT INTO events(task_id,kind,at,old_day,day) VALUES(?,?,?,?,?)",[id,type,String(stamp.timeIntervalSince1970+offset),from,to])
        }
        try event("baseline",-8)
        try event("added",-1)
        try event("completed",0)
        try event("reopened",1)
        try event("completed",2)
        try event("rescheduled",3,"2027-01-01","2027-01-02")
        try event("rescheduled",4,"2027-01-02","2027-01-01")
        try event("rescheduled",5,"","2027-01-02")
        try event("added",3*86400)
        let week=try HistorySummary.read(db,annual:false,anchor:stamp,zone:zone)
        let year=try HistorySummary.read(db,annual:true,anchor:stamp,zone:zone)
        let previous=try HistorySummary.read(db,annual:true,anchor:stamp.addingTimeInterval(-1),zone:zone)
        let elsewhere=try HistorySummary.read(db,annual:true,anchor:stamp,zone:utc)
        precondition(week.events.count==7 && week.count("新增")==1 && week.count("延期")==1)
        precondition(week.count("完成")==2 && week.unique("完成")==1 && week.count("重开")==1)
        precondition(week.events.allSatisfy{$0.taskID==id} && week.baseline != nil)
        precondition(year.count("新增")==1 && year.count("完成")==2)
        precondition(previous.count("完成")==0 && previous.count("新增")==1)
        precondition(elsewhere.count("完成")==2 && elsewhere.count("新增")==1)
        precondition(week.repeatDelays==0)
        try event("rescheduled",6,"2027-01-02","2027-01-03")
        let repeats=try HistorySummary.read(db,annual:false,anchor:stamp,zone:zone)
        let q=try HistorySummary.read(db,span:.quarter,anchor:stamp,zone:zone)
        let month=try HistorySummary.read(db,span:.month,anchor:stamp,zone:zone)
        let today=try HistorySummary.read(db,span:.day,anchor:stamp,zone:zone)
        let all=try HistorySummary.read(db,span:.all,anchor:stamp,zone:zone)
        precondition(q.interval.start==stamp && DayKey.key(q.interval.end,timeZone:zone)=="2027-04-01")
        precondition(month.interval.start==stamp && today.interval.duration==86400)
        precondition(all.events.count==9 && today.unique("完成")==1 && today.count("新增")==0)
        precondition(HistorySpan.quarter.anchor(stamp,-1,zone).map{DayKey.key($0,timeZone:zone)}=="2026-10-01")
        precondition(repeats.repeatDelays==1)
        print("PASS empty, baseline, time zone, Monday and year cutoffs, reopen and repeat, moved earlier/later, unique UUID")
    }
}
