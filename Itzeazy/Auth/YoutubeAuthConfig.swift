import Foundation

/// Google sign-in settings for the YouTube like / dislike buttons.
/// Mirrors the Android setup: one scope, "Manage your YouTube account".
enum YoutubeAuthConfig {

    /// PASTE the iOS OAuth client ID here (Google Cloud Console → APIs & Services → Credentials →
    /// OAuth client ID → type iOS, bundle ID com.itzeazy.itzeazyapp). It is not a secret.
    /// Looks like "491171783301-xxxxxxxx.apps.googleusercontent.com".
    /// While this is empty, tapping like / dislike only shows a "not set up yet" message.
    static let clientId = "491171783301-dptra90eenf150n3snlvkf7asjt8rf3k.apps.googleusercontent.com"

    static let scope = "https://www.googleapis.com/auth/youtube"

    static var isConfigured: Bool { !clientId.isEmpty }

    /// Google's iOS clients redirect to the client ID written backwards:
    /// "com.googleusercontent.apps.<first part of the client ID>".
    static var redirectScheme: String {
        "com.googleusercontent.apps." + clientId.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
    }

    static var redirectURI: String { redirectScheme + ":/oauth2redirect" }
}
