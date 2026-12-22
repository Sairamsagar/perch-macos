import SwiftUI

private struct ActivityClockKey: EnvironmentKey {
    static let defaultValue: TrayPlayback? = nil
}

extension EnvironmentValues {
    var activityClock: TrayPlayback? {
        get { self[ActivityClockKey.self] }
        set { self[ActivityClockKey.self] = newValue }
    }
}

/// Format a plain string so SwiftUI does not schedule a timer for each row.
struct ActivityAge: View {
    @Environment(\.activityClock) private var clock
    let date: Date

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    var body: some View {
        Text(Self.label(for:date,relativeTo:clock?.ageReference ?? .now))
            .help(date.formatted(date:.abbreviated,time:.shortened))
    }

    static func label(for date: Date, relativeTo reference: Date) -> String {
        if abs(reference.timeIntervalSince(date)) < 60 {
            return String(localized:"Just now")
        }
        return relative.localizedString(for:date,relativeTo:reference)
    }
}
