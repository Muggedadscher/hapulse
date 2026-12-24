import Foundation

/// What the queue's window may change: the titles after the one that plays, as far as the player does not hold them yet.
public struct MusicQueueEdit: Equatable, Sendable {
    /// the place in the queue, counted from 0, of the list's first title
    public let start: Int
    /// `HomeSession.musicFirstEditable`; nil: nothing can be changed
    public let firstEditable: Int?

    public init(start: Int, firstEditable: Int?) {
        self.start = start
        self.firstEditable = firstEditable
    }

    /// The list's first title that can be changed.
    private var first: Int? { firstEditable.map { max(0, $0 - start) } }

    public func allows(_ index: Int, _ item: MusicAssistant.QueueItem) -> Bool {
        guard let first else { return false }
        return index >= first && item.queueItemId != nil
    }

    /// Moves the title at `from` in front of the one at `to` (as SwiftUI's `onMove` counts), never before a held one.
    /// Gives how far it went; nil: it stays where it is.
    public func move(_ titles: inout [MusicAssistant.QueueItem], from: Int, to: Int) -> (item: String, by: Int)? {
        guard let first, titles.indices.contains(from), allows(from, titles[from]), let item = titles[from].queueItemId else { return nil }
        let target = min(max(to > from ? to - 1 : to, first), titles.count - 1)
        guard target != from else { return nil }
        titles.insert(titles.remove(at: from), at: target)
        return (item, target - from)
    }

    /// Takes the title out of the list; nil: it cannot be removed.
    public func remove(_ titles: inout [MusicAssistant.QueueItem], at index: Int) -> String? {
        guard titles.indices.contains(index), allows(index, titles[index]), let item = titles[index].queueItemId else { return nil }
        titles.remove(at: index)
        return item
    }
}
