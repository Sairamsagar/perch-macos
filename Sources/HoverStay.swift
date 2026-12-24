import AppKit

/// A panel that opened because the pointer rested on the strip. It closes again once the pointer
/// has been away for a moment, until the user starts working in it.
struct HoverStay {
    static let grace = 0.6, step = 0.15
    private let draft: String
    private let image: URL?
    private let requests: Set<UUID>
    private var left: Date?

    init(_ store: Store) {
        draft = store.draft;image = store.attachment;requests = Set(store.requests.map(\.id))
    }
    /// Pinned, written in, or showing something that needs an answer. Then it stays like any open panel.
    func taken(_ store: Store) -> Bool {
        store.pinned || store.trustAsk != nil || store.draft != draft || store.attachment != image || store.requests.contains { !requests.contains($0.id) }
    }
    /// True once the pointer stayed outside for the whole grace period. `held` means a menu, a file picker or a pressed button.
    mutating func leaves(inside: Bool,held: Bool,now: Date = .now) -> Bool {
        guard !inside,!held else {left = nil;return false}
        guard let left else {self.left = now;return false}
        return now.timeIntervalSince(left) >= Self.grace
    }
    /// A little room around the panel, and all of the screen edge above it.
    static func contains(_ frame: CGRect,_ point: CGPoint) -> Bool {
        let room = frame.insetBy(dx:-8,dy:-8)
        return point.x >= room.minX && point.x <= room.maxX && point.y >= room.minY && point.y <= room.maxY
    }
}
