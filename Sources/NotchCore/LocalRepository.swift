import Foundation
import Darwin

final class LocalRepository {
    let directory:URL
    private var lockFD:Int32 = -1
    var fileURL:URL{directory.appendingPathComponent("workspace.sqlite")}
    var legacyURL:URL{directory.appendingPathComponent("state.json")}
    init(directory:URL)throws {
        self.directory=directory.standardizedFileURL
        try FileManager.default.createDirectory(at:self.directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:self.directory.path)
        let fd=open(self.directory.appendingPathComponent("instance.lock").path,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0o600)
        guard fd>=0 else{throw WorkspaceError.storage("无法打开实例锁，错误码\(errno)")}
        guard flock(fd,LOCK_EX|LOCK_NB)==0 else {
            let code=errno;Darwin.close(fd)
            if code==EWOULDBLOCK{throw WorkspaceError.alreadyRunning}
            throw WorkspaceError.storage("无法持有实例锁，错误码\(code)")
        }
        lockFD=fd
    }
    private func legacy()throws->WorkspaceData {
        guard FileManager.default.fileExists(atPath:legacyURL.path) else{return WorkspaceData()}
        let attrs=try FileManager.default.attributesOfItem(atPath:legacyURL.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular else{throw WorkspaceError.invalid("数据文件类型无效，原文件已保留")}
        let handle=try FileHandle(forReadingFrom:legacyURL)
        let bytes:Data
        do{bytes=try handle.read(upToCount:WorkspaceLimits.fileBytes+1) ?? Data();try handle.close()}
        catch{try? handle.close();throw error}
        guard bytes.count<=WorkspaceLimits.fileBytes else{throw WorkspaceError.invalid("数据文件超过16MiB，原文件已保留")}
        let data:WorkspaceData
        do{data=try JSONDecoder().decode(WorkspaceData.self,from:bytes)}catch{throw WorkspaceError.invalid("数据文件无法解析，原文件已保留")}
        try data.validate();return data
    }
    private let fm=FileManager.default
    private var growthActive=false
    private var lastSnapshot=""
    private var marker:URL {directory.appendingPathComponent("sqlite.active")}
    private func initialize()throws {
        if fm.fileExists(atPath:fileURL.path){return}
        let backup=directory.appendingPathComponent("legacy.backup")
        guard !fm.fileExists(atPath:marker.path),lastSnapshot.isEmpty else{throw WorkspaceError.storage("主库缺失，请从备份恢复")}
        let original=try legacy()
        if fm.fileExists(atPath:legacyURL.path){
            if !fm.fileExists(atPath:backup.path){try fm.copyItem(at:legacyURL,to:backup)}
            guard fm.contentsEqual(atPath:backup.path,andPath:legacyURL.path) else{throw WorkspaceError.storage("旧版备份不一致")}
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:backup.path)
        } else if fm.fileExists(atPath:backup.path){throw WorkspaceError.storage("缺少原始数据")}
        let tmp=directory.appendingPathComponent(UUID().uuidString+".tmp")
        defer{if fm.fileExists(atPath:tmp.path){try? fm.removeItem(at:tmp)}}
        do {
            let db=try Database(tmp,create:true)
            try db.transaction {
                try db.run("CREATE TABLE workspace(slot INTEGER PRIMARY KEY CHECK(slot=1),payload TEXT NOT NULL)")
                try db.run("CREATE TABLE tasks(id TEXT PRIMARY KEY NOT NULL,pos INTEGER NOT NULL,payload TEXT NOT NULL)")
                try db.run("CREATE TABLE events(seq INTEGER PRIMARY KEY,task_id TEXT NOT NULL,kind TEXT NOT NULL,at REAL NOT NULL,old_day TEXT,day TEXT,priority TEXT)")
                try db.run("PRAGMA user_version=1")
                try write(original,to:db,baseline:true)
            }
            guard try Self.read(db)==original else{throw WorkspaceError.storage("旧数据校验未通过")}
        }
        try fm.moveItem(at:tmp,to:fileURL)
    }
    static func read(_ db:Database)throws->WorkspaceData {
        try db.check()
        guard let raw=try db.run("SELECT payload FROM workspace WHERE slot=1").first?.first else{throw WorkspaceError.storage("工作区缺失")}
        var data=try JSONDecoder().decode(WorkspaceData.self,from:Data(raw.utf8))
        guard data.items.isEmpty else{throw WorkspaceError.storage("工作区结构错误")}
        for row in try db.run("SELECT id,payload FROM tasks ORDER BY pos"){
            let item=try JSONDecoder().decode(PendingItem.self,from:Data(row[1].utf8))
            guard item.id.uuidString==row[0] else{throw WorkspaceError.storage("任务标识异常")}
            data.items.append(item)
        }
        try data.validate()
        return data
    }
    func load()throws->WorkspaceData {
        guard lockFD>=0 else{throw WorkspaceError.closed}
        try initialize()
        let db=try Database(fileURL)
        guard try db.run("PRAGMA quick_check")==[["ok"]] else{throw WorkspaceError.storage("数据库损坏")}
        let data=try Self.read(db)
        growthActive=data.schemaVersion==2
        if !fm.fileExists(atPath:marker.path){try Data().write(to:marker,options:.withoutOverwriting)}
        try snapshot(db)
        return data
    }
    private func snapshot(_ db:Database)throws {
        let today=DayKey.key(Date(),timeZone:.current)
        guard today != lastSnapshot else{return}
        let folder=directory.appendingPathComponent("daily")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let target=folder.appendingPathComponent(today+".sqlite")
        if !fm.fileExists(atPath:target.path) {
            let temp=folder.appendingPathComponent(UUID().uuidString+".tmp")
            defer{if fm.fileExists(atPath:temp.path){try? fm.removeItem(at:temp)}}
            guard let parent=realpath(folder.path,nil) else{throw WorkspaceError.storage("备份目录无效")}
            defer{free(parent)}
            try db.run("VACUUM INTO ?",[String(cString:parent)+"/"+temp.lastPathComponent])
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:temp.path)
            try fm.moveItem(at:temp,to:target)
            let names=try fm.contentsOfDirectory(atPath:folder.path).filter{$0.hasSuffix(".sqlite") && DayKey.valid(String($0.dropLast(7)))}
            for name in names.sorted().dropLast(7){try fm.removeItem(at:folder.appendingPathComponent(name))}
        }
        lastSnapshot=today
    }
    func save(_ data:WorkspaceData)throws {
        guard lockFD>=0 else{throw WorkspaceError.closed}
        try data.validate()
        if lastSnapshot.isEmpty {_ = try load()}
        let db=try Database(fileURL)
        try snapshot(db)
        var next=data
        if growthActive {next.schemaVersion=2}
        else if let book=data.island?.daily,data.island?.awardSync?.milestones != nil || book.seats != nil || book.groups.contains(where:{$0.maintained}) || data.schemaVersion==2 {
            let current=try Self.read(db)
            if current.schemaVersion==1 {
                let url=directory.appendingPathComponent("before-growth-"+UUID().uuidString+".sqlite")
                guard let parent=realpath(directory.path,nil) else{throw WorkspaceError.storage("备份路径无效")}
                defer{free(parent)}
                try db.run("VACUUM INTO ?",[String(cString:parent)+"/"+url.lastPathComponent])
                try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
                guard try Self.read(Database(url))==current else{throw WorkspaceError.storage("成果升级备份不一致")}
            }
            next.schemaVersion=2
        }
        try db.transaction {
            try db.check()
            try write(next,to:db,baseline:false)
        }
        growthActive=next.schemaVersion==2
    }
    private func write(_ data:WorkspaceData,to db:Database,baseline:Bool)throws {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        var meta=data
        meta.items=[]
        let bytes=try encoder.encode(meta)
        guard bytes.count<=WorkspaceLimits.fileBytes else{throw WorkspaceError.invalid("速记和草稿超过16MiB")}
        try db.run("INSERT OR REPLACE INTO workspace VALUES(1,?)",[String(decoding:bytes,as:UTF8.self)])
        let old=try db.run("SELECT id,pos,payload FROM tasks")
        var byID=Dictionary(uniqueKeysWithValues:old.map{($0[0],$0)})
        for (i,item) in data.items.enumerated(){
            let id=item.id.uuidString
            let row=byID.removeValue(forKey:id)
            let payload=String(decoding:try encoder.encode(item),as:UTF8.self)
            if row?[2]==payload && row?[1]==String(i){continue}
            let before=try row.map{try JSONDecoder().decode(PendingItem.self,from:Data($0[2].utf8))}
            try db.run("INSERT OR REPLACE INTO tasks VALUES(?,?,?)",[id,String(i),payload])
            if before==item{continue}
            if !baseline {try Outbox.enqueue(db,item,isNew:before==nil)}
            var kind=baseline ? "baseline" : "added"
            if let before {
                if before.status != item.status {kind=item.status == .done ? "completed" : "reopened"}
                else if before.dueDay != item.dueDay {kind="rescheduled"}
                else {kind="edited"}
            }
            try db.run("INSERT INTO events(task_id,kind,at,old_day,day,priority) VALUES(?,?,?,?,?,?)",
                       [id,kind,String(Date().timeIntervalSince1970),before?.dueDay ?? "",item.dueDay ?? "",String(item.level.rawValue)])
        }
        for id in byID.keys {try db.run("DELETE FROM tasks WHERE id=?",[id])}
    }
    func close(){if lockFD>=0{flock(lockFD,LOCK_UN);Darwin.close(lockFD);lockFD = -1}}
    deinit{close()}
}
