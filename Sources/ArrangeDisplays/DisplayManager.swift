import AppKit
import CoreGraphics

/// A single connected display, described in the global "points" coordinate
/// space that macOS uses for display arrangement (origin top-left, y grows
/// downward; the main display sits at (0,0)).
struct DisplayInfo: Identifiable, Equatable {
    let id: CGDirectDisplayID
    /// Bounds in global display points (matches `CGDisplayBounds`). Used for
    /// layout — the arrangement coordinate space is in points.
    var bounds: CGRect
    /// Native pixel resolution of the current mode (e.g. 3840×2160 for a 4K
    /// panel running a "looks like 1920×1080" scaled mode).
    var pixelSize: CGSize
    var isMain: Bool
    var name: String

    static func == (lhs: DisplayInfo, rhs: DisplayInfo) -> Bool {
        lhs.id == rhs.id && lhs.bounds == rhs.bounds && lhs.isMain == rhs.isMain
    }
}

enum DisplayManager {

    /// All currently active displays.
    static func current() -> [DisplayInfo] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &ids, &count) == .success else { return [] }

        let main = CGMainDisplayID()
        return ids.map { id in
            DisplayInfo(
                id: id,
                bounds: CGDisplayBounds(id),
                pixelSize: pixelSize(for: id),
                isMain: id == main,
                name: name(for: id)
            )
        }
        // Stable order so tiles don't jump around between refreshes.
        .sorted { $0.id < $1.id }
    }

    /// Native pixel resolution of the display's current mode. Falls back to the
    /// point size if the mode is unavailable.
    static func pixelSize(for id: CGDirectDisplayID) -> CGSize {
        if let mode = CGDisplayCopyDisplayMode(id) {
            return CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
        }
        let b = CGDisplayBounds(id)
        return b.size
    }

    /// Human-readable name, via the matching `NSScreen` when possible.
    static func name(for id: CGDirectDisplayID) -> String {
        for screen in NSScreen.screens {
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            if let num = screen.deviceDescription[key] as? NSNumber,
               num.uint32Value == id {
                return screen.localizedName
            }
        }
        return CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display \(id)"
    }

    /// Apply a new arrangement. `layout` gives each display's desired origin in
    /// points relative to `mainID`, which is placed at (0,0). Returns true on
    /// success.
    @discardableResult
    static func apply(layout: [(id: CGDirectDisplayID, origin: CGPoint)],
                      mainID: CGDirectDisplayID) -> Bool {
        // Translate everything so the main display lands exactly on (0,0).
        guard let mainOrigin = layout.first(where: { $0.id == mainID })?.origin else { return false }
        let dx = mainOrigin.x
        let dy = mainOrigin.y

        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }

        for item in layout {
            let x = Int32((item.origin.x - dx).rounded())
            let y = Int32((item.origin.y - dy).rounded())
            let result = CGConfigureDisplayOrigin(config, item.id, x, y)
            if result != .success {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }

        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }
}
