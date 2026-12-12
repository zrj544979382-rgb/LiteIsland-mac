// Adapted from NotchIsland, MIT, Aditya Kasal 2026. See ThirdParty/NotchIsland.
import AppKit

extension NSScreen {
    var stableDisplayID: UInt32 {(deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0}
    var displayUUID: UUID? {
        guard stableDisplayID != 0,
              let uuid = CGDisplayCreateUUIDFromDisplayID(stableDisplayID)?.takeRetainedValue() else { return nil }
        return UUID(uuidString: CFUUIDCreateString(nil,uuid) as String)
    }
    struct NotchMetrics { let frameInScreen: CGRect; let hasPhysicalNotch: Bool }
    var notchMetrics: NotchMetrics {
        if let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea {
            let width = right.minX - left.maxX
            if width > 0, left.height > 0 {
                return NotchMetrics(frameInScreen: CGRect(x:left.maxX,y:left.minY,width:width,height:left.height),hasPhysicalNotch:true)
            }
        }
        return NotchMetrics(frameInScreen:CGRect.zero,hasPhysicalNotch:false)
    }
}
