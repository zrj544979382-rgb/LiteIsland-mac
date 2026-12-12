import AppKit
import SwiftUI
import ServiceManagement

@MainActor final class UtilityModel:ObservableObject {
    let isolated:Bool
    let file:URL
    private let testBoard:NSPasteboard?
    var board:NSPasteboard {testBoard ?? .general}
    @Published private(set) var clips=ClipHistory()
    @Published private(set) var message=""
    @Published private(set) var blocked=false
    @Published private(set) var login=SMAppService.Status.notRegistered
    @Published private(set) var loginMessage=""
    @Published var editing:ClipEntry?
    @Published var text=""
    private var change=0
    private var nextRead:TimeInterval=0
    private var nextClean=Date.distantPast
    init(directory:URL,isolated:Bool,readOnly:Bool) {
        self.isolated=isolated
        testBoard=isolated ? NSPasteboard(name:.init("007-"+UUID().uuidString)):nil
        file=directory.appendingPathComponent("clips.plist")
        guard !readOnly else {blocked=true;message="数据只读，暂停采集";return}
        guard FileManager.default.fileExists(atPath:file.path) else{return}
        do {
            let info=try file.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey])
            guard info.isSymbolicLink != true,info.isRegularFile==true,(info.fileSize ?? Int.max)<=10_000_000 else {
                throw WorkspaceError.invalid("历史文件异常")
            }
            var saved=try PropertyListDecoder().decode(ClipHistory.self,from:Data(contentsOf:file))
            guard saved.entries.count<=250,saved.entries.filter(\.pinned).count<=50,
                  Set(saved.entries.map(\.id)).count==saved.entries.count,
                  saved.entries.allSatisfy({ClipHistory.valid($0.text) && $0.date.timeIntervalSinceReferenceDate.isFinite})
            else {throw WorkspaceError.invalid("无效历史")}
            let oldCount=saved.entries.count
            saved.clean(at:Date())
            if oldCount != saved.entries.count {try write(saved)}
            clips=saved
            if saved.enabled {change=board.changeCount}
        }catch{blocked=true;message="历史文件异常，已停止记录并保留原文件"}
    }
    func close(){testBoard?.releaseGlobally()}
    private func write(_ value:ClipHistory)throws {
        let encoded=try PropertyListEncoder().encode(value)
        guard encoded.count<=10_000_000 else{throw WorkspaceError.invalid("历史记录过大")}
        let temp=file.deletingLastPathComponent().appendingPathComponent(UUID().uuidString+".tmp")
        defer {try? FileManager.default.removeItem(at:temp)}
        try encoded.write(to:temp,options:.withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:temp.path)
        guard rename(temp.path,file.path)==0 else{throw WorkspaceError.storage("剪贴板保存失败")}
    }
    @discardableResult func update(_ operation:(inout ClipHistory)throws->Void)->Bool {
        guard !blocked else{return false}
        do {
            var new=clips
            try operation(&new)
            if new != clips {try write(new);clips=new}
            message=""
            return true
        }catch {message=error.localizedDescription;return false}
    }
    func toggle() {
        if clips.enabled {
            if !update({$0.enabled=false}) {
                clips.enabled=false
                message="本次已停采，关闭设置未保存，重启可能恢复"
            }
        }else{
            guard board.accessBehavior != .alwaysDeny else{message="系统不允许读取剪贴板";return}
            change=board.changeCount
            update{$0.enabled=true}
        }
    }
    func tick(force:Bool=false) {
        guard !blocked else{return}
        let now=Date()
        if now>=nextClean {
            nextClean=now.addingTimeInterval(30)
            var fresh=clips
            fresh.clean(at:now)
            if fresh != clips && !update({$0=fresh}) {
                fresh.enabled=false;clips=fresh
                blocked=true;message="已隐藏过期项，未能写入清理结果，已暂停"
            }
        }
        let clock=ProcessInfo.processInfo.systemUptime
        guard clips.enabled,force || clock>=nextRead else{return}
        nextRead=clock+0.5
        let token=board.changeCount
        guard change != token else{return}
        change=token
        guard board.accessBehavior != .alwaysDeny else{message="系统不允许读取剪贴板";return}
        guard let items=board.pasteboardItems,items.count==1,let item=items.first,
              ClipHistory.safe(item.types.map(\.rawValue)),let value=item.string(forType:.string),
              board.changeCount==token,ClipHistory.valid(value) else{return}
        update{$0.accept(value,at:now)}
    }
    func copy(_ entry:ClipEntry) {
        board.clearContents()
        let written=board.setString(entry.text,forType:.string)
        change=board.changeCount
        message=written && board.string(forType:.string)==entry.text ? "已复制":"复制未确认，请重试"
    }
    func refreshLogin(){login=SMAppService.mainApp.status}
    static func loginText(_ state:SMAppService.Status)->String {
        switch state {
        case .notRegistered:return "未开启"
        case .enabled:return "已开启"
        case .requiresApproval:return "待系统批准"
        case .notFound:return "系统未找到应用"
        @unknown default:return "状态未知"
        }
    }
    static func loginAction(_ state:SMAppService.Status)->String {
        switch state {
        case .enabled:return "关闭"
        case .notRegistered:return "开启"
        default:return "前往系统设置"
        }
    }
    func changeLogin() {
        guard !isolated else{return}
        refreshLogin()
        do {
            switch login {
            case .enabled:try SMAppService.mainApp.unregister()
            case .notRegistered:try SMAppService.mainApp.register()
            default:SMAppService.openSystemSettingsLoginItems()
            }
            loginMessage=""
        }catch{loginMessage=error.localizedDescription}
        refreshLogin()
    }
}

struct LoginSetting:View {
    @ObservedObject var model:UtilityModel
    var body:some View {
        HStack {
            Image(systemName:"power")
            Text("登录 Mac 时启动")
            Text(UtilityModel.loginText(model.login)).foregroundStyle(.secondary)
            Spacer()
            if !model.loginMessage.isEmpty {Text(model.loginMessage).font(.caption).foregroundStyle(.red).lineLimit(2)}
            Button(UtilityModel.loginAction(model.login)){model.changeLogin()}
                .disabled(model.isolated)
        }.font(.system(size:13)).padding(.horizontal,12)
        .onAppear{model.refreshLogin()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){_ in model.refreshLogin()}
    }
}

struct ClipView:View {
    @ObservedObject var m:UtilityModel
    @ObservedObject var panel:PanelModel
    @State private var search=""
    @State private var clearing=false
    @State private var deleting:UUID?
    private var rows:[ClipEntry] {
        let result=m.clips.entries.filter{search.isEmpty || $0.text.localizedCaseInsensitiveContains(search)}
        return result.filter(\.pinned)+result.filter{!$0.pinned}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack {
                Text("剪贴板历史").font(.system(size:18,weight:.medium))
                Spacer()
                Button(m.clips.enabled ? "停止记录":"开启记录"){m.toggle()}.uiAnchor("clip-switch",model:panel)
            }
            Text("仅本机纯文本 · 7 天或 200 条 · 固定内容长期保留。未标记的密码也可能被记录。")
                .font(.system(size:12)).foregroundStyle(.secondary)
            if let entry=m.editing {
                TextEditor(text:$m.text).font(.body).padding(8).uiAnchor("clip-text",model:panel)
                HStack {
                    Button("取消"){m.editing=nil;m.text=""}
                    Spacer()
                    Button("保存固定内容"){
                        if m.update({try $0.edit(entry.id,m.text)}){m.editing=nil;m.text=""}
                    }.uiAnchor("clip-save",model:panel)
                }
            } else {
                HStack {
                    TextField("搜索本机历史",text:$search).textFieldStyle(.roundedBorder).uiAnchor("clip-search",model:panel)
                    if clearing {Button("取消"){clearing=false}}
                    Button(clearing ? "确认清空普通历史":"清空普通历史"){
                        if clearing {m.update{$0.entries.removeAll{!$0.pinned}}}
                        clearing.toggle()
                    }.uiAnchor("clip-clear",model:panel)
                }
                if rows.isEmpty {
                    Spacer()
                    Text(search.isEmpty ? (m.clips.enabled ? "复制新的纯文本后会出现在这里":"记录已关闭，不会读取先前复制的内容"):"没有匹配的记录")
                        .foregroundStyle(.secondary).frame(maxWidth:.infinity)
                    Spacer()
                }else{
                    ScrollView {LazyVStack(spacing:6){ForEach(rows){entry in row(entry)}}}
                }
            }
            if !m.message.isEmpty {Text(m.message).font(.caption).foregroundStyle(.secondary)}
        }.disabled(m.blocked).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
    }
    private func row(_ entry:ClipEntry)->some View {
        HStack {
            Text(entry.text).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
            Button("复制"){m.copy(entry)}.uiAnchor("clip-copy-"+entry.id.uuidString,model:panel)
            Button(entry.pinned ? "取消固定":"固定"){m.update{try $0.pin(entry.id,at:Date())}}
                .uiAnchor("clip-pin-"+entry.id.uuidString,model:panel)
            if entry.pinned {
                Button("编辑"){m.editing=entry;m.text=entry.text}.uiAnchor("clip-edit-"+entry.id.uuidString,model:panel)
            }
            Button(deleting==entry.id ? "确认删除":"删除"){
                if deleting==entry.id {m.update{$0.entries.removeAll{$0.id==entry.id}};deleting=nil}
                else {deleting=entry.id}
            }.uiAnchor("clip-delete-"+entry.id.uuidString,model:panel)
        }.font(.system(size:13)).padding(10)
            .background(entry.pinned ? Color.yellow.opacity(0.15):Color.white.opacity(0.48),in:RoundedRectangle(cornerRadius:14))
    }
}
