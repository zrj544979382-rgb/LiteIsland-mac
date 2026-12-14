import Foundation

@main struct ReleaseTests {
    static func main()async throws {
        let response=Data(#"[{"tag_name":"v1.0.0","draft":true},{"tag_name":"v0.10.0","draft":false,"prerelease":true,"html_url":"https://example.invalid"},{"tag_name":"v0.2.1","draft":false},{"tag_name":"v2.1/0","draft":false}]"#.utf8)
        let release=try AppRelease.latest(response,current:"0.2.0")
        precondition(release?.tag=="v0.10.0")
        precondition(release?.link.absoluteString=="https://github.com/zrj544979382-rgb/LiteIsland-mac/releases/tag/v0.10.0")
        let none=try AppRelease.latest(response,current:"0.10.0")
        precondition(none==nil)
        precondition((try? AppRelease.latest(Data("bad".utf8),current:"0.2.0"))==nil)
        for input in ["v10","v1.2.-1","v1.0.2/","v2.3.4-beta","v3.0..0","v000.01.0"] {
            precondition(AppRelease.version(input)==nil)
        }
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        var prefs=UpdatePreferences.load(dir)
        precondition(prefs.automatic && prefs.due(Date()) && !prefs.due(Date(),isolated:true))
        prefs.lastAttempt=Date()
        precondition(!prefs.due(Date()) && prefs.due(Date().addingTimeInterval(86401)))
        prefs.automatic=false
        try prefs.save(dir)
        let cold=UpdatePreferences.load(dir)
        precondition(!cold.automatic && !cold.due(Date().addingTimeInterval(86401)))
        print("PASS version ordering, draft ignored, trusted link, daily limit, disabled preference and isolation")
        if CommandLine.arguments.contains("--published"){
            let found=try await AppRelease.check(current:"0.2.0")
            precondition(found?.tag=="v0.3.0")
            print("PASS public update endpoint detects v0.3.0")
        }
    }
}
