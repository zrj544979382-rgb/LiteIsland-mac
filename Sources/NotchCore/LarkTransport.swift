import Foundation
import Darwin

enum SyncFailure:Error {case offline,conflict,paused}
struct LarkCommand {
    let method:String,path:String,body:Data,token:String?
}
enum LarkTransport {
    static func call(_ cmd:LarkCommand,executable:String,timeout:Double=20)throws->[String:Any] {
        let process=Process()
        process.executableURL=URL(fileURLWithPath:executable)
        var args=["api",cmd.method,cmd.path,"--as","user","--format","json","--data","-"]
        if let token=cmd.token {
            let options=try JSONEncoder().encode(["client_token":token])
            args += ["--params",String(decoding:options,as:UTF8.self)]
        }
        process.arguments=args
        var environment=ProcessInfo.processInfo.environment
        environment["PATH"]="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        process.environment=environment
        // Anonymous private files avoid pipe backpressure and keep task bodies out of argv.
        guard let input=tmpfile() else{throw SyncFailure.offline}
        defer{fclose(input)}
        guard let output=tmpfile() else{throw SyncFailure.offline}
        defer{fclose(output)}
        let writer=FileHandle(fileDescriptor:fileno(input),closeOnDealloc:false)
        let reader=FileHandle(fileDescriptor:fileno(output),closeOnDealloc:false)
        try writer.write(contentsOf:cmd.body)
        try writer.seek(toOffset:0)
        process.standardInput=writer
        process.standardOutput=reader
        process.standardError=FileHandle.nullDevice
        let finished=DispatchSemaphore(value:0)
        process.terminationHandler={_ in finished.signal()}
        try process.run()
        guard finished.wait(timeout:.now()+timeout) == .success else{
            if process.isRunning {process.terminate()}
            if finished.wait(timeout:.now()+0.5) == .timedOut && process.isRunning {kill(process.processIdentifier,SIGKILL)}
            throw SyncFailure.offline
        }
        try reader.seek(toOffset:0)
        guard process.terminationStatus==0,let bytes=try reader.read(upToCount:1_048_577),bytes.count<=1_048_576,
              let json=try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
              json["ok"] as? Bool != false,(json["code"] as? Int ?? 0)==0 else{throw SyncFailure.offline}
        return json["data"] as? [String:Any] ?? json
    }
}
