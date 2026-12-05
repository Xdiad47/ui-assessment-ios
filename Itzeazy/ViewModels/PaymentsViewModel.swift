import Foundation
import Combine

/// One card on Profile -> Payment.
struct PaymentOrderItem: Identifiable {
    let order: OrderSummary
    let paymentStatus: String
    let totalAmount: String
    /// The Advance / Remaining / Total Paid columns, by the same rules as the order detail screen.
    let payment: OrderPaymentSectionModel
    var additionalPayments: [AdditionalPayment] = []
    var id: String { order.orderId }
}

extension PaymentOrderItem {
    /// `payment` is nil when this order's payment details could not be loaded — the card then shows
    /// dashes instead of made-up numbers.
    init(order: OrderSummary, payment: OrderPaymentInfo?) {
        self.order = order

        switch payment?.status.lowercased() {
        case "paid":
            paymentStatus = "Paid"
        case "not_paid":
            paymentStatus = "Not Paid"
        case .some(let other):
            paymentStatus = other.prefix(1).uppercased() + other.dropFirst()
        case .none:
            if let listStatus = order.paymentStatus, !listStatus.isEmpty {
                paymentStatus = listStatus
            } else {
                paymentStatus = "Pending"
            }
        }

        totalAmount = order.totalPrice.map { "₹\($0)" } ?? "—"
        self.payment = payment.map { OrderPaymentSectionModel(payment: $0) }
            ?? OrderPaymentSectionModel(advance: .notApplicable, remaining: .notApplicable, totalPaid: "—")
        additionalPayments = AdditionalPayment.rows(payment?.additionalPayments)
    }
}

/// Profile -> Payment: the customer's orders (GET /orders) with each order's payment details
/// (GET /orders/{id}/payment). Same data as the Android app.
@MainActor
final class PaymentsViewModel: ObservableObject {
    @Published var items: [PaymentOrderItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String? = nil

    private let service = OrdersAPIService.shared

    func load() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            await refresh()
            isLoading = false
        }
    }

    /// Shared by load() and the screen's pull-to-refresh.
    func refresh() async {
        errorMessage = nil
        do {
            let orders = try await service.fetchOrders(page: 1, limit: 20).items
            // Fetch every order's payment at the same time, then keep the list's own order.
            let requests = orders.map { order in
                (order, Task { try? await service.fetchOrderPayment(orderId: order.orderId) })
            }
            var loaded: [PaymentOrderItem] = []
            for (order, request) in requests {
                loaded.append(PaymentOrderItem(order: order, payment: await request.value))
            }
            items = loaded
        } catch {
            errorMessage = OrdersListViewModel.message(for: error)
        }
    }
}
