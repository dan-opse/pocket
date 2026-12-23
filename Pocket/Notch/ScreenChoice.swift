import AppKit

/// A display the user can put the notch on.
struct ScreenChoice: Identifiable, Equatable {
    /// Stays the same when the display is unplugged and plugged back in, unlike the number macOS gives it.
    let id: String
    let name: String

    static func connected() -> [ScreenChoice] {
        // Left to right, so the numbers below follow how the displays are arranged.
        let screens = NSScreen.screens.sorted { ($0.frame.minX, $0.frame.minY) < ($1.frame.minX, $1.frame.minY) }
        return numbered(screens.compactMap { screen in
            screen.permanentID.map { ScreenChoice(id: $0, name: screen.localizedName) }
        })
    }

    /// Adds a number to names that appear more than once, such as two of the same monitor.
    static func numbered(_ choices: [ScreenChoice]) -> [ScreenChoice] {
        let sameName = Dictionary(grouping: choices, by: \.name)
        return choices.map { choice in
            guard let group = sameName[choice.name], group.count > 1, let index = group.firstIndex(of: choice) else { return choice }
            return ScreenChoice(id: choice.id, name: "\(choice.name) (\(index + 1))")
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
