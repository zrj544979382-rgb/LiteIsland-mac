import SwiftUI

struct TaskWorkspaceView:View {
    @ObservedObject var workspace:WorkspaceModel
    @ObservedObject var panel:PanelModel
    @ObservedObject var reorder:TaskReorder
    @State private var hovered:UUID?
    @State private var position=ScrollPosition(idType:UUID.self)
    private func color(_ kind:ItemKind)->Color{switch kind{case .confirm:return .mint;case .reply:return .blue;case .decide:return .yellow}}
    var body:some View {
        if workspace.searching {
            TaskSearchView(workspace:workspace,panel:panel)
        } else { taskList }
    }
    private var taskList:some View {
        VStack(spacing:12){
            HStack(spacing:5){
                ForEach(ItemRange.allCases,id:\.rawValue){range in
                    Button{workspace.selectRange(range)}label:{Text(range.label).font(.system(size:13,weight:workspace.data.selectedRange==range ? .semibold:.regular)).padding(.horizontal,12).padding(.vertical,7).background(workspace.data.selectedRange==range ? .white.opacity(0.7):.clear,in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain).uiAnchor("range-"+range.rawValue,model:panel)
                }
                Spacer()
                Button{workspace.beginSearch()}label:{Label("搜索",systemImage:"magnifyingglass").font(.system(size:13))}
                    .buttonStyle(.plain).help("搜索全部任务 ⌘F").disabled(workspace.data.form.open)
                    .uiAnchor("search-open",model:panel)
                Button{workspace.showDraft()}label:{Label("新建",systemImage:"plus").font(.system(size:13,weight:.medium))}.buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("new-task",model:panel)
            }
            .disabled(workspace.data.edit != nil)
            if workspace.data.form.open {composer.id(workspace.data.edit?.id)}
            else if let item=workspace.selectedItem {detail(item)}
            else {
                if workspace.data.selectedRange == .today {
                    ProgressGlass(progress:workspace.progress)
                }
                if workspace.data.selectedRange == .today && workspace.progress.complete && !workspace.dirty {
                    RewardArt(scene:workspace.scene,photo:workspace.rewards.photo).frame(maxHeight:163)
                        .uiAnchor("all-done-art",model:panel)
                    Text(workspace.scene.message).font(.system(size:17,weight:.medium))
                    Button("查看已处理"){workspace.selectRange(.completed)}.buttonStyle(.plain)
                        .foregroundStyle(.blue).uiAnchor("see-completed",model:panel)
                } else if workspace.visibleItems.isEmpty {emptyState}
                else {
                    let rows=workspace.visibleItems
                    let counts=Dictionary(grouping:rows,by:\.level).mapValues(\.count)
                    ScrollView {
                        LazyVStack(spacing:8) {
                            ForEach(rows) { item in
                                taskRow(item,canMove:workspace.canReorder && counts[item.level,default:0]>1)
                            }
                        }
                    }
                    .uiAnchor("sort-viewport",model:panel)
                    .scrollPosition($position)
                    .onScrollGeometryChange(for:CGPoint.self) { geo in
                        CGPoint(x:max(0,geo.contentSize.height-geo.containerSize.height),y:geo.contentOffset.y)
                    } action: { _, metrics in
                        reorder.limit=metrics.x
                        reorder.offset=metrics.y
                    }
                    .onAppear {
                        let binding=$position
                        reorder.scroll={ y in binding.wrappedValue.scrollTo(y:y) }
                    }
                    .onChange(of:workspace.data.selectedRange) { reorder.cancel() }
                    .onDisappear { reorder.cancel();reorder.scroll=nil;hovered=nil }
                    .overlay(alignment:.center) {
                        if reorder.line?.forbidden == true {
                            Text("只能在相同优先级内移动").font(.callout).padding(10)
                                .background(.regularMaterial,in:Capsule()).allowsHitTesting(false)
                        }
                    }
                }
            }
        }.disabled(workspace.readOnly).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
    }
    private func taskRow(_ item:PendingItem,canMove:Bool)->some View {
        let done=item.status == .done
        return HStack(spacing:11) {
            Button{workspace.toggleItem(item.id)}label:{
                Image(systemName:done ? "arrow.uturn.backward.circle":"circle")
                    .font(.system(size:20,weight:.regular)).frame(width:27,height:29).contentShape(Rectangle())
            }.buttonStyle(.plain).help(done ? "重新打开":"标记已完成").uiAnchor("item-toggle-"+item.id.uuidString,model:panel)
            Button{workspace.editItem(item.id)}label:{
                VStack(alignment:.leading,spacing:3){
                    Text(item.title).font(.system(size:16,weight:.medium)).lineLimit(1).strikethrough(done)
                    Text(item.kind.label+" · "+(item.dueDay ?? "无日期"))
                        .font(.system(size:12)).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("编辑任务").uiAnchor("item-edit-"+item.id.uuidString,model:panel)
            if canMove {
                TaskGrip(visible:hovered==item.id || reorder.source==item.id)
                    .uiAnchor("reorder-"+item.id.uuidString,model:panel)
            }
            Button{workspace.cyclePriority(item.id)}label:{
                Text(item.level.label).font(.system(size:13,weight:.medium)).foregroundStyle(item.level.ink)
                    .padding(.horizontal,10).padding(.vertical,5).background(item.level.tint.opacity(0.17),in:Capsule())
            }.buttonStyle(.plain).help("切换优先级").uiAnchor("priority-"+item.id.uuidString,model:panel)
            Button{workspace.selectItem(item.id)}label:{Text("查看 ›").font(.system(size:13))}
                .buttonStyle(.plain).uiAnchor("item-view-"+item.id.uuidString,model:panel)
        }.padding(.horizontal,14).padding(.vertical,10)
          .background(.white.opacity(0.45),in:RoundedRectangle(cornerRadius:15))
          .background(item.level.tint.opacity(done ? 0.04:0.24),in:RoundedRectangle(cornerRadius:15))
          .overlay(RoundedRectangle(cornerRadius:15).stroke(.white.opacity(0.76),lineWidth:1))
          .opacity(reorder.source==item.id ? 0.58 : 1)
          .uiAnchor("sort-row-"+item.id.uuidString,model:panel)
          .onHover { inside in
              if inside { hovered=item.id } else if hovered==item.id { hovered=nil }
          }
          .overlay(alignment:reorder.line?.after==true ? .bottom : .top) {
              if let line=reorder.line, line.id==item.id, !line.forbidden {
                  Capsule().fill(Color.accentColor).frame(height:3).padding(.horizontal,6)
                      .allowsHitTesting(false)
              }
          }
    }
    private var emptyState:some View {
        VStack(spacing:14){Spacer();Image(systemName:"checkmark.circle").font(.system(size:34,weight:.light)).foregroundStyle(.teal.opacity(0.7));Text("这里暂时没有事项").font(.system(size:19,weight:.medium));Text("记下需要你确认、回复或决策的事").font(.system(size:13)).foregroundStyle(.secondary);Button("新建一件事"){workspace.showDraft()}.buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("empty-new-task",model:panel);Spacer()}
    }
    @State private var calendarOpen=false
    private var dueShortcuts:some View {
        let choices=[("today","今日"),("tomorrow","明日"),("week","本周"),("weekend","本周末"),
                     ("month","本月"),("quarter","本季度"),("year","本年"),("none","无日期")]
        return HStack(spacing:6) {
            Text("到期").font(.system(size:12)).foregroundStyle(.secondary)
            ForEach(choices,id:\.0) { choice in
                let target=DayKey.shortcut(choice.0,at:workspace.now(),zone:workspace.timeZone)
                Button { workspace.setDraftDue(choice.0) } label: {
                    Text(choice.1).font(.system(size:13,weight:.medium)).padding(.horizontal,10)
                        .frame(height:30).background(.white.opacity(0.55),in:Capsule()).contentShape(Rectangle())
                }.buttonStyle(.plain).help(target ?? "清除日期").uiAnchor("draft-due-"+choice.0,model:panel)
            }
        }
    }
    @ViewBuilder private var composer:some View {
        if calendarOpen {
            TaskCalendar(workspace:workspace,panel:panel,isOpen:$calendarOpen)
                .onDisappear { calendarOpen=false }
        } else { formFields }
    }
    private var formFields:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{Text(workspace.data.edit==nil ? "新事项":"编辑事项").font(.system(size:17,weight:.semibold));Spacer();Button(workspace.data.edit==nil ? "保留草稿并返回":"取消修改"){if workspace.data.edit==nil {workspace.hideDraft()} else {workspace.cancelEdit()}}.buttonStyle(.plain).font(.system(size:12)).foregroundStyle(.secondary).uiAnchor("hide-draft",model:panel)}
            TextField("接下来要处理什么？",text:Binding(get:{workspace.data.form.title},set:workspace.editDraftTitle)).textFieldStyle(.plain).font(.system(size:16)).padding(11).background(.white.opacity(0.6),in:RoundedRectangle(cornerRadius:10)).onSubmit{workspace.commitDraft()}.uiAnchor("draft-title",model:panel)
            HStack(spacing:8){ForEach(ItemKind.allCases,id:\.rawValue){kind in Button{workspace.setDraftKind(kind)}label:{Text(kind.label).font(.system(size:13,weight:.medium)).padding(.horizontal,13).padding(.vertical,8).background(color(kind).opacity(workspace.data.form.kind == kind ? 0.28:0.06),in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain).uiAnchor("draft-kind-"+kind.rawValue,model:panel)}}
            dueShortcuts
            HStack(spacing:8){
                Text("优先级").font(.caption)
                ForEach(Priority.allCases,id:\.rawValue){level in
                    Button{workspace.setPriority(level)}label:{
                        Text(level.label).foregroundStyle(level.ink).padding(.horizontal,13).padding(.vertical,5)
                            .background(level.tint.opacity((workspace.data.form.priority ?? .normal)==level ? 0.42:0.08),in:Capsule())
                    }.buttonStyle(.plain).uiAnchor("draft-"+level.label,model:panel)
                }
                Spacer()
                Button { calendarOpen=true } label: {
                    HStack(spacing:8) {
                        Label("指定日期",systemImage:"calendar")
                        Text(workspace.data.form.dueDay ?? "无日期").monospacedDigit()
                        Image(systemName:"chevron.down").font(.caption)
                    }.font(.system(size:13,weight:.medium)).padding(.horizontal,12).frame(height:32)
                        .background(.white.opacity(0.6),in:RoundedRectangle(cornerRadius:10))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).uiAnchor("date-open",model:panel)
            }
            Text("背景 / 下一步（可选）").font(.system(size:12)).foregroundStyle(.secondary)
            TextEditor(text:Binding(get:{workspace.data.form.context},set:workspace.editDraftContext)).font(.system(size:14)).scrollContentBackground(.hidden).padding(8).frame(minHeight:44,maxHeight:72).background(.white.opacity(0.45),in:RoundedRectangle(cornerRadius:10)).uiAnchor("draft-context",model:panel)
            HStack{Text("草稿自动保存在本机").font(.system(size:11)).foregroundStyle(.secondary);Spacer();Button(workspace.data.edit==nil ? "添加到待处理":"保存修改"){workspace.commitDraft()}.buttonStyle(.borderedProminent).controlSize(.regular).disabled(workspace.data.form.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty).uiAnchor("commit-task",model:panel)}
            Spacer(minLength:0)
        }
    }
    private func detail(_ item:PendingItem)->some View {
        VStack(alignment:.leading,spacing:14){
            Button("‹ 返回列表"){workspace.selectItem(nil)}.buttonStyle(.plain).font(.system(size:13)).foregroundStyle(.blue).uiAnchor("back-to-list",model:panel)
            HStack{Text(item.kind.label).font(.system(size:13)).padding(7).background(color(item.kind).opacity(0.18),in:RoundedRectangle(cornerRadius:8));Spacer();Text(item.status == .done ? "本地已处理":"待你处理").font(.system(size:12)).foregroundStyle(.secondary)}
            Text(item.title).font(.system(size:20,weight:.medium)).textSelection(.enabled)
            Text("日期："+(item.dueDay ?? "未设置")+"   ·   "+(item.sourceNoteID == nil ? "手动记录":"来自速记")).font(.system(size:12)).foregroundStyle(.secondary)
            ScrollView{Text(item.context.isEmpty ? "未填写额外背景":item.context).font(.system(size:14)).lineSpacing(5).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)}
            Text("这里的标记仅影响本机，不会代你发送、批准或作出外部决策。").font(.system(size:11)).foregroundStyle(.secondary)
            HStack{Button("编辑"){workspace.editItem(item.id)}.uiAnchor("detail-edit",model:panel);Spacer();Button(item.status == .pending ? "标记本地已处理":"重新打开"){workspace.toggleItem(item.id)}.buttonStyle(.borderedProminent).uiAnchor("detail-toggle",model:panel)}
        }.frame(maxHeight:.infinity,alignment:.top)
    }
}

struct NotesWorkspaceView:View {
    @ObservedObject var workspace:WorkspaceModel
    @ObservedObject var panel:PanelModel
    var body:some View {
        VStack(spacing:12){
            HStack{
                ScrollView(.horizontal,showsIndicators:false){HStack(spacing:6){ForEach(workspace.data.notes.filter{!$0.archived}){note in
                    HStack(spacing:5){Button{workspace.selectNote(note.id)}label:{Text(note.displayTitle).font(.system(size:12,weight:note.id==workspace.data.selectedNoteID ? .semibold:.regular)).lineLimit(1).frame(maxWidth:100)}.buttonStyle(.plain).uiAnchor("note-tab-"+note.id.uuidString,model:panel)
                    Button{workspace.archiveNote(note.id)}label:{Image(systemName:"xmark").font(.system(size:9))}.buttonStyle(.plain).foregroundStyle(.secondary).help("关闭标签，正文仍保留在历史").uiAnchor("note-close-"+note.id.uuidString,model:panel)}.padding(.horizontal,9).padding(.vertical,8).background(note.id==workspace.data.selectedNoteID ? .white.opacity(0.7):.white.opacity(0.2),in:RoundedRectangle(cornerRadius:8))
                }}}
                Button("灵感 ⌃⌥I"){workspace.openPage(.ideas)}.buttonStyle(.plain).foregroundStyle(.teal)
                Button{workspace.newNote()}label:{Image(systemName:"plus")}.buttonStyle(.plain).uiAnchor("new-note",model:panel)
                Button(workspace.showingHistory ? "返回":"历史"){workspace.toggleNoteHistory()}.buttonStyle(.plain).font(.system(size:12)).foregroundStyle(.blue).uiAnchor("note-history",model:panel)
            }
            if workspace.showingHistory {
                ScrollView{VStack(spacing:10){ForEach(workspace.data.notes.filter(\.archived)){note in HStack{Text(note.displayTitle).font(.system(size:14));Spacer();Button("重新打开"){workspace.reopenNote(note.id)}.buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("note-reopen-"+note.id.uuidString,model:panel)}.padding(12).background(.white.opacity(0.35),in:RoundedRectangle(cornerRadius:10))};if workspace.data.notes.filter(\.archived).isEmpty{Text("没有关闭的速记").font(.system(size:14)).foregroundStyle(.secondary).padding(40)}}}
            } else if let note=workspace.selectedNote {
                TextField("给这篇速记起个名字",text:Binding(get:{workspace.data.notes.first{$0.id==note.id}?.title ?? ""},set:{workspace.editNote(id:note.id,title:$0)})).textFieldStyle(.plain).font(.system(size:18,weight:.medium)).padding(.horizontal,3).uiAnchor("note-title",model:panel).id(note.id)
                TextEditor(text:Binding(get:{workspace.data.notes.first{$0.id==note.id}?.body ?? ""},set:{workspace.editNote(id:note.id,body:$0)})).font(.system(size:15)).lineSpacing(4).scrollContentBackground(.hidden).padding(10).background(.white.opacity(0.4),in:RoundedRectangle(cornerRadius:12)).uiAnchor("note-body",model:panel).id(note.id)
                HStack{Text("\(note.body.count) 字 · 自动保存").font(.system(size:11)).foregroundStyle(.secondary);Spacer();Button("转为待确认事项"){workspace.convertNote(note.id)}.buttonStyle(.plain).font(.system(size:13,weight:.medium)).foregroundStyle(.blue).uiAnchor("note-convert",model:panel)}
            } else {
                Spacer();Image(systemName:"square.and.pencil").font(.system(size:32,weight:.light)).foregroundStyle(.teal);Text("随手记下重要内容").font(.system(size:19,weight:.medium));Text("多标签保存，关闭后仍可从历史找回").font(.system(size:12)).foregroundStyle(.secondary);Button("新建速记"){workspace.newNote()}.buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("empty-new-note",model:panel);Spacer()
            }
        }.disabled(workspace.readOnly).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

private struct TaskSearchView:View {
    @ObservedObject var workspace:WorkspaceModel
    let panel:PanelModel
    @State private var query=""
    @State private var expanded:UUID?
    @FocusState private var focused:Bool
    var body:some View {
        let matches=workspace.data.searchTasks(query)
        VStack(alignment:.leading,spacing:12){
            HStack(spacing:10){
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索任务标题和正文",text:$query)
                    .textFieldStyle(.plain).focused($focused).uiAnchor("search-query",model:panel)
                if !query.isEmpty {
                    Button{query="";focused=true} label:{Image(systemName:"xmark.circle.fill")}
                        .accessibilityLabel("清空搜索").uiAnchor("search-clear",model:panel)
                }
                Button("返回列表"){workspace.searching=false}
                    .foregroundStyle(.blue).uiAnchor("search-close",model:panel)
            }.buttonStyle(.plain).padding(12).background(.white.opacity(0.55),in:RoundedRectangle(cornerRadius:13))
            if matches.isEmpty {
                Text(query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "可跨日期搜索，包含已完成的任务":"未找到任务，试试更短的关键词")
                    .foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .uiAnchor("search-empty",model:panel)
            } else {
                Text("共 \(matches.count) 项 · 最近修改优先").foregroundStyle(.secondary).font(.caption)
                ScrollView {
                    LazyVStack(spacing:8){
                        ForEach(matches){item in
                            let open=expanded==item.id
                            VStack(alignment:.leading,spacing:6){
                                Button{expanded=open ? nil:item.id}label:{
                                    HStack{
                                        Text(item.level.label).foregroundStyle(item.level.ink)
                                        Text(item.title).fontWeight(.medium).lineLimit(open ? nil:1)
                                        Spacer()
                                        Text(item.dueDay ?? "无日期").font(.caption)
                                        Text(item.status == .done ? "已完成":"待处理").font(.caption)
                                        Image(systemName:open ? "chevron.up":"chevron.down")
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain).uiAnchor("search-result-"+item.id.uuidString,model:panel)
                                if open {
                                    Text(item.context.isEmpty ? "没有补充正文":item.context)
                                        .textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                                        .uiAnchor("search-detail",model:panel)
                                } else if !item.context.isEmpty {
                                    Text(item.context).font(.callout).lineLimit(1).foregroundStyle(.secondary)
                                }
                            }.padding(12).background(item.level.tint.opacity(0.17),in:RoundedRectangle(cornerRadius:14))
                        }
                    }
                }.id(query)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .onAppear{focused=true}.onChange(of:query){_,_ in expanded=nil}
    }
}

private struct TaskCalendar:View {
    @ObservedObject var workspace:WorkspaceModel
    @ObservedObject var panel:PanelModel
    @Binding var isOpen:Bool
    @State private var offset=0

    private var calendar:Calendar {
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=workspace.timeZone
        return calendar
    }
    private var month:Date {
        let c=calendar
        let fields=workspace.data.form.dueDay?.split(separator:"-").compactMap { Int($0) } ?? []
        let base=fields.count==3 ? c.date(from:DateComponents(year:fields[0],month:fields[1],day:1)) : nil
        let first=base ?? c.dateInterval(of:.month,for:workspace.now())?.start ?? workspace.now()
        return c.date(byAdding:.month,value:offset,to:first) ?? first
    }
    private func arrow(_ delta:Int,_ icon:String,_ id:String,_ hint:String)->some View {
        Button { offset+=delta } label: {
            Image(systemName:icon).frame(width:36,height:32).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(hint).help(hint).uiAnchor("date-"+id,model:panel)
    }
    var body:some View {
        let c=calendar, first=month
        let start=(c.component(.weekday,from:first)+5)%7
        let count=c.range(of:.day,in:.month,for:first)?.count ?? 0
        let today=DayKey.key(workspace.now(),timeZone:workspace.timeZone)
        VStack(spacing:10) {
            HStack {
                Label("指定日期",systemImage:"calendar").font(.headline)
                Text(workspace.data.form.dueDay ?? "无日期").foregroundStyle(.secondary)
                Spacer()
                Button("取消"){isOpen=false}.uiAnchor("date-cancel",model:panel)
            }
            HStack(spacing:6) {
                arrow(-12,"chevron.backward.2","prev-year","上一年")
                arrow(-1,"chevron.left","prev","上个月")
                Text(String(format:"%04d 年 %d 月",c.component(.year,from:first),c.component(.month,from:first)))
                    .font(.system(size:18,weight:.semibold)).frame(width:164)
                arrow(1,"chevron.right","next","下个月")
                arrow(12,"chevron.forward.2","next-year","下一年")
            }
            VStack(spacing:4) {
                HStack(spacing:4) {
                    ForEach(["一","二","三","四","五","六","日"],id:\.self) { label in
                        Text(label).frame(maxWidth:.infinity).foregroundStyle(.secondary)
                    }
                }.padding(.bottom,4)
                ForEach(0..<6,id:\.self) { row in
                    HStack(spacing:4) {
                        ForEach(0..<7,id:\.self) { col in
                            let index=row*7+col-start
                            if index>=0 && index<count,let date=c.date(byAdding:.day,value:index,to:first) {
                                dayButton(date,index+1,today)
                            } else { Color.clear.frame(maxWidth:.infinity) }
                        }
                    }.frame(height:34)
                }
            }.padding(12).background(.white.opacity(0.4),in:RoundedRectangle(cornerRadius:16))
            Spacer(minLength:0)
        }
    }
    private func dayButton(_ date:Date,_ number:Int,_ today:String)->some View {
        let key=DayKey.key(date,timeZone:workspace.timeZone)
        let selected=key==workspace.data.form.dueDay
        return Button { workspace.setDay(date);isOpen=false } label: {
            Text(String(number)).font(.system(size:14,weight:selected ? .bold:.medium))
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Color.teal.opacity(selected ? 0.32:0),in:RoundedRectangle(cornerRadius:10))
                .overlay { RoundedRectangle(cornerRadius:10).stroke(Color.teal.opacity(key==today ? 0.9:0)) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(key).uiAnchor("day-"+key,model:panel)
    }
}
