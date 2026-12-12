import Foundation

struct SyncStatus:Equatable {
    var enabled=false,pending=0,conflicts=0,retries=0
}
enum Outbox {
    private static func active(_ db:Database)throws->Bool {
        guard try !db.run("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_session'").isEmpty else{return false}
        return try !db.run("SELECT 1 FROM sync_session").isEmpty
    }
    static func status(_ db:Database)throws->SyncStatus {
        guard try active(db) else{return SyncStatus()}
        let row=try db.run("SELECT count(*),sum(blocked),sum(attempts>0) FROM outbox WHERE dirty=1")[0]
        return SyncStatus(enabled:true,pending:Int(row[0]) ?? 0,conflicts:Int(row[1]) ?? 0,retries:Int(row[2]) ?? 0)
    }
    static func enable(_ db:Database,_ config:SyncSettings)throws {
        try db.transaction {
            guard config.valid,try SyncSettings.load(db)==config,try !active(db) else{throw SyncFailure.paused}
            try db.run("CREATE TABLE IF NOT EXISTS sync_session(generation TEXT PRIMARY KEY)")
            try db.run("""
                CREATE TABLE IF NOT EXISTS outbox(
                  id TEXT PRIMARY KEY, desired TEXT NOT NULL, ack TEXT DEFAULT '', remote TEXT DEFAULT '',
                  inflight TEXT DEFAULT '', dirty INTEGER DEFAULT 1, next REAL, attempts INTEGER DEFAULT 0,
                  blocked INTEGER DEFAULT 0)
                """)
            try db.run("DELETE FROM outbox")
            try db.run("INSERT INTO sync_session VALUES(?)",[UUID().uuidString])
            if config.includeExisting {
                for task in try LocalRepository.read(db).items {try enqueue(db,task,isNew:true)}
            }
        }
    }
    static func disable(_ db:Database)throws {
        try db.transaction {
            if try active(db) {
                try db.run("DELETE FROM sync_session")
                try db.run("DELETE FROM outbox")
            }
        }
    }
    static func retry(_ db:Database)throws {
        guard try active(db) else{return}
        try db.run("UPDATE outbox SET blocked=0,next=0 WHERE dirty=1")
    }
    static func enqueue(_ db:Database,_ task:PendingItem,isNew:Bool)throws {
        guard try active(db) else{return}
        let id=task.id.uuidString
        if !isNew, (try db.run("SELECT 1 FROM outbox WHERE id=?",[id])).isEmpty {return}
        let config=try SyncSettings.load(db)
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        let value=String(decoding:try encoder.encode(config.fields(task)),as:UTF8.self)
        try db.run("""
            INSERT INTO outbox(id,desired,next) VALUES(?,?,?)
            ON CONFLICT(id) DO UPDATE SET desired=excluded.desired,dirty=1,next=excluded.next
            WHERE desired<>excluded.desired
            """,[id,value,String(Date().timeIntervalSince1970+4)])
    }
    typealias Request=(LarkCommand)throws->[String:Any]
    static func drain(_ db:Database,now:Double,request:Request)throws {
        try db.check()
        guard try active(db),let generation=try db.run("SELECT generation FROM sync_session").first?.first else{return}
        let config=try SyncSettings.load(db)
        guard config.valid else{throw SyncFailure.paused}
        let rows=try db.run("SELECT id,desired,ack,remote,inflight,attempts FROM outbox WHERE dirty=1 AND blocked=0 AND next<=? ORDER BY next LIMIT 12",[String(now)])
        for row in rows {
            let id=row[0],desired=row[1]
            func authorized()throws->Bool {
                try !db.run("SELECT 1 FROM sync_session,outbox WHERE generation=? AND id=? AND desired=?",[generation,id,desired]).isEmpty
            }
            func send(_ method:String,_ path:String,_ body:[String:Any],token:String?=nil)throws->[String:Any] {
                let payload=try JSONSerialization.data(withJSONObject:body)
                guard try authorized() else{throw SyncFailure.paused}
                return try request(LarkCommand(method:method,path:path,body:payload,token:token))
            }
            do {
                guard try authorized() else{continue}
                let fields=try JSONDecoder().decode([String:String].self,from:Data(desired.utf8))
                guard let uuid=UUID(uuidString:id),fields[config.key]==id else{throw SyncFailure.conflict}
                let path="/open-apis/base/v3/bases/\(config.base)/tables/\(config.table)/records"
                let result=try send("POST",path+"/search",["keyword":id,"search_fields":[config.key],
                    "select_fields":Array(fields.keys),"limit":2])
                // Base v3 returns a matrix. Its column order can differ from the request.
                guard let names=result["fields"] as? [String],Set(names)==Set(fields.keys),
                      names.count==fields.count,let records=result["record_id_list"] as? [String],
                      let matrix=result["data"] as? [[Any]],matrix.count==records.count,
                      records.count<=1,result["has_more"] as? Bool==false else{throw SyncFailure.conflict}
                var remote="",mustWrite=true
                if let rid=records.first {
                    guard rid.hasPrefix("rec"),rid.allSatisfy({$0.isASCII && ($0.isNumber || $0.isLetter)}),
                          row[3].isEmpty || row[3]==rid,let cells=matrix.first,
                          cells.count==names.count else{throw SyncFailure.conflict}
                    remote=rid
                    var values=[String:String]()
                    for (name,cell) in zip(names,cells) {
                        if let text=cell as? String {values[name]=text}
                        else if cell is NSNull {values[name]=""}
                        else {throw SyncFailure.conflict}
                    }
                    guard values[config.key]==id else{throw SyncFailure.conflict}
                    mustWrite=values != fields
                    if mustWrite {
                        guard try [row[2],row[4]].filter({!$0.isEmpty}).contains(where:{
                            try JSONDecoder().decode([String:String].self,from:Data($0.utf8))==values
                        }) else{throw SyncFailure.conflict}
                    }
                } else if !row[3].isEmpty {throw SyncFailure.conflict}
                if mustWrite {
                    guard try authorized() else{continue}
                    try db.run("UPDATE outbox SET inflight=? WHERE id=? AND EXISTS(SELECT 1 FROM sync_session WHERE generation=?)",[desired,id,generation])
                    let response=try send(remote.isEmpty ? "POST":"PATCH",remote.isEmpty ? path:path+"/"+remote,
                                          fields,token:remote.isEmpty ? uuid.uuidString.lowercased():nil)
                    guard let ids=response["record_id_list"] as? [String],ids.count==1,let rid=ids.first,
                          rid.hasPrefix("rec"),remote.isEmpty || remote==rid else{throw SyncFailure.offline}
                    remote=rid
                }
                try db.run("""
                    UPDATE outbox SET ack=?,remote=?,dirty=(desired<>?),attempts=0,inflight='',blocked=0
                    WHERE id=? AND EXISTS(SELECT 1 FROM sync_session WHERE generation=?)
                    """,[desired,remote,desired,id,generation])
            } catch SyncFailure.paused {continue}
            catch SyncFailure.conflict {
                try db.run("UPDATE outbox SET blocked=1 WHERE id=? AND desired=? AND EXISTS(SELECT 1 FROM sync_session WHERE generation=?)",[id,desired,generation])
            } catch {
                let delay=min(3600.0,300*pow(2.0,Double(row[5]) ?? 0))
                try db.run("UPDATE outbox SET attempts=attempts+1,next=? WHERE id=? AND desired=? AND EXISTS(SELECT 1 FROM sync_session WHERE generation=?)",[String(now+delay),id,desired,generation])
                break
            }
        }
    }
}
