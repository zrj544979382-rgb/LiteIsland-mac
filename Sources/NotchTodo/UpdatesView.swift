import SwiftUI

@MainActor final class UpdatesModel:ObservableObject {
    @Published private(set) var preferences:UpdatePreferences
    @Published private(set) var message="尚未检查"
    @Published private(set) var available:AppRelease?
    @Published private(set) var busy=false
    private let directory:URL
    private var timer:Timer?
    private var job:Task<Void,Never>?
    private var isolated=true

    init(directory:URL){
        self.directory=directory
        preferences=UpdatePreferences.load(directory)
        if let time=preferences.lastAttempt {message="上次检查 · "+time.formatted()}
    }
    func start(isolated:Bool) {
        self.isolated=isolated
        guard !isolated else{return}
        if preferences.due(Date()) {check()}
        timer=Timer.scheduledTimer(withTimeInterval:3600,repeats:true){[weak self] _ in
            Task {@MainActor in
                guard let self,self.preferences.due(Date(),isolated:self.isolated) else{return}
                self.check()
            }
        }
    }
    func stop(){timer?.invalidate();job?.cancel()}
    func toggle(){
        var next=preferences
        next.automatic.toggle()
        do {try next.save(directory);preferences=next}
        catch {message="未保存，请检查目录权限。";return}
        if !next.automatic {
            job?.cancel()
            busy=false
            message="自动检查已关闭"
        } else if next.due(Date(),isolated:isolated){check()}
    }
    func check(){
        guard !busy else{return}
        guard !isolated else{message="隔离模式未联网";return}
        busy=true
        message="正在检查…"
        preferences.lastAttempt=Date()
        try? preferences.save(directory)
        job=Task { [weak self] in
            do {
                let found=try await AppRelease.check(current:AppRelease.current)
                guard let self,!Task.isCancelled else{return}
                self.available=found
                self.message=found.map{"新版本 · "+$0.tag} ?? "没有发现更高版本"
            } catch {
                guard let self,!Task.isCancelled else{return}
                self.message="暂时无法检查，请稍后重试。"
            }
            self?.busy=false
        }
    }
}

struct UpdatesView:View {
    @ObservedObject var model:UpdatesModel
    let panel:PanelModel
    var body:some View {
        VStack(spacing:15){
            Spacer()
            Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:82,height:82)
            Text("LiteIsland").font(.system(size:25,weight:.semibold,design:.rounded))
            Text("轻岛 · "+AppRelease.current+" Preview").foregroundStyle(.secondary)
            Toggle("每天自动检查新版",isOn:Binding(get:{model.preferences.automatic},set:{_ in model.toggle()}))
                .uiAnchor("auto-update",model:panel)
            HStack{
                Text(model.message).font(.callout)
                Button("检查更新"){model.check()}.disabled(model.busy).uiAnchor("check-update",model:panel)
                if let release=model.available {Link("前往下载",destination:release.link)}
            }
            Text("仅查询 GitHub 公开版本，包含预览版。由你决定是否下载和安装。")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
        }.frame(maxWidth:.infinity)
    }
}
