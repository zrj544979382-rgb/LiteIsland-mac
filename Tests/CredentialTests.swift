import Foundation

// Run against a unique temporary workspace only. Never use the app's account.
@main enum CredentialTests {
    @MainActor static func main() async throws {
        let dir=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        guard dir.lastPathComponent.hasPrefix("test-ai-") else {fatalError()}
        let w=WorkspaceModel(directory:dir,cliPath:{nil})
        let key="dummy-"+dir.lastPathComponent
        if CommandLine.arguments[2]=="save" {
            precondition(w.reviewKey.isEmpty && !w.island.aiTags && w.book.recognizer==nil && w.book.provider==nil)
            w.reviewConfig.base="http://127.0.0.1:"+CommandLine.arguments[3]+"/v1"
            w.reviewConfig.model="test"
            do {
                try w.saveAIKey("invalid key")
                fatalError("invalid credential accepted")
            } catch {precondition(!w.hasSavedKey)}
            try w.saveAIKey(key+"old")
            try w.saveAIKey(key)
            let bytes=try Data(contentsOf:dir.appendingPathComponent("review.json"))
            precondition(!String(decoding:bytes,as:UTF8.self).contains(key))
            w.toggleTags(true);w.toggleGreeting(true);w.toggleRecognition(true)
        } else if CommandLine.arguments[2]=="load" {
            precondition(w.reviewKey==key && w.island.tagsProvider==w.islandProvider && w.book.provider==w.islandProvider && w.book.recognizer==w.islandProvider)
            for prompt in [nil,ReviewConfig.tagInstruction,ReviewConfig.greetingInstruction,CandidateInput.prompt] {
                let req=try w.reviewConfig.request(facts:"synthetic",key:w.reviewKey,instruction:prompt)
                guard req.url?.host=="127.0.0.1" else {fatalError()}
                let value=try await w.reviewConfig.decode(PrivateHTTP.fetch(req))
                precondition(value=="ok")
                precondition(req.value(forHTTPHeaderField:"Authorization")=="Bearer "+key)
            }
            w.reviewConfig.base="https://other.invalid"
            precondition(w.reviewKey.isEmpty && w.islandProvider != w.island.tagsProvider)
            try w.forgetAIKey()
        } else {
            precondition(w.reviewKey.isEmpty)
        }
        print("PASS keychain",CommandLine.arguments[2])
    }
}
