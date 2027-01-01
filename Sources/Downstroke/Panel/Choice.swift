import AppKit
import Observation

/// Which row of a list counts. The keys choose it, or the pointer.
struct Choice<ID: Equatable> {
    private(set) var id: ID?
    /// Another number whenever a key has chosen, because then the row has to come into view.
    private(set) var steps = 0
    /// Whether the person goes through the rows. While they type words, Space is a space.
    private(set) var isAmongRows = true
    private var pointer = NSEvent.mouseLocation

    mutating func take(_ id: ID?) { (self.id, steps) = (id, steps + 1) }

    /// Something else is looked for.
    mutating func search(_ words: String) { (id, isAmongRows) = (nil, words.isEmpty) }

    mutating func move(_ step: Int, through ids: [ID]) {
        isAmongRows = true
        guard !ids.isEmpty else { return }
        let now = ids.firstIndex { $0 == id } ?? 0
        take(ids[min(max(now + step, 0), ids.count - 1)])
    }

    /// The row is deleted. On to its neighbour, so that the same key deletes the next one.
    mutating func leave(_ id: ID, of ids: [ID]) {
        let i = ids.firstIndex { $0 == id } ?? 0
        take(i + 1 < ids.count ? ids[i + 1] : i > 0 ? ids[i - 1] : nil)
    }

    /// Only a pointer that moves chooses. Rows also run through under one that rests.
    mutating func point(at id: ID, from place: NSPoint = NSEvent.mouseLocation) {
        if place != pointer { self.id = id }
        pointer = place
    }
}

/// What was deleted last. For some seconds its row says so and it can come back. Then it is gone for good, or with the next one.
@MainActor @Observable
final class Bin<ID: Equatable> {
    private(set) var id: ID?
    @ObservationIgnored var onEmpty: (ID) -> Void = { _ in }
    @ObservationIgnored private var waiting: Task<Void, Error>?

    func take(_ id: ID) {
        empty()
        self.id = id
        waiting = Task {
            try await Task.sleep(for: .seconds(6))
            empty()
        }
    }

    func giveBack() -> ID? {
        waiting?.cancel()
        defer { id = nil }
        return id
    }

    func empty() { giveBack().map(onEmpty) }
}
