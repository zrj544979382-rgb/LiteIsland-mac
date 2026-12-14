import SwiftUI

extension WorkspaceModel {
    func toggleRecognition(_ enabled:Bool) {
        let provider=islandProvider
        guard !enabled || authorizeProvider() else{return}
        if updateBook({$0.recognizer=enabled ? provider:nil;$0.suggestions=nil}) {
            recognitionJob?.cancel()
            recognitionMessage=""
            islandMessage=""
        }
    }
    func inputForDay(_ day:String)->CandidateInput {
        CandidateInput(book.rows(data.items,day,timeZone))
    }
    func validSuggestions(_ day:String)->DaySuggestions? {
        guard book.recognizer==islandProvider,let result=book.suggestions?[day],
              result.input==inputForDay(day) else{return nil}
        return result
    }
    func ignore(_ id:UUID,_ day:String) {
        updateBook{$0.suggestions?[day]?.selected.removeAll{$0.id==id}}
    }
    func recognize(_ day:String) {
        recognitionJob?.cancel()
        recognitionMessage=""
        guard let provider=book.recognizer,validSuggestions(day)==nil else{return}
        guard provider==islandProvider else{recognitionMessage="模型已更换，请重新开启成果识别";return}
        let input=inputForDay(day)
        guard !input.rows.isEmpty else{return}
        let secret=provider.local ? "":reviewKey
        recognitionMessage="正在识别值得收录的交付…"
        recognitionJob=Task { @MainActor in
            do {
                try Task.checkCancellation()
                guard provider==islandProvider,book.recognizer==provider,input==inputForDay(day) else{return}
                let req=try provider.request(facts:input.facts,key:secret,instruction:CandidateInput.prompt)
                let response=try await provider.decode(islandFetch(req))
                let choices=try input.decode(response)
                try Task.checkCancellation()
                guard provider==islandProvider,book.recognizer==provider,input==inputForDay(day) else {
                    recognitionMessage="记录已变化，请重新识别";return
                }
                updateBook { value in
                    if value.suggestions==nil {value.suggestions=[:]}
                    value.suggestions?[day]=DaySuggestions(input:input,selected:choices)
                    if let keys=value.suggestions?.keys.sorted(),keys.count>60 {
                        for key in keys.dropLast(60){value.suggestions?[key]=nil}
                    }
                }
                recognitionMessage=""
            } catch {
                if !Task.isCancelled {recognitionMessage="AI 暂不可用，可手动收录"}
            }
        }
    }
}

struct CandidateStatus: View {
    @ObservedObject var w:WorkspaceModel
    var body:some View {
        HStack {
            if w.book.recognizer==nil {
                Text("只收录真正有用的交付。撤销收录不会重开任务。")
            } else if let result=w.validSuggestions(w.reportDay) {
                let count=result.selected.filter{w.book.parent($0.id)==nil}.count
                Text(count==0 ? "暂无待确认建议，仍可手动收录":"AI 建议 · "+String(count)+" 项待确认，只有点击收录才会保存")
            } else {
                Text(w.recognitionMessage)
                Spacer()
                Button("重新识别"){w.recognize(w.reportDay)}.foregroundStyle(.blue)
            }
        }.font(.caption).foregroundStyle(.secondary)
    }
}
