import Foundation

struct SyncSettings:Codable,Equatable {
    var base="",table="",key="任务ID",title="标题",day="日期",priority="优先级",status="状态"
    var includeExisting=false
    var templateTables:[String:String]?
    static func detect(_ paths:[String]=["/opt/homebrew/bin/lark-cli","/usr/local/bin/lark-cli",NSHomeDirectory()+"/.local/bin/lark-cli"])->String? {
        paths.first{FileManager.default.isExecutableFile(atPath:$0)}
    }
    var valid:Bool {
        func identifier(_ value:String)->Bool {
            (4...128).contains(value.utf8.count) && value.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber)}
        }
        let names=[key,title,day,priority,status].filter{!$0.isEmpty}
        return identifier(base) && identifier(table) && table.hasPrefix("tbl") && !key.isEmpty && !title.isEmpty &&
            Set(names.map{$0.lowercased()}).count==names.count &&
            names.allSatisfy{$0.count<=100 && $0.trimmingCharacters(in:.whitespacesAndNewlines)==$0 && $0.rangeOfCharacter(from:.controlCharacters)==nil}
    }
    func fields(_ item:PendingItem)->[String:String] {
        guard valid else{return [:]}
        var result=[key:item.id.uuidString,title:item.title]
        if !day.isEmpty{result[day]=item.dueDay ?? ""}
        if !status.isEmpty{result[status]=item.status == .done ? "已完成":"待处理"}
        if !priority.isEmpty{result[priority]="P\(item.level.rawValue)"}
        return result
    }
    static func load(_ db:Database)throws->Self {
        try db.check()
        guard try !db.run("SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_config'").isEmpty,
              let payload=try db.run("SELECT payload FROM sync_config WHERE slot=1").first?.first else{return Self()}
        let settings=try JSONDecoder().decode(Self.self,from:Data(payload.utf8))
        guard settings.valid else{throw WorkspaceError.invalid("同步配置异常，已停止")}
        return settings
    }
    func save(_ db:Database)throws {
        guard valid else{throw WorkspaceError.invalid("请检查目标 ID、必填列和重复列名")}
        try db.transaction {
            try db.check()
            guard try !Outbox.status(db).enabled else{throw SyncFailure.paused}
            try db.run("CREATE TABLE IF NOT EXISTS sync_config(slot INTEGER PRIMARY KEY CHECK(slot=1),payload TEXT NOT NULL)")
            try db.run("INSERT OR REPLACE INTO sync_config VALUES(1,?)",[String(decoding:try JSONEncoder().encode(self),as:UTF8.self)])
        }
    }
}
