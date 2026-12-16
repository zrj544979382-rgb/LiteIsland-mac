import Foundation

@main struct ReviewTests {
    static func main()async throws {
        var config=ReviewConfig()
        config.model="qwen3:0.6b"
        for url in ["http://example.invalid","https://bad@host.invalid","https://host.invalid/?key=x","https://host.invalid/#x","http://127.0.0.1.bad.invalid","file:///tmp","https://a.example\\@b.example"] {
            config.base=url
            precondition((try? config.request(facts:"x",key:"demo"))==nil)
        }
        config.base="https://example.invalid/v1/"
        let req=try config.request(facts:"x",key:"demo")
        precondition(req.url?.absoluteString=="https://example.invalid/v1/chat/completions")
        precondition(req.value(forHTTPHeaderField:"Authorization")=="Bearer demo")
        precondition((try? config.request(facts:"",key:"demo"))==nil)
        let event=HistorySummary.Event(id:"1",taskID:"secret-id",action:"完成",time:Date(),from:"",to:"")
        let period=DateInterval(start:Date(),duration:86400)
        let summary=HistorySummary(interval:period,baseline:Date(),events:Array(repeating:event,count:24))
        let facts=ReviewConfig.facts(summary,tasks:[],zone:.current)
        precondition(!facts.contains("secret-id") && facts.contains("24") && facts.contains("[20]") && !facts.contains("[21]"))
        precondition(!ReviewConfig.validReferences("虚构 [21]",facts:facts))
        precondition(ReviewConfig.validReferences("核实 [1]",facts:facts))
        precondition(!ReviewConfig.validReferences("**[1]**",facts:facts))
        precondition(!ReviewConfig.validReferences("[1][2]。",facts:facts))
        let empty=HistorySummary(interval:period,baseline:Date(),events:[])
        precondition(ReviewConfig.facts(empty,tasks:[],zone:.current).isEmpty)
        let response=Data(#"{"choices":[{"message":{"content":"建议 [1]"}}]}"#.utf8)
        let decoded=try config.decode(response)
        precondition(decoded=="建议 [1]" && (try? config.decode(Data("{}".utf8)))==nil)
        config.local=true
        let local=try config.request(facts:"demo",key:"secret")
        precondition(local.url?.absoluteString=="http://127.0.0.1:11434/api/chat" && local.value(forHTTPHeaderField:"Authorization")==nil)
        print("PASS request scope, endpoints, projection, limit, invalid response, empty history, no token to Ollama")
        if CommandLine.arguments.contains("--live-loopback"){
            config.base="http://127.0.0.1:11434/v1"
            for mode in [true,false] {
                config.local=mode
                let result=try await config.generate(facts:"本周新增 1 项，完成 1 项。[1] 完成 整理测试样本。",key:"local-test")
                precondition(!result.isEmpty)
                print("PASS loopback",mode ? "Ollama":"OpenAI-compatible",result.prefix(150))
            }
        }
    }
}
