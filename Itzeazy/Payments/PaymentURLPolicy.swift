import Foundation

/// The web-address rules of the payment checkout. Plain Foundation, so every rule is tested
/// (PaymentTests/run.sh). The same rules as the Android app's PaymentUrlPolicy.
enum PaymentURLPolicy {

    /// Domains the *first* checkout page may be on (the domain itself or a subdomain). From the
    /// Swagger example (api.pluralpay.in), Pine Labs' documentation (pluraluat.v2.pinepg.in,
    /// plural.v2.pinepg.in, pluralonline.com) and the page Itzeazy's website checkout opens
    /// (checkout.pinelabsonline.com). Add here if Pine Labs gives this merchant another one.
    /// Later pages are not limited to these: banks use their own domains for authentication.
    static let checkoutDomains = ["pluralpay.in", "pinepg.in", "pluralonline.com", "pinelabsonline.com"]

    /// The return address must be on Itzeazy's own domain.
    private static let returnDomain = "itzeazy.in"

    /// Links with these schemes open a payment app on the phone. Nothing else is handed outside.
    static let paymentAppSchemes: Set<String> = [
        "upi", "tez", "gpay", "phonepe", "paytmmp", "paytm", "bhim", "credpay"
    ]

    private static let hostCharacters = Set("abcdefghijklmnopqrstuvwxyz0123456789.-")

    /// An https address with a plain host name and no "user@" part (used to disguise hosts).
    private static func secureComponents(_ address: String?) -> URLComponents? {
        guard let text = address?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              let parts = URLComponents(string: text, encodingInvalidCharacters: false),
              parts.scheme?.lowercased() == "https",
              parts.user == nil, parts.password == nil,
              let host = parts.encodedHost?.lowercased(), !host.isEmpty,
              host.allSatisfy({ hostCharacters.contains($0) })
        else { return nil }
        return parts
    }

    private static func host(_ host: String, isOn domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    /// True when `address` may be loaded as the start of a checkout.
    static func isAllowedCheckoutURL(_ address: String?) -> Bool {
        guard let parts = secureComponents(address), let name = parts.encodedHost?.lowercased() else { return false }
        return (parts.port ?? 443) == 443 && checkoutDomains.contains { host(name, isOn: $0) }
    }

    /// True when the backend's `return_url_prefix` is one we are prepared to watch for.
    static func isAllowedReturnPrefix(_ prefix: String?) -> Bool {
        guard let parts = secureComponents(prefix), let name = parts.encodedHost?.lowercased() else { return false }
        return host(name, isOn: returnDomain) && !parts.percentEncodedPath.isEmpty && parts.percentEncodedPath != "/"
    }

    /// True when `address` is the checkout coming back to Itzeazy: same scheme, host and port as
    /// `prefix`, and the same path or something below it. A plain "starts with" would also accept
    /// "…/payments/return.attacker.com" or "…/payments/returned".
    static func isReturnURL(_ address: String?, prefix: String?) -> Bool {
        guard let target = secureComponents(address), let expected = secureComponents(prefix),
              target.encodedHost?.lowercased() == expected.encodedHost?.lowercased(),
              (target.port ?? 443) == (expected.port ?? 443)
        else { return false }

        let targetPath = resolved(target.percentEncodedPath)
        var expectedPath = expected.percentEncodedPath
        while expectedPath.hasSuffix("/") { expectedPath.removeLast() }
        if expectedPath.isEmpty { return false }
        return targetPath == expectedPath || targetPath.hasPrefix(expectedPath + "/")
    }

    /// The path with its "." and ".." parts applied.
    private static func resolved(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: false).dropFirst() {
            switch part.lowercased() {
            case ".", "%2e": continue
            case "..", ".%2e", "%2e.", "%2e%2e": if !parts.isEmpty { parts.removeLast() }
            default: parts.append(part)
            }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// What to do when the checkout page navigates somewhere.
    enum Navigation: Equatable {
        /// An https page (gateway or bank): let the web view load it.
        case load
        /// A UPI / payment-app link: open it outside the app.
        case openPaymentApp
        /// Everything else, including plain http, file:, javascript: and custom schemes.
        case block
    }

    /// `isMainFrame` is false for a frame inside the page, which may also use data: and blob:.
    static func navigation(for address: String?, isMainFrame: Bool = true) -> Navigation {
        guard let address, let colon = address.firstIndex(of: ":") else { return .block }
        // Read only the scheme: UPI links often contain characters a URL parser rejects.
        let scheme = address[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        switch scheme {
        case "https":
            var authority = address[address.index(after: colon)...]
            guard authority.hasPrefix("//") else { return .block }
            authority = authority.dropFirst(2).prefix { $0 != "/" && $0 != "?" && $0 != "#" && $0 != "\\" }
            return authority.isEmpty || authority.contains("@") ? .block : .load
        case "about":
            // The blank pages web views use between and inside frames.
            return address == "about:blank" || !isMainFrame ? .load : .block
        case "data", "blob":
            return isMainFrame ? .block : .load
        default:
            return paymentAppSchemes.contains(scheme) ? .openPaymentApp : .block
        }
    }
}
