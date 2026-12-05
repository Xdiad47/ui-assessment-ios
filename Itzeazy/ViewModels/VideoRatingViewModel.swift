import Foundation
import Combine

/// Like / dislike for the video in the player. The rating is saved only on YouTube, under the
/// user's own Google account; nothing about it is stored in the app or on the Itzeazy backend.
/// Mirrors Android's `VideoRatingViewModel.kt`.
@MainActor
final class VideoRatingViewModel: ObservableObject {

    @Published private(set) var rating: VideoRating = .none
    /// Public like count from YouTube, plus this user's own change. Nil until the user has connected
    /// Google (the app holds no YouTube key, so it can only read the count with a token).
    @Published private(set) var likeCount: Int64?
    @Published private(set) var isBusy = false
    @Published private(set) var toastMessage: String?

    private let auth = YoutubeAuthManager.shared
    private let repository = YoutubeRatingRepository()
    private var videoId: String?

    /// Call when a video opens: resets the state and, if already connected, reads the user's rating + count.
    func loadVideo(_ videoId: String) async {
        self.videoId = videoId
        rating = .none
        likeCount = nil
        isBusy = false
        guard auth.isConnected else { return }
        if case .token(let token) = await auth.silentToken() {
            await refresh(token: token, videoId: videoId)
        }
    }

    func likeTapped() { Task { await ratingTapped(.like) } }

    func dislikeTapped() { Task { await ratingTapped(.dislike) } }

    // Tapping the button that is already active clears the rating.
    private func ratingTapped(_ tapped: VideoRating) async {
        guard let videoId, !isBusy else { return }
        guard YoutubeAuthConfig.isConfigured else {
            showToast("YouTube sign-in isn't set up yet.")
            return
        }
        let target: VideoRating = rating == tapped ? .none : tapped
        isBusy = true

        switch await auth.silentToken() {
        case .token(let token):
            await submit(token: token, videoId: videoId, target: target)
        case .needsSignIn:
            // Google's sign-in sheet appears only now, on the user's first tap.
            guard let token = await auth.signIn() else {
                isBusy = false // closed without approving: nothing saved, no error
                return
            }
            await submit(token: token, videoId: videoId, target: target)
            await refreshCount(token: token, videoId: videoId)
        case .failed:
            isBusy = false
            showToast("Couldn't connect to YouTube. Please try again.")
        }
    }

    private func submit(token: String, videoId: String, target: VideoRating) async {
        let before = (rating: rating, likeCount: likeCount)
        // Show the tap at once; undone below if YouTube doesn't accept it.
        isBusy = true
        likeCount = adjusted(likeCount, from: rating, to: target)
        rating = target

        var failure = await attempt(token: token, videoId: videoId, target: target)
        if failure == .unauthorized {
            // Token expired between asking for it and using it — ask for a fresh one and try once more.
            auth.invalidateAccessToken()
            if case .token(let fresh) = await auth.silentToken() {
                failure = await attempt(token: fresh, videoId: videoId, target: target)
            }
        }

        guard let failure else {
            isBusy = false
            return
        }
        rating = before.rating
        likeCount = before.likeCount
        isBusy = false
        if failure == .unauthorized { auth.signOutLocally() }
        showToast(message(for: failure))
    }

    private func attempt(token: String, videoId: String, target: VideoRating) async -> RatingError? {
        do {
            try await repository.setRating(accessToken: token, videoId: videoId, rating: target)
            return nil
        } catch let error as RatingError {
            return error
        } catch {
            return .other
        }
    }

    private func refresh(token: String, videoId: String) async {
        async let loadedRating = try? repository.getRating(accessToken: token, videoId: videoId)
        async let loadedCount = fetchCount(token: token, videoId: videoId)
        let (newRating, newCount) = await (loadedRating, loadedCount)
        guard self.videoId == videoId else { return }
        if let newRating { rating = newRating }
        if let newCount { likeCount = newCount }
    }

    private func refreshCount(token: String, videoId: String) async {
        guard let count = await fetchCount(token: token, videoId: videoId), self.videoId == videoId else { return }
        // Keep this user's own change on top of YouTube's number, which can lag by a few minutes.
        likeCount = adjusted(count, from: .none, to: rating)
    }

    private func fetchCount(token: String, videoId: String) async -> Int64? {
        try? await repository.getLikeCount(accessToken: token, videoId: videoId)
    }

    private func message(for error: RatingError) -> String {
        switch error {
        case .unauthorized: return "Please connect your YouTube account again."
        case .quotaOrForbidden: return "Rating is unavailable right now. Please try later."
        case .network: return "Check your internet connection."
        case .notFound: return "This video can't be rated."
        case .other: return "Couldn't save your rating. Please try again."
        }
    }

    // Moves the displayed like count by the effect of changing this user's rating.
    private func adjusted(_ count: Int64?, from: VideoRating, to: VideoRating) -> Int64? {
        guard let count else { return nil }
        let delta: Int64 = (to == .like ? 1 : 0) - (from == .like ? 1 : 0)
        return max(count + delta, 0)
    }

    private func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toastMessage == message { toastMessage = nil }
        }
    }
}
