import Foundation

@main enum DiaryTests {
    static func main() throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let test=DiaryContext(scope:"sample",completed:2,cleared:true,kept:0)
        var p=DiaryPrefs()
        p.mode = .clock
        let expected:[Int:DiaryScene]=[4:.kitten,5:.leaf,8:.leaf,9:.sky,15:.sky,16:.sunset,18:.sunset,19:.photo,21:.photo,22:.kitten]
        for (h,s) in expected {precondition(p.preferred(test,hour:h,sunday:false)==s)}
        p.mode = .smart
        precondition(p.preferred(test,hour:18,sunday:false) == .sky)
        let kept=DiaryContext(scope:"day2",completed:1,cleared:false,kept:1)
        precondition(p.preferred(kept,hour:18,sunday:false) == .photo)
        precondition(p.preferred(kept,hour:23,sunday:false) == .kitten)
        let day="2026-12-16"
        let original=p.pick(test,day:day,hour:10,sunday:false)
        precondition(original == .sky)
        try p.save(dir)
        p=try DiaryPrefs.load(dir)
        precondition(p.pick(test,day:day,hour:23,sunday:false)==original)
        precondition(p.pick(test,day:"2026-12-17",hour:10,sunday:false) != original)
        p.mode = .fixed;p.fixed = .letter;p.reset()
        precondition(p.pick(test,day:day,hour:1,sunday:false) == .letter)
        p.mode = .random;p.allowed=[.leaf];p.reset()
        for _ in 0..<20 {precondition(p.pick(test,day:day,hour:1,sunday:false,change:true) == .leaf)}
        p.allowed=[]
        precondition((try? p.save(dir))==nil)
        try Data("bad".utf8).write(to:dir.appendingPathComponent("diary.json"))
        precondition((try? DiaryPrefs.load(dir))==nil)
        precondition(DiaryCopy.clean("**成果**：完成课件 [1][2]。") == "成果：完成课件。")
        precondition(DiaryCopy.clean("### [9]").isEmpty)
        precondition(DiaryCopy.clean("明天 [1] 再看").contains("明天"))
        print("PASS time, work, cold start, anti-repeat, fixed, random, invalid")
    }
}
