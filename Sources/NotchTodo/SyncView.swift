import SwiftUI

struct SyncView:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    @State private var draft=SyncSettings()
    @State private var feedback=""
    @State private var confirming=false
    @State private var preparing=false
    @State private var templateNotice=""
    private func prepare() {
        let base=draft.base.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let cli=w.cliPath(),!preparing else{templateNotice="请先安装并登录 lark-cli";return}
        preparing=true
        templateNotice="正在核对四张表…"
        Task { @MainActor in
            defer {preparing=false}
            do {
                let ids=try await Task.detached(priority:.utility) {
                    try BaseTemplate.prepare(base){try LarkTransport.call($0,executable:cli)}
                }.value
                guard let table=ids["任务清单"],!w.syncStatus.enabled else{return}
                var next=SyncSettings(base:base,table:table)
                next.templateTables=ids
                try w.saveSync(next)
                draft=next
                templateNotice="已配置四表。灵感和成果可在「灵感与成果」分别开启。"
            } catch SyncFailure.conflict {templateNotice="同名表重复或列不兼容，请核对。未覆盖原表。"}
              catch {templateNotice="未完成，请检查 Base、登录和权限。可重新核对已建表。"}
        }
    }
    private func field(_ name:String,_ value:Binding<String>)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(name).foregroundStyle(.secondary)
            TextField(name,text:value).textFieldStyle(.roundedBorder).labelsHidden().disabled(w.syncStatus.enabled)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:11){
            HStack{
                Label("飞书多维表格",systemImage:"square.grid.2x2").font(.headline)
                Spacer()
                Text(SyncSettings.detect()==nil ? "未找到 lark-cli · 本机可用":"已发现 lark-cli · 未核验权限").foregroundStyle(.secondary)
            }
            HStack{field("Base ID",$draft.base);field("数据表 ID · tbl 开头",$draft.table)}
            if !w.syncStatus.enabled {
                HStack {
                    Button("创建或复用四表并保存"){prepare()}
                        .disabled(preparing || draft.base.isEmpty || w.readOnly || w.island.awardSync != nil || w.island.ideaSync != nil)
                    Text(templateNotice.isEmpty ? "填写 Base ID，自动配好任务、灵感、成果和里程碑。不会开启同步。":templateNotice).font(.caption)
                }
            }
            Text("对应文本列 · 前两列必填，其他留空可排除").foregroundStyle(.secondary)
            HStack{field("唯一标识",$draft.key);field("标题",$draft.title);field("日期",$draft.day);field("优先级",$draft.priority);field("状态",$draft.status)}
            Toggle("包含现在的 \(w.data.items.count) 条任务（含已完成）",isOn:$draft.includeExisting).disabled(w.syncStatus.enabled)
            VStack(alignment:.leading,spacing:6){
                Text(draft.includeExisting ? "首次范围 · 全部任务及以后新增":"首次范围 · 仅启用后新建，历史 0 条").fontWeight(.medium)
                Text("样例　ID · 设计评审"+(draft.day.isEmpty ? "":" · 2026-01-01")+(draft.priority.isEmpty ? "":" · P1")+(draft.status.isEmpty ? "":" · 待处理"))
                Text("单向写入。上下文、速记、图片和剪贴板仅留本机。").foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(.blue.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
            HStack{
                Text(w.syncStatus.enabled ? "同步已开启 · 队列 \(w.syncStatus.pending) · 重试 \(w.syncStatus.retries) · 冲突 \(w.syncStatus.conflicts)" : feedback.isEmpty ? (draft.valid ? "关闭 · 未上传":"请检查 ID 和列名，列名不可重复"):feedback).lineLimit(2)
                Spacer()
                Button("保存配置"){
                    do{if draft.base != w.syncSettings.base {draft.templateTables=nil};try w.saveSync(draft);feedback="已保存到本机 · 同步关闭"}
                    catch{feedback=error.localizedDescription}
                }.disabled(!draft.valid || w.readOnly || w.syncStatus.enabled).uiAnchor("sync-save",model:panel)
                if w.syncStatus.enabled {
                    Button("重查"){w.retrySync()}.buttonStyle(.plain)
                    Button("停用"){w.switchSync(false);confirming=false;feedback=""}
                        .buttonStyle(.plain).foregroundStyle(.red).uiAnchor("sync-off",model:panel)
                } else {
                    Button(confirming ? "确认并启用":"启用同步"){
                        if confirming {w.switchSync(true);confirming=false}
                        else {confirming=true}
                    }.buttonStyle(.plain).foregroundStyle(.blue)
                    .disabled(!draft.valid || draft != w.syncSettings || w.readOnly || (SyncSettings.detect()==nil && !CommandLine.arguments.contains("--self-test")))
                    .uiAnchor("sync-on",model:panel)
                }
            }
            if !w.syncMessage.isEmpty{Text(w.syncMessage).foregroundStyle(.orange)}
            if w.syncStatus.conflicts>0 {
                Text("存在冲突。请在表中核对任务 ID 和独占列，修正后重查。").foregroundStyle(.orange)
            } else if w.syncStatus.enabled {
                Text("停用将清空待传队列。在途请求可能完成，远端数据保留。").foregroundStyle(.secondary)
            } else if confirming {
                Text("请确认以上范围与目标，仅使用本助手独占的文本列。确认后自动写入。").foregroundStyle(.orange)
            }
            Spacer(minLength:0)
        }.font(.system(size:13)).padding(.horizontal,8)
        .disabled(preparing)
        .onAppear{draft=w.syncSettings}
        .onChange(of:draft){_,_ in feedback="";confirming=false}
    }
}
