import Foundation
import CoreGraphics

@main struct PanelTests {
    static func main() {
        var count=0, failures=0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            if condition() { print("PASS \(name)") } else { failures += 1; print("FAIL \(name)") }
        }
        var m=PanelMachine()
        expect(m.state == .compact,"initial compact")
        m.send(.hoverEntered); expect(m.state == .preview,"hover opens preview")
        m.send(.hoverEntered); expect(m.state == .preview,"repeated hover idempotent")
        m.send(.click); expect(m.state == .expanded,"preview click expands")
        m.send(.hoverLeft); expect(m.state == .expanded,"expanded persists on leave")
        m.send(.click); expect(m.state == .expanded,"expanded click unchanged")
        m.send(.toggle); expect(m.state == .compact,"toggle closes expanded")
        m.send(.click); expect(m.state == .expanded,"compact click expands")
        m.send(.dismiss); m.send(.dismiss); expect(m.state == .compact,"dismiss idempotent")
        m.send(.hoverEntered);m.send(.hoverLeft);expect(m.state == .compact,"preview leaves to compact")
        m.send(.toggle);expect(m.state == .expanded,"shortcut expands compact")
        m.send(.dismiss);m.send(.hoverEntered);m.send(.toggle);expect(m.state == .expanded,"shortcut expands preview")
        let screen=CGRect(x:0,y:0,width:1512,height:982),notch=CGRect(x:663,y:950,width:185,height:32)
        let compact=PanelGeometry.frame(state:.compact,screen:screen,notch:notch)
        expect(compact.width == 305 && compact.height == 32,"physical compact size 305x32")
        expect(compact.midX == notch.midX && compact.maxY == 982,"physical notch top anchor")
        let preview=PanelGeometry.frame(state:.preview,screen:screen,notch:notch)
        expect(preview.size == CGSize(width:380,height:260),"preview 380x260")
        let full=PanelGeometry.frame(state:.expanded,screen:screen,notch:notch)
        expect(full.size == CGSize(width:640,height:560),"expanded 640x560")
        let external=CGRect(x:1512,y:-98,width:1920,height:1080)
        let synthetic=CGRect(x:external.midX,y:external.maxY,width:0,height:0)
        let ext=PanelGeometry.frame(state:.compact,screen:external,notch:synthetic)
        expect(ext.size == CGSize(width:128,height:32) && ext.maxY == 982 && ext.midX == external.midX,"no-notch compact centered 128x32")
        let negative=CGRect(x:-1920,y:-500,width:1920,height:1080)
        let small=CGRect(x:-300,y:0,width:300,height:240)
        for s in [negative,small] {
            let n=CGRect(x:s.midX,y:s.maxY,width:0,height:0)
            for mode in PanelState.allCases {
                let f=PanelGeometry.frame(state:mode,screen:s,notch:n)
                expect(s.contains(f) && f.maxY == s.maxY,"screen bounds \(s.width) \(mode)")
            }
        }
        expect(PanelGeometry.frame(state:.expanded,screen:.zero,notch:.zero) == .zero,"no valid screen returns empty")
        func badge(_ done:Int, _ total:Int, _ priority:Priority?, _ pending:Int) -> CompactSummary {
            CompactSummary(progress:DayProgress(done:done,total:total,urgency:priority),pending:pending)
        }
        let empty=badge(0,0,nil,500)
        expect(empty.title == "待处理" && empty.number == 500 && empty.fraction == 0 && !empty.completed,"empty day with future items")
        expect(badge(0,8,.high,8).urgency == .high && badge(0,8,.high,8).fraction == 0,"zero progress retains pressure")
        for (done,priority) in [(2,Priority.high),(4,.normal),(6,.low)] {
            let b=badge(done,8,priority,9-done)
            expect(b.urgency == priority && b.fraction == CGFloat(done)/8 && b.number == 9-done && b.title == "待处理","progress independent of all pending \(done)")
        }
        let finished=badge(8,8,nil,1)
        expect(finished.completed && finished.fraction == 1 && finished.number == 8 && finished.title == "今日完成","today complete with future item")
        expect(badge(7,8,.normal,2).number == 2 && !badge(7,8,.normal,2).completed,"reopen shows pending again")
        var dwell=DisplayDwell()
        let top=CGPoint(x:negative.midX,y:negative.maxY-1)
        expect(DisplayDwell.contains(CGPoint(x:negative.midX,y:negative.maxY),in:negative),"absolute top edge belongs to target")
        expect(!DisplayDwell.contains(CGPoint(x:negative.midX,y:negative.maxY+1),in:negative),"stacked display stays distinct")
        expect(DisplayDwell.contains(top,in:negative),"negative-origin top zone")
        expect(!DisplayDwell.contains(CGPoint(x:top.x+151,y:top.y),in:negative),"outside top band")
        expect(!DisplayDwell.contains(CGPoint(x:top.x,y:top.y-12),in:negative),"below top band")
        for i in 0..<12 {expect(dwell.sample(7,now:Double(i)/10)==nil,"no early switch \(i)")}
        expect(dwell.sample(7,now:1.2)==7,"dwell threshold")
        for i in 0...5 {_ = dwell.sample(7,now:2+Double(i)/10)}
        expect(dwell.sample(nil,now:2.55)==nil,"cancel on leave or protected input")
        for i in 0...10 {expect(dwell.sample(7,now:2.6+Double(i)/10)==nil,"interrupted visits do not add \(i)")}
        expect(dwell.sample(9,now:3.8)==nil,"different display resets timer")
        expect(dwell.sample(9,now:9)==nil,"wake or stalled event loop resets timer")
        expect(!PanelDrag.moved(from:.zero,to:CGPoint(x:3,y:4)),"small jitter is click")
        expect(PanelDrag.moved(from:.zero,to:CGPoint(x:-6,y:0)),"drag threshold in either direction")
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
            defer {try? FileManager.default.removeItem(at:dir)}
            let pin=DisplayPin(directory:dir)
            expect(pin.load()==nil,"automatic by default")
            let value=UUID()
            try pin.save(value)
            expect(DisplayPin(directory:dir).load()==value,"pin survives cold load")
            try pin.save(nil)
            expect(pin.load()==nil,"unpin persists")
            do {
                try DisplayPin(directory:dir.appendingPathComponent("missing")).save(value)
                expect(false,"bad path must fail")
            } catch {expect(true,"pin write failure surfaces")}
        } catch {expect(false,"pin fixture \(error)")}
        if CommandLine.arguments.contains("--force-failure") {expect(false,"runner controlled failure")}
        print("RESULT executed=\(count) failed=\(failures)")
        exit(failures == 0 && count > 0 ? 0:1)
    }
}
