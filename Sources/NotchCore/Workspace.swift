import Foundation

enum WorkspaceError: Error, LocalizedError {
    case invalid(String), alreadyRunning, closed, storage(String)
    var errorDescription:String? {switch self{case .invalid(let m):return m;case .alreadyRunning:return "应用已在运行，请使用菜单栏或快捷键打开";case .closed:return "保存入口已关闭";case .storage(let m):return "本地存储失败："+m}}
}
enum WorkspaceLimits {static let notes=50, openNotes=20, title=200, context=5000, noteTitle=80, noteBody=100000, fileBytes=16*1024*1024}
enum ItemKind:String,Codable,CaseIterable {case confirm,reply,decide;var label:String{switch self{case .confirm:return "待确认";case .reply:return "待回复";case .decide:return "待决策"}}}
enum ItemStatus:String,Codable {case pending,done}
enum WorkspaceSection:String,Codable,CaseIterable {case tasks,notes,clipboard;var label:String{switch self{case .tasks:return "待我处理";case .notes:return "速记";case .clipboard:return "剪贴板"}}}
enum ItemRange:String,Codable,CaseIterable {case today,week,inbox,completed;var label:String{switch self{case .today:return "今天";case .week:return "本周";case .inbox:return "无日期";case .completed:return "已处理"}}}
struct PendingItem:Codable,Equatable,Identifiable {
    var id=UUID();var title:String;var context="";var kind:ItemKind = .confirm;var dueDay:String?;var status:ItemStatus = .pending
    var createdAt=Date();var updatedAt=Date();var sourceNoteID:UUID?;var sourceRevision:Int?;var priority:Priority?;var completedAt:Date?
}
struct QuickNote:Codable,Equatable,Identifiable {
    var id=UUID();var title="";var body="";var archived=false;var revision=0;var createdAt=Date();var updatedAt=Date()
    var displayTitle:String{title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? "未命名速记":title}
}
struct TaskDraft:Codable,Equatable {var title="";var context="";var kind:ItemKind = .confirm;var dueDay:String?;var open=false;var priority:Priority?}
struct DayKey {
    private static func calendar(_ timeZone:TimeZone)->Calendar {var c=Calendar(identifier:.gregorian);c.timeZone=timeZone;c.firstWeekday=2;c.minimumDaysInFirstWeek=4;return c}
    static func key(_ date:Date,timeZone:TimeZone)->String {
        guard date.timeIntervalSinceReferenceDate.isFinite else{return ""}
        let c=calendar(timeZone).dateComponents([.year,.month,.day],from:date)
        return String(format:"%04d-%02d-%02d",c.year ?? 0,c.month ?? 0,c.day ?? 0)
    }
    static func valid(_ key:String)->Bool {
        let parts=key.split(separator:"-",omittingEmptySubsequences:false)
        guard key.count==10,parts.count==3,parts[0].count==4,parts[1].count==2,parts[2].count==2,
              parts.allSatisfy({$0.utf8.allSatisfy{$0>=48 && $0<=57}}),
              let y=Int(parts[0]),let m=Int(parts[1]),let d=Int(parts[2]),y>0 else{return false}
        let c=calendar(TimeZone(secondsFromGMT:0)!)
        guard let date=c.date(from:DateComponents(year:y,month:m,day:d)) else{return false}
        let check=c.dateComponents([.year,.month,.day],from:date)
        return check.year==y && check.month==m && check.day==d
    }
    static func shortcut(_ choice:String,at date:Date,zone:TimeZone)->String? {
        let c=calendar(zone)
        switch choice {
        case "today": return key(date,timeZone:zone)
        case "tomorrow": return addingDays(1,to:date,timeZone:zone)
        case "week":
            let mondayOffset=(c.component(.weekday,from:date)+5)%7
            return addingDays(max(0,4-mondayOffset),to:date,timeZone:zone)
        case "weekend": return weekEnd(date,timeZone:zone)
        case "month","quarter","year":
            let month=c.component(.month,from:date)
            let span=choice=="month" ? 1 : (choice=="quarter" ? 3 : 12)
            guard let start=c.dateInterval(of:.month,for:date)?.start,
                  let next=c.date(byAdding:.month,value:span-(month-1)%span,to:start) else{return nil}
            return addingDays(-1,to:next,timeZone:zone)
        default: return nil
        }
    }
    static func weekEnd(_ date:Date,timeZone:TimeZone)->String {
        let c=calendar(timeZone)
        guard let end=c.dateInterval(of:.weekOfYear,for:date)?.end,let sunday=c.date(byAdding:.day,value:-1,to:end) else{return key(date,timeZone:timeZone)}
        return key(sunday,timeZone:timeZone)
    }
    static func addingDays(_ days:Int,to date:Date,timeZone:TimeZone)->String {
        guard let value=calendar(timeZone).date(byAdding:.day,value:days,to:date) else{return ""}
        return key(value,timeZone:timeZone)
    }
}
struct WorkspaceData:Codable,Equatable {
    var island: Island?
    var manualOrder: [String:[UUID]]?
    var edit:TaskEdit?
    var schemaVersion=1;var items:[PendingItem]=[];var notes:[QuickNote]=[];var selectedNoteID:UUID?
    var selectedSection:WorkspaceSection = .tasks;var selectedRange:ItemRange = .today;var selectedItemID:UUID?;var draft=TaskDraft()
    func validate()throws {
        func require(_ condition:Bool,_ message:String)throws {if !condition{throw WorkspaceError.invalid(message)}}
        let groups=island?.daily?.groups ?? []
        try require(Set(groups.map(\.id)).count==groups.count,"成果 ID 重复")
        if let seats=island?.daily?.seats {
            let ids=seats.compactMap{$0}
            try require(seats.count==5 && Set(ids).count==ids.count && Set(ids).isSubset(of:Set(groups.map(\.id))),"展柜席位无效")
        }
        try require(schemaVersion==1 || (schemaVersion==2 && island?.daily != nil),"数据版本不受支持，原文件已保留")
        try require(notes.count<=WorkspaceLimits.notes && notes.filter{!$0.archived}.count<=WorkspaceLimits.openNotes,"速记数量超过上限（共50篇/打开20篇）")
        try require(Set(items.map(\.id)).count==items.count && Set(notes.map(\.id)).count==notes.count,"数据存在重复ID")
        if let e=edit {
            try require(items.contains{$0.id==e.id},"被编辑的任务不存在")
            try require(e.fields.title.count<=WorkspaceLimits.title && e.fields.context.count<=WorkspaceLimits.context,"请缩短标题或背景")
            try require(e.fields.dueDay.map(DayKey.valid) ?? true,"编辑日期无效")
        }
        for item in items {
            try require(item.completedAt==nil || (item.status == .done && item.completedAt?.timeIntervalSinceReferenceDate.isFinite==true),"完成记录无效")
            try require(!item.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && item.title.count<=WorkspaceLimits.title,"事项标题须为1至200字")
            try require(item.context.count<=WorkspaceLimits.context,"事项背景最多5000字")
            try require(item.dueDay.map(DayKey.valid) ?? true,"事项日期无效")
            try require(item.createdAt.timeIntervalSinceReferenceDate.isFinite && item.updatedAt.timeIntervalSinceReferenceDate.isFinite,"事项时间无效")
            try require((item.sourceNoteID==nil)==(item.sourceRevision==nil),"事项来源字段不完整")
            if let noteID=item.sourceNoteID,let revision=item.sourceRevision {
                try require(revision>=0 && notes.contains{$0.id==noteID},"事项关联的速记来源无效")
            }
        }
        for note in notes {
            try require(note.title.count<=WorkspaceLimits.noteTitle && note.body.count<=WorkspaceLimits.noteBody,"速记标题最多80字、正文最多100000字")
            try require(note.revision>=0 && note.createdAt.timeIntervalSinceReferenceDate.isFinite && note.updatedAt.timeIntervalSinceReferenceDate.isFinite,"速记版本或时间无效")
        }
        if let id=selectedNoteID {try require(notes.contains{$0.id==id && !$0.archived},"选中的速记不存在或已归档")}
        if let id=selectedItemID {try require(items.contains{$0.id==id},"选中的事项不存在")}
        try require(draft.title.count<=WorkspaceLimits.title && draft.context.count<=WorkspaceLimits.context,"草稿标题/背景超过长度上限，请缩短后重试保存")
        try require(draft.dueDay.map(DayKey.valid) ?? true,"草稿日期无效")
        let sourceKeys=items.compactMap{item->String? in guard let id=item.sourceNoteID,let rev=item.sourceRevision else{return nil};return id.uuidString+":"+String(rev)}
        try require(Set(sourceKeys).count==sourceKeys.count,"同一速记版本存在重复关联事项")
    }
    private static func earlier(_ a: PendingItem, _ b: PendingItem) -> Bool {
        if (a.dueDay == nil) != (b.dueDay == nil) { return a.dueDay != nil }
        if let left=a.dueDay, let right=b.dueDay, left != right { return left < right }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }
    private func orderedPending() -> [PendingItem] {
        ranked(items.filter { $0.status == .pending }.sorted { a,b in
            a.level != b.level ? a.level.rawValue < b.level.rawValue : Self.earlier(a,b)
        })
    }
    func filtered(_ range:ItemRange,now:Date,timeZone:TimeZone)->[PendingItem] {
        if range == .completed { return items.filter { $0.status == .done }.sorted(by:Self.earlier) }
        let last = range == .week ? DayKey.weekEnd(now,timeZone:timeZone) : DayKey.key(now,timeZone:timeZone)
        return orderedPending().filter { item in
            if range == .inbox { return item.dueDay == nil }
            return item.dueDay.map { $0 <= last } ?? false
        }
    }
    mutating func commitDraft(now:Date=Date())throws->UUID {
        try validate();let title=draft.title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty else{throw WorkspaceError.invalid("请先填写事项标题")}
        let item=PendingItem(title:title,context:draft.context,kind:draft.kind,dueDay:draft.dueDay,createdAt:now,updatedAt:now,priority:draft.priority)
        items.append(item);draft=TaskDraft();selectedItemID=nil;return item.id
    }
    mutating func setStatus(_ status:ItemStatus,id:UUID,now:Date=Date())throws {
        guard let index=items.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("事项不存在")}
        guard edit==nil else {throw WorkspaceError.invalid("请先保存或取消编辑")}
        guard items[index].status != status else {return}
        items[index].completedAt = status == .done ? now : nil
        items[index].status=status;items[index].updatedAt=now
        sanitizeOrder(pruning:true)
    }
    mutating func addNote(now:Date=Date())throws->UUID {
        try validate()
        guard notes.count<WorkspaceLimits.notes && notes.filter({!$0.archived}).count<WorkspaceLimits.openNotes else{throw WorkspaceError.invalid("速记已达上限，请关闭部分标签或从历史打开已有速记")}
        let note=QuickNote(title:"",createdAt:now,updatedAt:now);notes.append(note);selectedNoteID=note.id;selectedSection = .notes;return note.id
    }
    mutating func editNote(id:UUID,title:String?=nil,body:String?=nil,now:Date=Date())throws {
        guard let index=notes.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("速记不存在")}
        guard (title != nil && title != notes[index].title) || (body != nil && body != notes[index].body) else{return}
        let (revision,overflow)=notes[index].revision.addingReportingOverflow(1)
        guard !overflow else{throw WorkspaceError.invalid("速记版本计数已超出范围")}
        if let title{notes[index].title=title};if let body{notes[index].body=body}
        notes[index].revision=revision;notes[index].updatedAt=now
        // Editing may temporarily exceed a limit. Repository validation refuses the save;
        // the UI retains this exact in-memory input until the user corrects it.
    }
    mutating func archiveNote(id:UUID)throws {
        guard let index=notes.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("速记不存在")}
        notes[index].archived=true
        if selectedNoteID==id{selectedNoteID=notes.first(where:{!$0.archived})?.id}
    }
    mutating func reopenNote(id:UUID)throws {
        guard let index=notes.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("速记不存在")}
        if notes[index].archived && notes.filter({!$0.archived}).count>=WorkspaceLimits.openNotes {throw WorkspaceError.invalid("最多同时打开20个速记标签")}
        notes[index].archived=false;selectedNoteID=id;selectedSection = .notes
    }
    mutating func convertNote(id:UUID,now:Date,timeZone:TimeZone)throws->UUID {
        try validate()
        guard let note=notes.first(where:{$0.id==id && !$0.archived}) else{throw WorkspaceError.invalid("请先打开这篇速记")}
        if let existing=items.first(where:{$0.sourceNoteID==id && $0.sourceRevision==note.revision}){return existing.id}
        guard !note.body.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{throw WorkspaceError.invalid("请先写下要转为事项的内容")}
        guard note.body.count<=WorkspaceLimits.context else{throw WorkspaceError.invalid("速记超过5000字，无法整篇转为事项；原速记已保留")}
        let originalTitle=note.title.trimmingCharacters(in:.whitespacesAndNewlines)
        let line=note.body.split(separator:"\n").map{String($0).trimmingCharacters(in:.whitespacesAndNewlines)}.first(where:{!$0.isEmpty}) ?? "速记事项"
        let title=originalTitle.isEmpty ? String(line.prefix(WorkspaceLimits.title)):originalTitle
        let item=PendingItem(title:title,context:note.body,kind:.confirm,dueDay:DayKey.key(now,timeZone:timeZone),createdAt:now,updatedAt:now,sourceNoteID:id,sourceRevision:note.revision)
        items.append(item);return item.id
    }
}

enum Priority: Int, Codable, CaseIterable {case high, normal, low}
extension PendingItem {var level:Priority {priority ?? .normal}}
struct TaskEdit: Codable,Equatable {var id:UUID;var fields:TaskDraft}
struct DayProgress {
    var done=0, total=0
    var urgency: Priority?
    var complete:Bool {total > 0 && done==total}
}
enum SceneChoice: String,Codable,CaseIterable {
    case automatic, flower, star, kitten, custom
    func resolve(hour:Int)->SceneChoice {
        guard self == .automatic else {return self}
        return hour < 12 ? .flower : (hour < 18 ? .star : .kitten)
    }
}
extension WorkspaceData {
    func progress(at now:Date,timeZone:TimeZone)->DayProgress {
        let today = DayKey.key(now,timeZone:timeZone)
        var result = DayProgress()
        for item in items {
            guard let due=item.dueDay, due <= today else {continue}
            if item.status == .pending {
                if item.level.rawValue < (result.urgency?.rawValue ?? Int.max) {result.urgency=item.level}
            } else {
                guard let date=item.completedAt, DayKey.key(date,timeZone:timeZone)==today else {continue}
                result.done += 1
            }
            result.total += 1
        }
        return result
    }
    mutating func beginEdit(_ id:UUID)throws {
        guard edit==nil,let item=items.first(where:{$0.id==id}) else {throw WorkspaceError.invalid("请先结束当前编辑")}
        edit=TaskEdit(id:id,fields:TaskDraft(title:item.title,context:item.context,kind:item.kind,dueDay:item.dueDay,open:true,priority:item.level))
    }
    mutating func saveEdit(at now:Date)throws {
        try validate()
        guard let copy=edit,let i=items.firstIndex(where:{$0.id==copy.id}) else {throw WorkspaceError.invalid("找不到原事项")}
        let title=copy.fields.title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty else {throw WorkspaceError.invalid("请填写标题")}
        items[i].title=title
        items[i].kind=copy.fields.kind
        items[i].context=copy.fields.context
        items[i].dueDay=copy.fields.dueDay
        items[i].priority=copy.fields.priority
        items[i].updatedAt=now
        edit=nil
        selectedItemID=nil
    }
    var form:TaskDraft {
        get {edit?.fields ?? draft}
        set {if edit != nil {edit?.fields=newValue} else {draft=newValue}}
    }
}

extension WorkspaceData {
    func searchTasks(_ text:String)->[PendingItem] {
        func fold(_ value:String)->String {
            value.folding(options:[.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX"))
        }
        let words=Set(fold(text).split(whereSeparator:\.isWhitespace).map(String.init))
        guard !words.isEmpty else{return []}
        return items.filter { item in
            let body=fold(item.title+"\n"+item.context)
            return words.allSatisfy{body.contains($0)}
        }.sorted{a,b in
            a.updatedAt==b.updatedAt ? a.id.uuidString<b.id.uuidString : a.updatedAt>b.updatedAt
        }
    }
}

enum MoveResult { case moved, unchanged, rejected, stale }

struct TaskMove: Equatable {
    let source: UUID
    let range: ItemRange
    let day: String
    let group: String
    let rows: [PendingItem]
    let visible: [UUID]
}

extension PendingItem {
    var orderGroup: String { (dueDay == nil ? "inbox" : "dated") + String(level.rawValue) }
}

extension WorkspaceData {
    // Keep unranked tasks in their original slots. Only ranked IDs are permuted.
    func ranked(_ base: [PendingItem]) -> [PendingItem] {
        guard let manualOrder, !manualOrder.isEmpty else { return base }
        let index = Dictionary(uniqueKeysWithValues: base.enumerated().map { ($1.id, $0) })
        var result = base
        for (group, ids) in manualOrder {
            let positions = ids.compactMap { index[$0] }
            guard positions.count == ids.count, Set(positions).count == ids.count,
                  positions.allSatisfy({ base[$0].orderGroup == group }) else { continue }
            let members = Set(positions)
            var originals = positions.makeIterator()
            for slot in base.indices where members.contains(slot) {
                if let original = originals.next() { result[slot] = base[original] }
            }
        }
        return result
    }

    // On load refuse only a corrupt group's ordering. On edits prune departed members.
    @discardableResult mutating func sanitizeOrder(pruning: Bool = false) -> Bool {
        guard let original = manualOrder else { return false }
        let members = Dictionary(uniqueKeysWithValues: items.filter { $0.status == .pending }.map { ($0.id, $0.orderGroup) })
        var valid: [String:[UUID]] = [:]
        for (key, ids) in original {
            let kept = ids.filter { members[$0] == key }
            if (pruning || kept.count == ids.count), kept.count > 1, Set(kept).count == kept.count {
                valid[key] = kept
            }
        }
        manualOrder = valid.isEmpty ? nil : valid
        return manualOrder != original
    }

    func startMove(_ id: UUID, now: Date, zone: TimeZone) -> TaskMove? {
        guard selectedSection == .tasks, selectedRange != .completed, selectedItemID == nil,
              !form.open, edit == nil, let source = items.first(where: { $0.id == id && $0.status == .pending })
        else { return nil }
        let group = source.orderGroup
        let rows = orderedPending().filter { $0.orderGroup == group }
        let day = DayKey.key(now,timeZone:zone)
        let end = selectedRange == .week ? DayKey.weekEnd(now,timeZone:zone) : day
        let visible = rows.filter { $0.dueDay.map { $0 <= end } ?? (selectedRange == .inbox) }.map(\.id)
        guard (source.dueDay == nil) == (selectedRange == .inbox), visible.count > 1, visible.contains(id) else { return nil }
        return TaskMove(source:id,range:selectedRange,day:day,group:group,rows:rows,visible:visible)
    }

    mutating func move(_ drag: TaskMove, to target: UUID, after: Bool, now: Date, zone: TimeZone) -> MoveResult {
        guard startMove(drag.source,now:now,zone:zone) == drag else { return .stale }
        if target == drag.source { return .unchanged }
        var moved = drag.visible.filter { $0 != drag.source }
        guard let index = moved.firstIndex(of: target) else { return .rejected }
        moved.insert(drag.source,at:index + (after ? 1 : 0))
        guard moved != drag.visible else { return .unchanged }
        let replacements = Dictionary(uniqueKeysWithValues:zip(drag.visible,moved))
        var orders = manualOrder ?? [:]
        let previous = Set(orders[drag.group] ?? [])
        // Invisible rows retain their exact slots, even if already ranked in another view.
        orders[drag.group] = drag.rows.compactMap { item in
            replacements[item.id] ?? (previous.contains(item.id) ? item.id : nil)
        }
        manualOrder = orders
        return .moved
    }
}
