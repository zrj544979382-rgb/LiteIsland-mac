import SwiftUI

struct ReviewView:View {
    @ObservedObject var w:WorkspaceModel
    let panel:PanelModel
    let facts:String
    @State private var submitted=""
    @State private var result=""
    @State private var warning=""
    @State private var job:Task<Void,Never>?
    @State private var token=UUID()
    @State private var showFacts=false

    private func cancel(){
        token=UUID()
        job?.cancel()
        job=nil
    }
    private func submit(){
        guard job==nil else{return}
        let config=w.reviewConfig
        let secret=config.local ? "":w.reviewKey
        warning=""
        do {
            _ = try config.request(facts:facts,key:secret)
            try w.saveReviewPreferences()
        } catch {warning=error.localizedDescription;return}
        submitted=facts
        let current=UUID()
        token=current
        job=Task { @MainActor in
            do {
                let text=try await config.generate(facts:facts,key:secret)
                guard current==token,!Task.isCancelled else{return}
                result=text
                if !ReviewConfig.validReferences(text,facts:facts) {
                    warning="模型没有给出有效的记录编号，或引用超出范围。请核对原始记录。"
                }
            } catch {
                guard current==token,!Task.isCancelled else{return}
                warning=(error as? WorkspaceError)?.localizedDescription ?? "生成失败，请检查服务、网络或模型。没有切换服务。"
            }
            job=nil
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Label("AI 复盘",systemImage:"sparkles").font(.headline)
                Spacer()
                Button("返回统计"){cancel();w.reviewing=false}.buttonStyle(.plain)
                    .foregroundStyle(.blue).uiAnchor("review-back",model:panel)
            }
            if facts.isEmpty {
                Text("本期还没有变更记录。迁入前的历史无法推断。")
                Spacer()
            } else if result.isEmpty {
                HStack(spacing:16){
                    ForEach([false,true],id:\.self){local in
                        Button {
                            w.reviewConfig.local=local
                            warning=""
                        } label:{
                            Label(local ? "本机 Ollama":"兼容 API",systemImage:local==w.reviewConfig.local ? "checkmark.circle.fill":"circle")
                        }.buttonStyle(.plain).uiAnchor(local ? "review-local":"review-api",model:panel)
                    }
                }.disabled(job != nil)
                Group {
                    if w.reviewConfig.local {
                        HStack{
                            Text("127.0.0.1 · 11434")
                            TextField("本机模型",text:$w.reviewConfig.localModel)
                        }
                    } else {
                        TextField("服务商 Base URL，含版本路径",text:Binding(get:{w.reviewConfig.base},set:{w.reviewKey="";w.reviewConfig.base=$0}))
                            .uiAnchor("review-endpoint",model:panel)
                        HStack{
                            TextField("模型名称",text:$w.reviewConfig.model)
                            Text(w.reviewKey.isEmpty ? "请到设置 → 灵感与成果配置密钥":"已使用共享密钥").font(.caption)
                        }
                    }
                }.textFieldStyle(.roundedBorder).disabled(job != nil)
                Text(w.reviewConfig.local ? "仅调用本机 Ollama，不携带密钥。" : "将发送至 \(w.reviewConfig.base) · 服务商可能计费。")
                    .foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                Text("发送预览 · 仅本期任务事件").fontWeight(.medium)
                ScrollView {
                    Text(job==nil ? facts:submitted).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
                }.padding(10).background(.white.opacity(0.45),in:RoundedRectangle(cornerRadius:12))
                HStack{
                    Text(warning.isEmpty ? "不发送正文、速记或剪贴板。":warning).lineLimit(3)
                        .foregroundStyle(warning.isEmpty ? Color.secondary:.orange).uiAnchor("review-message",model:panel)
                    Spacer()
                    if job != nil {
                        ProgressView().controlSize(.small)
                        Button("取消"){cancel()}.uiAnchor("review-cancel",model:panel)
                    } else {
                        Button(w.reviewConfig.local ? "在本机生成":"确认发送并生成"){submit()}
                            .buttonStyle(.borderedProminent).uiAnchor("review-submit",model:panel)
                    }
                }
            } else {
                Text("AI 建议 · 可能有误，数字以本机记录为准").foregroundStyle(.secondary)
                if !warning.isEmpty {Text(warning).foregroundStyle(.orange)}
                ScrollView {
                    Text(showFacts ? submitted:result).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading).lineSpacing(5)
                }.padding(12).background(.white.opacity(0.55),in:RoundedRectangle(cornerRadius:12))
                HStack {
                    Button(showFacts ? "查看建议":"核对记录"){showFacts.toggle()}.uiAnchor("review-facts",model:panel)
                    Spacer()
                    Button("重新配置"){result="";warning="";showFacts=false}
                }
            }
        }.font(.system(size:13)).padding(.horizontal,4).onDisappear{cancel()}
    }
}
