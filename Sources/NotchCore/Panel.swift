import Foundation
import CoreGraphics

enum PanelState: String, CaseIterable, Codable { case compact, preview, expanded }
enum PanelEvent: CaseIterable { case hoverEntered, hoverLeft, click, toggle, dismiss }
struct PanelMachine {
    private(set) var state: PanelState = .compact
    mutating func send(_ event: PanelEvent) {
        switch event {
        case .hoverEntered: if state == .compact { state = .preview }
        case .hoverLeft: if state == .preview { state = .compact }
        case .click: state = .expanded
        case .toggle: state = state == .expanded ? .compact : .expanded
        case .dismiss: state = .compact
        }
    }
}
struct CompactSummary {
    let progress: DayProgress
    let pending: Int
    var completed: Bool { progress.complete }
    var title: String { completed ? "今日完成" : "待处理" }
    var number: Int { completed ? progress.done : pending }
    var urgency: Priority? { progress.urgency }
    var fraction: CGFloat { progress.total > 0 ? CGFloat(progress.done) / CGFloat(progress.total) : 0 }
}

struct PanelGeometry {
    static func frame(state: PanelState, screen: CGRect, notch: CGRect, previewCount: Int = 2) -> CGRect {
        guard screen.width > 0, screen.height > 0 else { return .zero }
        let size: CGSize
        switch state {
        case .compact: size = CGSize(width: notch.width == 0 ? 128 : max(305, notch.width + 120), height: 32)
        case .preview:
            let desired = 260 + CGFloat(max(0,previewCount - 2)) * 38
            size = CGSize(width:380,height:min(desired,max(260,screen.height-90)))
        case .expanded: size = CGSize(width: 640, height: 560)
        }
        let width = min(size.width, screen.width), height = min(size.height, screen.height)
        let center = notch.width == 0 ? screen.midX : notch.midX
        let x = min(max(center - width / 2, screen.minX), screen.maxX - width)
        return CGRect(x: x, y: screen.maxY - height, width: width, height: height)
    }
}
