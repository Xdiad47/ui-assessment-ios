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
    /// Dummy ticket orders only: the route or stay line, its label, and flight | hotel | both.
    var travel: String? = nil
    var travelLabel: String? = nil
    var ticketType: String? = nil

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

    /// Challan, Degree certificate and Insurance never get a plan card. Same rules as Android.
    var isPlanExcludedService: Bool {
        matches("challan", code: "ch") || matches("degree", code: "deg") || matches("insurance", code: "ins")
    }

    var isAttestation: Bool { matches("attestation", code: "atst") }

    var isDummyTicket: Bool { matches("dummy", code: "dmtk") }

    /// Attestation and Dummy Tickets: the plan card has Buy Plan. Other services show the card alone.
    var isBuyPlanService: Bool { !isPlanExcludedService && (isAttestation || isDummyTicket) }

    private func matches(_ word: String, code: String) -> Bool {
        let name = service.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let id = serviceCode.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return name.contains(word) || id.contains(word) || id == code || id.hasPrefix(code + "_")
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
        case travel
        case travelLabel = "travel_label"
        case ticketType = "ticket_type"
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

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        city = (try? fields.decodeIfPresent(String.self, forKey: .city)) ?? ""
        estimatedDelivery = (try? fields.decodeIfPresent(String.self, forKey: .estimatedDelivery)) ?? ""
        visit = (try? fields.decodeIfPresent(String.self, forKey: .visit)) ?? ""
        priceBreakup = (try? fields.decodeIfPresent([PriceBreakupItem].self, forKey: .priceBreakup)) ?? []
        totalPrice = (try? fields.decodeIfPresent(Int.self, forKey: .totalPrice)) ?? 0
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

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        code = (try? fields.decodeIfPresent(String.self, forKey: .code)) ?? ""
        name = (try? fields.decodeIfPresent(String.self, forKey: .name)) ?? ""
        price = (try? fields.decodeIfPresent(Int.self, forKey: .price)) ?? 0
        benefits = (try? fields.decodeIfPresent([String].self, forKey: .benefits)) ?? []
        mostPopular = (try? fields.decodeIfPresent(Bool.self, forKey: .mostPopular)) ?? false
        purchasable = (try? fields.decodeIfPresent(Bool.self, forKey: .purchasable)) ?? true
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
    var additionalPayments: [AdditionalPaymentInfo]? = nil
    /// `paid` plus the paid additional payments: the website's "Total Paid".
    var totalPaid: Int? = nil

    enum CodingKeys: String, CodingKey {
        case status, total, paid
        case walletUsed = "wallet_used"
        case mode, advance, balance, full
        case additionalPayments = "additional_payments"
        case totalPaid = "total_paid"
    }
}

/// One extra charge an admin added to an order.
struct AdditionalPaymentInfo: Decodable {
    var id: Int? = nil
    var name: String? = nil
    var remarks: String? = nil
    var amount: Int? = nil
    var payableNow: Bool? = nil
    var paid: Bool? = nil
    var paidAt: String? = nil
    var receiptNo: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, name, remarks, amount, paid
        case payableNow = "payable_now"
        case paidAt = "paid_at"
        case receiptNo = "receipt_no"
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

/// The object form of `amount_due`. Both fields optional so a missing one never fails the screen.
private struct AmountDueObject: Decodable {
    let type: String?
    let amount: Int?
}

// MARK: - Attestation order — GET /attestations/{order_id}
// Only the fields Order Details shows; the rest of the response is already on the order.

struct AttestationOrderData: Decodable {
    let attestation: AttestationInfo?
}

struct AttestationInfo: Decodable {
    let documentLabel: String?
    let destinationCountry: String?
    let purpose: String?
    let pickupCity: String?
    let pickupLabel: String?

    enum CodingKeys: String, CodingKey {
        case documentLabel = "document_label"
        case destinationCountry = "destination_country"
        case purpose
        case pickupCity = "pickup_city"
        case pickupLabel = "pickup_label"
    }
}

// MARK: - What was booked (GET /orders/{id})

struct LabelValue: Codable, Equatable {
    var label: String? = nil
    var value: String? = nil
}

struct ServiceDetailsInfo: Decodable {
    var service: String? = nil
    var items: [LabelValue]? = nil
}

struct AttestationAnswer: Codable, Equatable {
    var id: String? = nil
    var label: String? = nil
    var value: String? = nil
}

struct AttestationDocumentDetail: Decodable {
    var category: String? = nil
    var document: String? = nil
    var details: [AttestationAnswer]? = nil
}

struct AttestationOrderInfo: Decodable {
    var destinationCountry: String? = nil
    var purpose: String? = nil
    var pickupCity: String? = nil
    var pickupLabel: String? = nil
    var documentLabel: String? = nil
    var documents: [AttestationDocumentDetail]? = nil

    enum CodingKeys: String, CodingKey {
        case destinationCountry = "destination_country"
        case purpose
        case pickupCity = "pickup_city"
        case pickupLabel = "pickup_label"
        case documentLabel = "document_label"
        case documents
    }
}

struct DummyRoute: Codable, Equatable {
    var from: String? = nil
    var to: String? = nil
    var date: String? = nil
}

struct DummyFlight: Codable, Equatable {
    var trip: String? = nil
    var routes: [DummyRoute]? = nil
    var returnDate: String? = nil
    var travelClass: String? = nil

    enum CodingKeys: String, CodingKey {
        case trip, routes
        case returnDate = "return_date"
        case travelClass = "travel_class"
    }
}

struct DummyStay: Codable, Equatable {
    var city: String? = nil
    var checkIn: String? = nil
    var checkOut: String? = nil

    enum CodingKeys: String, CodingKey {
        case city
        case checkIn = "check_in"
        case checkOut = "check_out"
    }
}

struct DummyHotel: Codable, Equatable {
    var category: String? = nil
    var stay: String? = nil
    var rooms: Int? = nil
    var guests: Int? = nil
    var stays: [DummyStay]? = nil
}

struct DummyTicketInfo: Decodable {
    var typeLabel: String? = nil
    var travel: String? = nil
    var travelLabel: String? = nil
    var purpose: String? = nil
    var contactEmail: String? = nil
    var urgent: Bool? = nil
    var flight: DummyFlight? = nil
    var hotel: DummyHotel? = nil
    var passengers: [String]? = nil

    enum CodingKeys: String, CodingKey {
        case typeLabel = "type_label"
        case travel
        case travelLabel = "travel_label"
        case purpose
        case contactEmail = "contact_email"
        case urgent, flight, hotel, passengers
    }
}

struct OrderDetailData: Decodable {
    let order: OrderSummary
    let details: OrderDetails
    let plans: [OrderPlan]
    let selectedPlan: String?
    let quotationRequired: Bool
    /// What is due now. The backend first sent a plain number, and now sends an object
    /// `{"type": "full", "amount": 2399}` — both are read into this amount (see init below).
    let amountDue: Int?
    /// "full", "advance", … — only present in the object form.
    let amountDueType: String?
    let payment: OrderPaymentInfo
    let receiptURL: String?
    let challanInfo: ChallanInfo?
    /// The same list as `payment.additionalPayments`; empty on most orders.
    let additionalPayments: [AdditionalPaymentInfo]?
    let attestation: AttestationOrderInfo?
    let dummyTicket: DummyTicketInfo?
    /// Other services (Passport, RTO, PAN ...): the booking answers.
    let serviceDetails: ServiceDetailsInfo?

    enum CodingKeys: String, CodingKey {
        case additionalPayments = "additional_payments"
        case attestation
        case dummyTicket = "dummy_ticket"
        case serviceDetails = "service_details"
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
        plans = (try? container.decodeIfPresent([OrderPlan].self, forKey: .plans)) ?? []
        selectedPlan = try container.decodeIfPresent(String.self, forKey: .selectedPlan)
        quotationRequired = (try? container.decodeIfPresent(Bool.self, forKey: .quotationRequired)) ?? false
        if let plainAmount = try? container.decodeIfPresent(Int.self, forKey: .amountDue) {
            amountDue = plainAmount
            amountDueType = nil
        } else if let dueObject = try? container.decodeIfPresent(AmountDueObject.self, forKey: .amountDue) {
            amountDue = dueObject.amount
            amountDueType = dueObject.type
        } else {
            amountDue = nil
            amountDueType = nil
        }
        payment = try container.decode(OrderPaymentInfo.self, forKey: .payment)
        receiptURL = try container.decodeIfPresent(String.self, forKey: .receiptURL)
        challanInfo = (try? container.decodeIfPresent(ChallanInfo.self, forKey: .challanInfo)) ?? nil
        // Extra information only: a shape the app doesn't know never fails the whole screen.
        additionalPayments = (try? container.decodeIfPresent([AdditionalPaymentInfo].self, forKey: .additionalPayments)) ?? nil
        attestation = (try? container.decodeIfPresent(AttestationOrderInfo.self, forKey: .attestation)) ?? nil
        dummyTicket = (try? container.decodeIfPresent(DummyTicketInfo.self, forKey: .dummyTicket)) ?? nil
        serviceDetails = (try? container.decodeIfPresent(ServiceDetailsInfo.self, forKey: .serviceDetails)) ?? nil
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
    /// Web link the "View" button opens. Optional: a form the backend sent without one just can't be opened.
    let url: String?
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
