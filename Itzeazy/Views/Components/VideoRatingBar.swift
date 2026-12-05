import SwiftUI

/// Like / dislike pill shown over the video player, stacked vertically. The like count appears once
/// the user has connected Google; there is never a dislike number (YouTube hides it from everyone
/// but the owner). Mirrors Android's `VideoRatingBar.kt`.
struct VideoRatingBar: View {
    let rating: VideoRating
    let likeCount: Int64?
    let isBusy: Bool
    let onLike: () -> Void
    let onDislike: () -> Void

    private let selectedTint = Color(red: 0.929, green: 0.129, blue: 0.141) // 0xED2124

    var body: some View {
        VStack(spacing: 0) {
            ratingButton(
                icon: rating == .like ? "hand.thumbsup.fill" : "hand.thumbsup",
                description: "Like",
                selected: rating == .like,
                label: likeCount.map(formatLikeCount),
                action: onLike
            )
            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 24, height: 1)
            ratingButton(
                icon: rating == .dislike ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                description: "Dislike",
                selected: rating == .dislike,
                label: nil,
                action: onDislike
            )
        }
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func ratingButton(
        icon: String,
        description: String,
        selected: Bool,
        label: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .foregroundColor(selected ? selectedTint : .white)
                if let label {
                    Text(label)
                        .font(Font.custom("PlusJakartaSans-SemiBold", size: 13))
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? 0.6 : 1)
        .accessibilityLabel(description)
    }
}

// 999 -> "999", 1,234 -> "1.2K", 1,500,000 -> "1.5M"
func formatLikeCount(_ count: Int64) -> String {
    func compact(_ value: Double, _ suffix: String) -> String {
        var text = String(format: "%.1f", value)
        if text.hasSuffix(".0") { text.removeLast(2) }
        return text + suffix
    }
    switch count {
    case ..<1_000: return String(count)
    case ..<1_000_000: return compact(Double(count) / 1_000, "K")
    default: return compact(Double(count) / 1_000_000, "M")
    }
}

#Preview {
    VStack(alignment: .trailing, spacing: 12) {
        VideoRatingBar(rating: .none, likeCount: nil, isBusy: false, onLike: {}, onDislike: {})
        VideoRatingBar(rating: .none, likeCount: 128, isBusy: false, onLike: {}, onDislike: {})
        VideoRatingBar(rating: .like, likeCount: 129, isBusy: false, onLike: {}, onDislike: {})
        VideoRatingBar(rating: .dislike, likeCount: 1_234, isBusy: false, onLike: {}, onDislike: {})
        VideoRatingBar(rating: .like, likeCount: 1_500_000, isBusy: true, onLike: {}, onDislike: {})
    }
    .padding()
    .frame(maxWidth: .infinity, alignment: .trailing)
    .background(Color.black)
}
