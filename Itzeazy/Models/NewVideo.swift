import Foundation

/// A video counts as "new" for this many days after it was uploaded to YouTube.
/// One value for every screen — mirrors Android's `NEW_VIDEO_DAYS` in `util/NewVideo.kt`.
let newVideoDays = 7

private let isoDateParser: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
}()

/// True when `isoDate` (e.g. "2026-04-01T12:05:52Z") is within the last `newVideoDays` days.
/// This must be the video's upload date, not the date it was added to a playlist.
/// Missing or unreadable dates simply mean "not new".
func isRecentUpload(_ isoDate: String?) -> Bool {
    guard let isoDate, !isoDate.isEmpty, let uploadedAt = isoDateParser.date(from: isoDate) else { return false }
    let age = Date().timeIntervalSince(uploadedAt)
    return age >= 0 && age <= TimeInterval(newVideoDays) * 24 * 60 * 60
}

extension Array {
    /// Newest upload first. ISO dates sort correctly as text; a missing date goes last, and equal
    /// dates keep YouTube's own order (Swift's `sorted` is not stable, so the original index breaks ties).
    func sortedNewestFirst(by date: (Element) -> String?) -> [Element] {
        enumerated()
            .sorted { lhs, rhs in
                let l = date(lhs.element) ?? ""
                let r = date(rhs.element) ?? ""
                return l != r ? l > r : lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
