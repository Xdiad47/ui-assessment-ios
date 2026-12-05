import Foundation
import OSLog

/// Why a payment call did not give an answer. None of these means "the payment failed".
enum PaymentError: Error, Equatable {
    case unauthorized
    case badRequest(String?)
    case notFound(String?)
    case notDue(String?)
    case stageChanged(String?)
    case keyReused(String?)
    case gateway(String?)
    case unavailable(String?)
    case server(Int, String?)
    /// No answer reached the phone: the request may or may not have reached the server.
    case network
    /// An answer arrived but could not be understood.
    case invalidResponse

    /// The backend's own explanation, when it sent one.
    var serverMessage: String? {
        switch self {
        case .badRequest(let text), .notFound(let text), .notDue(let text), .stageChanged(let text),
             .keyReused(let text), .gateway(let text), .unavailable(let text), .server(_, let text):
            return text
        case .unauthorized, .network, .invalidResponse:
            return nil
        }
    }
}

typealias PaymentResult<Value> = Result<Value, PaymentError>

/// What the payment flow needs from the backend; a protocol so tests can fake it.
protocol PaymentsGateway {
    func start(
        token: String, orderId: String, stage: PaymentStage?, idempotencyKey: String, additionalPaymentId: Int?
    ) async -> PaymentResult<Payment>
    func attempts(token: String, orderId: String) async -> PaymentResult<[Payment]>
    func verify(token: String, paymentId: String) async -> PaymentResult<Payment>
    func status(token: String, paymentId: String) async -> PaymentResult<Payment>
}

/// The payment APIs, exactly as Swagger describes them. The app never talks to Pine Labs' own APIs
/// and never sends an amount: the server decides it.
///
/// It has its own URL session instead of using ItzeazyAPIService, because that logs whole responses
/// and payment responses carry the checkout address and its token. In debug builds this logs each
/// call under "API_LOG" with private values hidden; release builds log nothing.
final class PaymentsService: PaymentsGateway {

    private let baseURL: String
    private let session: URLSession
    private let log: ((String) -> Void)?

    init(baseURL: String, configuration: URLSessionConfiguration? = nil, log: ((String) -> Void)? = PaymentsService.debugLog) {
        self.baseURL = baseURL
        self.log = log
        let configuration = configuration ?? .ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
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

    func start(
        token: String, orderId: String, stage: PaymentStage?, idempotencyKey: String, additionalPaymentId: Int?
    ) async -> PaymentResult<Payment> {
        // Every field is optional: without a stage the body is {}. Buy Plan sends only `plan`, and an
        // additional payment only its id. An amount is never sent.
        let body: [String: Any]
        switch stage {
        case .premium:
            body = ["plan": PaymentStage.premium.rawValue]
        case .additional:
            // Without its id the request would be {}, which starts the order's own payment instead.
            guard let additionalPaymentId else { return .failure(.badRequest("This additional payment can't be paid.")) }
            body = ["additional_payment_id": additionalPaymentId]
        default:
            body = stage.map { ["type": $0.rawValue] } ?? [:]
        }
        let answer = await send(
            "POST", "orders/\(segment(orderId))/payments", token: token,
            body: body, headers: ["Idempotency-Key": idempotencyKey]
        )
        return answer.flatMap { single($0) }
    }

    /// The app's payment attempts for an order, newest first — used to recover a lost payment id.
    func attempts(token: String, orderId: String) async -> PaymentResult<[Payment]> {
        let answer = await send("GET", "orders/\(segment(orderId))/payments", token: token)
        return answer.flatMap { data in
            guard let envelope = try? JSONDecoder().decode(Envelope<[PaymentDTO]>.self, from: data), envelope.isOK
            else { return .failure(.invalidResponse) }
            return .success((envelope.data ?? []).compactMap { $0.payment })
        }
    }

    /// Same answer as `status` but always asks Pine Labs. Called once when the checkout closes.
    func verify(token: String, paymentId: String) async -> PaymentResult<Payment> {
        let answer = await send("POST", "payments/verify", token: token, body: ["payment_id": paymentId])
        return answer.flatMap { single($0, expecting: paymentId) }
    }

    func status(token: String, paymentId: String) async -> PaymentResult<Payment> {
        let answer = await send("GET", "payments/\(segment(paymentId))", token: token)
        return answer.flatMap { single($0, expecting: paymentId) }
    }

    // MARK: - Requests

    private func segment(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func send(
        _ method: String, _ path: String, token: String,
        body: [String: Any]? = nil, headers: [String: String] = [:]
    ) async -> PaymentResult<Data> {
        guard let url = URL(string: baseURL + path) else { return .failure(.invalidResponse) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "accept")
        request.setValue("ios", forHTTPHeaderField: "X-Platform")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }

        let call = "\(method) \(path)"
        log?("--> \(call)")
        if let sent = request.httpBody { logBody(sent) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            log?("<-- \(call) failed: \((error as NSError).code)")
            return .failure(.network)
        }
        guard let http = response as? HTTPURLResponse else { return .failure(.invalidResponse) }
        log?("<-- \(http.statusCode) \(call)")
        logBody(data)
        guard (200...299).contains(http.statusCode) else {
            return .failure(Self.mapHTTPError(http.statusCode, body: data))
        }
        return .success(data)
    }

    /// Nil when the essentials are missing or the answer is about another payment.
    private func single(_ data: Data, expecting paymentId: String? = nil) -> PaymentResult<Payment> {
        guard let envelope = try? JSONDecoder().decode(Envelope<PaymentDTO>.self, from: data),
              envelope.isOK, let payment = envelope.data?.payment,
              paymentId == nil || payment.paymentId == paymentId
        else { return .failure(.invalidResponse) }
        return .success(payment)
    }

    /// Reads `{ "error": ..., "message": ..., "status_code": ... }`; both texts can be any JSON.
    static func mapHTTPError(_ code: Int, body: Data?) -> PaymentError {
        let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        func text(_ value: Any?) -> String? {
            guard let value, !(value is NSNull) else { return nil }
            let string = value as? String ?? "\(value)"
            return string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : string
        }
        let error = text(json?["error"])
        let message = text(json?["message"])
        let codes = "\(error ?? "") \(message ?? "")".uppercased()
        // A bare error code such as "PAYMENT_NOT_DUE" is not a sentence worth showing.
        let readable = message.flatMap { text in
            text.allSatisfy { $0 == "_" || $0.isNumber || ($0.isLetter && $0.isUppercase) } ? nil : text
        }

        switch code {
        case 400: return .badRequest(readable)
        case 401: return .unauthorized
        case 404: return .notFound(readable)
        // PAYMENT_STAGE_CHANGED, and the safe choice for any other conflict: refresh the order and
        // let the user look again.
        case 409: return codes.contains("PAYMENT_NOT_DUE") ? .notDue(readable) : .stageChanged(readable)
        case 422: return .keyReused(readable)
        case 502: return .gateway(readable)
        case 503: return .unavailable(readable)
        default: return .server(code, readable)
        }
    }

    // MARK: - Debug logging

    static let hidden = "[HIDDEN]"

    /// A JSON field whose name contains one of these is never printed.
    private static let privateFieldParts = [
        "token", "password", "otp", "secret", "signature", "authorization",
        "url", "email", "phone", "mobile", "address"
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
        if privateFieldParts.contains(where: { field.lowercased().contains($0) }) { return hidden }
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

nonisolated final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

// MARK: - Response bodies

private struct Envelope<Value: Decodable>: Decodable {
    let data: Value?
    let statusCode: Int?

    var isOK: Bool { statusCode.map { $0 == 0 || (200...299).contains($0) } ?? true }

    enum CodingKeys: String, CodingKey {
        case data
        case statusCode = "status_code"
    }
}

/// Swagger's dto.AppPayment. Everything is optional: the backend can omit or null any of it, and a
/// field of an unexpected type is treated as missing.
private struct PaymentDTO: Decodable {
    let payment: Payment?

    enum CodingKeys: String, CodingKey {
        case paymentId = "payment_id"
        case orderId = "order_id"
        case amount, type, status, message
        case additionalPaymentId = "additional_payment_id"
        case isFinal = "final"
        case orderUpdated = "order_updated"
        case checkoutURL = "checkout_url"
        case returnURLPrefix = "return_url_prefix"
        case pollAfterSeconds = "poll_after_seconds"
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            let value = (try? fields.decodeIfPresent(String.self, forKey: key)) ?? nil
            return value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? value : nil
        }
        func number(_ key: CodingKeys) -> Int? { (try? fields.decodeIfPresent(Int.self, forKey: key)) ?? nil }
        func flag(_ key: CodingKeys) -> Bool? { (try? fields.decodeIfPresent(Bool.self, forKey: key)) ?? nil }

        // Without a payment id and its order there is no payment.
        guard let id = text(.paymentId), let order = text(.orderId) else {
            payment = nil
            return
        }
        payment = Payment(
            paymentId: id,
            orderId: order,
            amount: number(.amount),
            stage: PaymentStage(wire: text(.type)),
            status: PaymentStatus(wire: text(.status)),
            isFinal: flag(.isFinal),
            orderUpdated: flag(.orderUpdated) == true,
            checkoutURL: text(.checkoutURL),
            returnURLPrefix: text(.returnURLPrefix),
            pollAfterSeconds: number(.pollAfterSeconds),
            message: text(.message),
            additionalPaymentId: number(.additionalPaymentId)
        )
    }
}
