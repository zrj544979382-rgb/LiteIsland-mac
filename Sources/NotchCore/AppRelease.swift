import Foundation

struct AppRelease {
    static let current=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.3.0"
    private static let repo="zrj544979382-rgb/LiteIsland-mac"
    private struct Row:Decodable {let tag_name:String,draft:Bool}
    let tag:String
    var link:URL {URL(string:"https://github.com/\(Self.repo)/releases/tag/\(tag)")!}
    private init(tag:String){self.tag=tag}

    static func version(_ name:String)->[Int]? {
        guard name.hasPrefix("v") else{return nil}
        let parts=name.dropFirst().split(separator:".",omittingEmptySubsequences:false)
        let numbers=parts.compactMap{Int($0)}
        guard numbers.count==3, numbers.allSatisfy({$0>=0}),
              "v"+numbers.map(String.init).joined(separator:".")==name else{return nil}
        return numbers
    }
    static func latest(_ bytes:Data,current:String)throws->Self? {
        let rows=try JSONDecoder().decode([Row].self,from:bytes)
        guard var best=version("v"+current) else{throw WorkspaceError.invalid("无法识别当前版本")}
        var result:Self?
        for row in rows where !row.draft {
            guard let value=version(row.tag_name),best.lexicographicallyPrecedes(value) else{continue}
            best=value
            result=Self(tag:row.tag_name)
        }
        return result
    }
    static func check(current:String)async throws->Self? {
        let url=URL(string:"https://api.github.com/repos/\(repo)/releases?per_page=20")!
        var req=URLRequest(url:url,timeoutInterval:15)
        req.setValue("LiteIsland",forHTTPHeaderField:"User-Agent")
        req.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        return try await latest(PrivateHTTP.fetch(req,limit:4_194_304),current:current)
    }
}

struct UpdatePreferences:Codable {
    var automatic=true
    var lastAttempt:Date?
    func due(_ now:Date,isolated:Bool=false)->Bool {
        !isolated && automatic && (lastAttempt.map{now.timeIntervalSince($0)>=86400} ?? true)
    }
    static func load(_ dir:URL)->Self {
        let file=dir.appendingPathComponent("updates.json")
        guard FileManager.default.fileExists(atPath:file.path) else{return Self()}
        return (try? JSONDecoder().decode(Self.self,from:Data(contentsOf:file))) ?? Self(automatic:false)
    }
    func save(_ dir:URL)throws {
        try JSONEncoder().encode(self).write(to:dir.appendingPathComponent("updates.json"),options:.atomic)
    }
}
