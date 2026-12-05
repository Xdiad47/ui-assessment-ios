import Foundation

// Pine Labs hosted checkout, through the Itzeazy backend. Same behaviour as the Android app; see
// docs/PINE_LABS_PAYMENT_INTEGRATION.md in the Android project.

/// Which payment of an order is being made. The raw value is what the API sends and expects.
enum PaymentStage: String, CaseIterable {
    case advance, full, balance
    /// Buy Plan: the Premium price. The request sends `plan`, not `type`.
    case premium
    /// One extra charge on the order. The request sends only its `additional_payment_id`.
    case additional

    var label: String {
        switch self {
        case .advance: return "Advance payment"
        case .full: return "Full payment"
        case .balance: return "Balance payment"
        case .premium: return "Premium plan"
        case .additional: return "Additional payment"
        }
    }

    init?(wire: String?) {
        guard let wire else { return nil }
        self.init(rawValue: wire.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}

/// The backend's payment statuses. Anything it adds later is `unknown` — neither success nor failure.
enum PaymentStatus: String, CaseIterable {
    case created, pending, paid, failed, expired, unknown

    init(wire: String?) {
        let value = wire?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        self = PaymentStatus(rawValue: value) ?? .unknown
    }
}

/// One payment as the backend reports it.
struct Payment: Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    var paymentId: String
    var orderId: String
    /// Whole rupees, as sent by the backend.
    var amount: Int?
    var stage: PaymentStage?
    var status: PaymentStatus
    var isFinal: Bool?
    var orderUpdated: Bool
    var checkoutURL: String?
    var returnURLPrefix: String?
    var pollAfterSeconds: Int?
    var message: String?
    /// Set when `stage` is `.additional`: which additional payment this pays.
    var additionalPaymentId: Int? = nil

    var isPaid: Bool { status == .paid }

    /// The backend's `type` doesn't always say that a payment buys the plan, so a payment that answers
    /// a remembered Buy Plan request is marked here. Without this it would later be continued as an
    /// ordinary advance or full payment.
    func asRequested(by record: PendingPayment) -> Payment {
        guard record.stage == PaymentStage.premium.rawValue, stage != .additional,
              record.paymentId == nil || record.paymentId == paymentId
        else { return self }
        var copy = self
        copy.stage = .premium
        return copy
    }

    /// True when this is the payment of that one additional charge.
    func pays(_ additionalId: Int?) -> Bool {
        stage == .additional && additionalId != nil && additionalPaymentId == additionalId
    }

    /// The backend has given an answer that will not change: paid, or failed / expired and not marked
    /// as still open. `final` alone is never enough — only the status says what happened.
    var isSettled: Bool {
        switch status {
        case .paid: return true
        case .failed, .expired: return isFinal != false
        case .created, .pending, .unknown: return false
        }
    }

    // The checkout URL carries a token, so it never reaches a log, a dump or a crash report.
    var description: String { "Payment(status: \(status.rawValue))" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["status": status.rawValue]) }
}

/// What the phone remembers about a payment that has no final answer yet, so it can be recovered after
/// the app is closed. It deliberately holds no checkout URL, token or payment instrument.
struct PendingPayment: Codable, Equatable {
    /// Which signed-in user it belongs to.
    var accountKey: String
    var orderId: String
    /// Nil while we don't know whether the start request reached the server.
    var paymentId: String?
    /// `PaymentStage.rawValue` of the request, or nil if none was sent.
    var stage: String?
    var idempotencyKey: String
    /// Milliseconds since 1970.
    var createdAt: Int64
    var lastStatus: String?
    /// Which additional payment, when `stage` is `additional`.
    var additionalPaymentId: Int? = nil
}
