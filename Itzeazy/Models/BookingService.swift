import Foundation
import OSLog

// MARK: - Booking service
// Creating orders (Dummy Tickets, Attestation) and what those screens need to load.
// It has its own URL session instead of using ItzeazyAPIService, because that logs whole requests
// and these carry passport and contact details. In debug builds this logs each call under
// "API_LOG" with private values hidden; release builds log nothing.

/// A failure with a sentence that can be shown to the user; `field` names the rejected input.
struct BookingError: Error, Equatable {
    let message: String
    var code: Int? = nil
    var field: String? = nil

    /// Only 401 means the login is no longer accepted; a server error must not log anyone out.
    var isSessionExpired: Bool { code == 401 }

    static let generic = "Something went wrong. Please try again."
    static let unreadableAnswer = "The server's answer could not be read. Please try again."
    static let noConnection = "The server did not respond. Please check your internet and try again."
    static let serviceUnavailable = "This service is not available right now. Please try again later."
    static let sessionExpired = BookingError(message: "Your session has expired. Please log in again.", code: 401)

    /// Reads `{ "error": ..., "message": ..., "field": ..., "status_code": ... }`.
    static func fromHTTP(_ code: Int, body: Data?, unavailable: String = serviceUnavailable) -> BookingError {
        if code == 401 { return sessionExpired }
        let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        // A bare code such as "ORDER_STAGE" is not a sentence worth showing.
        func text(_ value: Any?) -> String? {
            guard let string = value as? String,
                  !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  string.range(of: "^[A-Z0-9_]+$", options: .regularExpression) == nil
            else { return nil }
            return string
        }
        let serverText = text(json?["message"]) ?? text(json?["error"])
        let message: String
        if code == 503 {
            message = unavailable
        } else if let serverText {
            message = serverText
        } else if code == 409 {
            message = "This step is not available for this order right now."
        } else if code == 413 {
            message = "The files are too large."
        } else {
            message = generic
        }
        return BookingError(message: message, code: code, field: text(json?["field"]))
    }
}

typealias BookingResult<Value> = Result<Value, BookingError>

struct CreatedOrder: Decodable, Equatable {
    var orderId: String?

    enum CodingKeys: String, CodingKey {
        case orderId = "order_id"
    }
}

struct PlaceSuggestion: Decodable, Equatable {
    var flightValue: String?
    var hotelValue: String?

    enum CodingKeys: String, CodingKey {
        case flightValue = "flight_value"
        case hotelValue = "hotel_value"
    }
}

/// What the booking screens need from the backend; a protocol so tests can fake it.
protocol BookingGateway {
    func dummyPrices() async -> BookingResult<DummyPricesDTO>
    func searchPlaces(_ query: String) async -> BookingResult<[PlaceSuggestion]>
    func createDummyTicket(token: String, key: String, body: Data) async -> BookingResult<CreatedOrder>
    func attestationPrices() async -> BookingResult<AttestationPricesDTO>
    func attestationCatalogue() async -> BookingResult<AttestationCatalogueDTO>
    func createAttestation(token: String, key: String, body: Data) async -> BookingResult<CreatedOrder>
}

/// One part of an upload: a file (with its name) or a plain value.
nonisolated struct UploadPart: Sendable {
    let name: String
    var fileName: String? = nil
    var file: URL? = nil
    var value: String? = nil

    /// The multipart body of the parts, or nil when a file cannot be read.
    static func body(_ parts: [UploadPart], boundary: String) -> Data? {
        func clean(_ text: String) -> String {
            text.replacingOccurrences(of: "\"", with: "_")
                .replacingOccurrences(of: "\r", with: "_")
                .replacingOccurrences(of: "\n", with: "_")
        }
        var body = Data()
        for part in parts {
            var head = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(clean(part.name))\""
            if let fileName = part.fileName {
                head += "; filename=\"\(clean(fileName))\"\r\nContent-Type: application/octet-stream"
            }
            body.append(Data((head + "\r\n\r\n").utf8))
            if let file = part.file {
                guard let content = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
                body.append(content)
            } else {
                body.append(Data((part.value ?? "").utf8))
            }
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }
}

/// What the steps of an existing order need: documents, pickup and delivery address.
protocol OrderStepGateway {
    func savedAddresses(token: String) async -> BookingResult<[UserAddress]>
    func documentSlots(token: String, orderId: String) async -> BookingResult<DocumentSlotsDTO>
    func uploadDocuments(token: String, orderId: String, parts: [UploadPart]) async -> BookingResult<OrderStepResult>
    func pickupOptions(token: String, orderId: String) async -> BookingResult<PickupOptionsDTO>
    func schedulePickup(token: String, orderId: String, request: PickupRequest) async -> BookingResult<OrderStepResult>
    func setDeliveryAddress(token: String, orderId: String, request: DeliveryAddressRequest) async -> BookingResult<OrderStepResult>
}

final class BookingService: BookingGateway, OrderStepGateway {

    static let uploadsUnavailable = "Document upload is not available right now. Please try again later."

    private let baseURL: String
    private let session: URLSession
    private let log: ((String) -> Void)?

    init(baseURL: String, configuration: URLSessionConfiguration? = nil, log: ((String) -> Void)? = BookingService.debugLog) {
        self.baseURL = baseURL
        self.log = log
        let configuration = configuration ?? .ephemeral
        configuration.timeoutIntervalForRequest = 30
        // Long enough for a large document upload on a slow line.
        configuration.timeoutIntervalForResource = 600
        configuration.urlCache = nil
        // A redirect is never followed, so the sign-in token can't be sent anywhere else.
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    static var debugLog: ((String) -> Void)? {
        #if DEBUG
        return { message in
            Logger(subsystem: "com.itzeazy.app", category: "API_LOG").debug("API_LOG \(message, privacy: .public)")
        }
        #else
        return nil
        #endif
    }

    /// The same request always gives the same bytes, so it keeps the same Idempotency-Key.
    static func encode<Body: Encodable>(_ body: Body) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(body)) ?? Data()
    }

    // Prices and choice lists need no login.
    func dummyPrices() async -> BookingResult<DummyPricesDTO> {
        await send("GET", "dummy-tickets/prices")
    }

    func searchPlaces(_ query: String) async -> BookingResult<[PlaceSuggestion]> {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return await send("GET", "places?q=\(encoded)&limit=10")
    }

    func createDummyTicket(token: String, key: String, body: Data) async -> BookingResult<CreatedOrder> {
        await createOrder("dummy-tickets", token: token, key: key, body: body)
    }

    func attestationPrices() async -> BookingResult<AttestationPricesDTO> {
        await send("GET", "attestations/prices")
    }

    func attestationCatalogue() async -> BookingResult<AttestationCatalogueDTO> {
        await send("GET", "attestations/form-options")
    }

    func createAttestation(token: String, key: String, body: Data) async -> BookingResult<CreatedOrder> {
        await createOrder("attestations", token: token, key: key, body: body)
    }

    private func createOrder(_ path: String, token: String, key: String, body: Data) async -> BookingResult<CreatedOrder> {
        let answer: BookingResult<CreatedOrder> = await send(
            "POST", path, token: token, body: body, headers: ["Idempotency-Key": key]
        )
        return answer.flatMap { order in
            (order.orderId ?? "").isEmpty
                ? .failure(BookingError(message: BookingError.unreadableAnswer))
                : .success(order)
        }
    }

    // MARK: - Steps of an existing order

    private static func segment(_ orderId: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_")
        return orderId.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    func savedAddresses(token: String) async -> BookingResult<[UserAddress]> {
        await send("GET", "user/address", token: token)
    }

    func documentSlots(token: String, orderId: String) async -> BookingResult<DocumentSlotsDTO> {
        await send("GET", "orders/\(Self.segment(orderId))/documents", token: token)
    }

    func uploadDocuments(token: String, orderId: String, parts: [UploadPart]) async -> BookingResult<OrderStepResult> {
        let boundary = "itzeazy-\(UUID().uuidString)"
        // Reading up to 60 MB of files is kept off the main thread.
        guard let body = await Task.detached(operation: { UploadPart.body(parts, boundary: boundary) }).value else {
            return .failure(BookingError(message: "A chosen file cannot be read. Please choose it again."))
        }
        return await send(
            "POST", "orders/\(Self.segment(orderId))/documents", token: token, body: body,
            contentType: "multipart/form-data; boundary=\(boundary)",
            timeout: 120, unavailable: Self.uploadsUnavailable
        )
    }

    func pickupOptions(token: String, orderId: String) async -> BookingResult<PickupOptionsDTO> {
        await send("GET", "orders/\(Self.segment(orderId))/pickup-options", token: token)
    }

    func schedulePickup(token: String, orderId: String, request: PickupRequest) async -> BookingResult<OrderStepResult> {
        await send("POST", "orders/\(Self.segment(orderId))/pickup", token: token, body: Self.encode(request))
    }

    func setDeliveryAddress(token: String, orderId: String, request: DeliveryAddressRequest) async -> BookingResult<OrderStepResult> {
        await send("POST", "orders/\(Self.segment(orderId))/delivery-address", token: token, body: Self.encode(request))
    }

    private func send<Value: Decodable>(
        _ method: String, _ path: String, token: String? = nil,
        body: Data? = nil, headers: [String: String] = [:],
        contentType: String = "application/json", timeout: TimeInterval? = nil,
        unavailable: String = BookingError.serviceUnavailable
    ) async -> BookingResult<Value> {
        guard let url = URL(string: baseURL + path) else {
            return .failure(BookingError(message: BookingError.generic))
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "accept")
        request.setValue("ios", forHTTPHeaderField: "X-Platform")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        if let body {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        if let timeout { request.timeoutInterval = timeout }

        // The search words are what the user typed, so only the path is printed.
        let call = "\(method) \(path.prefix { $0 != "?" })"
        log?("--> \(call)")
        // Uploaded files are never printed.
        if let body, contentType == "application/json" { logBody(body) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            log?("<-- \(call) failed: \((error as NSError).code)")
            return .failure(BookingError(message: BookingError.noConnection))
        }
        guard let http = response as? HTTPURLResponse else {
            return .failure(BookingError(message: BookingError.unreadableAnswer))
        }
        log?("<-- \(http.statusCode) \(call)")
        logBody(data)
        guard (200...299).contains(http.statusCode) else {
            return .failure(BookingError.fromHTTP(http.statusCode, body: data, unavailable: unavailable))
        }
        return Self.read(data)
    }

    /// Unwraps `{ "data": ..., "message": ..., "status_code": ... }`.
    static func read<Value: Decodable>(_ data: Data) -> BookingResult<Value> {
        guard let envelope = try? JSONDecoder().decode(APIEnvelope<Value>.self, from: data) else {
            return .failure(BookingError(message: BookingError.unreadableAnswer))
        }
        if let code = envelope.statusCode, code != 0, !(200...299).contains(code) {
            return .failure(BookingError(message: envelope.message ?? BookingError.generic, code: code))
        }
        guard let value = envelope.data else {
            return .failure(BookingError(message: BookingError.unreadableAnswer))
        }
        return .success(value)
    }

    // MARK: - Debug logging

    static let hidden = "[HIDDEN]"

    /// A JSON field whose name contains one of these is never printed.
    private static let privateFieldParts = [
        "token", "password", "otp", "secret", "signature", "authorization",
        "url", "email", "phone", "mobile", "address"
    ]

    /// Personal details whose field names are too short or common to match by part.
    private static let privateFields: Set<String> = [
        "passport", "passport_expiry", "dob", "passengers", "contact", "value", "first", "last",
        "user_name", "flat_house", "area", "landmark", "pin_code", "instructions"
    ]

    /// The JSON with private values hidden, or nil when it isn't JSON that can be checked.
    static func redacted(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let output = try? JSONSerialization.data(
                withJSONObject: hide(json, field: ""),
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
              )
        else { return nil }
        return String(data: output, encoding: .utf8)
    }

    private static func hide(_ value: Any, field: String) -> Any {
        if value is NSNull { return value }
        let name = field.lowercased()
        if privateFields.contains(name) || privateFieldParts.contains(where: { name.contains($0) }) { return hidden }
        if let object = value as? [String: Any] {
            return Dictionary(uniqueKeysWithValues: object.map { ($0.key, hide($0.value, field: $0.key)) })
        }
        if let list = value as? [Any] { return list.map { hide($0, field: field) } }
        // A link can carry a token, whatever its field is called.
        if let text = value as? String, text.contains("://") { return hidden }
        return value
    }

    /// The system log cuts long messages, so a long body is sent in several pieces.
    private func logBody(_ data: Data) {
        guard let log else { return }
        guard let body = Self.redacted(data) else {
            log("(body not shown)")
            return
        }
        var piece = ""
        for line in body.split(separator: "\n") {
            if !piece.isEmpty && piece.count + line.count > 700 {
                log(piece)
                piece = ""
            }
            piece += piece.isEmpty ? String(line) : "\n" + line
        }
        if !piece.isEmpty { log(piece) }
    }
}

/// Keeps one Idempotency-Key per request body, so tapping again after a lost answer cannot create
/// a second order. A changed body, or `clear` after success, gives a new key.
final class IdempotencyKeys {
    private let newKey: () -> String
    private var request: Data?
    private var key: String?

    init(newKey: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        self.newKey = newKey
    }

    func key(for body: Data) -> String {
        if let key, body == request { return key }
        let fresh = newKey()
        request = body
        key = fresh
        return fresh
    }

    func clear() {
        request = nil
        key = nil
    }
}

/// Sends one "create order" request at a time. It only creates the order: payment is started by
/// the user from the order itself.
final class OrderSubmitter {
    private let keys: IdempotencyKeys
    private(set) var isSubmitting = false

    init(keys: IdempotencyKeys = IdempotencyKeys()) {
        self.keys = keys
    }

    /// Nil when a request is already on its way.
    func submit(
        token: String?,
        body: Data,
        send: (_ token: String, _ key: String, _ body: Data) async -> BookingResult<CreatedOrder>
    ) async -> BookingResult<CreatedOrder>? {
        guard !isSubmitting else { return nil }
        guard let token, !token.isEmpty else { return .failure(.sessionExpired) }
        isSubmitting = true
        defer { isSubmitting = false }
        // The same request keeps its key, so retrying after a lost answer cannot order twice.
        let result = await send(token, keys.key(for: body), body)
        if case .success = result { keys.clear() }
        return result
    }
}
