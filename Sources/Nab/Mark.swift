import CoreGraphics

/// Something added to the picture. Positions are points from the picture's bottom-left corner.
nonisolated enum Mark: Equatable {
    case text(String, topLeft: CGPoint, MarkStyle)
    case arrow(from: CGPoint, to: CGPoint, MarkStyle)
    case box(CGRect, MarkStyle)
    case blur(CGRect)
}

nonisolated struct MarkStyle: Equatable {
    var colour: Colour
    var outlined = false
}

nonisolated enum Tool: String, CaseIterable {
    case text, arrow, box, blur
}

nonisolated enum Colour: String, CaseIterable {
    case red, yellow, white, black

    var next: Colour {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }

    var cgColor: CGColor {
        switch self {
        case .red: CGColor(srgbRed: 1, green: 0.27, blue: 0.23, alpha: 1)
        case .yellow: CGColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1)
        case .white: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        case .black: CGColor(srgbRed: 0.11, green: 0.11, blue: 0.12, alpha: 1)
        }
    }

    /// A thin edge in the opposite tone, drawn when the outline is on.
    var edge: CGColor {
        switch self {
        case .red, .black: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9)
        case .yellow, .white: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.7)
        }
    }
}

nonisolated struct History {
    private(set) var marks: [Mark] = []
    private var undone: [[Mark]] = []
    private var done: [[Mark]] = []

    mutating func commit(_ new: [Mark]) {
        guard new != marks else { return }
        done.append(marks)
        undone = []
        marks = new
    }

    mutating func undo() {
        guard let previous = done.popLast() else { return }
        undone.append(marks)
        marks = previous
    }

    mutating func redo() {
        guard let next = undone.popLast() else { return }
        done.append(marks)
        marks = next
    }
}
