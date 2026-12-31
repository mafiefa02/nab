import AppKit

/// Where a display is and how sharp it is. If either changes, a frozen picture no longer fits it.
nonisolated struct DisplayShape: Equatable {
    let frame: CGRect
    let scale: CGFloat

    @MainActor static var current: [DisplayShape] {
        NSScreen.screens.map { DisplayShape(frame: $0.frame, scale: $0.backingScaleFactor) }
    }
}

nonisolated extension [DisplayShape] {
    /// Whether all of these are still there. A new display does not matter.
    func stillStands(in current: [DisplayShape]) -> Bool { allSatisfy(current.contains) }
}
