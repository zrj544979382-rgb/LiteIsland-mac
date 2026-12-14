import SwiftUI

extension WorkspaceModel {
    func setIdeaTarget(_ id:String?) {
        var target:IdeaTarget?
        if let id {
            let table=id.trimmingCharacters(in:.whitespacesAndNewlines)
            guard syncSettings.valid,table != syncSettings.table,SyncSettings(base:syncSettings.base,table:table).valid else {
                islandMessage="请先配置任务 Base，并填写独立灵感表 ID";return
            }
            target=IdeaTarget(base:syncSettings.base,table:table)
        }
        if updateIsland({$0.ideaSync=target.map(IdeaQueue.init)}) {
            delivery?.cancel()
            islandMessage=id==nil ? "已停止灵感同步":"只同步此后收录的灵感"
            scheduleDelivery()
        }
    }
    func scheduleDelivery() {
        guard !readOnly,!delivering,!CommandLine.arguments.contains("--self-test") else{return}
        delivery?.cancel()
        guard let queue=island.ideaSync,queue.target.base==syncSettings.base,let next=queue.pending.filter({!$0.conflict && !tagging.contains($0.id)}).map(\.next).min() else{return}
        let work=DispatchWorkItem{[weak self] in self?.deliverOne()}
        delivery=work
        DispatchQueue.main.asyncAfter(deadline:.now()+max(0.3,next.timeIntervalSinceNow),execute:work)
    }
    func deliverOne() {
        guard !delivering,!readOnly,let queue=island.ideaSync,
              queue.target.base==syncSettings.base,queue.target.table != syncSettings.table,
              let entry=queue.pending.first(where:{!$0.conflict && !tagging.contains($0.id) && $0.next<=Date()}),
              let idea=island.ideas.first(where:{$0.id==entry.id}) else{return}
        delivering=true
        let path=cliPath()
        let database=directory.appendingPathComponent("workspace.sqlite")
        delivery=nil
        Task { @MainActor in
            let failure=await Task.detached(priority:.utility) { () -> SyncFailure? in
                do {
                    guard let path else{throw SyncFailure.offline}
                    try queue.target.send(idea) { cmd in
                        let db=try Database(database,readOnly:true)
                        let config=try SyncSettings.load(db)
                        let current=try LocalRepository.read(db).island?.ideaSync
                        guard config.base==queue.target.base, config.table != queue.target.table,
                              current?.generation==queue.generation,
                              current?.pending.contains(where:{$0.id==idea.id})==true else{throw SyncFailure.paused}
                        return try LarkTransport.call(cmd,executable:path)
                    }
                    return nil
                } catch SyncFailure.conflict {return .conflict}
                  catch {return .offline}
            }.value
            delivering=false
            guard !deliveryClosed else{return}
            if island.ideaSync?.generation==queue.generation {
                guard updateIsland({$0.ideaSync?.finish(idea.id,error:failure,at:Date())}) else {
                    islandMessage="同步结果未保存，重启后将重新核对";return
                }
            }
            scheduleDelivery()
        }
    }
    func retryIdeas() {
        if updateIsland({ state in
            guard var queue=state.ideaSync else{return}
            for i in queue.pending.indices {
                queue.pending[i].next=Date()
                queue.pending[i].conflict=false
            }
            state.ideaSync=queue
        }) {scheduleDelivery()}
    }
}

struct IdeaSyncSettings:View {
    @ObservedObject var w:WorkspaceModel
    @State private var id=""
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Text("飞书 · 灵感收集").font(.headline)
            if let queue=w.island.ideaSync {
                HStack {
                    Text("待同步 "+String(queue.pending.count)+" · 冲突 "+String(queue.pending.filter(\.conflict).count))
                    Button("重新核对"){w.retryIdeas()}
                    Button("关闭并清空待发"){id=queue.target.table;w.setIdeaTarget(nil)}
                }
                Text(queue.target.base==w.syncSettings.base ? "已开启 · "+queue.target.table : "Base 已变，暂停发送")
            } else {
                HStack {
                    TextField("当前任务 Base 内的独立灵感表 ID",text:$id).textFieldStyle(.roundedBorder)
                    Button("开启"){w.setIdeaTarget(id)}
                }
            }
            Text("只同步启用后收录的原文、标签、时间和去重 ID。关闭不会删除飞书记录。").font(.caption)
        }
    }
}
