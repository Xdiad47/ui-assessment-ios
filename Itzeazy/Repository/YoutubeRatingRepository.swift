import Foundation

enum VideoRating {
    case none, like, dislike

    /// Value YouTube's `videos.rate` expects ("none" clears the rating).
    var apiValue: String {
        switch self {
        case .none: return "none"
        case .like: return "like"
        case .dislike: return "dislike"
        }
    }

    init(apiValue: String?) {
        switch apiValue {
        case "like": self = .like
        case "dislike": self = .dislike
        default: self = .none
        }
    }
}

enum RatingError: Error {
    case unauthorized, quotaOrForbidden, notFound, network, other
}

/// The two YouTube Data API calls behind the like / dislike buttons, made straight from the phone
/// with the user's own Google token. Nothing about a rating goes through the Itzeazy backend.
/// Uses its own session with no logging, so the token never reaches a log. Mirrors Android's
/// `YoutubeRatingRepository.kt`.
final class YoutubeRatingRepository {

    private let baseURL = "https://www.googleapis.com/youtube/v3/"

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    /// The signed-in user's current rating of the video.
    func getRating(accessToken: String, videoId: String) async throws -> VideoRating {
        struct Response: Decodable {
            struct Item: Decodable { let rating: String? }
            let items: [Item]?
        }
        let data = try await send(path: "videos/getRating", query: ["id": videoId], method: "GET", token: accessToken)
        let response = try? JSONDecoder().decode(Response.self, from: data)
        return VideoRating(apiValue: response?.items?.first?.rating)
    }

    /// Public like count of the video; nil when YouTube doesn't return one (owner hid it).
    func getLikeCount(accessToken: String, videoId: String) async throws -> Int64? {
        struct Response: Decodable {
            struct Item: Decodable {
                struct Statistics: Decodable { let likeCount: String? }
                let statistics: Statistics?
            }
            let items: [Item]?
        }
        let data = try await send(path: "videos", query: ["part": "statistics", "id": videoId], method: "GET", token: accessToken)
        let response = try? JSONDecoder().decode(Response.self, from: data)
        return response?.items?.first?.statistics?.likeCount.flatMap { Int64($0) }
    }

    func setRating(accessToken: String, videoId: String, rating: VideoRating) async throws {
        _ = try await send(path: "videos/rate", query: ["id": videoId, "rating": rating.apiValue], method: "POST", token: accessToken)
    }

    private func send(path: String, query: [String: String], method: String, token: String) async throws -> Data {
        var components = URLComponents(string: baseURL + path)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw RatingError.other }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method == "POST" { request.httpBody = Data() }

        do {
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else { throw error(forStatus: status) }
            return data
        } catch let error as RatingError {
            throw error
        } catch is URLError {
            throw RatingError.network
        } catch {
            throw RatingError.other
        }
    }

    private func error(forStatus status: Int) -> RatingError {
        switch status {
        case 401: return .unauthorized
        case 403: return .quotaOrForbidden // includes quotaExceeded
        case 404: return .notFound
        default: return .other
        }
    }
}
