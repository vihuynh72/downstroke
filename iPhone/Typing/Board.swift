import CoreGraphics

/// Where each key of the keyboard lies, and which one a finger means.
public struct Board: Equatable, Sendable {
    public enum Page: Sendable { case letters, numbers, signs }
    public enum Shift: Sendable { case off, once, locked }

    public enum Key: Hashable, Sendable {
        case text(String), shift, delete, page(Page), globe, space, enter
    }

    public struct Place: Equatable, Sendable {
        public let key: Key
        /// What is drawn, and the larger part around it that belongs to it, so that no tap goes between two keys.
        public let frame: CGRect, reach: CGRect
    }

    public let places: [Place]

    /// `extra` are keys beside the space bar, such as "@" where an address is written.
    public init(page: Page, shift: Shift, size: CGSize, showsGlobe: Bool, extra: [String] = []) {
        let rows: [String] = switch page {
        case .letters: ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        case .numbers: ["1234567890", "-/:;()$&@\"", ".,?!'"]
        case .signs: ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
        }
        func keys(_ row: String) -> [Key] { row.map { .text(shift != .off && page == .letters ? $0.uppercased() : String($0)) } }
        let side = 3.0, unit = (size.width - 2 * side) / 10, high = size.height / 4
        var places: [Place] = []
        /// Puts keys side by side. Each has a width, and the first and the last one reach to the edge.
        func add(_ row: Int, _ keys: [(Key, width: Double)], from start: Double) {
            var x = start
            for (i, (key, width)) in keys.enumerated() {
                let cell = CGRect(x: x, y: Double(row) * high, width: width, height: high)
                let left = i == 0 ? 0 : cell.minX, right = i == keys.count - 1 ? size.width : cell.maxX
                places.append(Place(key: key, frame: cell.insetBy(dx: 3, dy: 5), reach: CGRect(x: left, y: cell.minY, width: right - left, height: high)))
                x += width
            }
        }
        for row in 0...1 {
            let keys = keys(rows[row])
            add(row, keys.map { ($0, unit) }, from: side + (10 - Double(keys.count)) * unit / 2)
        }
        let middle = keys(rows[2]), wide = 1.4 * unit, each = (10 * unit - 2 * wide) / Double(middle.count)
        let first: Key = switch page { case .letters: .shift; case .numbers: .page(.signs); case .signs: .page(.numbers) }
        add(2, [(first, wide)] + middle.map { ($0, each) } + [(.delete, wide)], from: side)
        let beside = extra.map { (Key.text($0), width: unit) }, globe = showsGlobe ? [(Key.globe, width: 1.2 * unit)] : []
        let space = 10 * unit - 1.4 * unit - 2 * unit - Double(beside.count) * unit - (showsGlobe ? 1.2 * unit : 0)
        add(3, [(.page(page == .letters ? .numbers : .letters), 1.4 * unit)] + globe + [(.space, space)] + beside + [(.enter, 2 * unit)], from: side)
        self.places = places
    }

    /// The key under a finger. Just outside of the keys it is the nearest one.
    public func place(at point: CGPoint) -> Place? {
        places.first { $0.reach.contains(point) } ?? places.min { Self.distance($0.reach, point) < Self.distance($1.reach, point) }
    }

    private static func distance(_ frame: CGRect, _ point: CGPoint) -> Double {
        hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY))
    }
}
