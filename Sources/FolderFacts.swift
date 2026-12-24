import SwiftUI

/// What a session row says about its folder.
struct FolderFact: Equatable, Sendable {
    var missing = false
    /// The branch or short commit it is on now, which may differ from when the chat ran.
    var branch: String?
    var worktree = false
}

/// Reads folders away from the main thread and remembers the answers for a short time, so scrolling reads nothing twice.
enum FolderFacts {
    static let life = 20.0
    static let most = 400
    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept = [String:(fact: FolderFact,time: Date)]()
    nonisolated(unsafe) private static var reading = [String:Task<FolderFact,Never>]()

    static func load(_ folder: String) -> FolderFact {
        #if !QUINDEO_PREVIEW
        guard !FolderMoves.gone(folder) else {return FolderFact(missing:true)}
        #endif
        guard let branch = CheckoutLabel.read(folder) else {return FolderFact()}
        return FolderFact(branch:branch,worktree:CheckoutLabel.isWorktree(folder))
    }
    /// The last answer, however old. A row shows it until the next one arrives.
    static func known(_ folder: String) -> FolderFact? { lock.withLock { kept[folder]?.fact } }
    static func fresh(_ folder: String,at now: Date = .now) -> FolderFact? {
        lock.withLock { kept[folder].flatMap { abs(now.timeIntervalSince($0.time)) < life ? $0.fact:nil } }
    }
    static func keep(_ fact: FolderFact,_ folder: String,at now: Date = .now) {
        lock.withLock {
            if kept.count >= most && kept[folder] == nil {kept.removeAll()}
            kept[folder] = (fact,now)
            reading[folder] = nil
        }
    }
    static func forget() {lock.withLock {kept.removeAll()}}
    /// Rows that ask for the same folder at once share one read.
    private static func begin(_ folder: String) -> Task<FolderFact,Never> {
        lock.withLock {
            if let task = reading[folder] {return task}
            let task = Task.detached(priority:.utility) {
                let fact = load(folder)
                keep(fact,folder)
                return fact
            }
            reading[folder] = task
            return task
        }
    }
    static func read(_ folder: String) async -> FolderFact? {
        // Folders on other computers have no answer here.
        guard folder.hasPrefix("/") else {return nil}
        if let fact = fresh(folder) {return fact}
        return await begin(folder).value
    }
}

private struct FolderReading: ViewModifier {
    @Environment(\.activityClock) private var clock
    struct Key: Equatable {let folder: String;let time: Date?;let shown: Bool}
    let folder: String
    let time: Date?
    @Binding var fact: FolderFact?
    func body(content: Content) -> some View {
        content.task(id:Key(folder:folder,time:time,shown:clock != nil)) {
            let found = await FolderFacts.read(folder)
            if !Task.isCancelled,found != fact {fact = found}
        }
    }
}

extension View {
    /// Looks again when the page opens and after `time` changes.
    func reading(_ folder: String,after time: Date? = nil,into fact: Binding<FolderFact?>) -> some View { modifier(FolderReading(folder:folder,time:time,fact:fact)) }
}

struct BranchLabel: View {
    let fact: FolderFact?
    var body: some View {
        if let fact,let branch = fact.branch {
            HStack(spacing:3) {
                Image(systemName:fact.worktree ? "square.on.square":"arrow.triangle.branch").font(.system(size:8.5))
                Text(verbatim:branch.shortened(30)).truncationMode(.middle)
            }.foregroundStyle(muted).help((fact.worktree ? "Separate Git worktree, now on ":"Now on ")+branch)
                .accessibilityElement(children:.ignore).accessibilityLabel((fact.worktree ? "Worktree on branch ":"Branch ")+branch)
        }
    }
}
