import SwiftUI

extension WorkspaceModel {
    func setDiary(_ change:(inout DiaryPrefs)->Void) {
        guard !readOnly else{return}
        var p=diary
        change(&p)
        guard p != diary else{return}
        do {
            if !diaryError.isEmpty { _ = try DiaryPrefs.load(directory) }
            try p.save(directory)
            diary=p
            diaryError=""
        } catch {diaryError="画面偏好保存失败，原配置已保留"}
    }
    func chooseScene(_ context:DiaryContext,change:Bool=false) {
        let stamp=now()
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=timeZone
        var selected=DiaryScene.sky
        setDiary { p in
            selected=p.pick(context,day:DayKey.key(stamp,timeZone:timeZone),
                            hour:cal.component(.hour,from:stamp),
                            sunday:cal.component(.weekday,from:stamp)==1,change:change)
        }
        if diaryScene != selected {diaryScene=selected}
    }
}

struct DiaryOptions:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            Text("回顾画面").font(.headline)
            HStack {
                ForEach(DiaryMode.allCases,id:\.self) {mode in
                    Button {
                        w.setDiary { $0.mode=mode;$0.reset() }
                    } label: {
                        Text(mode.rawValue).fontWeight(.medium).frame(maxWidth:.infinity).frame(height:29)
                            .foregroundStyle(w.diary.mode==mode ? Color.white:Color.primary)
                            .background(w.diary.mode==mode ? Color(red:0.03,green:0.46,blue:0.49):Color.white.opacity(0.78),in:Capsule())
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).uiAnchor("mode-"+mode.rawValue,model:panel)
                }
            }
            let fixed=w.diary.mode == .fixed
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:3)) {
                ForEach(DiaryScene.allCases,id:\.self) { s in
                    let chosen=fixed ? w.diary.fixed==s:w.diary.allowed.contains(s)
                    Button {
                        w.setDiary { p in
                            if fixed { p.fixed=s }
                            else if chosen {p.allowed.remove(s)}
                            else {p.allowed.insert(s)}
                            p.reset()
                        }
                    } label: {
                        VStack(spacing:3) {
                            DiaryBanner(scene:s).frame(height:45).clipShape(RoundedRectangle(cornerRadius:9))
                            Label(s.name,systemImage:chosen ? "checkmark.circle.fill":"circle")
                                .frame(maxWidth:.infinity,alignment:.leading).frame(height:22)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(chosen ? Color.teal:Color.secondary)
                        .disabled(!fixed && chosen && w.diary.allowed.count==1)
                        .uiAnchor("theme-"+String(s.rawValue),model:panel)
                }
            }
            if w.diary.mode == .smart || w.diary.mode == .random {
                Toggle("尽量避免连续两天相同",isOn:Binding(get:{w.diary.avoid},set:{value in
                    w.setDiary{$0.avoid=value;$0.reset()}
                }))
            }
            Text(w.diaryError.isEmpty ? "同一天重看保留首次选择。可在回顾中手动换图。":w.diaryError).font(.caption)
        }
    }
}

struct DiaryBanner:View {
    let scene:DiaryScene
    private static let atlas=Bundle.main.url(forResource:"Diary",withExtension:"png").flatMap{NSImage(contentsOf:$0)}
    var body:some View {
        GeometryReader { size in
            if let atlas=Self.atlas {
                let width=size.size.width
                let height=size.size.height
                let scale=max((width+6)/887,(height+6)/295)
                let cellW=atlas.size.width*scale/2
                let cellH=atlas.size.height*scale/3
                Image(nsImage:atlas).resizable().frame(width:cellW*2,height:cellH*3)
                    .offset(x:(width-cellW)/2-CGFloat(scene.rawValue%2)*cellW,
                            y:(height-cellH)/2-CGFloat(scene.rawValue/2)*cellH)
            }
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DiaryCard:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    let context:DiaryContext
    let caption:String
    let title:String
    let metrics:[(String,Int)]
    let prose:String
    var greeting:String?=nil
    var frozen:DiaryScene?=nil
    private var scene:DiaryScene {frozen ?? w.diaryScene}
    @State private var options=false
    private var closing:String {
        if let greeting,!DiaryCopy.clean(greeting).isEmpty {return DiaryCopy.clean(greeting)}
        switch w.book.tone {
        case .warm: return scene.line
        case .minimal: return scene.name
        case .clear: return "按记录回顾，完成 \(context.completed) 项。"
        }
    }
    var body:some View {
        VStack(spacing:0) {
            if options {
                DiaryOptions(w:w,panel:panel).padding(16).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                Button("返回回顾"){options=false;w.chooseScene(context)}
                    .buttonStyle(.borderedProminent).padding(10).uiAnchor("diary-options",model:panel)
            } else {
            ZStack(alignment:.leading) {
                DiaryBanner(scene:scene)
                LinearGradient(colors:[Color.black.opacity(0.50),.clear],startPoint:.leading,endPoint:.trailing)
                VStack(alignment:.leading,spacing:8) {
                    Text(caption).font(.system(size:13,weight:.medium))
                    Text(title).font(.system(size:25,weight:.semibold,design:.serif))
                }.foregroundStyle(.white).shadow(radius:4).padding(.horizontal,20)
            }.frame(height:164).clipShape(RoundedRectangle(cornerRadius:19))
            HStack(spacing:0) {
                ForEach(metrics.indices,id:\.self){i in
                    if i>0 {Divider().frame(height:22)}
                    HStack(spacing:8) {
                        Image(systemName:["checkmark.circle.fill","flag.fill","sparkles"][i])
                            .foregroundStyle([Color.teal,.orange,.blue][i])
                        Text(metrics[i].0).font(.system(size:13,weight:.medium))
                        Text(String(metrics[i].1)).font(.system(size:23,weight:.semibold,design:.rounded))
                    }.frame(maxWidth:.infinity)
                }
            }.frame(height:47).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.88)))
                .shadow(color:.black.opacity(0.09),radius:6,y:3).padding(.horizontal,10).padding(.top,-16)
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Label(scene.name,systemImage:"bookmark.fill").font(.system(size:15,weight:.semibold))
                    Spacer()
                    if frozen==nil {
                    Button {options=true} label:{
                        Label("画面偏好",systemImage:"slider.horizontal.3").frame(height:24).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(.secondary).uiAnchor("diary-options",model:panel)
                    if w.diary.mode != .fixed && w.diary.allowed.count>1 {
                        Button {w.chooseScene(context,change:true)} label:{
                            Label("换一张",systemImage:"arrow.triangle.2.circlepath").frame(height:24).contentShape(Rectangle())
                        }.buttonStyle(.plain).foregroundStyle(.teal).uiAnchor("diary-next",model:panel)
                    }
                }
                }
                if !w.diaryError.isEmpty {Text(w.diaryError).font(.caption).foregroundStyle(.orange)}
                Text(prose).font(.system(size:14)).lineSpacing(4).textSelection(.enabled)
                    .fixedSize(horizontal:false,vertical:true)
                Divider()
                HStack {
                    Image(systemName:"leaf").foregroundStyle(.teal)
                    Text(closing).font(.system(size:16,weight:.medium,design:.serif)).fixedSize(horizontal:false,vertical:true)
                }
            }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
                .background(LinearGradient(colors:[Color.white.opacity(0.92),Color(red:1,green:0.966,blue:0.89)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:18))
                .padding(.top,10)
            }
        }.foregroundStyle(Color(red:0.08,green:0.21,blue:0.26))
            .onAppear{if frozen==nil {w.chooseScene(context)}}
            .onChange(of:context.scope){_,_ in options=false;if frozen==nil {w.chooseScene(context)}}
    }
}
