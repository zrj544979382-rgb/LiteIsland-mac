import SwiftUI
import AppKit

/// The panel owns the mouse sequence. SwiftUI supplies live frames, including while scrolling.
@MainActor final class TaskReorder: ObservableObject {
    struct Indicator: Equatable {
        let id: UUID
        let after: Bool
        let forbidden: Bool
    }
    @Published private(set) var line: Indicator?
    @Published private(set) var source: UUID?
    private var request: TaskMove?
    private var start = CGPoint.zero
    private var pointer = CGPoint.zero
    private var ticker: Timer?
    private weak var panel: PanelModel?
    var scroll: ((CGFloat)->Void)?
    var offset: CGFloat = 0
    var limit: CGFloat = 0
    var active: Bool { request != nil }

    func cancel() {
        ticker?.invalidate()
        ticker=nil
        request=nil
        if source != nil { source=nil }
        if line != nil { line=nil }
    }

    func handle(_ event: NSEvent, panel: PanelModel, workspace: WorkspaceModel, height: CGFloat) -> Bool {
        let point=CGPoint(x:event.locationInWindow.x,y:height-event.locationInWindow.y)
        let frames=panel.controlFrames
        if event.type == .leftMouseDown {
            cancel()
            guard workspace.canReorder, frames["sort-viewport"]?.contains(point)==true,
                  let handle=frames.first(where: { $0.key.hasPrefix("reorder-") && $0.value.contains(point) }),
                  let id=UUID(uuidString:String(handle.key.dropFirst("reorder-".count))),
                  let drag=workspace.data.startMove(id,now:workspace.now(),zone:workspace.timeZone)
            else { return false }
            self.panel=panel
            request=drag
            start=point
            return true
        }
        guard let drag=request else { return false }
        pointer=point
        if event.type == .leftMouseDragged {
            if source == nil && hypot(start.x-point.x,start.y-point.y) >= 4 {
                source=drag.source
                let timer=Timer(timeInterval:1.0/30,repeats:true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.tick() }
                }
                ticker=timer
                RunLoop.main.add(timer,forMode:.common)
            }
            if source != nil { updateLine() }
        } else if event.type == .leftMouseUp {
            defer { cancel() }
            guard source != nil else { return true }
            updateLine()
            // A drop outside the list resolves to self, still detecting a stale gesture.
            workspace.finishMove(drag,to:line?.id ?? drag.source,after:line?.after ?? false)
        }
        return true
    }

    private func tick() {
        guard let view=panel?.controlFrames["sort-viewport"],view.contains(pointer) else { return }
        let step: CGFloat = pointer.y < view.minY+24 ? -10 : (pointer.y > view.maxY-24 ? 10 : 0)
        let target=min(limit,max(0,offset+step))
        if step != 0 && abs(target-offset)>0.5 { scroll?(target) }
        updateLine()
    }

    private func updateLine() {
        var next: Indicator?
        defer { if next != line { line=next } }
        guard let frames=panel?.controlFrames,let drag=request,
              frames["sort-viewport"]?.contains(pointer)==true,
              let row=frames.first(where: { $0.key.hasPrefix("sort-row-") && $0.value.contains(pointer) }),
              let id=UUID(uuidString:String(row.key.dropFirst("sort-row-".count))),
              id != drag.source else { return }
        next=Indicator(id:id,after:pointer.y>=row.value.midY,forbidden:!drag.visible.contains(id))
    }
}

struct TaskGrip: View {
    var visible: Bool
    var body: some View {
        HStack(spacing:3) {
            ForEach(0..<2,id:\.self) { _ in
                VStack(spacing:3) {
                    ForEach(0..<3,id:\.self) { _ in Circle().frame(width:3,height:3) }
                }
            }
        }
        .foregroundStyle(.secondary)
        .frame(width:22,height:30)
        .opacity(visible ? 1 : 0)
        .help("拖动调整同级顺序")
        .accessibilityLabel("拖动调整同级顺序")
    }
}
