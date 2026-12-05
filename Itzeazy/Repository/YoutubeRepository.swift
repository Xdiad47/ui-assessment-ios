import Foundation

final class YoutubeRepository {
    private let baseURL = AppEnvironment.current.baseURL + "youtube/playlist/videos"

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    func getPlaylistVideos(playlistId: String) async throws -> YoutubePlaylistResponse {
        var components = URLComponents(string: baseURL)!
        components.queryItems = [URLQueryItem(name: "playlistId", value: playlistId)]
        guard let url = components.url else { throw URLError(.badURL) }
        return try await cachedDecode(url, as: YoutubePlaylistResponse.self)
    }

    private let searchURL = AppEnvironment.current.baseURL + "youtube/search/videos"

    /// Backs the Home Video Tutorials category tiles — a live search scoped to whichever
    /// category was tapped, distinct from the fixed curated playlists above.
    func searchVideos(query: String, maxResults: Int = 30) async throws -> VideoSearchResponse {
        var components = URLComponents(string: searchURL)!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "maxResults", value: String(maxResults))
        ]
        guard let url = components.url else { throw URLError(.badURL) }
        return try await cachedDecode(url, as: VideoSearchResponse.self)
    }

    /// Answers are saved on the phone for 24 hours — see YoutubeResponseCache. A search costs about
    /// 100 YouTube quota units and a playlist call about 1, so this keeps usage low.
    private func cachedDecode<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let data = try await YoutubeResponseCache.shared.data(for: url, session: session) { data in
            _ = try decoder.decode(T.self, from: data)
        }
        return try decoder.decode(T.self, from: data)
    }
}
