import Foundation
import Combine

// MARK: - My Orders flow ViewModels
// One file for all 7 screens in the My Orders flow (MyOrdersView, OrderDetailsView,
// OrderCurrentStatusView, OrderTimelineView, OrderRequiredDocumentsView, OrderContactMatrixView,
// OrderRaiseTicketView) — grouped the same way Models/OrdersAPIModels.swift groups their response
// shapes, since each ViewModel here is small and specific to exactly one of those screens. Every
// one follows the same shape already established by WebLoginViewModel (Services/WebLoginViewModel)
// and ULIPChallanViewModel: @Published isLoading/errorMessage, a Task { @MainActor in ... } load.
//
// Note: the Payment accordion inside OrderDetailsView reuses OrderDetailViewModel's already-fetched
// `detail.payment` rather than calling GET /orders/{id}/payment separately — that endpoint returns
// the identical `payment` object Order Details already embeds, so a second round-trip for the same
// data the screen already has would be redundant. fetchOrderPayment(orderId:) is still implemented
// on OrdersAPIService for any screen that truly only needs payment status in isolation (Overview →
// Payments mentioned in the reference lives outside the screens built this session).

// MARK: - Orders List (MyOrdersView)

@MainActor
final class OrdersListViewModel: ObservableObject {
    @Published var orders: [OrderSummary] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String? = nil

    private let service = OrdersAPIService.shared
    private let pageLimit = 20
    private var currentPage = 1
    private var totalCount = 0

    var hasMorePages: Bool { orders.count < totalCount }

    func loadFirstPage() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            await refresh()
            isLoading = false
        }
    }

    /// Shared by loadFirstPage() and SwiftUI's `.refreshable` (which awaits this directly — the
    /// pull-to-refresh spinner is its own UI, so this doesn't touch `isLoading`).
    func refresh() async {
        errorMessage = nil
        currentPage = 1
        do {
            let data = try await service.fetchOrders(page: currentPage, limit: pageLimit)
            orders = data.items
            totalCount = data.total
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    func loadNextPageIfNeeded(currentItem order: OrderSummary) {
        guard order.id == orders.last?.id, hasMorePages, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        let nextPage = currentPage + 1
        Task {
            defer { isLoadingMore = false }
            do {
                let data = try await service.fetchOrders(page: nextPage, limit: pageLimit)
                orders.append(contentsOf: data.items)
                currentPage = nextPage
                totalCount = data.total
            } catch {
                // Silent on purpose — a failed "load more" shouldn't blow away the list already on
                // screen; scrolling back down simply retries.
            }
        }
    }

    static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

// MARK: - Order Details + Payment accordion (OrderDetailsView)

@MainActor
final class OrderDetailViewModel: ObservableObject {
    @Published var detail: OrderDetailData? = nil
    @Published var isLoading = false
    @Published var errorMessage: String? = nil
    /// Attestation orders only: destination, purpose and pickup.
    @Published var attestation: AttestationInfo? = nil

    private let service = OrdersAPIService.shared
    private var reloadRequested = false

    func load(orderId: String) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            defer {
                isLoading = false
                if reloadRequested {
                    reloadRequested = false
                    load(orderId: orderId)
                }
            }
            do {
                let loaded = try await service.fetchOrderDetail(orderId: orderId)
                detail = loaded
                if loaded.order.isAttestation && loaded.attestation == nil { loadAttestation(orderId: orderId) }
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }

    /// Extra information only: if the call fails, the order details simply show without these rows.
    private func loadAttestation(orderId: String) {
        Task {
            if let info = try? await service.fetchAttestation(orderId: orderId).attestation {
                attestation = info
            }
        }
    }

    /// Loads again, even if a load that started earlier is still running.
    func reload(orderId: String) {
        if isLoading { reloadRequested = true } else { load(orderId: orderId) }
    }
}

// MARK: - Current Status (OrderCurrentStatusView)

@MainActor
final class OrderStatusViewModel: ObservableObject {
    @Published var status: OrderStatusData? = nil
    @Published var isLoading = false
    @Published var errorMessage: String? = nil

    private let service = OrdersAPIService.shared
    private var reloadRequested = false

    func load(orderId: String) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            defer {
                isLoading = false
                if reloadRequested {
                    reloadRequested = false
                    load(orderId: orderId)
                }
            }
            do {
                status = try await service.fetchOrderStatus(orderId: orderId)
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }

    /// Loads again, even if a load that started earlier is still running.
    func reload(orderId: String) {
        if isLoading { reloadRequested = true } else { load(orderId: orderId) }
    }
}

// MARK: - Order Timeline (OrderTimelineView)

@MainActor
final class OrderTimelineViewModel: ObservableObject {
    @Published var timeline: OrderTimelineData? = nil
    @Published var isLoading = false
    @Published var errorMessage: String? = nil

    private let service = OrdersAPIService.shared

    func load(orderId: String) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            defer { isLoading = false }
            do {
                timeline = try await service.fetchOrderTimeline(orderId: orderId)
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }
}

// MARK: - Required Documents (OrderRequiredDocumentsView)

@MainActor
final class OrderRequiredDocumentsViewModel: ObservableObject {
    @Published var documents: OrderRequiredDocumentsData? = nil
    @Published var isLoading = false
    @Published var errorMessage: String? = nil

    private let service = OrdersAPIService.shared

    func load(orderId: String) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            defer { isLoading = false }
            do {
                documents = try await service.fetchRequiredDocuments(orderId: orderId)
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }
}

// MARK: - Contact Matrix (OrderContactMatrixView)

@MainActor
final class OrderContactsViewModel: ObservableObject {
    @Published var contacts: [ContactEntry] = []
    @Published var isLoading = false
    @Published var errorMessage: String? = nil

    private let service = OrdersAPIService.shared

    func load(orderId: String) {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        Task {
            defer { isLoading = false }
            do {
                contacts = try await service.fetchOrderContacts(orderId: orderId).contacts
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }
}

// MARK: - Raise Ticket (OrderRaiseTicketView)

/// The optional file a customer attaches when raising a ticket. The bytes are read as soon as the file
/// is picked (see OrderRaiseTicketView), so nothing depends on the picker's temporary access later.
struct TicketAttachment {
    let name: String
    let data: Data
    let mimeType: String
}

@MainActor
final class OrderTicketsViewModel: ObservableObject {
    @Published var issues: [TicketIssueOption] = []
    @Published var tickets: [TicketEntry] = []
    @Published var isLoadingIssues = false
    @Published var isLoadingTickets = false
    @Published var isSubmitting = false
    @Published var errorMessage: String? = nil
    @Published var submitErrorMessage: String? = nil
    @Published var didSubmit = false

    private let service = OrdersAPIService.shared

    func loadIssues() {
        guard issues.isEmpty, !isLoadingIssues else { return }
        isLoadingIssues = true
        Task {
            defer { isLoadingIssues = false }
            do {
                issues = try await service.fetchTicketIssues()
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }

    func loadTickets(orderId: String) {
        guard !isLoadingTickets else { return }
        isLoadingTickets = true
        Task {
            defer { isLoadingTickets = false }
            do {
                tickets = try await service.fetchTickets(orderId: orderId)
            } catch {
                errorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }

    func submit(orderId: String, issueCode: String, description: String, attachment: TicketAttachment? = nil) {
        guard !isSubmitting else { return }
        isSubmitting = true
        submitErrorMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                let ticket = try await service.createTicket(
                    orderId: orderId,
                    issueCode: issueCode,
                    description: description,
                    fileData: attachment?.data,
                    fileName: attachment?.name,
                    mimeType: attachment?.mimeType
                )
                tickets.insert(ticket, at: 0)
                didSubmit = true
            } catch {
                submitErrorMessage = OrdersListViewModel.message(for: error)
            }
        }
    }
}
