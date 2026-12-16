import AppKit

/// Commands are accepted only by the instance already holding the workspace lock.
@MainActor final class TaskBridge {
    private struct Request: Decodable {
        let nonce:String
        let issued:Double
        let command:[String:String]
    }
    private var deadline:TimeInterval = 0
    private var firstPoll=true

    func poll(_ w:WorkspaceModel, panel:NSPanel) {
        let clock=ProcessInfo.processInfo.systemUptime
        guard clock>=deadline else{return}
        deadline=clock+0.25
        guard !w.readOnly else{return}
        let inbox=w.directory.appendingPathComponent("request.json")
        let claimed=w.directory.appendingPathComponent("processing.json")
        let result=w.directory.appendingPathComponent("result.json")
        let fm=FileManager.default
        if firstPoll {
            firstPoll=false
            // Never replay a command interrupted after its claim.
            if (try? claimed.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true {
                try? fm.removeItem(at:claimed)
            }
        }
        guard fm.fileExists(atPath:inbox.path),rename(inbox.path,claimed.path)==0 else{return}
        guard let info=try? claimed.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              info.isRegularFile==true,info.isSymbolicLink != true else{return}
        defer {try? fm.removeItem(at:claimed)}
        guard (info.fileSize ?? Int.max)<=65536,let bytes=try? Data(contentsOf:claimed),
              let req=try? JSONDecoder().decode(Request.self,from:bytes),UUID(uuidString:req.nonce) != nil else{return}
        var reply:[String:Any]=["nonce":req.nonce]
        do {
            guard (0...5).contains(Date().timeIntervalSince1970-req.issued) else {
                throw WorkspaceError.invalid("请求已过期，请重新核对")
            }
            let typing = panel.firstResponder is NSTextView
            let rows=try Self.execute(req.command,on:w,typing:typing)
            reply["items"]=rows
            reply["ok"]=true
        }catch{
            reply["ok"]=false
            reply["error"]=error.localizedDescription
        }
        do {
            let data=try JSONSerialization.data(withJSONObject:reply)
            try data.write(to:result,options:.atomic)
        }catch{NSLog("NotchTodo: 无法写入本地命令回执")}
    }

    private static func row(_ i:PendingItem)->[String:String] {
        ["id":i.id.uuidString,"title":i.title,"due":i.dueDay ?? "none","kind":i.kind.rawValue,
         "priority":i.level.label,"version":String(i.updatedAt.timeIntervalSinceReferenceDate)]
    }

    private static func execute(_ fields:[String:String],on w:WorkspaceModel,typing:Bool)throws->[[String:String]] {
        let action=fields["action"]
        if action=="list" && fields.count==1 {return w.data.items.filter{$0.status == .pending}.map(row)}
        if action?.hasPrefix("award.")==true {
            var book=w.book
            let rows=try book.command(fields,today:DayKey.key(w.now(),timeZone:w.timeZone))
            if book != w.book {
                guard !w.dirty,w.data.edit==nil,!typing,!w.choosingImage else{throw WorkspaceError.invalid("正在编辑，稍后再试")}
                guard w.updateBook({$0=book}) else{throw WorkspaceError.storage(w.error)}
            }
            return rows
        }
        let edit=action=="edit"
        let keys:Set<String>=["title","context","priority","due","kind"]
        let allowed=keys.union(edit ? ["action","id","version"]:["action","id"])
        guard (edit || action=="add"),let id=UUID(uuidString:fields["id"] ?? ""),
              Set(fields.keys).isSubset(of:allowed),!keys.isDisjoint(with:fields.keys) else {
            throw WorkspaceError.invalid("检查操作类型、任务 ID 和字段")
        }
        guard !w.dirty,w.data.edit==nil,!w.choosingImage,!typing else {
            throw WorkspaceError.invalid("正在编辑或有未保存输入，稍后再试")
        }
        let date=w.now()
        let existing=w.data.items.firstIndex{$0.id==id}
        var item=PendingItem(id:id,title:"",kind:.confirm,dueDay:DayKey.key(date,timeZone:w.timeZone),
                             createdAt:date,updatedAt:date,priority:.normal)
        if edit {
            guard let index=existing,w.data.items[index].status == .pending else {
                throw WorkspaceError.invalid("待办不存在或已处理")
            }
            item=w.data.items[index]
            guard row(item)["version"]==fields["version"] else {throw WorkspaceError.invalid("版本冲突，请先 list 核对")}
            item.updatedAt=max(date,item.updatedAt.addingTimeInterval(0.000001))
        }
        if let title=fields["title"] {item.title=title.trimmingCharacters(in:.whitespacesAndNewlines)}
        if let text=fields["context"] {item.context=text}
        if let due=fields["due"] {item.dueDay=due=="none" ? nil:due}
        if let name=fields["kind"] {
            guard let kind=ItemKind(rawValue:name) else {throw WorkspaceError.invalid("类型无效")}
            item.kind=kind
        }
        if let label=fields["priority"] {
            guard let level=Priority.allCases.first(where:{$0.label==label}) else {throw WorkspaceError.invalid("优先级无效")}
            item.priority=level
        }
        var next=w.data
        if let index=existing {
            if !edit {
                let old=next.items[index]
                guard old.status == .pending,old.title==item.title,old.context==item.context,
                      old.dueDay==item.dueDay,old.kind==item.kind,old.level==item.level else {
                    throw WorkspaceError.invalid("ID 已存在且内容不同，请核对")
                }
                return [row(old)]
            }
            next.items[index]=item
        } else {
            next.items.append(item)
        }
        try w.persistCommand(next)
        return [row(item)]
    }
}
