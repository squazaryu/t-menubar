import AppKit
import CoreGraphics
import MenuBarCore

@MainActor
enum ConnectedDisplaySetup {
    static func current() -> DisplaySetup? {
        let screens = NSScreen.screens
        let ids = screens.compactMap { screen -> UUID? in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                  let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return nil }
            let bytes = CFUUIDGetUUIDBytes(uuid)
            return UUID(uuid: (
                bytes.byte0, bytes.byte1, bytes.byte2, bytes.byte3,
                bytes.byte4, bytes.byte5, bytes.byte6, bytes.byte7,
                bytes.byte8, bytes.byte9, bytes.byte10, bytes.byte11,
                bytes.byte12, bytes.byte13, bytes.byte14, bytes.byte15
            ))
        }
        // An incomplete enumeration during hot-plug is not a different configuration.
        guard ids.count == screens.count else { return nil }
        return DisplaySetup(displayIDs: ids)
    }
}
