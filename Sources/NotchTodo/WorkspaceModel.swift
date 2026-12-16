import AppKit
import SwiftUI

@MainActor final class WorkspaceModel:ObservableObject {
    @Published var page: IslandPage?
    @Published var islandMessage = ""
    @Published var diary=DiaryPrefs()
    @Published var diaryError=""
    @Published var diaryScene=DiaryScene.sky
    @Published var reportDay=""
    @Published var awardDay=""
    @Published var readyDay=""
    @Published var recognitionMessage=""
    var recognitionJob:Task<Void,Never>?
    var messageJob:Task<Void,Never>?
    var islandFetch: (URLRequest) async throws -> Data = { try await PrivateHTTP.fetch($0,limit:65536) }
    var delivery:DispatchWorkItem?
    var deliveryClosed=false
    var delivering=false
    var tagging=Set<UUID>()
    var tagEpoch = UUID()
    var island: Island { data.island ?? Island() }
    func typeLine(_ day:String,_ text:String) {
        guard DayKey.valid(day) else{return}
        change { data in
            var island=data.island ?? Island()
            var book=island.daily ?? DailyBook()
            if book.lines==nil {book.lines=[:]}
            book.lines?[day]=text.isEmpty ? nil:text
            island.daily=book
            data.island=island
        }
    }
    func editAward(_ id:UUID,_ field:WritableKeyPath<Keepsake,String?>,_ value:String) {
        updateBook { book in
            guard let i=book.groups.firstIndex(where:{$0.id==id}) else{return}
            book.groups[i][keyPath:field]=value
        }
    }
    func typePurpose(_ id:UUID,_ value:String) {
        change { data in
            guard let i=data.island?.daily?.groups.firstIndex(where:{$0.id==id}) else{return}
            data.island?.daily?.groups[i].purpose=value
        }
    }
    func typeIdea(_ text:String) {
        change { data in
            if data.island == nil { data.island = Island() }
            data.island?.draft = text
        }
    }
    @Published var data=WorkspaceData()
    @Published private(set) var dirty=false
    @Published private(set) var readOnly=false
    @Published private(set) var error=""
    @Published var showingHistory=false
    @Published var searching=false
    func beginSearch(){
        guard page == nil,!readOnly,!showingStats,!settingsOpen,data.selectedSection == .tasks,
              !data.form.open,!dirty else{return}
        searching=true
    }
    @Published var showingStats=false
    @Published var reviewing=false
    private func invalidateIslandAI() {
        tagEpoch=UUID()
        messageJob?.cancel()
        recognitionJob?.cancel()
        recognitionMessage=""
    }
    @Published var reviewConfig=ReviewConfig() {
        didSet {
            if oldValue.base != reviewConfig.base { reviewKey="" }
            if oldValue != reviewConfig { invalidateIslandAI() }
        }
    }
    @Published var reviewKey="" {
        didSet { if oldValue != reviewKey {invalidateIslandAI()} }
    }
    @Published var keyNotice=""
    @Published var hasSavedKey=false
    private var vault:ModelKeychain {ModelKeychain(directory:directory)}
    func saveAIKey(_ input:String)throws {
        guard !readOnly else {throw WorkspaceError.closed}
        let key=input.isEmpty ? reviewKey:input
        _ = try reviewConfig.request(facts:"配置检查",key:key)
        if !reviewConfig.local && !key.isEmpty {
            try vault.store(key,base:reviewConfig.base)
            hasSavedKey=true
            reviewKey=key
        }
        try saveReviewPreferences()
        keyNotice=reviewConfig.local || key.isEmpty ? "模型已保存":"已保存到本机钥匙串"
    }
    func forgetAIKey()throws {
        guard !readOnly else {throw WorkspaceError.closed}
        reviewKey=""
        try vault.remove()
        hasSavedKey=false
        keyNotice="已移除密钥"
    }
    func saveReviewPreferences()throws {
        guard !readOnly else{throw WorkspaceError.closed}
        var value=reviewConfig
        if value.local {
            // Never persist an unvalidated address typed before switching to Ollama.
            let old=try? JSONDecoder().decode(ReviewConfig.self,from:Data(contentsOf:directory.appendingPathComponent("review.json")))
            value.base=old?.base ?? ReviewConfig().base
            value.model=old?.model ?? ""
        }
        try JSONEncoder().encode(value).write(to:directory.appendingPathComponent("review.json"),options:.atomic)
    }
    @Published private(set) var stats:HistorySummary?
    private(set) var statTitles=[String:String]()
    private(set) var span=HistorySpan.week,offset=0
    var annual:Bool {span == .year}
    func openStats(span:HistorySpan = .week,offset:Int=0) {
        guard flushPendingInput(),let repository else{return}
        guard let date=span.anchor(now(),offset,timeZone) else{return}
        page=nil
        reviewing=false
        self.span=span
        self.offset=offset
        statTitles=Dictionary(uniqueKeysWithValues:data.items.map{($0.id.uuidString,$0.title)})
        stats=try? HistorySummary.read(Database(repository.fileURL,readOnly:true),span:span,anchor:date,zone:timeZone)
        searching=false
        showingStats=true
    }
    @Published var settingsOpen=false
    @Published var showingSync=false
    @Published var showingUpdates=false
    let updates:UpdatesModel
    @Published private(set) var syncSettings=SyncSettings()
    @Published private(set) var syncStatus=SyncStatus()
    @Published private(set) var syncMessage=""
    private var timer:Timer?
    private var scheduled:DispatchWorkItem?
    private var uploading=false
    private var closed=false
    private func refreshSync()throws {
        guard let repository else{throw WorkspaceError.closed}
        let db=try Database(repository.fileURL,readOnly:true)
        syncSettings=try SyncSettings.load(db)
        syncStatus=try Outbox.status(db)
    }
    func switchSync(_ enable:Bool) {
        guard !readOnly,let repository else{return}
        do {
            let db=try Database(repository.fileURL)
            if enable {
                guard cliPath() != nil || CommandLine.arguments.contains("--self-test") else{
                    syncMessage="请先安装 lark-cli 并登录";return
                }
                try Outbox.enable(db,syncSettings)
            } else {try Outbox.disable(db)}
            syncMessage=""
            try refreshSync()
            scheduleSync()
        } catch {syncMessage="切换失败，请核对配置及本机权限"}
    }
    func retrySync() {
        guard !readOnly,let repository else{return}
        do {try Outbox.retry(Database(repository.fileURL));pump()}
        catch {syncMessage="无法重查，请稍后重试"}
    }
    private func scheduleSync() {
        scheduled?.cancel()
        guard !closed,syncStatus.enabled else{timer?.invalidate();timer=nil;return}
        if timer==nil {
            timer=Timer.scheduledTimer(withTimeInterval:300,repeats:true){[weak self] _ in
                Task {@MainActor in self?.pump()}
            }
        }
        let task=DispatchWorkItem{[weak self] in self?.pump()}
        scheduled=task
        DispatchQueue.main.asyncAfter(deadline:.now()+4.15,execute:task)
    }
    private func pump() {
        guard !closed,!readOnly,!uploading,syncStatus.enabled,let repository,
              !CommandLine.arguments.contains("--self-test") else{return}
        guard let path=cliPath() else{syncMessage="缺少 lark-cli，队列留在本机";return}
        uploading=true
        let url=repository.fileURL
        Task { [weak self] in
            let ok=await Task.detached(priority:.utility){
                do {
                    try Outbox.drain(Database(url),now:Date().timeIntervalSince1970){
                        try LarkTransport.call($0,executable:path)
                    }
                    return true
                } catch {return false}
            }.value
            guard let self,!self.closed else{return}
            self.uploading=false
            do {
                try self.refreshSync()
                self.syncMessage=ok ? "":"同步暂缓，稍后自动重试"
                if self.syncStatus.pending>self.syncStatus.conflicts+self.syncStatus.retries && self.syncStatus.retries==0 {
                    self.scheduleSync()
                }
            } catch {self.syncMessage="无法读取队列"}
        }
    }
    func saveSync(_ draft:SyncSettings)throws {
        guard !readOnly,let repository else{throw WorkspaceError.closed}
        guard draft.table != island.awardSync?.milestones, ![island.ideaSync,island.awardSync].contains(where:{$0?.target.table==draft.table}) else{throw WorkspaceError.invalid("任务表不能与灵感或成果表相同")}
        try draft.save(Database(repository.fileURL))
        syncSettings=draft
        scheduleDelivery()
    }
    @Published private(set) var rewards = RewardPreferences()
    @Published private(set) var rewardError=""
    var choosingImage=false
    var progress:DayProgress {data.progress(at:now(),timeZone:timeZone)}
    var scene:SceneChoice {rewards.choice.resolve(hour:Calendar.autoupdatingCurrent.component(.hour,from:now()))}
    func applyScene(_ choice:SceneChoice, url:URL?=nil) {
        guard !readOnly else {return}
        do {
            var next=rewards
            if let url {next.photo=try RewardPreferences.imported(url)}
            next.choice=choice
            try next.save(in:directory)
            rewards=next
            rewardError=""
        } catch {rewardError=error.localizedDescription}
    }
    var canReorder: Bool {
        !closed && !readOnly && !dirty && !searching && !showingStats && !settingsOpen &&
        data.selectedSection == .tasks && data.selectedRange != .completed &&
        !data.form.open && data.edit == nil && selectedItem == nil
    }

    @discardableResult func finishMove(_ drag: TaskMove, to target: UUID, after: Bool) -> Bool {
        guard canReorder, let repository else { return false }
        var next = data
        switch next.move(drag,to:target,after:after,now:now(),zone:timeZone) {
        case .rejected, .unchanged: return false
        case .stale: error="清单已变化，请重新拖动"; return false
        case .moved: break
        }
        // No task edits, events or sync scheduling for a presentation-only change.
        do {
            try repository.save(next)
            data=next
            error=""
            return true
        } catch {
            self.error="顺序未保存，请重试"
            return false
        }
    }

    private func loadWorkspace(_ repo: LocalRepository) throws {
        var value = try repo.load()
        error = value.sanitizeOrder() ? "部分排序记录无效，已按默认顺序显示" : ""
        data = value
    }
    func clearMessage(){if !dirty && !readOnly {error=""}}
    func toggleSettings(){
        guard flushPendingInput() else{return}
        showingSync=false
        showingUpdates=false
        showingStats=false
        searching=false
        page=nil
        settingsOpen.toggle()
    }
    private(set) var duplicateInstance=false
    private var repository:LocalRepository?
    let directory:URL
    var now:()->Date = {Date()}
    var commitActiveInput:()->Void = {}
    @discardableResult func flushPendingInput()->Bool {commitActiveInput();return flush()}
    var timeZone:TimeZone {.autoupdatingCurrent}
    var pendingCount:Int {data.items.filter{$0.status == .pending}.count}
    var selectedNote:QuickNote? {data.notes.first{$0.id==data.selectedNoteID && !$0.archived}}
    var selectedItem:PendingItem? {data.items.first{$0.id==data.selectedItemID}}
    var visibleItems:[PendingItem]{data.filtered(data.selectedRange,now:now(),timeZone:timeZone)}
    var previewItems: [PendingItem] {
        let today = todayItems
        let urgent = today.filter { $0.level == .high }
        return urgent.isEmpty ? Array(today.prefix(2)) : urgent
    }
    var todayItems:[PendingItem]{data.filtered(.today,now:now(),timeZone:timeZone)}
    let cliPath:()->String?
    init(directory:URL,cliPath:@escaping ()->String? = {SyncSettings.detect()}){
        self.cliPath=cliPath
        updates=UpdatesModel(directory:directory)
        self.directory=directory
        do {diary=try DiaryPrefs.load(directory)}
        catch {diaryError="画面偏好读取失败，暂用默认主题，原文件已保留"}
        if let bytes=try? Data(contentsOf:directory.appendingPathComponent("review.json")),
           let saved=try? JSONDecoder().decode(ReviewConfig.self,from:bytes){reviewConfig=saved}
        do{let repo=try LocalRepository(directory:directory);repository=repo;try loadWorkspace(repo)
            do {
                if let saved=try vault.load() {
                    hasSavedKey=true
                    if saved.base==reviewConfig.base {reviewKey=saved.key}
                    else {keyNotice="地址已变更，原密钥未加载"}
                }
            } catch {keyNotice="无法读取钥匙串，请检查访问权限"}
            do {try refreshSync();scheduleSync();scheduleDelivery()}
            catch {self.error="同步设置读取失败，保留本机模式"}
            do {rewards=try RewardPreferences.load(in:directory)}
            catch {rewardError="无法读取原设置，已暂用按时段切换"}
        }
        catch WorkspaceError.alreadyRunning{duplicateInstance=true;readOnly=true;error=WorkspaceError.alreadyRunning.localizedDescription}
        catch{readOnly=true;self.error="数据只读，原文件未覆盖："+error.localizedDescription}
    }
    @discardableResult private func change(_ action:(inout WorkspaceData)throws->Void)->Bool {
        guard !readOnly else{return false}
        do{try action(&data);dirty=true;return flush()}catch{self.error=error.localizedDescription;return false}
    }
    @discardableResult func flush()->Bool {
        guard dirty else{return true}
        guard !readOnly,let repository else{error="未保存：数据当前只读，请保留输入并修复数据文件";return false}
        do{try repository.save(data);scheduleSync();dirty=false;error="";return true}
        catch{self.error="未保存，输入仍在："+error.localizedDescription;return false}
    }
    func reload(){
        guard !dirty else{error="有未保存输入，请先保存或复制，不能重新读取覆盖";return}
        do{guard let repository else{throw WorkspaceError.closed};try loadWorkspace(repository);readOnly=false;try refreshSync();scheduleSync()}
        catch{readOnly=true;self.error="读取失败，原文件未覆盖："+error.localizedDescription}
    }
    // Publish a discrete action only after persistence. Live typing still retains dirty text.
    @discardableResult func commit(_ action:(inout WorkspaceData)throws->Void)->Bool {
        guard flushPendingInput() else{return false}
        return commitStored(action)
    }
    // Background acknowledgements must not unmark a live IME composition.
    @discardableResult func commitStored(_ action:(inout WorkspaceData)throws->Void)->Bool {
        guard !readOnly, let repository, flush() else{return false}
        do {
            var next=data
            try action(&next)
            next.sanitizeOrder(pruning:true)
            try repository.save(next);scheduleSync()
            data=next
            error=""
            return true
        }catch{self.error=error.localizedDescription;return false}
    }
    func persistCommand(_ candidate: WorkspaceData) throws {
        var next=candidate
        next.sanitizeOrder(pruning:true)
        guard !dirty,!readOnly,let repository else {throw WorkspaceError.closed}
        try repository.save(next);scheduleSync()
        data=next
    }
    func editItem(_ id:UUID){commit{try $0.beginEdit(id)}}
    func cancelEdit(){commit{$0.edit=nil}}
    func cyclePriority(_ id:UUID){
        commit{d in
            guard d.edit==nil,let i=d.items.firstIndex(where:{$0.id==id}) else{throw WorkspaceError.invalid("请先结束编辑")}
            d.items[i].priority = Priority(rawValue:(d.items[i].level.rawValue+1)%3)
            d.items[i].updatedAt=now()
        }
    }
    func setPriority(_ level:Priority){change{$0.form.priority=level}}
    func setDay(_ date:Date){change{$0.form.dueDay=DayKey.key(date,timeZone:timeZone)}}
    func selectSection(_ section:WorkspaceSection){guard flushPendingInput(),!readOnly else{return};page=nil;searching=false;settingsOpen=false;showingStats=false;guard data.selectedSection != section else{return};change{$0.selectedSection=section}}
    func selectRange(_ range:ItemRange){guard flushPendingInput(),!readOnly else{return};change{$0.selectedRange=range;$0.selectedItemID=nil;$0.draft.open=false}}
    func showDraft(){guard flushPendingInput(),!readOnly else{return};change{d in d.draft.open=true;d.selectedItemID=nil;if d.draft.title.isEmpty && d.draft.context.isEmpty{d.draft.dueDay=DayKey.key(now(),timeZone:timeZone)}}}
    func hideDraft(){guard flushPendingInput() else{return};change{$0.draft.open=false}}
    func editDraftTitle(_ text:String){change{$0.form.title=text}}
    func editDraftContext(_ text:String){change{$0.form.context=text}}
    func setDraftKind(_ kind:ItemKind){change{$0.form.kind=kind}}
    func setDraftDue(_ choice:String){
        let day=DayKey.shortcut(choice,at:now(),zone:timeZone)
        guard choice=="none" || day.map(DayKey.valid)==true else{return}
        change{$0.form.dueDay=day}
    }
    func commitDraft(){
        commit{d in
            if d.edit != nil {try d.saveEdit(at:now())}
            else {_ = try d.commitDraft(now:now())}
        }
    }
    func selectItem(_ id:UUID?){guard flushPendingInput() else{return};change{$0.selectedItemID=id;$0.draft.open=false}}
    func toggleItem(_ id:UUID) {
        guard let item=data.items.first(where:{$0.id==id}) else{return}
        let instant=now()
        commit { next in
            try next.setStatus(item.status == .pending ? .done:.pending,id:id,now:instant)
            if item.status == .pending && next.selectedRange == .today &&
                next.progress(at:instant,timeZone:timeZone).complete {
                next.selectedItemID=nil
            }
        }
    }
    func newNote(){guard flushPendingInput() else{return};if change({d in _ = try d.addNote(now:now())}){showingHistory=false}}
    func toggleNoteHistory(){guard flushPendingInput(),!readOnly else{return};showingHistory.toggle()}
    func selectNote(_ id:UUID){guard flushPendingInput(),data.notes.contains(where:{$0.id==id && !$0.archived}) else{return};if change({$0.selectedNoteID=id}){showingHistory=false}}
    func editNote(id:UUID,title:String?=nil,body:String?=nil){change{try $0.editNote(id:id,title:title,body:body,now:now())}}
    func archiveNote(_ id:UUID){guard flushPendingInput() else{return};change{try $0.archiveNote(id:id)}}
    func reopenNote(_ id:UUID){guard flushPendingInput() else{return};if change({try $0.reopenNote(id:id)}){showingHistory=false}}
    func convertNote(_ id:UUID){guard data.edit==nil else{error="请先保存或取消事项编辑";return};commit{d in let item=try d.convertNote(id:id,now:now(),timeZone:timeZone);d.selectedSection = .tasks;d.selectedRange = .today;d.selectedItemID=item;d.draft.open=false}}
    func close(){recognitionJob?.cancel();deliveryClosed=true;delivery?.cancel();messageJob?.cancel();tagEpoch=UUID();updates.stop();closed=true;timer?.invalidate();scheduled?.cancel();repository?.close()}
    static var defaultDirectory:URL {
        if let path=ProcessInfo.processInfo.environment["NOTCHTODO_DATA_DIR"],!path.isEmpty{return URL(fileURLWithPath:path,isDirectory:true)}
        let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("LiteIsland",isDirectory:true)
    }
}
