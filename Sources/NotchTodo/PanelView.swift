import SwiftUI
import AppKit

@MainActor final class PanelModel: ObservableObject {
    @Published var state: PanelState = .compact
    @Published var notchWidth: CGFloat = 185
    @Published var notice = ""
    let reorder=TaskReorder()
    var testMode=false
    var controlFrames:[String:CGRect]=[:]
    var send: (PanelEvent) -> Void = { _ in }
}

struct NotchedGlass: Shape {
    var notchWidth: CGFloat
    func path(in r: CGRect) -> Path {
        if notchWidth == 0 {
            return RoundedRectangle(cornerRadius:min(24,r.height/2),style:.circular).path(in:r)
        }
        let left = r.midX-notchWidth/2, right = r.midX+notchWidth/2
        let depth = min(32,r.height), corner = min(24,r.height/2)
        var p=Path();p.move(to:CGPoint(x:0,y:0));p.addLine(to:CGPoint(x:left-10,y:0))
        p.addQuadCurve(to:CGPoint(x:left,y:10),control:CGPoint(x:left,y:0))
        p.addLine(to:CGPoint(x:left,y:max(10,depth-12)))
        p.addQuadCurve(to:CGPoint(x:left+12,y:depth),control:CGPoint(x:left,y:depth))
        p.addLine(to:CGPoint(x:right-12,y:depth))
        p.addQuadCurve(to:CGPoint(x:right,y:max(10,depth-12)),control:CGPoint(x:right,y:depth))
        p.addLine(to:CGPoint(x:right,y:10));p.addQuadCurve(to:CGPoint(x:right+10,y:0),control:CGPoint(x:right,y:0))
        p.addLine(to:CGPoint(x:r.width,y:0));p.addLine(to:CGPoint(x:r.width,y:r.height-corner))
        p.addQuadCurve(to:CGPoint(x:r.width-corner,y:r.height),control:CGPoint(x:r.width,y:r.height))
        p.addLine(to:CGPoint(x:corner,y:r.height));p.addQuadCurve(to:CGPoint(x:0,y:r.height-corner),control:CGPoint(x:0,y:r.height));p.closeSubpath();return p
    }
}

private struct FlatCapsule: View {
    let summary: CompactSummary

    private var accent: Color {
        if summary.completed { return Color(red:0.04,green:0.80,blue:0.46) }
        switch summary.urgency {
        case .high: return Color(red:1,green:0.42,blue:0.40)
        case .normal: return Color(red:1,green:0.76,blue:0.14)
        case .low: return Color(red:0.15,green:0.66,blue:1)
        case nil: return .clear
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.88),lineWidth:3)
            if summary.fraction == 0 {
                Circle().fill(accent).frame(width:4,height:4).offset(y:-9.5)
            } else {
                Circle().trim(from:0,to:summary.fraction)
                    .stroke(accent,style:StrokeStyle(lineWidth:3,lineCap:.round))
                    .rotationEffect(.degrees(-90))
            }
            if summary.completed {
                Image(systemName:"checkmark").font(.system(size:10,weight:.heavy))
                    .foregroundStyle(Color(red:0.01,green:0.54,blue:0.32))
            }
        }
        .frame(width:19,height:19)
        .frame(width:24,height:26)
    }

    var body: some View {
        HStack(spacing:3) {
            ring
            Text(summary.title)
                .font(.system(size:summary.completed ? 12.5 : 14,weight:.semibold))
                .foregroundStyle(Color(red:0.02,green:0.24,blue:0.21))
                .frame(maxWidth:.infinity)
            Text(String(summary.number))
                .font(.system(size:16,weight:.bold,design:.rounded)).monospacedDigit()
                .foregroundStyle(Color(red:0.02,green:0.15,blue:0.36))
                .frame(width:summary.number >= 100 ? 34 : 26,height:24)
                .background(LinearGradient(colors:[Color(red:0.83,green:0.93,blue:1),Color(red:0.59,green:0.81,blue:1)],startPoint:.top,endPoint:.bottom),in:Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.85),lineWidth:0.8))
                .shadow(color:.blue.opacity(0.16),radius:2,y:1)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.leading,7).padding(.trailing,5).frame(height:32)
        .accessibilityElement(children:.ignore)
        .accessibilityLabel("\(summary.title) \(summary.number)，今日已完成 \(summary.progress.done) 项，共 \(summary.progress.total) 项")
    }
}

struct PanelView: View {
    @ObservedObject var model: PanelModel
    @ObservedObject var workspace: WorkspaceModel
    let utilities:UtilityModel
    private let ink=Color(red:0.10,green:0.17,blue:0.21)
    var body: some View {
        VStack(spacing:0) {
            if model.notchWidth > 0 {
                physicalHeader
            } else if model.state == .compact {
                FlatCapsule(summary: CompactSummary(progress:workspace.progress,pending:workspace.pendingCount))
            } else {
                HStack(spacing:14) {
                    Text("全部待处理 \(workspace.pendingCount)")
                    Text("今日已完成 \(workspace.progress.done)")
                }
                .font(.system(size:12,weight:.semibold)).monospacedDigit()
                .frame(height:32)
            }
            if model.state == .preview { preview.padding(.horizontal,24).padding(.top,12) }
            if model.state == .expanded { expanded.padding(.horizontal,24).padding(.top,14) }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .foregroundStyle(ink)
        .background {
            if model.notchWidth == 0 && model.state == .compact {
                Capsule().fill(LinearGradient(colors:[
                    Color(red:0.73,green:1,blue:0.91).opacity(0.88),
                    Color(red:0.72,green:0.90,blue:1).opacity(0.91)
                ],startPoint:.leading,endPoint:.trailing))
                .glassEffect(.regular.tint(.white.opacity(0.12)),in:Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.9),lineWidth:1))
            } else {
                let shape=NotchedGlass(notchWidth:model.notchWidth)
                shape.fill(Color.white.opacity(0.67))
                    .overlay(LinearGradient(colors:[Color.blue.opacity(0.09),Color.mint.opacity(0.10),Color.yellow.opacity(0.05)],startPoint:.topLeading,endPoint:.bottomTrailing).clipShape(shape))
                    .glassEffect(.regular.tint(.white.opacity(0.18)),in:shape)
                    .overlay(shape.stroke(.white.opacity(0.8),lineWidth:1))
            }
        }
        .overlay {
            if workspace.unread && model.state == .compact {DailyGlow().allowsHitTesting(false)}
        }
        .contentShape(NotchedGlass(notchWidth:model.notchWidth))
        .onTapGesture { if model.state != .expanded { model.send(.click) } }
        .environment(\.colorScheme,.light)
        .coordinateSpace(name:"panel")
        .onPreferenceChange(UIFrameKey.self){model.controlFrames=$0}
        .accessibilityElement(children:.contain)
        .accessibilityIdentifier("notch-surface")
    }
    private var physicalHeader: some View {
        HStack(spacing:0) {
            if model.state == .compact {
                Text("待处理")
                    .font(.system(size:13,weight:.semibold))
                    .foregroundStyle(Color(red:0.02,green:0.25,blue:0.22))
                    .frame(width:52,height:24)
                    .background(Color(red:0.74,green:0.94,blue:0.87),in:Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.85),lineWidth:0.75))
                    .frame(width:60)
            } else {
                Text("待处理").font(.system(size:12,weight:.medium)).frame(width:60)
            }
            Color.clear.frame(width:model.notchWidth,height:32).allowsHitTesting(false)
            if model.state == .compact {
                Text(String(workspace.pendingCount))
                    .font(.system(size:16,weight:.bold,design:.rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.84)
                    .foregroundStyle(Color(red:0.02,green:0.22,blue:0.46))
                    .frame(width:40,height:24)
                    .background(Color(red:0.73,green:0.87,blue:1),in:Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.85),lineWidth:0.75))
                    .frame(width:60)
            } else {
                Text(String(workspace.pendingCount)).font(.system(size:12,weight:.semibold)).frame(width:24,height:22).background(.blue.opacity(0.13),in:Capsule()).frame(width:60)
            }
        }.frame(height:32)
    }
    private var preview: some View {
        VStack(spacing:10) {
            ProgressGlass(progress:workspace.progress,small:true)
            if workspace.progress.complete {
                Text(workspace.scene.message).font(.system(size:16,weight:.medium))
            } else {
                let rows=workspace.previewItems
                if rows.isEmpty {
                    Text("暂时没有待处理事项")
                } else {
                    ScrollView {
                        VStack(spacing:6) {
                            ForEach(rows) { item in
                                HStack(spacing:8) {
                                    Text(item.level.label).font(.caption).foregroundStyle(item.level.ink)
                                    Text(item.title).font(.system(size:14,weight:.medium))
                                        .fixedSize(horizontal:false,vertical:true)
                                    Spacer(minLength:0)
                                }
                                .padding(.horizontal,12).padding(.vertical,5).frame(minHeight:32)
                                .background(item.level.tint.opacity(0.15),in:RoundedRectangle(cornerRadius:9))
                                .uiAnchor("peek-"+item.id.uuidString,model:model)
                            }
                        }
                    }
                    .id(rows.first?.id)
                }
            }
            HStack {
                Spacer()
                if workspace.unread {
                    Button {model.send(.click);workspace.openDaily()} label:{
                        Label("读日记",systemImage:"book.closed").padding(.horizontal,9).frame(height:26)
                            .background(.white.opacity(0.7),in:Capsule()).overlay(DailyGlow().allowsHitTesting(false))
                    }.buttonStyle(.plain).uiAnchor("preview-diary",model:model)
                }
                Button {model.send(.click)} label:{Label("展开全部",systemImage:"chevron.down").font(.system(size:14,weight:.medium))}.buttonStyle(.plain).foregroundStyle(.blue).accessibilityIdentifier("expand-all").uiAnchor("expand-all",model:model);Spacer()}.padding(.bottom,14)
        }
    }
    private func navigationTab(_ title:String,_ id:String,_ selected:Bool,
                               unread:Bool=false,action:@escaping ()->Void)->some View {
        Button(action:action) {
            Text(title)
                .font(.system(size:15,weight:selected ? .semibold:.regular))
                .foregroundStyle(ink)
                .lineLimit(1)
                .padding(.horizontal,12).padding(.vertical,9)
                .background(selected ? Color.white.opacity(0.65):.clear,in:RoundedRectangle(cornerRadius:11))
                .overlay(alignment:.topTrailing) {
                    if unread {
                        Circle().fill(Color(red:0.93,green:0.70,blue:0.25))
                            .frame(width:6,height:6).padding(4).allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .uiAnchor(id,model:model)
    }
    private var expanded: some View {
        VStack(spacing:12) {
            HStack(spacing:8) {
                if workspace.settingsOpen {
                    navigationTab("灵感与成果","island-prefs",workspace.page == .preferences) {
                        workspace.openPage(.preferences)
                    }
                    navigationTab("通用","general-tab",workspace.page == nil && !workspace.showingSync && !workspace.showingUpdates) {
                        workspace.page=nil;workspace.showingUpdates=false;workspace.showingSync=false
                    }
                    navigationTab("飞书同步","sync-tab",workspace.page == nil && workspace.showingSync) {
                        workspace.page=nil;workspace.showingUpdates=false;workspace.showingSync=true
                    }
                    navigationTab("版本更新","update-tab",workspace.page == nil && workspace.showingUpdates) {
                        workspace.page=nil;workspace.showingSync=false;workspace.showingUpdates=true
                    }
                } else {
                    let regular=workspace.page == nil && !workspace.showingStats
                    navigationTab("待我处理","tab-待我处理",regular && workspace.data.selectedSection == .tasks){workspace.selectSection(.tasks)}
                    navigationTab("灵感","ideas",workspace.page == .ideas || (regular && workspace.data.selectedSection == .notes)) {workspace.openPage(.ideas)}
                    navigationTab("日记","daily",workspace.page == .daily,unread:workspace.unread) {workspace.openDaily()}
                    let candidate=workspace.pendingAwardDay
                    navigationTab("成果","awards",workspace.page == .awards,unread:candidate != nil){workspace.openAwards(candidate)}
                    navigationTab("统计","stats",workspace.showingStats) {workspace.openStats()}
                    navigationTab("剪贴板","tab-剪贴板",regular && workspace.data.selectedSection == .clipboard){workspace.selectSection(.clipboard)}
                }
                Spacer()
                Button {workspace.toggleSettings()} label:{SettingsEntry(open:workspace.settingsOpen,updates:workspace.updates)}
                    .buttonStyle(.plain).padding(.trailing,8).uiAnchor("settings",model:model)
                Button {model.send(.dismiss)} label:{Label("收起",systemImage:"chevron.up").font(.system(size:13))}.buttonStyle(.plain).accessibilityIdentifier("collapse").uiAnchor("collapse",model:model)
            }
            Divider()
            if workspace.page == .daily || workspace.page == .awards {DailyView(w:workspace,panel:model).id(workspace.page)}
            else if workspace.page == .ideas {IdeaView(w:workspace,panel:model)}
            else if workspace.page == .preferences {IslandSettings(w:workspace,panel:model)}
            else if workspace.settingsOpen {
                if workspace.showingUpdates {UpdatesView(model:workspace.updates,panel:model)}
                else if workspace.showingSync {SyncView(w:workspace,panel:model)}
                else {
                    RewardSettings(w:workspace,panel:model)
                    LoginSetting(model:utilities)
                }
            }
            else if workspace.showingStats {StatisticsView(w:workspace,panel:model)}
            else {switch workspace.data.selectedSection {
            case .tasks:TaskWorkspaceView(workspace:workspace,panel:model,reorder:model.reorder)
            case .notes:NotesWorkspaceView(workspace:workspace,panel:model)
            case .clipboard:ClipView(m:utilities,panel:model)
            }
            }
            if !workspace.error.isEmpty {HStack(alignment:.top){Text(workspace.error).font(.system(size:12)).foregroundStyle(.red).lineLimit(3).frame(maxWidth:.infinity,alignment:.leading);Button(workspace.readOnly ? "重新读取":(workspace.dirty ? "重试保存":"知道了")){if workspace.readOnly{workspace.reload()}else if workspace.dirty{_ = workspace.flush()}else{workspace.clearMessage()}}.buttonStyle(.plain).font(.system(size:12)).uiAnchor("retry-save",model:model)}}
            if !model.notice.isEmpty {Text(model.notice).font(.system(size:12)).foregroundStyle(.red).accessibilityIdentifier("notice")}
            HStack {Text(workspace.showingStats ? "仅本机统计" : workspace.data.selectedSection == .clipboard && !workspace.settingsOpen ? "仅保存在本机" : workspace.readOnly ? "只读 · 原文件保留":(workspace.dirty ? "未保存 · 输入仍在":(!workspace.error.isEmpty ? "本次操作未完成":"已保存到本机 · 不代办外部事项")));Spacer();Text(Bundle.main.bundleIdentifier=="local.liteisland.GrowthAcceptance" ? "独立验收 · 示例数据":Bundle.main.bundleIdentifier=="local.liteisland.P28Preview" ? "独立预览 · ⌃⌥I":"⌃⌥ Space")}.font(.system(size:11)).foregroundStyle(.secondary).padding(.bottom,18)
        }
    }
}

private struct UIFrameKey:PreferenceKey {
    static var defaultValue:[String:CGRect]=[:]
    static func reduce(value:inout [String:CGRect],nextValue:()->[String:CGRect]){value.merge(nextValue(),uniquingKeysWith:{$1})}
}
extension View {
    @ViewBuilder func uiAnchor(_ id:String,model:PanelModel)->some View {
        if model.testMode || id.hasPrefix("sort-") || id.hasPrefix("reorder-") {self.background(GeometryReader{geo in Color.clear.preference(key:UIFrameKey.self,value:[id:geo.frame(in:.named("panel"))])})} else {self}
    }
}

private struct SettingsEntry:View {
    let open:Bool
    @ObservedObject var updates:UpdatesModel
    var body:some View{
        Label(open ? "返回":"设置",systemImage:open ? "chevron.left":"gearshape")
            .overlay(alignment:.topTrailing){
                if updates.available != nil && !open {
                    Circle().fill(.blue).frame(width:7,height:7).offset(x:5,y:-3)
                }
            }
    }
}
