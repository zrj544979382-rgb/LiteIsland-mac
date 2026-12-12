import Foundation

struct ClipEntry: Codable, Identifiable, Equatable {
    var id=UUID()
    var text:String
    var date:Date
    var pinned=false
}

struct ClipHistory: Codable, Equatable {
    var enabled=false
    var entries:[ClipEntry]=[]

    static func safe(_ types:[String])->Bool {
        let plain:Set<String>=["public.utf8-plain-text","public.utf16-plain-text","public.utf16-external-plain-text",
                               "public.plain-text","NSStringPboardType"]
        return !types.isEmpty && types.allSatisfy(plain.contains)
    }
    static func valid(_ text:String)->Bool {
        text.utf8.count<=16384 && !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
    }
    mutating func clean(at date:Date) {
        var count=0
        entries.removeAll {
            if $0.pinned {return false}
            if date.timeIntervalSince($0.date)>=604800 {return true}
            count+=1
            return count>200
        }
    }
    mutating func accept(_ value:String,at date:Date) {
        guard Self.valid(value), !entries.contains(where:{$0.pinned && $0.text==value}) else{return}
        entries.removeAll{!$0.pinned && $0.text==value}
        entries.insert(ClipEntry(text:value,date:date),at:0)
        clean(at:date)
    }
    mutating func pin(_ id:UUID,at date:Date)throws {
        guard let index=entries.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("内容已过期")}
        guard entries[index].pinned || entries.filter(\.pinned).count<50 else {
            throw WorkspaceError.invalid("已固定 50 条，请先取消一条")
        }
        var entry=entries.remove(at:index)
        entry.pinned.toggle()
        entry.date=date
        entries.insert(entry,at:0)
        clean(at:date)
    }
    mutating func edit(_ id:UUID,_ value:String)throws {
        guard let index=entries.firstIndex(where:{$0.id==id && $0.pinned}),Self.valid(value) else{
            throw WorkspaceError.invalid("固定内容不能为空或超过 16 KiB")
        }
        entries[index].text=value
    }
}
