import SwiftUI
import AppKit
import ImageIO
import UniformTypeIdentifiers

struct RewardPreferences: Codable {
    var choice: SceneChoice = .automatic
    var photo: Data?

    static func imported(_ url: URL,badge:Bool=false) throws -> Data {
        let limit = 10 * 1024 * 1024
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard url.isFileURL, values.isRegularFile == true, (values.fileSize ?? Int.max) <= limit else {
            throw WorkspaceError.invalid("请选择 10 MB 以内的本地 PNG 或 JPEG")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer {try? file.close()}
        let bytes = try file.read(upToCount:limit+1) ?? Data()
        guard bytes.count <= limit,
              let source = CGImageSourceCreateWithData(bytes as CFData,nil),
              let type = CGImageSourceGetType(source) as String?,
              [UTType.png.identifier,UTType.jpeg.identifier].contains(type),
              CGImageSourceGetCount(source)==1,
              let meta = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width = meta[kCGImagePropertyPixelWidth] as? Int,
              let height = meta[kCGImagePropertyPixelHeight] as? Int,
              width>0, height>0, width <= 40_000_000 / height else {
            throw WorkspaceError.invalid("仅支持有效的静态 PNG 或 JPEG，最多 4000 万像素")
        }
        let options: [CFString:Any] = [kCGImageSourceThumbnailMaxPixelSize:badge ? 288:1200,
            kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source,0) == .statusComplete,
              let png = NSBitmapImageRep(cgImage:image).representation(using:badge ? .jpeg:.png,properties:badge ? [.compressionFactor:0.8]:[:]) else {
            throw WorkspaceError.invalid("图片不完整，请重新选择")
        }
        return png
    }

    static func load(in directory:URL)throws -> Self {
        let url=directory.appendingPathComponent("reward.plist")
        guard FileManager.default.fileExists(atPath:url.path) else{return Self()}
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard info.isSymbolicLink != true,info.isRegularFile==true,(info.fileSize ?? Int.max)<12_000_000 else {
            throw WorkspaceError.invalid("设置文件异常")
        }
        let prefs=try PropertyListDecoder().decode(Self.self,from:Data(contentsOf:url))
        if prefs.choice == .custom && prefs.photo.flatMap({NSImage(data:$0)}) == nil {
            throw WorkspaceError.invalid("无法显示自选图片")
        }
        return prefs
    }

    func save(in directory:URL)throws {
        guard choice != .custom || photo != nil else{throw WorkspaceError.invalid("请先选择图片")}
        let url=directory.appendingPathComponent("reward.plist")
        let tmp=directory.appendingPathComponent(UUID().uuidString+".tmp")
        defer {try? FileManager.default.removeItem(at:tmp)}
        try PropertyListEncoder().encode(self).write(to:tmp,options:.withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:tmp.path)
        guard rename(tmp.path,url.path)==0 else{throw WorkspaceError.storage("设置保存失败，已保留原设置")}
    }
}

extension Priority {
    var tint:Color {
        switch self {
        case .high:return Color(red:0.98,green:0.39,blue:0.36)
        case .normal:return Color(red:0.98,green:0.71,blue:0.13)
        case .low:return Color(red:0.19,green:0.58,blue:1)
        }
    }
    var ink:Color {
        switch self {case .high:return Color(red:0.67,green:0.14,blue:0.13)
        case .normal:return Color(red:0.52,green:0.31,blue:0)
        case .low:return Color(red:0.03,green:0.31,blue:0.66)}
    }
    var label:String {"P\(rawValue)"}
}
extension SceneChoice {
    var title:String {
        switch self{case .automatic:return "按时段";case .flower:return "开花";case .star:return "星星";case .kitten:return "小猫";case .custom:return "自选"}
    }
    var message:String {
        switch self{case .flower:return "今天的努力，开花了";case .star:return "今天的任务，全部搞定"
        case .kitten:return "辛苦了，安心收工";default:return "今天的事都完成了"}
    }
}

private struct Arc:Shape {
    var fraction:Double
    var animatableData:Double {get{fraction} set{fraction=newValue}}
    func path(in rect:CGRect)->Path {
        var path=Path()
        path.addArc(center:CGPoint(x:rect.midX,y:rect.maxY),radius:rect.width/2,
                    startAngle:.degrees(180),endAngle:.degrees(180+180*fraction),clockwise:false)
        return path
    }
}

struct ProgressGlass: View {
    let progress:DayProgress
    var small=false
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        let ratio=Double(progress.done)/Double(max(1,progress.total))
        let tint=progress.complete ? Color.green : (progress.urgency?.tint ?? .gray)
        let r:CGFloat=small ? 61:95
        let line:CGFloat=small ? 7:12
        let stroke=StrokeStyle(lineWidth:line,lineCap:.round)
        ZStack(alignment:.bottom) {
            Arc(fraction:1).stroke(.white.opacity(0.9),style:StrokeStyle(lineWidth:line+2,lineCap:.round))
            Arc(fraction:1).stroke(.cyan.opacity(0.13),style:stroke)
            if progress.total>0 {
                Arc(fraction:ratio).stroke(LinearGradient(colors:[.mint,tint],startPoint:.leading,
                    endPoint:UnitPoint(x:max(0.02,(1-cos(.pi*ratio))/2),y:0.5)),style:stroke)
                Circle().fill(RadialGradient(colors:[.white,tint,tint.opacity(0.74)],center:.topLeading,
                     startRadius:0,endRadius:line*1.3))
                    .overlay(Circle().stroke(.white,lineWidth:1))
                    .overlay {if progress.complete {Image(systemName:"checkmark").font(.system(size:line,weight:.bold)).foregroundStyle(.white).rotationEffect(.degrees(-180*ratio))}}
                    .frame(width:line*1.8,height:line*1.8).shadow(color:tint.opacity(0.44),radius:5)
                    .offset(x:-r,y:line*0.9).rotationEffect(.degrees(180*ratio),anchor:.bottom)
            }
            VStack(spacing:0) {
                HStack(alignment:.firstTextBaseline,spacing:2) {
                    Text("\(progress.done)").font(.system(size:small ? 25:39,weight:.semibold,design:.serif))
                    Text("/\(progress.total)").font(.system(size:small ? 21:33,weight:.light,design:.serif)).italic()
                }.lineLimit(1).minimumScaleFactor(0.58).frame(width:r*1.45)
                Text(progress.complete ? "今日已完成":"今日进度").font(.system(size:small ? 11:13,weight:.medium))
            }
            .foregroundStyle(Color(red:0.06,green:0.24,blue:0.30))
        }
        .frame(width:2*r,height:r).padding(.vertical,9)
        .animation(reduce ? nil : .easeInOut(duration:0.48),value:ratio)
        .animation(reduce ? nil : .easeInOut(duration:0.38),value:progress.urgency)
    }
}

struct RewardArt: View {
    let scene:SceneChoice
    let photo:Data?
    // The three illustrations share one original board. Omit its sample numbers and captions.
    private static let illustrations: [SceneChoice:NSImage] = {
        guard let url=Bundle.main.url(forResource:"Completion",withExtension:"png"),
              let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              let board=CGImageSourceCreateImageAtIndex(source,0,nil) else {return [:]}
        var images=[SceneChoice:NSImage]()
        for (i,choice) in [SceneChoice.flower,.star,.kitten].enumerated() {
            if let tile=board.cropping(to:CGRect(x:18+i*573,y:334,width:536,height:416)) {
                images[choice]=NSImage(cgImage:tile,size:NSSize(width:536,height:416))
            }
        }
        return images
    }()
    private var illustration:NSImage? {
        if scene == .custom,let photo {return NSImage(data:photo)}
        return Self.illustrations[scene]
    }
    var body:some View {
        if let image=illustration {
            Image(nsImage:image).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius:19))
                .overlay(RoundedRectangle(cornerRadius:19).stroke(.white.opacity(0.85),lineWidth:1))
                .shadow(color:.teal.opacity(0.14),radius:9,y:4)
        } else {
            let icon = scene == .flower ? "camera.macro" : scene == .star ? "star.fill" : "cat.fill"
            let colors:[Color] = scene == .flower ? [.mint,.teal] : scene == .star ? [.orange,.pink] : [.blue,.indigo]
            RoundedRectangle(cornerRadius:19).fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing))
                .aspectRatio(1.29,contentMode:.fit)
                .overlay(Image(systemName:icon).font(.system(size:48)).foregroundStyle(.white))
        }
    }
}

struct RewardSettings:View {
    @ObservedObject var w:WorkspaceModel
    @ObservedObject var panel:PanelModel
    var body:some View {
        VStack(spacing:13){
            Text("今日完成画面").font(.system(size:18,weight:.medium))
            HStack(spacing:7){
                ForEach(SceneChoice.allCases,id:\.rawValue){choice in
                    if choice != .custom || w.rewards.photo != nil {
                        Button {w.applyScene(choice)} label:{
                            Text(choice.title).padding(.horizontal,13).padding(.vertical,7)
                                .background(w.rewards.choice==choice ? .white.opacity(0.84):.white.opacity(0.22),in:Capsule())
                                .overlay(Capsule().stroke(w.rewards.choice==choice ? Color.teal.opacity(0.65):.clear,lineWidth:1))
                                .contentShape(Capsule())
                        }.buttonStyle(.plain)
                            .uiAnchor("scene-"+choice.rawValue,model:panel)
                    }
                }
            }
            Text("上午开花  ·  12 点起星星  ·  18 点起小猫").foregroundStyle(.secondary)
            RewardArt(scene:w.scene,photo:w.rewards.photo).frame(height:160)
            Text(w.scene.message).font(.system(size:16,weight:.medium))
            HStack {
                Button("从 Mac 选择图片…"){pick()}.uiAnchor("pick-image",model:panel)
                Button("恢复按时段切换"){w.applyScene(.automatic)}.uiAnchor("reset-scene",model:panel)
            }
            Text(w.rewardError.isEmpty ? "仅保存在本机 · 支持 PNG、JPEG，最大 10 MB":w.rewardError)
                .font(.system(size:12)).foregroundStyle(w.rewardError.isEmpty ? Color.secondary:Color.red)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .disabled(w.readOnly)
    }
    func pick(){
        let dialog=NSOpenPanel()
        dialog.allowedContentTypes=[.png,.jpeg]
        dialog.canChooseDirectories=false
        dialog.allowsMultipleSelection=false
        dialog.level = .popUpMenu
        w.choosingImage=true
        defer {w.choosingImage=false}
        if dialog.runModal() == .OK,let url=dialog.url {w.applyScene(.custom,url:url)}
    }
}
