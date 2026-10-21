import Foundation

// MARK: - Generic envelope
// Every endpoint in the My Orders flow wraps its payload the same way: { data, message,
// status_code }. The rest of the app writes one bespoke Response struct per endpoint (see
// WebLoginTokenResponse, AuthResponse in Auth/AuthModels.swift) — this generic does the same job
// for the 10 My Orders endpoints without 10 near-identical copies of the same 3 fields.
struct APIEnvelope<T: Decodable>: Decodable {
    let data: T?
    let message: String?
    let statusCode: Int?

    enum CodingKeys: String, CodingKey {
        case data, message
        case statusCode = "status_code"
    }
}

// MARK: - Shared "order" header
// Embedded identically (as "order") in the Order Details, Status, Timeline and Required Documents
// responses, and reused as the Orders List item shape itself (which additionally carries
// total_price/payment_status — both nil when this type is decoded from the nested "order" header
// instead of a list item, which is fine: JSONDecoder leaves an Optional nil for an absent key).
struct OrderStatusInfo: Decodable {
    let key: String
    let label: String
}

struct OrderSummary: Decodable, Identifiable {
    let orderId: String
    let service: String
    let serviceCode: String
    let serviceImageURL: String?
    let status: OrderStatusInfo
    let placedAt: String
    let totalPrice: Int?
    let paymentStatus: String?

    var id: String { orderId }

    var placedAtDate: Date? {
        ISO8601DateFormatter().date(from: placedAt)
    }

    /// The backend sends a raw service key ("passport", "duplicate_rc"), never a display name.
    /// Figma's own mock showed Title Case ("Duplicate RC", "Passport"), so this humanizes the key
    /// the same way — best-effort, not guaranteed to match any backend-intended display name.
    var displayServiceName: String {
        service
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.isEmpty ? "" : $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    enum CodingKeys: String, CodingKey {
        case orderId = "order_id"
        case service
        case serviceCode = "service_code"
        case serviceImageURL = "service_image_url"
        case status
        case placedAt = "placed_at"
        case totalPrice = "total_price"
        case paymentStatus = "payment_status"
    }
}

// MARK: - 3. Orders List — GET /orders?page=&limit=

struct OrdersListData: Decodable {
    let items: [OrderSummary]
    let page: Int
    let limit: Int
    let total: Int
}

// MARK: - 4. Order Details — GET /orders/{id}

struct PriceBreakupItem: Decodable, Identifiable {
    let label: String
    let amount: Int
    var id: String { label }
}

struct OrderDetails: Decodable {
    let city: String
    let estimatedDelivery: String
    let visit: String
    let priceBreakup: [PriceBreakupItem]
    let totalPrice: Int

    enum CodingKeys: String, CodingKey {
        case city
        case estimatedDelivery = "estimated_delivery"
        case visit
        case priceBreakup = "price_breakup"
        case totalPrice = "total_price"
    }
}

struct OrderPlan: Decodable, Identifiable {
    let code: String
    let name: String
    let price: Int
    let benefits: [String]
    let mostPopular: Bool
    let purchasable: Bool
    var id: String { code }

    enum CodingKeys: String, CodingKey {
        case code, name, price, benefits
        case mostPopular = "most_popular"
        case purchasable
    }
}

// One "leg" of a payment (the full amount, or — unconfirmed, see PaymentMode below — an advance
// or balance leg). Modeled after the one shape the reference actually shows (`full`).
struct PaymentLegInfo: Decodable {
    let amount: Int
    let paid: Bool
    let paidAt: String?
    let receiptNo: String?
    let receiptURL: String?
    let payableNow: Bool

    enum CodingKeys: String, CodingKey {
        case amount, paid
        case paidAt = "paid_at"
        case receiptNo = "receipt_no"
        case receiptURL = "receipt_url"
        case payableNow = "payable_now"
    }
}

// ASSUMPTION (flagged per the user's "best-effort, defensive" call): the only sample response
// available has mode == "full" with advance/balance both null. A split-payment order presumably
// sets mode to something else (e.g. "advance") and populates `advance`/`balance` with the same
// shape as `full` — PaymentLegInfo mirrors that guess. All three legs are Optional so a real
// response that omits or shapes them differently still decodes instead of crashing the screen;
// verify this against a real split-payment order and adjust PaymentLegInfo if it differs.
struct OrderPaymentInfo: Decodable {
    let status: String
    let total: Int
    let paid: Int
    let walletUsed: Int
    let mode: String
    let advance: PaymentLegInfo?
    let balance: PaymentLegInfo?
    let full: PaymentLegInfo?

    enum CodingKeys: String, CodingKey {
        case status, total, paid
        case walletUsed = "wallet_used"
        case mode, advance, balance, full
    }
}

extension OrderPaymentInfo {
    /// The leg the user should pay next, if any — checked in `full`, `advance`, `balance` order,
    /// the first one found that isn't already paid. Nil means there's nothing currently owed (e.g.
    /// everything's paid). Screens use `leg.paid` / `leg.payableNow` to decide between showing a
    /// "Paid" confirmation, an active "Pay Now" button, or a plain "Pending, not yet payable" state
    /// — never inferring "paid" unless the leg itself says so.
    var nextPayableLeg: (label: String, leg: PaymentLegInfo)? {
        if let full, !full.paid { return ("Full Payment", full) }
        if let advance, !advance.paid { return ("Advance Payment", advance) }
        if let balance, !balance.paid { return ("Remaining Payment", balance) }
        return nil
    }
}

// ASSUMPTION: the Order Details screen's redesigned "Order Details" dropdown (Figma node
// 8514:2172) shows a per-order challan table + total + "price to pay including challan" — none of
// that was in the original GET /orders/{id} reference response, and no updated sample with these
// fields was provided. The user confirmed this is still the same endpoint, so these are modeled as
// new optional fields on that same response rather than a separate call, with a custom decode
// (below) that tolerates the field genuinely being named something else or shaped differently —
// orders with no challans (or before the backend adds this) just get `challanInfo == nil`.
struct ChallanEntry: Decodable, Identifiable {
    let challanNo: String
    let city: String
    let fineAmount: Int
    var id: String { challanNo }

    enum CodingKeys: String, CodingKey {
        case challanNo = "challan_no"
        case city
        case fineAmount = "fine_amount"
    }
}

struct ChallanInfo: Decodable {
    let challans: [ChallanEntry]
    let totalChallanAmount: Int
    let priceToPayIncludingChallan: Int

    enum CodingKeys: String, CodingKey {
        case challans
        case totalChallanAmount = "total_challan_amount"
        case priceToPayIncludingChallan = "price_to_pay_including_challan"
    }
}

struct OrderDetailData: Decodable {
    let order: OrderSummary
    let details: OrderDetails
    let plans: [OrderPlan]
    let selectedPlan: String?
    let quotationRequired: Bool
    let amountDue: Int?
    let payment: OrderPaymentInfo
    let receiptURL: String?
    let challanInfo: ChallanInfo?

    enum CodingKeys: String, CodingKey {
        case order, details, plans
        case selectedPlan = "selected_plan"
        case quotationRequired = "quotation_required"
        case amountDue = "amount_due"
        case payment
        case receiptURL = "receipt_url"
        case challanInfo = "challan_info"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        order = try container.decode(OrderSummary.self, forKey: .order)
        details = try container.decode(OrderDetails.self, forKey: .details)
        plans = try container.decode([OrderPlan].self, forKey: .plans)
        selectedPlan = try container.decodeIfPresent(String.self, forKey: .selectedPlan)
        quotationRequired = try container.decode(Bool.self, forKey: .quotationRequired)
        amountDue = try container.decodeIfPresent(Int.self, forKey: .amountDue)
        payment = try container.decode(OrderPaymentInfo.self, forKey: .payment)
        receiptURL = try container.decodeIfPresent(String.self, forKey: .receiptURL)
        challanInfo = (try? container.decodeIfPresent(ChallanInfo.self, forKey: .challanInfo)) ?? nil
    }
}

// MARK: - 5. Order Current Status — GET /orders/{id}/status

struct StageAction: Decodable {
    let type: String
    let label: String
    let enabled: Bool
}

struct OrderStage: Decodable, Identifiable {
    let key: String
    let label: String
    let state: String
    let completedAt: String?
    let action: StageAction?
    // `details` (always null in the reference, shape unconfirmed if ever populated) is
    // deliberately not modeled — nothing in the UI renders it, so there's nothing to guess at.
    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, label, state
        case completedAt = "completed_at"
        case action
    }
}

struct OrderStatusData: Decodable {
    let order: OrderSummary
    let stages: [OrderStage]
}

// MARK: - 6. Order Timeline — GET /orders/{id}/timeline

struct TimelineEvent: Decodable, Identifiable {
    let key: String
    let label: String
    let state: String
    let at: String?
    let message: String?
    var id: String { key }
}

struct OrderTimelineData: Decodable {
    let order: OrderSummary
    let events: [TimelineEvent]
}

// MARK: - 7. Required Documents — GET /orders/{id}/required-documents

struct RTOFormEntry: Decodable, Identifiable {
    let name: String
    let audioAidedURL: String?
    let blankURL: String?
    var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name
        case audioAidedURL = "audio_aided_url"
        case blankURL = "blank_url"
    }
}

struct SampleFormEntry: Decodable, Identifiable {
    let name: String
    var id: String { name }
}

// ASSUMPTION: `documents` is always `[]` in the only sample seen (a passport order — RTO-style
// document checklists presumably only populate for RTO services). Shape is an unconfirmed guess;
// see OrderRequiredDocumentsData's custom decode below, which treats a shape mismatch here as "no
// documents" instead of failing the whole response.
struct OrderRequiredDocumentItem: Decodable, Identifiable {
    let name: String
    var id: String { name }
}

struct OrderRequiredDocumentsData: Decodable {
    let order: OrderSummary
    let documents: [OrderRequiredDocumentItem]
    let rtoForms: [RTOFormEntry]
    let sampleForms: [SampleFormEntry]

    enum CodingKeys: String, CodingKey {
        case order, documents
        case rtoForms = "rto_forms"
        case sampleForms = "sample_forms"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        order = try container.decode(OrderSummary.self, forKey: .order)
        rtoForms = try container.decode([RTOFormEntry].self, forKey: .rtoForms)
        sampleForms = try container.decode([SampleFormEntry].self, forKey: .sampleForms)
        documents = (try? container.decode([OrderRequiredDocumentItem].self, forKey: .documents)) ?? []
    }
}

// MARK: - 8. Order Contacts Matrix — GET /orders/{id}/contacts

struct ContactEntry: Decodable, Identifiable {
    let role: String
    let roleLabel: String
    let assigned: Bool
    let name: String?
    let email: String?
    let phone: String?
    var id: String { role }

    enum CodingKeys: String, CodingKey {
        case role
        case roleLabel = "role_label"
        case assigned, name, email, phone
    }
}

struct OrderContactsData: Decodable {
    let contacts: [ContactEntry]
}

// MARK: - 9. Order Payment Details — GET /orders/{id}/payment
// Same shape as OrderDetailData.payment, returned standalone here.

typealias OrderPaymentData = OrderPaymentInfo

// MARK: - 10. Ticket Issues — GET /tickets/issues

struct TicketIssueOption: Decodable, Identifiable {
    let code: String
    let label: String
    var id: String { code }
}

// MARK: - 11 / 12. Tickets — GET /tickets?order_id=, POST /tickets

struct TicketEntry: Decodable, Identifiable {
    let ticketId: String
    let orderId: String
    let service: String
    let issue: String
    let issueLabel: String
    let description: String
    let status: String
    let itzeazyRemarks: String?
    let attachmentURL: String?
    let raisedAt: String
    var id: String { ticketId }

    var raisedAtDate: Date? {
        ISO8601DateFormatter().date(from: raisedAt)
    }

    enum CodingKeys: String, CodingKey {
        case ticketId = "ticket_id"
        case orderId = "order_id"
        case service, issue
        case issueLabel = "issue_label"
        case description, status
        case itzeazyRemarks = "itzeazy_remarks"
        case attachmentURL = "attachment_url"
        case raisedAt = "raised_at"
    }
}

struct TicketsListData: Decodable {
    let items: [TicketEntry]
}

// MARK: - Preview sample
// Every screen in the My Orders flow takes an OrderSummary (the lightweight header passed down the
// push chain) and fetches its own deeper data live — so SwiftUI previews, which never run against a
// real backend, need one hand-built sample to render the header with. Mirrors the shape of the
// reference's own example order (INDPPNW7097 / passport).
let previewOrderSummary = OrderSummary(
    orderId: "INDPPNW7097",
    service: "passport",
    serviceCode: "PPNW",
    serviceImageURL: nil,
    status: OrderStatusInfo(key: "book_order", label: "Pay Full Payment"),
    placedAt: "2026-08-12T09:25:38+05:30",
    totalPrice: 2399,
    paymentStatus: "paid"
)
