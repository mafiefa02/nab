import CoreGraphics
import Testing
@testable import Nab

struct GridLayoutTests {
    private let width: CGFloat = 700

    /// The frames of each row, told apart by their top edge.
    private func rows(_ ratios: [CGFloat]) -> [[CGRect]] {
        let frames = Rows.frames(for: ratios, width: width)
        #expect(frames.count == ratios.count)
        return Dictionary(grouping: frames, by: \.minY).sorted { $0.key < $1.key }.map(\.value)
    }

    private func mixed(_ count: Int) -> [CGFloat] {
        (0..<count).map { [1.6, 0.8, 1.8, 60, 0.19, 1, 2][$0 % 7] }
    }

    @Test func everyRowButTheLastFillsTheWidthAndNothingOverlaps() {
        let rows = rows(mixed(200))
        for row in rows {
            for (left, right) in zip(row, row.dropFirst()) { #expect(right.minX - left.maxX >= Rows.gap - 1) }
            #expect(row.allSatisfy { $0.minX >= 0 && $0.maxX <= width && $0.width > 0 })
        }
        for row in rows.dropLast() { #expect(row.last?.maxX == width) }
        for (above, below) in zip(rows, rows.dropFirst()) { #expect(below[0].minY == above[0].maxY + Rows.gap) }
    }

    @Test func rowsStayNearTheNormalHeight() {
        for row in rows(mixed(200)) { #expect((0.6...1.6).contains(row[0].height / Rows.height)) }
    }

    @Test func aFewPicturesAreNotBlownUp() {
        #expect(rows([1.6]) == [[CGRect(x: 0, y: 0, width: (1.6 * Rows.height).rounded(), height: Rows.height)]])
        #expect(Rows.frames(for: [], width: width).isEmpty)
    }

    @Test func aPictureIsShownWholeAndNeverEnlarged() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        #expect(CGRect(fitting: CGSize(width: 60, height: 30), in: bounds, scale: 2) == CGRect(x: 85, y: 42.5, width: 30, height: 15))
        #expect(CGRect(fitting: CGSize(width: 4000, height: 1000), in: bounds, scale: 2) == CGRect(x: 0, y: 25, width: 200, height: 50))
        #expect(CGRect(fitting: CGSize(width: 9000, height: 9), in: bounds, scale: 2).height == 1)
    }

    @Test func rightAndLeftVisitEveryPicture() {
        let frames = Rows.frames(for: mixed(50), width: width)
        var index = 0
        for expected in 1..<50 {
            index = Rows.index(from: index, going: .right, in: frames)
            #expect(index == expected)
        }
        #expect(Rows.index(from: 49, going: .right, in: frames) == 49)
        #expect(Rows.index(from: 49, going: .left, in: frames) == 48)
        #expect(Rows.index(from: 0, going: .left, in: frames) == 0)
    }

    @Test func upAndDownGoToTheNearestPictureInTheNextRow() {
        // Two above three, then one.
        let frames = [(0, 0, 50), (60, 0, 50), (0, 20, 30), (40, 20, 30), (80, 20, 30), (0, 40, 20)]
            .map { CGRect(x: $0.0, y: $0.1, width: $0.2, height: 10) }
        #expect(Rows.index(from: 1, going: .down, in: frames) == 4)
        #expect(Rows.index(from: 4, going: .up, in: frames) == 1)
        #expect(Rows.index(from: 2, going: .up, in: frames) == 0)
        #expect(Rows.index(from: 4, going: .down, in: frames) == 5)
        #expect(Rows.index(from: 5, going: .down, in: frames) == 5)
        #expect(Rows.index(from: 0, going: .up, in: frames) == 0)
    }
}
