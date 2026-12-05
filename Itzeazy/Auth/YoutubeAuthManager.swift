import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

enum YoutubeAuthResult {
    case token(String)
    /// No saved Google permission (or it was removed): the user has to sign in.
    case needsSignIn
    case failed
}

/// Gets Google access tokens for the YouTube like / dislike calls.
///
/// Signing in uses Apple's secure sign-in sheet (`ASWebAuthenticationSession`) with PKCE straight
/// against Google — no third-party SDK. After the first approval a refresh token is kept in the
/// Keychain, so later taps get a fresh access token silently. The rating itself is never stored on
/// the phone or on the Itzeazy backend; only this permission is. Mirrors Android's `YoutubeAuthManager.kt`.
@MainActor
final class YoutubeAuthManager: NSObject {

    static let shared = YoutubeAuthManager()

    private let refreshTokenAccount = "com.itzeazy.youtube.refresh_token"
    private let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    private let tokenEndpoint = "https://oauth2.googleapis.com/token"

    private var cachedAccessToken: String?
    private var cachedExpiry: Date?
    private var activeSession: ASWebAuthenticationSession?

    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }()

    private override init() { super.init() }

    /// True once the user has approved Google and the permission is still saved.
    var isConnected: Bool { loadRefreshToken() != nil }

    // MARK: - Silent token

    /// A valid access token without showing anything, or `.needsSignIn` when the user must approve first.
    func silentToken() async -> YoutubeAuthResult {
        if let token = cachedAccessToken, let expiry = cachedExpiry, expiry > Date().addingTimeInterval(60) {
            return .token(token)
        }
        guard YoutubeAuthConfig.isConfigured, let refresh = loadRefreshToken() else { return .needsSignIn }
        do {
            let response = try await requestToken(form: [
                "grant_type": "refresh_token",
                "refresh_token": refresh,
                "client_id": YoutubeAuthConfig.clientId
            ])
            remember(response)
            return .token(response.accessToken)
        } catch TokenError.rejected {
            // Permission was removed in the user's Google account — they'll be asked again on the next tap.
            signOutLocally()
            return .needsSignIn
        } catch {
            return .failed
        }
    }

    /// Forget the cached access token (e.g. after a 401) so the next `silentToken()` fetches a new one.
    func invalidateAccessToken() {
        cachedAccessToken = nil
        cachedExpiry = nil
    }

    func signOutLocally() {
        invalidateAccessToken()
        deleteRefreshToken()
    }

    // MARK: - Interactive sign-in

    /// Shows Google's sign-in + permission sheet. Returns an access token, or nil if the user closed
    /// it or anything went wrong (closing the sheet is not an error).
    func signIn() async -> String? {
        guard YoutubeAuthConfig.isConfigured else { return nil }

        let verifier = Self.makeCodeVerifier()
        let state = Self.makeCodeVerifier()
        var components = URLComponents(string: authEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: YoutubeAuthConfig.clientId),
            URLQueryItem(name: "redirect_uri", value: YoutubeAuthConfig.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: YoutubeAuthConfig.scope),
            URLQueryItem(name: "code_challenge", value: Self.codeChallenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            // Asks Google for a long-lived refresh token so later taps don't need the sheet again.
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent")
        ]
        guard let authURL = components.url else { return nil }

        let callback: URL? = await withCheckedContinuation { continuation in
            let webSession = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: YoutubeAuthConfig.redirectScheme
            ) { url, _ in
                continuation.resume(returning: url)
            }
            webSession.presentationContextProvider = self
            webSession.prefersEphemeralWebBrowserSession = false
            activeSession = webSession
            if !webSession.start() {
                continuation.resume(returning: nil)
            }
        }
        activeSession = nil

        guard let callback,
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems,
              items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value
        else { return nil }

        do {
            let response = try await requestToken(form: [
                "grant_type": "authorization_code",
                "code": code,
                "client_id": YoutubeAuthConfig.clientId,
                "redirect_uri": YoutubeAuthConfig.redirectURI,
                "code_verifier": verifier
            ])
            if let refresh = response.refreshToken { saveRefreshToken(refresh) }
            remember(response)
            return response.accessToken
        } catch {
            return nil
        }
    }

    // MARK: - Token endpoint

    private struct TokenResponse {
        let accessToken: String
        let expiresIn: TimeInterval
        let refreshToken: String?
    }

    private enum TokenError: Error {
        /// Google refused the refresh token (revoked, expired or from another client).
        case rejected
        case other
    }

    private func requestToken(form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: tokenEndpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formEncoded(form).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]

        guard status == 200, let access = json?["access_token"] as? String else {
            if status == 400, let error = json?["error"] as? String, error == "invalid_grant" {
                throw TokenError.rejected
            }
            throw TokenError.other
        }
        let expiresIn = (json?["expires_in"] as? Double) ?? 3600
        return TokenResponse(accessToken: access, expiresIn: expiresIn, refreshToken: json?["refresh_token"] as? String)
    }

    private func remember(_ response: TokenResponse) {
        cachedAccessToken = response.accessToken
        cachedExpiry = Date().addingTimeInterval(response.expiresIn)
    }

    // MARK: - PKCE helpers

    private static func makeCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func codeChallenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncoded(_ form: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return form
            .map { key, value in
                let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(k)=\(v)"
            }
            .joined(separator: "&")
    }

    // MARK: - Keychain (refresh token only)

    private func saveRefreshToken(_ token: String) {
        deleteRefreshToken()
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: refreshTokenAccount,
            kSecValueData: Data(token.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    private func loadRefreshToken() -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: refreshTokenAccount,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteRefreshToken() {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrAccount: refreshTokenAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}

extension YoutubeAuthManager: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}
