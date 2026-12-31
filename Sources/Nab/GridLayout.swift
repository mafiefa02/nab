import AppKit

/// Rows that fill the width, in which every picture keeps its own shape.
nonisolated enum Rows {
    static let gap: CGFloat = 8
    static let height: CGFloat = 112
    /// The shape of a tile. A picture that is longer than this is shown whole inside it.
    private static let shapes: ClosedRange<CGFloat> = 0.55...3.2

    /// Frames from the top left, for pictures given as width divided by height.
    static func frames(for ratios: [CGFloat], width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = [], row: [CGFloat] = [], y: CGFloat = 0

        func close(filling: Bool) {
            // The last row keeps the normal height, or a few pictures would tower over the rest.
            let height = filling ? fitted(row) : min(fitted(row), Self.height)
            var x: CGFloat = 0
            for ratio in row {
                let end = x + ratio * height
                frames.append(CGRect(x: x.rounded(), y: y, width: end.rounded() - x.rounded(), height: height.rounded()))
                x = end + gap
            }
            y += height.rounded() + gap
            row = []
        }

        func fitted(_ row: [CGFloat]) -> CGFloat { (width - gap * CGFloat(row.count - 1)) / row.reduce(0, +) }

        for ratio in ratios {
            let next = row + [min(max(ratio, shapes.lowerBound), shapes.upperBound)]
            // Break before or after this picture, whichever comes closer to the normal height.
            if !row.isEmpty, fitted(next) < height, fitted(row) - height < height - fitted(next) { close(filling: true) }
            row.append(next[next.count - 1])
            if fitted(row) <= height { close(filling: true) }
        }
        if !row.isEmpty { close(filling: false) }
        return frames
    }
}

nonisolated extension Rows {
    enum Direction { case left, right, up, down }

    /// Left and right go through every picture in order. Up and down go to the nearest one in the next row.
    static func index(from index: Int, going direction: Direction, in frames: [CGRect]) -> Int {
        let current = frames[index]
        let row: Range<Int>
        switch direction {
        case .left: return max(0, index - 1)
        case .right: return min(frames.count - 1, index + 1)
        case .up:
            guard let last = frames[..<index].lastIndex(where: { $0.minY < current.minY }) else { return index }
            row = (frames[...last].firstIndex { $0.minY == frames[last].minY } ?? last)..<last + 1
        case .down:
            guard let first = frames[index...].firstIndex(where: { $0.minY > current.minY }) else { return index }
            row = first..<(frames[first...].firstIndex { $0.minY > frames[first].minY } ?? frames.count)
        }
        return row.min { abs(frames[$0].midX - current.midX) < abs(frames[$1].midX - current.midX) } ?? index
    }
}

/// `Rows` for each day, under a heading that stays in view.
final class GridLayout: NSCollectionViewLayout {
    static let margin: CGFloat = 18
    /// The heading is a little shorter than its space, so it does not cover the ring of a selected picture.
    static let heading: CGFloat = 34
    private static let ring: CGFloat = 5

    /// The width divided by the height of each picture, by day.
    var days: [[CGFloat]] = [] {
        didSet { invalidateLayout() }
    }

    var frames: [CGRect] {
        prepare()
        return items.flatMap { $0.map(\.frame) }
    }

    private var width: CGFloat = 0
    private var items: [[NSCollectionViewLayoutAttributes]] = []
    private var sections: [CGRect] = []
    private var isStale = true

    override func prepare() {
        guard let collectionView, isStale || width != collectionView.bounds.width else { return }
        isStale = false
        width = collectionView.bounds.width
        items = []
        sections = []
        var top: CGFloat = 0
        for (section, ratios) in days.enumerated() {
            let frames = Rows.frames(for: ratios, width: max(1, width - 2 * Self.margin))
            items.append(frames.enumerated().map { index, frame in
                let attributes = NSCollectionViewLayoutAttributes(forItemWith: IndexPath(item: index, section: section))
                attributes.frame = frame.offsetBy(dx: Self.margin, dy: top + Self.heading)
                return attributes
            })
            let bottom = top + Self.heading + (frames.last?.maxY ?? 0) + Rows.gap
            sections.append(CGRect(x: 0, y: top, width: width, height: bottom - top))
            top = bottom
        }
    }

    override func invalidateLayout(with context: NSCollectionViewLayoutInvalidationContext) {
        if context.invalidateEverything || context.invalidateDataSourceCounts { isStale = true }
        super.invalidateLayout(with: context)
    }

    override func invalidateLayout() {
        isStale = true
        super.invalidateLayout()
    }

    override var collectionViewContentSize: NSSize {
        NSSize(width: width, height: (sections.last?.maxY ?? 0) + Self.margin - Rows.gap)
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        sections.indices.filter { sections[$0].intersects(rect) }.flatMap { section in
            items[section].filter { $0.frame.intersects(rect) } + [heading(of: section)]
        }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard items.indices.contains(indexPath.section), items[indexPath.section].indices.contains(indexPath.item) else { return nil }
        return items[indexPath.section][indexPath.item]
    }

    override func layoutAttributesForSupplementaryView(
        ofKind kind: NSCollectionView.SupplementaryElementKind, at indexPath: IndexPath
    ) -> NSCollectionViewLayoutAttributes? {
        sections.indices.contains(indexPath.section) ? heading(of: indexPath.section) : nil
    }

    // The headings move while scrolling. The rows do not, so `prepare` keeps them.
    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool { true }

    private func heading(of section: Int) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(
            forSupplementaryViewOfKind: NSCollectionView.elementKindSectionHeader, with: IndexPath(item: 0, section: section)
        )
        let frame = sections[section], top = collectionView?.enclosingScrollView?.contentView.bounds.minY ?? 0
        attributes.frame = CGRect(
            x: 0, y: min(max(frame.minY, top), frame.maxY - Self.heading), width: width, height: Self.heading - Self.ring
        )
        attributes.zIndex = 1
        return attributes
    }
}
