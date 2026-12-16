import SwiftUI

enum IslandPage { case ideas, preferences, daily, awards }

extension WorkspaceModel {
    func openPage(_ target:IslandPage) {
        guard flushPendingInput(),!readOnly else{return}
        searching=false
        showingStats=false
        settingsOpen = target == .preferences
        page=target
    }
    @discardableResult func updateIsland(_ update:(inout Island)throws->Void) -> Bool {
        commitStored { data in
            var state=data.island ?? Island()
            try update(&state)
            data.island=state
        }
    }
    var islandProvider:ReviewConfig {
        var copy=reviewConfig
        if copy.local {
            copy.base=ReviewConfig().base
            copy.model=""
        } else {copy.localModel=ReviewConfig().localModel}
        return copy
    }
    func authorizeProvider()->Bool {
        do {
            _ = try reviewConfig.request(facts:"检查",key:reviewConfig.local ? "":reviewKey)
            try saveReviewPreferences()
            return true
        } catch {islandMessage=error.localizedDescription;return false}
    }
    func toggleTags(_ enable:Bool) {
        let config=islandProvider
        guard !enable || authorizeProvider() else{return}
        if updateIsland({$0.tagsProvider=enable ? config:nil}) {
            tagEpoch=UUID()
            islandMessage=""
        }
    }
    func saveIdea() {
        guard flushPendingInput() else{return}
        let date=now()
        guard updateIsland({ _ = try $0.capture(date) }), let idea=island.ideas.first else{return}
        islandMessage="已保存到本机"
        scheduleDelivery()
        guard let provider=island.tagsProvider else{return}
        guard provider==islandProvider else{islandMessage="已本地分类 · 模型已变更，请重新授权";return}
        tagging.insert(idea.id)
        let epoch=tagEpoch
        let secret=provider.local ? "":reviewKey
        Task { @MainActor in
            defer {
                tagging.remove(idea.id)
                if !deliveryClosed,let index=island.ideaSync?.pending.firstIndex(where:{$0.id==idea.id}) {
                    updateIsland { $0.ideaSync?.pending[index].next=Date() }
                    scheduleDelivery()
                }
            }
            do {
                guard tagEpoch==epoch, island.tagsProvider==provider,islandProvider==provider else{return}
                let request=try provider.request(facts:String(idea.body.prefix(3000)),key:secret,
                    instruction:ReviewConfig.tagInstruction)
                let text=try await provider.decode(islandFetch(request))
                let tags=IdeaTarget.tags(text)
                guard !tags.isEmpty else{throw WorkspaceError.invalid("无标签")}
                guard tagEpoch==epoch, island.tagsProvider==provider,islandProvider==provider else{return}
                updateIsland { state in
                    if let i=state.ideas.firstIndex(where:{$0.id==idea.id}) {state.ideas[i].tags=Array(tags)}
                }
            } catch {
                if tagEpoch==epoch {islandMessage="已保存 · AI 不可用，保留本地分类"}
            }
        }
    }
}

struct IdeaView: View {
    @ObservedObject var w: WorkspaceModel
    let panel: PanelModel
    @FocusState private var focus: Bool
    @State private var query=""
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label("记下灵感",systemImage:"pencil.and.outline").font(.headline)
                Text("⌃⌥I").foregroundStyle(.secondary)
                Spacer()
                Button("多标签速记"){w.selectSection(.notes)}.buttonStyle(.plain).foregroundStyle(.blue).uiAnchor("tab-速记",model:panel)
            }
            VStack {
                TextEditor(text:Binding(get:{w.island.draft},set:w.typeIdea))
                    .scrollContentBackground(.hidden).font(.system(size:16)).focused($focus)
                    .frame(height:78).uiAnchor("idea-body",model:panel)
                HStack {
                    Text(w.islandMessage.isEmpty ? "可用输入法口述 · 草稿自动保存":w.islandMessage)
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("收录  ⌘↩"){w.saveIdea();focus=true}
                        .keyboardShortcut(.return,modifiers:.command).buttonStyle(.borderedProminent)
                        .disabled(w.island.draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .uiAnchor("idea-save",model:panel)
                }
            }.padding(12).background(.white.opacity(0.6),in:RoundedRectangle(cornerRadius:18))
            TextField("搜索灵感和标签",text:$query).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    if query.isEmpty, let old=w.island.reunion(w.now(),w.timeZone) {
                        card(old,true)
                    }
                    ForEach(w.island.ideas.filter { query.isEmpty || ($0.body+$0.tags.joined()).localizedCaseInsensitiveContains(query) }) { item in
                        card(item,false)
                    }
                }
            }
        }.onAppear {focus=true}
    }
    func card(_ idea:Idea,_ old:Bool)->some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                if old {Label("今日重逢",systemImage:"sparkles")}
                Text(idea.tags.map{"#"+$0}.joined(separator:"  ")).foregroundStyle(.teal)
                Spacer()
                Text(idea.created,style:.date).foregroundStyle(.secondary)
            }.font(.caption)
            Text(idea.body).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
        }.padding(12).background(old ? Color.yellow.opacity(0.18):Color.white.opacity(0.4),in:RoundedRectangle(cornerRadius:14))
    }
}

struct IslandSettings:View {
    @State private var inputKey=""
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:12) {
            Text("灵感与成果").font(.title2)
            Text("共享 AI 配置 · 复盘、灵感标签、寄语、成果建议").font(.headline)
            Group {
                Toggle("使用本机 Ollama",isOn:$w.reviewConfig.local)
                if w.reviewConfig.local {
                    TextField("本机模型",text:$w.reviewConfig.localModel)
                } else {
                    TextField("兼容 API 根地址",text:Binding(get:{w.reviewConfig.base},set:{inputKey="";w.keyNotice="";w.reviewConfig.base=$0}))
                    HStack {
                        TextField("模型名称",text:$w.reviewConfig.model)
                        SecureField(w.reviewKey.isEmpty ? "API 密钥":"已保存 · 输入新密钥替换",text:$inputKey).uiAnchor("ai-key",model:panel)
                    }
                }
            }.textFieldStyle(.roundedBorder)
            HStack {
                Button("保存配置") {
                    do {try w.saveAIKey(inputKey);inputKey=""}
                    catch {w.keyNotice=error.localizedDescription}
                }.uiAnchor("ai-save",model:panel)
                if w.hasSavedKey {
                    Button("忘记密钥") {
                        do {try w.forgetAIKey();inputKey=""}
                        catch {w.keyNotice=error.localizedDescription}
                    }.uiAnchor("ai-forget",model:panel)
                }
                Text(w.keyNotice).font(.caption).foregroundStyle(.secondary)
            }
            Text("密钥保存在本机钥匙串。保存不会发送请求，自动功能请分别开启。").font(.caption)
            if [w.book.provider,w.island.tagsProvider,w.book.recognizer].compactMap({$0}).contains(where:{$0 != w.islandProvider}) {
                Text("模型已变更，原授权暂停。关闭对应开关后重新开启。").font(.caption)
            }
            Toggle("AI 标签 · 发送新灵感前 3000 字",isOn:Binding(get:{w.island.aiTags},set:w.toggleTags))
            Toggle("AI 寄语 · 仅发送完成数量和表达风格",isOn:Binding(get:{w.book.provider != nil},set:w.toggleGreeting))
            Toggle("AI 成果建议 · 仅发送完成标题和数量",isOn:Binding(get:{w.book.recognizer != nil},set:w.toggleRecognition))
            Picker("寄语风格",selection:Binding(get:{w.book.tone},set:{ tone in
                w.updateBook { $0.tone=tone }
            })) {
                ForEach(Tone.allCases,id:\.self){ Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Divider()
            DiaryOptions(w:w,panel:panel)
            Divider()
            IdeaSyncSettings(w:w)
            Divider()
            IdeaSyncSettings(w:w,awards:true)
            Text(w.islandMessage).foregroundStyle(.secondary)
            Spacer()
        }.frame(maxWidth:.infinity,alignment:.leading) }
    }
}
