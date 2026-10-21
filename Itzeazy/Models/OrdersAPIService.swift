import Foundation

enum OrdersAPIError: LocalizedError {
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "Please log in to view this."
        }
    }
}

/// Thin wrapper around ItzeazyAPIService for the My Orders flow's 10 endpoints — same shape as
/// ULIPChallanService (ULIP/Services/ULIPChallanService.swift): a shared instance, async throws
/// methods, each unwrapping the generic `{ data, message, status_code }` envelope so callers
/// (the per-screen ViewModels) just get the payload or a thrown error.
final class OrdersAPIService {
    static let shared = OrdersAPIService()
    private init() {}

    private let api = ItzeazyAPIService.shared
    private let storage = AuthSessionStorage.shared

    private func requireToken() throws -> String {
        guard let token = storage.getToken() else { throw OrdersAPIError.notAuthenticated }
        return token
    }

    func fetchOrders(page: Int, limit: Int) async throws -> OrdersListData {
        let token = try requireToken()
        let response: APIEnvelope<OrdersListData> = try await api.get(
            endpoint: "orders?page=\(page)&limit=\(limit)",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchOrderDetail(orderId: String) async throws -> OrderDetailData {
        let token = try requireToken()
        let response: APIEnvelope<OrderDetailData> = try await api.get(
            endpoint: "orders/\(orderId)",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchOrderStatus(orderId: String) async throws -> OrderStatusData {
        let token = try requireToken()
        let response: APIEnvelope<OrderStatusData> = try await api.get(
            endpoint: "orders/\(orderId)/status",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchOrderTimeline(orderId: String) async throws -> OrderTimelineData {
        let token = try requireToken()
        let response: APIEnvelope<OrderTimelineData> = try await api.get(
            endpoint: "orders/\(orderId)/timeline",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchRequiredDocuments(orderId: String) async throws -> OrderRequiredDocumentsData {
        let token = try requireToken()
        let response: APIEnvelope<OrderRequiredDocumentsData> = try await api.get(
            endpoint: "orders/\(orderId)/required-documents",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchOrderContacts(orderId: String) async throws -> OrderContactsData {
        let token = try requireToken()
        let response: APIEnvelope<OrderContactsData> = try await api.get(
            endpoint: "orders/\(orderId)/contacts",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchOrderPayment(orderId: String) async throws -> OrderPaymentData {
        let token = try requireToken()
        let response: APIEnvelope<OrderPaymentData> = try await api.get(
            endpoint: "orders/\(orderId)/payment",
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }

    func fetchTicketIssues() async throws -> [TicketIssueOption] {
        let token = try requireToken()
        let response: APIEnvelope<[TicketIssueOption]> = try await api.get(
            endpoint: "tickets/issues",
            token: token
        )
        return response.data ?? []
    }

    func fetchTickets(orderId: String) async throws -> [TicketEntry] {
        let token = try requireToken()
        let response: APIEnvelope<TicketsListData> = try await api.get(
            endpoint: "tickets?order_id=\(orderId)",
            token: token
        )
        return response.data?.items ?? []
    }

    /// `fileField`'s real multipart field name isn't in the reference (the curl sample never
    /// attaches a file), so it's an unconfirmed guess — moot for now since OrderRaiseTicketView has
    /// no attachment picker UI yet and always calls this with fileData: nil. Wired here so adding a
    /// real attachment picker later is a UI-only change.
    func createTicket(
        orderId: String,
        issueCode: String,
        description: String,
        fileData: Data? = nil,
        fileName: String? = nil,
        mimeType: String? = nil
    ) async throws -> TicketEntry {
        let token = try requireToken()
        let response: APIEnvelope<TicketEntry> = try await api.postMultipart(
            endpoint: "tickets",
            fields: ["order_id": orderId, "issue": issueCode, "description": description],
            fileField: fileData != nil ? "attachment" : nil,
            fileData: fileData,
            fileName: fileName,
            mimeType: mimeType,
            token: token
        )
        guard let data = response.data else { throw ItzeazyAPIError.decodingError }
        return data
    }
}
