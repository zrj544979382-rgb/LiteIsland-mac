#if DIARY_PREVIEW
import SwiftUI

extension DailyBook {
    mutating func seedCabinet()throws {
        let names=["个人网站","轻岛 LiteIsland","一堂高手营","个人知识库","Agent 课程"]
        for (i,n) in names.enumerated(){
            let id=UUID()
            try record(id,n,"2025-12-10",i==1 ? .S:i==2 ? .B:.A)
            try cover(id,[3,0,1,2,4][i],nil)
            try place(id,i)
            if i==1 {try advance(id,UUID(),"发布第一版","2026-01-10",nil)}
        }
    }
}

/// Local acceptance window. No notch, clipboard, global shortcuts or production workspace.
@MainActor final class DiaryPreview {
    let w:WorkspaceModel
    let window:NSWindow
    let panel=PanelModel()
    init(testDirectory:URL?=nil) {
        let path=testDirectory ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/LiteIsland-CabinetPreview",isDirectory:true)
        w=WorkspaceModel(directory:path,cliPath:{nil})
        if w.data.items.isEmpty && !w.readOnly {
            let examples=[PendingItem(title:"梳理课程主题",priority:.high),PendingItem(title:"整理演示素材")]
            if w.commit({$0.items=examples}) {
                let now=Date()
                w.commit{ data in
                    for i in data.items.indices { data.items[i].status = .done;data.items[i].completedAt=now }
                    data.items.append(PendingItem(title:"准备下次分享",dueDay:DayKey.key(now,timeZone:.current),priority:.high))
                }
            }
        }
        w.rollDay()
        if testDirectory==nil {
            if w.book.groups.isEmpty {w.updateBook{try $0.seedCabinet()}}
            w.openAwards()
        } else {w.openDaily()}
        panel.testMode=testDirectory != nil
        panel.notchWidth=0
        panel.state = .expanded
        let utilities=UtilityModel(directory:path,isolated:true,readOnly:w.readOnly)
        panel.send={ [weak panel,weak w] event in
            guard let panel,let w,w.flushPendingInput() else{return}
            switch event {
            case .click,.toggle:w.selectSection(.tasks);panel.state = .expanded
            case .dismiss:panel.state = .compact
            case .hoverEntered:panel.state = .preview
            case .hoverLeft:panel.state = .compact
            }
        }
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:640,height:560),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="轻岛   ·   成长验收   /   离线示例"
        window.isReleasedWhenClosed=false
        window.appearance=NSAppearance(named:.aqua)
        window.contentView=NSHostingView(rootView:DiaryDemo(w:w,panel:panel,utilities:utilities))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
}

private struct DiaryDemo:View {
    @ObservedObject var w:WorkspaceModel
    @ObservedObject var panel:PanelModel
    let utilities:UtilityModel
    var body:some View {
        let size=PanelGeometry.frame(state:panel.state,screen:CGRect(x:0,y:0,width:640,height:560),notch:.zero,previewCount:w.previewItems.count).size
        PanelView(model:panel,workspace:w,utilities:utilities)
            .frame(width:size.width,height:size.height)
            .onHover { inside in
                if panel.state != .expanded {panel.send(inside ? .hoverEntered:.hoverLeft)}
            }
            .frame(width:640,height:560,alignment:.top)
            .background(LinearGradient(colors:[Color(red:0.86,green:0.93,blue:1),Color(red:0.86,green:0.97,blue:0.95),Color(red:1,green:0.96,blue:0.86)],startPoint:.topLeading,endPoint:.bottomTrailing))
    }
}
#endif
