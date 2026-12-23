import AppKit

/// A display the user can put the notch on.
struct ScreenChoice: Identifiable, Equatable {
    /// Stays the same when the display is unplugged and plugged back in, unlike the number macOS gives it.
    let id: String
    let name: String

    static func connected() -> [ScreenChoice] {
        NSScreen.screens.compactMap { screen in
            screen.permanentID.map { ScreenChoice(id: $0, name: screen.localizedName) }
        }
    }
}

extension NSScreen {
    var permanentID: String? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = deviceDescription[key] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
