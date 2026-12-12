import AppKit

extension NSScreen {
    struct NotchMetrics {
        let frameInScreen: CGRect
        let hasPhysicalNotch: Bool
    }

    var notchMetrics: NotchMetrics {
        if #available(macOS 12.0, *),
           let left = auxiliaryTopLeftArea,
           let right = auxiliaryTopRightArea {
            let notchWidth = right.minX - left.maxX
            let notchHeight = left.height
            if notchWidth > 0, notchHeight > 0 {
                let rect = CGRect(
                    x: left.maxX,
                    y: left.origin.y,
                    width: notchWidth,
                    height: notchHeight
                )
                return NotchMetrics(frameInScreen: rect, hasPhysicalNotch: true)
            }
        }

        let width: CGFloat = 190
        let height: CGFloat = 32
        let rect = CGRect(
            x: frame.midX - width / 2,
            y: frame.maxY - height,
            width: width,
            height: height
        )
        return NotchMetrics(frameInScreen: rect, hasPhysicalNotch: false)
    }
}
