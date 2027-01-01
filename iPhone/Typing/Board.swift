import CoreGraphics

/// Where each key of the keyboard lies, and which one a finger means.
public struct Board: Equatable, Sendable {
    public enum Page: Sendable { case letters, numbers, signs, emoji }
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

    /// How high a row is. All of this was measured on the keyboard of iOS, so that the fingers find every key where they are used to it.
    /// Under a keyboard that is not its own iOS leaves more room, so the last row has none of its own below the keys.
    public static let row = 54.0, height = 4 * row - 10

    /// `extra` are keys beside the space bar, such as "@" where an address is written.
    public init(page: Page, shift: Shift, size: CGSize, showsGlobe: Bool, extra: [String] = []) {
        let rows: [String] = switch page {
        case .letters: ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
        case .numbers: ["1234567890", "-/:;()$&@\"", ".,?!'"]
        case .signs: ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
        // The emoji scroll by themselves above the last row.
        case .emoji: []
        }
        func keys(_ row: String) -> [Key] { row.map { .text(shift != .off && page == .letters ? $0.uppercased() : String($0)) } }
        // Every key is some of these wide, and ten of them are a row.
        let side = 4.67, unit = (size.width - 7) / 10
        var places: [Place] = []
        /// Puts keys side by side. Each has a width, and the first and the last one reach to the edge.
        func add(_ row: Int, _ keys: [(Key, width: Double)], from start: Double = 0) {
            var x = side + start * unit
            for (i, (key, width)) in keys.enumerated() {
                let cell = CGRect(x: x, y: Double(row) * Self.row, width: width * unit, height: Self.row)
                let isLast = i == keys.count - 1, left = i == 0 ? 0 : cell.minX, right = isLast ? size.width : cell.maxX
                // Shift and delete keep some distance to the letters between them.
                let apart = row == 2 && (i == 0 || isLast) ? 0.2 * unit : 0
                places.append(Place(key: key, frame: CGRect(x: cell.minX + 2 + (isLast ? apart : 0), y: cell.minY + 1, width: cell.width - 6 - apart, height: 43),
                                    reach: CGRect(x: left, y: cell.minY, width: right - left, height: Self.row)))
                x += width * unit
            }
        }
        if page != .emoji {
            for row in 0...1 {
                let keys = keys(rows[row])
                add(row, keys.map { ($0, 1) }, from: (10 - Double(keys.count)) / 2)
            }
            let middle = keys(rows[2])
            let first: Key = switch page { case .letters, .emoji: .shift; case .numbers: .page(.signs); case .signs: .page(.numbers) }
            add(2, [(first, 1.5)] + middle.map { ($0, 7 / Double(middle.count)) } + [(.delete, 1.5)])
        }
        let beside = extra.map { (Key.text($0), width: 1.25) }, back = (Key.page(page == .letters ? .numbers : .letters), width: 1.25)
        add(3, page == .emoji ? [back, (.space, width: 6.25), (.delete, width: 2.5)]
            : [back, (showsGlobe ? .globe : .page(.emoji), width: 1.25), (.space, width: 5 - 1.25 * Double(beside.count))] + beside + [(.enter, width: 2.5)])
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
