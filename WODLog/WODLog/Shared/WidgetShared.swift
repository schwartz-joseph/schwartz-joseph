import Foundation

// Shared by the iPhone app and the widget (compiled into both targets).
// The app records which days have a logged workout; the widget uses it to
// move on to tomorrow's WOD once today's is done.
enum WidgetShared {
    static let appGroup = "group.com.schwartzjoseph.wodlog"
    private static let loggedDaysKey = "loggedDays"

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func loggedDays() -> Set<String> {
        Set(defaults?.stringArray(forKey: loggedDaysKey) ?? [])
    }

    /// Returns true if the stored value changed.
    @discardableResult
    static func setLoggedDays(_ days: Set<String>) -> Bool {
        guard let defaults, days != loggedDays() else { return false }
        defaults.set(days.sorted(), forKey: loggedDaysKey)
        return true
    }

    static func isLogged(_ date: Date) -> Bool {
        loggedDays().contains(dayKey(date))
    }
}
