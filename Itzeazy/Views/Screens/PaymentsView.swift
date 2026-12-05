import SwiftUI

// MARK: - PaymentsView
// Figma: "All Payment" (node 9351:7790), reached from Profile -> Payment and from Overview ->
// Payments; Back returns to whichever opened it. A native screen, like the
// Android app's: the welcome bar, then one card per order — service and order ID, an "Order Details"
// bar, payment status / order status / total, the Advance / Remaining / Total Paid columns and the
// Additional Payment table (both in Views/Components/OrderPaymentSection.swift).
//
// It replaces the earlier version of this screen, which showed itzeazy.in/profile/payment in a web
// view. "Order Details" pushes that order's detail screen, so Back returns here.
struct PaymentsView: View {
    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = PaymentsViewModel()
    @ObservedObject private var paymentFlow = PaymentFlowController.shared
    @State private var seenPaymentRevision = 0

    @State private var toast: (icon: String, message: String)? = nil

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let mutedText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let brandRed = Color.red

    private func goBack() { presentationMode.wrappedValue.dismiss() }

    private func showToast(_ icon: String, _ message: String) {
        toast = (icon, message)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if toast?.message == message { toast = nil }
        }
    }

    /// An additional payment is started by its id alone; the server decides the amount.
    private func payAdditional(_ orderId: String, _ extra: AdditionalPayment) {
        if extra.payableNow {
            paymentFlow.pay(orderId: orderId, stage: .additional, additionalPaymentId: extra.id)
        } else {
            showToast("info.circle.fill", "This payment isn't due yet.")
        }
    }

    /// A column's Pay button: starts that stage's payment, or says it isn't due yet.
    private func payIfDue(_ orderId: String, _ stage: PaymentStage, _ payableNow: Bool) {
        if payableNow {
            paymentFlow.pay(orderId: orderId, stage: stage)
        } else {
            showToast("info.circle.fill", "This payment isn't due yet.")
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageFill.ignoresSafeArea()

                VStack(spacing: 0) {
                    OrdersFlowHeader(title: "All Payment", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

                    ScrollView(showsIndicators: false) {
                        content
                    }
                    .refreshable { await viewModel.refresh() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let toast {
                    VStack {
                        Spacer()
                        ToastView(icon: toast.icon, message: toast.message)
                            .padding(.bottom, max(24, tabBarState.height + 8))
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: toast?.message)
        }
        .navigationBarHidden(true)
        .onAppear {
            if viewModel.items.isEmpty { viewModel.load() }
        }
        .onReceive(paymentFlow.$orderChange) { change in
            guard let change, change.revision != seenPaymentRevision else { return }
            seenPaymentRevision = change.revision
            if !viewModel.items.isEmpty { Task { await viewModel.refresh() } }
        }
    }

    private var content: some View {
        LazyVStack(spacing: 16) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })

            if viewModel.isLoading && viewModel.items.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            } else if let errorMessage = viewModel.errorMessage, viewModel.items.isEmpty {
                errorState(errorMessage)
            } else if viewModel.items.isEmpty {
                Text("No payments found")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(mutedText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else {
                ForEach(viewModel.items) { item in
                    PaymentOrderCard(
                        item: item,
                        onPayAdvance: {
                            payIfDue(item.order.orderId, item.payment.advanceStage, item.payment.advancePayableNow)
                        },
                        onPayRemaining: {
                            payIfDue(item.order.orderId, .balance, item.payment.remainingPayableNow)
                        },
                        onAdditionalPay: { payAdditional(item.order.orderId, $0) }
                    ) {
                        OrderDetailsView(order: item.order)
                            .environmentObject(tabBarState)
                            .environmentObject(userSession)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(mutedText)
                .multilineTextAlignment(.center)

            Button(action: { viewModel.load() }) {
                Text("Retry")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(brandRed)
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}

// MARK: - One order's card

private struct PaymentOrderCard<Destination: View>: View {
    let item: PaymentOrderItem
    let onPayAdvance: () -> Void
    let onPayRemaining: () -> Void
    let onAdditionalPay: (AdditionalPayment) -> Void
    @ViewBuilder let orderDetails: () -> Destination

    private let darkCard = Color(red: 0.098, green: 0.110, blue: 0.114)        // #191C1D
    private let detailsBarFill = Color(red: 0.275, green: 0.275, blue: 0.275)  // #464646
    private let borderColor = Color(red: 0.718, green: 0.718, blue: 0.718)     // #B7B7B7
    private let summaryLabel = Color(red: 0.267, green: 0.267, blue: 0.267)    // #444444
    private let unpaidTotal = Color(red: 0.118, green: 0.118, blue: 0.118)     // #1E1E1E

    private var hasPaidPart: Bool {
        item.payment.advance.isPaid || item.payment.remaining.isPaid
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            orderDetailsBar
            summaryRow

            // The design shows the total bigger once something has been paid.
            OrderPaymentSection(
                model: item.payment,
                onPayAdvance: onPayAdvance,
                onPayRemaining: onPayRemaining,
                totalFontSize: hasPaidPart ? 16 : 14,
                totalColor: hasPaidPart ? detailsBarFill : unpaidTotal
            )

            AdditionalPaymentTable(payments: item.additionalPayments, onPayTap: onAdditionalPay)
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(borderColor, lineWidth: 1))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(item.order.service.lowercased().contains("visa") ? "order_globe_icon" : "order_file_text_icon")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundColor(.white)

            Text(item.order.displayServiceName)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Text("Order ID :")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.7))
                Text(item.order.orderId)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
            }
            .lineLimit(1)
            .layoutPriority(1)
        }
        .padding(16)
        .background(darkCard)
    }

    private var orderDetailsBar: some View {
        NavigationLink(destination: orderDetails()) {
            HStack {
                Text("Order Details")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(detailsBarFill)
        }
        .buttonStyle(.plain)
    }

    private var summaryRow: some View {
        HStack(alignment: .top, spacing: 12) {
            summaryColumn("Payment Status:", item.paymentStatus)
                .frame(maxWidth: .infinity, alignment: .leading)
            summaryColumn("Order Status:", item.order.status.label)
                .frame(maxWidth: .infinity, alignment: .leading)
            summaryColumn("Total:", item.totalAmount)
                .frame(minWidth: 70, alignment: .leading)
        }
        .padding(16)
    }

    private func summaryColumn(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(summaryLabel)
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(darkCard)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Previews (sample values only for Xcode previews; the app shows the real orders and payments)

#Preview("Cards") {
    let paidPart = OrderPaymentColumn.paid(amount: "₹2500", date: "10 May, 2022", time: "1:22 PM", payId: "MOJO1294845040N381")
    return NavigationStack {
        ScrollView {
            VStack(spacing: 16) {
                PaymentOrderCard(
                    item: PaymentOrderItem(
                        order: previewOrderSummary,
                        paymentStatus: "Not Paid",
                        totalAmount: "₹5000",
                        payment: OrderPaymentSectionModel(advance: .due(payLabel: "Pay ₹2500"), remaining: .due(payLabel: "Pay ₹2500"), totalPaid: "₹0")
                    ),
                    onPayAdvance: {},
                    onPayRemaining: {},
                    onAdditionalPay: { _ in }
                ) { EmptyView() }

                PaymentOrderCard(
                    item: PaymentOrderItem(
                        order: previewOrderSummary,
                        paymentStatus: "Paid",
                        totalAmount: "₹5000",
                        payment: OrderPaymentSectionModel(advance: paidPart, remaining: paidPart, totalPaid: "₹5000")
                    ),
                    onPayAdvance: {},
                    onPayRemaining: {},
                    onAdditionalPay: { _ in }
                ) { EmptyView() }
            }
            .padding(16)
        }
        .background(Color(red: 0.961, green: 0.961, blue: 0.969))
    }
}

#Preview("Screen") {
    NavigationStack {
        PaymentsView()
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
    }
}
