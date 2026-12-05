import Foundation

struct RecentUpload {
    let videoId: String
    let title: String
    let publishedAt: String
}

/// Which Video Tutorials category a channel upload belongs to, judged by words in its title.
/// Keys are the same `query` strings the Home tiles pass on tap. Short words are matched as whole
/// words so "RC" doesn't match "Source" and "PAN" doesn't match "Japan". Mirrors Android's `CategoryKeywords`.
enum CategoryKeywords {
    private static let keywords: [String: [String]] = [
        "RTO": ["rto", "rc", "challan", "noc", "vehicle", "ownership"],
        "Passport": ["passport"],
        "Visa": ["visa"],
        "Driving License": ["driving licen[cs]e", "dl", "learner"],
        "Birth Certificate": ["birth certificate"],
        "Marriage Registration": ["marriage"],
        "Aadhaar Card": ["aadhaar", "aadhar"],
        "PAN Card": ["pan"]
    ]

    static var queries: [String] { Array(keywords.keys) }

    static func matches(query: String, title: String) -> Bool {
        (keywords[query] ?? []).contains { word in
            title.range(of: "\\b\(word)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}

/// The Itzeazy channel's "Uploads" playlist (channel ID with UC -> UU): every upload, newest first.
/// One call to the existing playlist API (about 1 YouTube quota unit, then saved for 24 hours).
final class RecentUploadsRepository {
    private static let channelUploadsPlaylistId = "UUmKdYuwzmkdKywDeiogphNA"

    private let repository = YoutubeRepository()

    /// Channel uploads from the last `newVideoDays` days, newest first; nil if nothing could be loaded.
    func recentUploads() async -> [RecentUpload]? {
        guard let response = try? await repository.getPlaylistVideos(playlistId: Self.channelUploadsPlaylistId) else {
            return nil
        }
        return response.items
            .filter { isRecentUpload($0.contentDetails.videoPublishedAt) }
            .map { RecentUpload(videoId: $0.contentDetails.videoId, title: $0.snippet.title, publishedAt: $0.contentDetails.videoPublishedAt ?? "") }
            .sortedNewestFirst(by: { $0.publishedAt })
    }
}
