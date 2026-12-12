import Foundation
import CoreGraphics

struct DisplayDwell {
    private var target: UInt32?
    private var start: TimeInterval = 0
    private var last: TimeInterval = 0

    // Cursor coordinates include the very top pixel. A shared horizontal
    // boundary belongs to the screen below, never to both displays.
    static func onScreen(_ point: CGPoint, in frame: CGRect) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y > frame.minY && point.y <= frame.maxY
    }

    static func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        onScreen(point, in:frame) && abs(point.x - frame.midX) <= 150 && frame.maxY - point.y <= 12
    }

    mutating func sample(_ id: UInt32?, now: TimeInterval) -> UInt32? {
        guard let id else { target = nil; return nil }
        defer { last = now }
        if id != target || now < last || now - last > 0.35 {
            target = id
            start = now
        }
        guard now - start >= 1.2 else { return nil }
        target = nil
        return id
    }
}

struct PanelDrag {
    let start: CGPoint
    var dragging = false
    static func moved(from: CGPoint, to: CGPoint) -> Bool {
        hypot(to.x - from.x, to.y - from.y) >= 6
    }
}

struct DisplayPin {
    private let url: URL
    init(directory: URL) { url = directory.appendingPathComponent("display-pin.txt") }

    func load() -> UUID? {
        guard let value = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return UUID(uuidString: value)
    }

    func save(_ uuid: UUID?) throws {
        try Data((uuid?.uuidString ?? "auto").utf8).write(to: url, options: .atomic)
    }
}
