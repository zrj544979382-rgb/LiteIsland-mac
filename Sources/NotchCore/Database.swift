import Foundation
import SQLite3

final class Database {
    private let handle:OpaquePointer

    init(_ url:URL,create:Bool=false,readOnly:Bool=false)throws {
        var db:OpaquePointer?
        let flags=(readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE) | SQLITE_OPEN_NOFOLLOW | (create ? SQLITE_OPEN_CREATE : 0)
        guard let parent=realpath(url.deletingLastPathComponent().path,nil) else{throw WorkspaceError.storage("数据库目录无效")}
        defer{free(parent)}
        guard sqlite3_open_v2(String(cString:parent)+"/"+url.lastPathComponent,&db,flags,nil)==SQLITE_OK,let db else{
            sqlite3_close(db)
            throw WorkspaceError.storage("无法打开本机数据库，请检查文件和权限")
        }
        handle=db
        sqlite3_busy_timeout(db,500)
        if create {try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)}
    }
    deinit {sqlite3_close(handle)}

    @discardableResult func run(_ sql:String,_ args:[String]=[])throws->[[String]] {
        var stmt:OpaquePointer?
        func failure()->WorkspaceError{.storage("数据库操作失败（\(sqlite3_extended_errcode(handle))），请保留原文件")}
        guard sqlite3_prepare_v2(handle,sql,-1,&stmt,nil)==SQLITE_OK,let stmt else{throw failure()}
        defer{sqlite3_finalize(stmt)}
        guard sqlite3_bind_parameter_count(stmt)==args.count else{throw failure()}
        for (index,value) in args.enumerated(){
            guard sqlite3_bind_text(stmt,Int32(index+1),value,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))==SQLITE_OK else{throw failure()}
        }
        var rows=[[String]]()
        while true {
            switch sqlite3_step(stmt){
            case SQLITE_DONE:return rows
            case SQLITE_ROW:
                rows.append((0..<sqlite3_column_count(stmt)).map{sqlite3_column_text(stmt,$0).map{String(cString:$0)} ?? ""})
            default:throw failure()
            }
        }
    }
    func transaction(_ body:()throws->Void)throws {
        try run("BEGIN IMMEDIATE")
        do {try body();try run("COMMIT")}
        catch {_ = try? run("ROLLBACK");throw error}
    }
    func check()throws {
        guard try run("PRAGMA user_version")==[["1"]] else{throw WorkspaceError.invalid("数据库版本不兼容，已停止写入")}
    }
}
