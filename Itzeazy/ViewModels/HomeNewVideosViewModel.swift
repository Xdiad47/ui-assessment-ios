import Foundation
import Combine

/// Works out which Video Tutorials tiles on Home should wear a NEW tag: a tile is "new" when the
/// channel uploaded a matching video within the last `newVideoDays` days. The uploads list is saved on
/// the phone for 24 hours (see YoutubeResponseCache), so this rarely calls the backend. If nothing can
/// be loaded the tiles just show no tag. Mirrors Android's `HomeNewVideosViewModel.kt`.
@MainActor
final class HomeNewVideosViewModel: ObservableObject {

    private static let maxAttempts = 3
    private static let retryDelaySeconds: UInt64 = 2

    // Last result, kept for the life of the app process so the tags don't flash away if Home is rebuilt.
    private static var lastKnownNewTiles: Set<String> = []

    @Published private(set) var newTileQueries: Set<String> = HomeNewVideosViewModel.lastKnownNewTiles

    private let recentUploads = RecentUploadsRepository()

    init() {
        Task { await load() }
    }

    private func load() async {
        for attempt in 1...Self.maxAttempts {
            if let uploads = await recentUploads.recentUploads() {
                let fresh = Set(CategoryKeywords.queries.filter { query in
                    uploads.contains { CategoryKeywords.matches(query: query, title: $0.title) }
                })
                Self.lastKnownNewTiles = fresh
                newTileQueries = fresh
                return
            }
            // The backend sometimes answers the first call after launch with an error (YouTube 403),
            // so a failure is retried quietly instead of leaving the tiles untagged.
            print("[NewVideoTags] Uploads call failed (attempt \(attempt)/\(Self.maxAttempts))")
            if attempt < Self.maxAttempts {
                try? await Task.sleep(nanoseconds: Self.retryDelaySeconds * UInt64(attempt) * 1_000_000_000)
            }
        }
    }
}
