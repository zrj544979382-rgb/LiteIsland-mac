import SwiftUI

extension Island {
    subscript(awards:Bool)->IdeaQueue? {
        get {awards ? awardSync:ideaSync}
        set {if awards {awardSync=newValue} else {ideaSync=newValue}}
    }
}

extension WorkspaceModel {
    func setIdeaTarget(_ id:String?,awards:Bool=false,milestones:String?=nil) {
        var target:IdeaTarget?
        if let id {
            let table=id.trimmingCharacters(in:.whitespacesAndNewlines)
            guard syncSettings.valid,table != syncSettings.table,table != island[!awards]?.target.table,SyncSettings(base:syncSettings.base,table:table).valid else {
                islandMessage="请先配置任务 Base，并填写不同的独立表 ID";return
            }
            if let child=milestones {
                guard awards,SyncSettings(base:syncSettings.base,table:child).valid,
                      child != table,child != syncSettings.table,child != island.ideaSync?.target.table else{
                    islandMessage="请核对里程碑表 ID";return
                }
            }
            guard table != island.awardSync?.milestones else{islandMessage="不能使用里程碑表";return}
            target=IdeaTarget(base:syncSettings.base,table:table)
        }
        if updateIsland({state in
            if milestones != nil && state.daily==nil {state.daily=DailyBook()}
            state[awards]=target.map{IdeaQueue(target:$0,milestones:milestones)}
        }) {
            delivery?.cancel()
            islandMessage=id==nil ? "已停止该表同步":"只同步此后新收录的内容"
            scheduleDelivery()
        }
    }
    private var nextDelivery:(Bool,IdeaQueue,IdeaQueue.Entry)? {
        var result:(Bool,IdeaQueue,IdeaQueue.Entry)?
        for awards in [false,true] {
            guard let q=island[awards],q.target.base==syncSettings.base,
                  q.target.table != syncSettings.table,q.target.table != island[!awards]?.target.table else{continue}
            var queued=Set<UUID>()
            for e in q.pending {
                if let packet=e.growth,!queued.insert(packet.parent.id).inserted {continue}
                guard !e.conflict,!tagging.contains(e.id) else{continue}
                if let current=result,current.2.next<=e.next {continue}
                result=(awards,q,e)
            }
        }
        return result
    }
    func scheduleDelivery() {
        guard !readOnly,!delivering,!CommandLine.arguments.contains("--self-test") else{return}
        delivery?.cancel()
        guard let (_,_,entry)=nextDelivery else{return}
        let next=entry.next
        let work=DispatchWorkItem{[weak self] in self?.deliverOne()}
        delivery=work
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0.3,next.timeIntervalSinceNow),execute:work)
    }
    func deliverOne() {
        guard !delivering,!readOnly,!deliveryClosed,let (awards,queue,candidate)=nextDelivery,candidate.next<=Date() else{return}
        var entry=candidate
        if entry.growth != nil && entry.started != true {
            entry.started=true
            guard let index=queue.pending.firstIndex(of:candidate),
                  updateIsland({$0.awardSync?.pending[index]=entry}) else{return}
        }
        let sending=entry
        let idea=awards ? nil:island.ideas.first{$0.id==entry.id}
        delivering=true
        let path=cliPath()
        let database=directory.appendingPathComponent("workspace.sqlite")
        delivery=nil
        Task { @MainActor in
            let failure=await Task.detached(priority:.utility) { () -> SyncFailure? in
                do {
                    guard let path else{throw SyncFailure.offline}
                    let request:Outbox.Request = { cmd in
                        let db=try Database(database,readOnly:true)
                        let config=try SyncSettings.load(db)
                        let current=try LocalRepository.read(db).island?[awards]
                        guard config.base==queue.target.base, config.table != queue.target.table,config.table != queue.milestones,
                              current?.generation==queue.generation,
                              current?.pending.contains(sending)==true else{throw SyncFailure.paused}
                        return try LarkTransport.call(cmd,executable:path)
                    }
                    if awards,let packet=sending.growth {
                        guard let child=queue.milestones else{throw SyncFailure.conflict}
                        try packet.deliver(queue.target,child:child,request:request)
                    } else if awards {try queue.target.send(sending,request:request)}
                    else if let idea {try queue.target.send(idea,request:request)}
                    else {throw SyncFailure.conflict}
                    return nil
                } catch SyncFailure.conflict {return .conflict}
                  catch {return .offline}
            }.value
            delivering=false
            guard !deliveryClosed else{return}
            if island[awards]?.generation==queue.generation {
                guard updateIsland({$0[awards]?.finish(entry.id,error:failure,at:Date())}) else {
                    islandMessage="同步结果未保存，重启后将重新核对";return
                }
            }
            scheduleDelivery()
        }
    }
    func retryIdeas(awards:Bool=false) {
        if updateIsland({ state in
            guard var queue=state[awards] else{return}
            for i in queue.pending.indices {
                queue.pending[i].next=Date()
                queue.pending[i].conflict=false
            }
            state[awards]=queue
        }) {scheduleDelivery()}
    }
}

struct IdeaSyncSettings:View {
    @ObservedObject var w:WorkspaceModel
    var awards=false
    @State private var id=""
    @State private var child=""
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(awards ? "飞书 · 成果库":"飞书 · 灵感收集").font(.headline)
            if let queue=w.island[awards] {
                HStack {
                    Text("待同步 "+String(queue.pending.count)+" · 冲突 "+String(queue.pending.filter(\.conflict).count))
                    Button("重新核对"){w.retryIdeas(awards:awards)}
                    Button("关闭并清空待发"){id=queue.target.table;w.setIdeaTarget(nil,awards:awards)}
                }
                Text(queue.target.base==w.syncSettings.base ? "已开启 · "+queue.target.table : "Base 已变，暂停发送")
            } else {
                HStack {
                    TextField("当前任务 Base 内的不同的独立表 ID",text:$id).textFieldStyle(.roundedBorder)
                        .onAppear{if id.isEmpty {id=w.syncSettings.templateTables?[awards ? "成果库":"灵感收集"] ?? ""}}
                    Button("开启"){w.setIdeaTarget(id,awards:awards,milestones:awards && !child.isEmpty ? child:nil)}
                }
                if awards {
                    TextField("里程碑表 ID · 留空仅旧版首次快照",text:$child).textFieldStyle(.roundedBorder)
                        .onAppear{child=w.syncSettings.templateTables?["成果里程碑"] ?? ""}
                }
            }
            Text(awards ? (w.island.awardSync?.milestones != nil || (w.island.awardSync==nil && !child.isEmpty) ? "双表 · 新成果名称、等级、分类、日期、里程碑与统计，撤销归档。图片和私人说明留在本机。":"旧版仅首次快照，不同步后续变化。"):"只同步启用后收录的原文、标签、时间和去重 ID。关闭不会删除飞书记录。").font(.caption)
        }
    }
}
