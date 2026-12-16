import SwiftUI
import UniformTypeIdentifiers

struct Badge:View {
    let group:Keepsake
    let size:CGFloat
    private static let atlas=Bundle.main.url(forResource:"Badges",withExtension:"png").flatMap{NSImage(contentsOf:$0)}
    private static let crest=Bundle.main.url(forResource:"GoldCrest",withExtension:"png").flatMap{NSImage(contentsOf:$0)}
    static func art(_ index:Int,_ size:CGFloat)->some View {
        let i=(0...8).contains(index) ? index:0
        return Image(nsImage:atlas ?? NSImage(named:NSImage.applicationIconName) ?? NSImage())
            .resizable().frame(width:size*3,height:size*3)
            .offset(x:CGFloat(1-i%3)*size,y:CGFloat(1-i/3)*size)
            .frame(width:size,height:size).clipShape(Circle()).contentShape(Circle())
    }
    var body:some View {
        let gold=LinearGradient(colors:[.orange,.yellow,.white,.orange],startPoint:.topLeading,endPoint:.bottomTrailing)
        let star=group.grade == .S
        let hue:Color=group.grade == .B ? .blue:group.grade == .A ? .orange:star ? .yellow:.gray
        ZStack {
            if let data=group.photo,let image=NSImage(data:data){
                Image(nsImage:image).resizable().scaledToFill().frame(width:size,height:size).clipShape(Circle())
            }else{Self.art(group.art ?? 0,size)}
            if star,let crest=Self.crest {
                // Align the transparent aperture with the cover, independently of the crown.
                Image(nsImage:crest).resizable().interpolation(.high)
                    .frame(width:size*1.38,height:size*1.38)
                    .offset(y:-size*0.026)
            } else {
                Circle().strokeBorder(gold,lineWidth:3)
                Circle().strokeBorder(.white,lineWidth:1).padding(3)
                ForEach([-1,1],id:\.self){sign in
                    ForEach(0..<4,id:\.self){i in
                        Ellipse().fill(gold).frame(width:size*0.055,height:size*0.13)
                            .rotationEffect(.degrees(Double(sign)*47))
                            .offset(y:size*0.47)
                            .rotationEffect(.degrees(Double(sign)*(19+Double(i)*8)))
                    }
                }
                Text(group.grade?.rawValue ?? "·").font(.system(size:size*0.16,weight:.bold,design:.rounded))
                    .frame(width:size*0.26,height:size*0.26).background(.white,in:Circle())
                    .backgroundStyle(.white).overlay(Circle().fill(hue.opacity(0.32)).stroke(.white,lineWidth:1))
                    .offset(y:size*0.45)
            }
        }.frame(width:size,height:size).compositingGroup().allowsHitTesting(false).shadow(color:.black.opacity(0.13),radius:3,y:3)
    }
}

struct BadgeEditor:View {
    @ObservedObject var w:WorkspaceModel
    let group:Keepsake
    @State private var failure=""
    var body:some View {
        HStack(spacing:8){
            ForEach(0..<9,id:\.self){i in
                Button {w.updateBook{try $0.cover(group.id,i,nil)}} label:{
                    Badge.art(i,30).allowsHitTesting(false).overlay(Circle().stroke(group.art==i && group.photo==nil ? Color.blue:.clear,lineWidth:2)).contentShape(Circle())
                }.contentShape(Circle()).accessibilityLabel("内置插画 \(i+1)")
            }
            Button(group.photo==nil ? "自选图片":"更换图片"){
                let dialog=NSOpenPanel()
                dialog.allowedContentTypes=[.png,.jpeg]
                dialog.level = .popUpMenu
                w.choosingImage=true
                defer{w.choosingImage=false}
                if dialog.runModal() == .OK,let url=dialog.url {
                    do {
                        let data=try RewardPreferences.imported(url,badge:true)
                        failure=w.updateBook{try $0.cover(group.id,group.art ?? 0,data)} ? "":w.error
                    } catch {failure=error.localizedDescription}
                }
            }.foregroundStyle(.blue)
            if group.photo != nil {Badge(group:group,size:28)}
        }
        if !failure.isEmpty {Text(failure).foregroundStyle(.red)}
    }
}

struct Cabinet:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    let open:(UUID?)->Void
    @State private var editing=false
    @State private var choosing:Int?
    var body:some View {
        VStack(spacing:8){
            HStack {
                Text("我的代表作").font(.title3.bold())
                Spacer()
                Button(editing ? "完成":"编辑展柜"){editing.toggle();choosing=nil}.foregroundStyle(.blue).uiAnchor("cabinet-edit",model:panel)
            }
            if let slot=choosing {
                HStack {
                    Button("返回"){choosing=nil}
                    Spacer()
                    Button("移出展柜"){put(nil,slot)}.uiAnchor("unpin",model:panel)
                }
                ScrollView {
                    ForEach(w.book.groups){g in
                        Button {put(g.id,slot)} label:{
                            HStack {
                                Badge(group:g,size:34)
                                Text(g.displayName)
                                Spacer()
                                Text(g.firstDay ?? "待补日期")
                                Text(String(g.id.uuidString.prefix(6))).foregroundStyle(.secondary)
                            }.padding(6).contentShape(Rectangle())
                        }
                    }
                    if w.book.groups.isEmpty {Text("请先记录成果，再选择展位。")}
                }
            } else {
                HStack(spacing:24){slot(0);slot(1);slot(2)}
                HStack(spacing:40){slot(3);slot(4)}
                Button("查看全部成果  ›"){open(nil)}.foregroundStyle(.blue)
            }
        }.padding(12).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .background(LinearGradient(colors:[.blue.opacity(0.1),.white.opacity(0.55),.cyan.opacity(0.1)],startPoint:.top,endPoint:.bottom),in:RoundedRectangle(cornerRadius:18))
    }
    private func put(_ id:UUID?,_ slot:Int){
        if w.updateBook({try $0.place(id,slot)}){choosing=nil}
    }
    private func slot(_ i:Int)->some View {
        let id=w.book.seats?[i]
        let group=w.book.groups.first{$0.id==id}
        let d:CGFloat=i==1 ? 110:82
        return Button {
            if editing || id==nil {choosing=i} else {open(id)}
        } label:{
            VStack(spacing:10) {
                if let group {Badge(group:group,size:d)}
                else {
                    Circle().strokeBorder(.blue.opacity(0.28),style:StrokeStyle(lineWidth:1.5,dash:[5]))
                        .frame(width:d,height:d).overlay(Image(systemName:"plus").foregroundStyle(.blue))
                }
                Text(group?.displayName ?? "选择成果").font(.system(size:i==1 ? 16:14,weight:.medium))
                    .lineLimit(1).truncationMode(.middle)
                    .offset(y:group?.grade == .S ? 3:0)
            }.padding(.top,10).frame(width:148).contentShape(Rectangle())
        }.uiAnchor("seat-"+String(i),model:panel).draggable(editing ? id?.uuidString ?? "":"")
        .dropDestination(for:String.self){values,_ in
            guard editing,let value=values.first,let key=UUID(uuidString:value),w.book.seats?.contains(key)==true else{return false}
            return w.updateBook{try $0.place(key,i)}
        }
    }
}
