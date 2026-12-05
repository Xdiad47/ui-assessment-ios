import SwiftUI
import UIKit

// MARK: - OrderDetailsView
// Figma: "Order Details" (node 8395:12234) and "Facilities Included" (node 8190:3762) — the same
// screen with its "How Itzeazy Works" / "Facilities Included" segmented control flipped; both are
// built inline here as one screen with `@State private var infoTab`, not two separate files.
//
// `order` (OrderSummary) is the lightweight header handed down from MyOrdersView's list — enough to
// paint the top of the screen (ID, service name, status, placed date) instantly. Everything below
// that — price breakup, payment legs — comes from GET /orders/{id} via OrderDetailViewModel, fetched
// on appear; `detail` is nil until that lands, so the price/payment sections show a loading
// placeholder in the meantime rather than stale/fabricated numbers.
//
// The row list below the service card is 6 rows: Current Status, Order Details, Raise Ticket, Order
// Timeline, Required Documents, Contact Matrix. "Order Details" (Figma 9461:1466) is an accordion that
// opens in place; the other five push a real screen. There is no separate "Payment" row any more.
//
// Payment: the bottom of the opened "Order Details" holds the Advance / Final / Total Paid rows and the
// Additional Payment table (Views/Components/OrderPaymentRowsView.swift, Figma 9461:1960). Figma's
// sample values are never shown — it reads the real `payment` object. Every Pay button starts the
// Pine Labs flow (Payments/PaymentFlowController.swift). Same as the Android app.
struct OrderDetailsView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = OrderDetailViewModel()
    @ObservedObject private var paymentFlow = PaymentFlowController.shared
    @State private var seenPaymentRevision = 0

    @State private var isOrderDetailsExpanded = false
    @State private var infoTab: InfoTab = .howItWorks
    @State private var toast: (icon: String, message: String)? = nil

    private enum InfoTab { case howItWorks, facilities }

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let darkText = Color(red: 0.102, green: 0.102, blue: 0.102)
    private let mutedText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let dividerColor = Color(red: 0.933, green: 0.933, blue: 0.933)
    private let chevronGray = Color(red: 0.6, green: 0.6, blue: 0.6)
    private let paidGreen = Color(red: 0.298, green: 0.686, blue: 0.314)
    private let brandRed = Color.red

    // Challan-based Order Details dropdown (Figma node 8514:2172)
    private let challanCellFill = Color(red: 0.878, green: 0.878, blue: 0.878)
    private let orderTableGray = Color(red: 0.788, green: 0.788, blue: 0.788)      // #C9C9C9
    private let challanHeaderText = Color(red: 0.098, green: 0.110, blue: 0.114)
    private let challanValueDark = Color(red: 0.176, green: 0.216, blue: 0.282)
    private let challanValueMuted = Color(red: 0.290, green: 0.335, blue: 0.406)
    private let challanTotalText = Color(red: 0.102, green: 0.125, blue: 0.173)
    private let planNameText = Color(red: 0.067, green: 0.094, blue: 0.153)
    private let featureText = Color(red: 0.294, green: 0.333, blue: 0.388)
    private let checkmarkGreen = Color(red: 0.020, green: 0.588, blue: 0.412)

    private func goBack() { presentationMode.wrappedValue.dismiss() }

    private func showToast(_ icon: String, _ message: String) {
        toast = (icon, message)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if toast?.message == message { toast = nil }
        }
    }

    private func showComingSoon() {
        showToast("hourglass", "Coming soon! We're working hard to bring this to you.")
    }

    /// A column's Pay button: starts that stage's payment, or says it isn't due yet.
    private func payIfDue(_ stage: PaymentStage, _ payableNow: Bool) {
        if payableNow {
            paymentFlow.pay(orderId: order.orderId, stage: stage)
        } else {
            showToast("info.circle.fill", "This payment isn't due yet.")
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageFill.ignoresSafeArea()

                VStack(spacing: 0) {
                    OrdersFlowHeader(title: "My Orders", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

                    ScrollView(showsIndicators: false) {
                        content
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if let toast {
                    VStack {
                        Spacer()
                        ToastView(icon: toast.icon, message: toast.message)
                            .padding(.bottom, 24)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: toast?.message)
        }
        .navigationBarHidden(true)
        .onAppear {
            if viewModel.detail == nil { viewModel.load(orderId: order.orderId) }
            // Looks again at any payment of this order that had no final answer.
            paymentFlow.recover(orderId: order.orderId)
        }
        .onReceive(paymentFlow.$orderChange) { change in
            guard let change, change.orderId == order.orderId, change.revision != seenPaymentRevision else { return }
            seenPaymentRevision = change.revision
            viewModel.reload(orderId: order.orderId)
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })
                .padding(.horizontal, 16)

            orderIDCard
                .padding(.horizontal, 16)

            serviceSummaryCard
                .padding(.horizontal, 16)

            if paymentFlow.pendingOrders.contains(order.orderId) {
                PendingPaymentNotice { paymentFlow.showPending(orderId: order.orderId) }
                    .padding(.horizontal, 16)
            }

            if let errorMessage = viewModel.errorMessage, viewModel.detail == nil {
                detailErrorCard(errorMessage)
                    .padding(.horizontal, 16)
            }

            accordionList

            infoSegmentedControl
                .padding(.top, 8)

            Group {
                switch infoTab {
                case .howItWorks: howItWorksContent
                case .facilities: facilitiesIncludedContent
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
    }

    private func detailErrorCard(_ message: String) -> some View {
        HStack {
            Text(message)
                .font(Font.custom("Inter", size: 13))
                .foregroundColor(mutedText)
            Spacer(minLength: 12)
            Button(action: { viewModel.load(orderId: order.orderId) }) {
                Text("Retry")
                    .font(Font.custom("Inter-Bold", size: 13))
                    .foregroundColor(brandRed)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Order ID card

    private var orderIDCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Order ID:")
                    .font(Font.custom("Inter", size: 12))
                    .foregroundColor(mutedText)
                Text(order.orderId)
                    .font(Font.custom("Inter-Bold", size: 16))
                    .foregroundColor(darkText)
            }

            Spacer()

            Button(action: { UIPasteboard.general.string = order.orderId }) {
                Image("order_copy_icon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .foregroundColor(mutedText)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
    }

    // MARK: - Service summary card

    private var serviceSummaryCard: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(red: 0.62, green: 0.62, blue: 0.62))
                        .frame(width: 32, height: 32)
                        .overlay(
                            Image("order_file_icon")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 16, height: 16)
                        )

                    Text(order.displayServiceName)
                        .font(Font.custom("Inter-Bold", size: 15))
                        .foregroundColor(.white)
                }

                Spacer()

                Text(order.status.label)
                    .font(Font.custom("Inter", size: 11).weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(brandRed)
                    .clipShape(Capsule())
            }
            .padding(16)
            .background(darkCard)

            HStack {
                Text("Order Placed")
                    .font(Font.custom("Inter", size: 12))
                    .foregroundColor(mutedText)
                Spacer()
                Text(order.placedAtDate.map(Self.placedDateFormatter.string(from:)) ?? order.placedAt)
                    .font(Font.custom("Inter", size: 13).weight(.medium))
                    .foregroundColor(darkText)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
    }

    // MARK: - Accordion row list

    // The rows read as one list while everything is closed. An opened section (Order Details or
    // Order Details) is lifted out as its own card with a gap above and below, so it is easy to tell apart
    // from its neighbours. Same as the Android app.
    private enum ListRow: CaseIterable {
        case currentStatus, orderDetails, raiseTicket, orderTimeline, requiredDocuments, contactMatrix
    }

    private func isOpen(_ listRow: ListRow) -> Bool {
        switch listRow {
        case .orderDetails: return isOrderDetailsExpanded
        default: return false
        }
    }

    /// The rows split into cards: each opened section alone, neighbouring closed rows together.
    private var listGroups: [[ListRow]] {
        var groups: [[ListRow]] = []
        var closed: [ListRow] = []
        for listRow in ListRow.allCases {
            if isOpen(listRow) {
                if !closed.isEmpty {
                    groups.append(closed)
                    closed = []
                }
                groups.append([listRow])
            } else {
                closed.append(listRow)
            }
        }
        if !closed.isEmpty { groups.append(closed) }
        return groups
    }

    private var accordionList: some View {
        VStack(spacing: 14) {
            ForEach(listGroups, id: \.self) { group in
                let radius: CGFloat = group.contains(where: isOpen) ? 12 : 16
                VStack(spacing: 0) {
                    ForEach(group, id: \.self) { listRowView($0) }
                }
                // No white backdrop on the card itself: every row and every expanded block paints its
                // own background.
                .overlay(RoundedRectangle(cornerRadius: radius).stroke(strokeColor.opacity(0.4), lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: radius))
                .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
            }
        }
        .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func listRowView(_ listRow: ListRow) -> some View {
        switch listRow {
        case .currentStatus:
            NavigationLink(
                destination: OrderCurrentStatusView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(title: "Current Status")
            }
            .buttonStyle(.plain)

        case .orderDetails:
            orderDetailsAccordionRow

            if isOrderDetailsExpanded {
                orderDetailsExpandedContent
            }

        case .raiseTicket:
            NavigationLink(
                destination: OrderRaiseTicketView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_ticket_icon", title: "Raise Ticket")
            }
            .buttonStyle(.plain)

        case .orderTimeline:
            NavigationLink(
                destination: OrderTimelineView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_calendar_icon", title: "Order Timeline")
            }
            .buttonStyle(.plain)

        case .requiredDocuments:
            NavigationLink(
                destination: OrderRequiredDocumentsView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_file_text_icon", title: "Required Documents")
            }
            .buttonStyle(.plain)

        case .contactMatrix:
            NavigationLink(
                destination: OrderContactMatrixView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_ticket_icon", title: "Contact Matrix")
            }
            .buttonStyle(.plain)
        }
    }

    private func row(icon: String? = nil, title: String) -> some View {
        HStack(spacing: 12) {
            if let icon {
                Image(icon)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundColor(darkText)
            }

            Text(title)
                .font(Font.custom("Inter-Bold", size: 15))
                .foregroundColor(darkText)

            Spacer()

            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(chevronGray)
        }
        .padding(16)
        .background(Color.white)
        .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
    }

    private var orderDetailsAccordionRow: some View {
        Button(action: { withAnimation(.easeInOut(duration: 0.2)) { isOrderDetailsExpanded.toggle() } }) {
            HStack {
                Text("Order Details")
                    .font(Font.custom("Inter-Bold", size: 15))
                    .foregroundColor(darkText)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(chevronGray)
                    .rotationEffect(.degrees(isOrderDetailsExpanded ? -90 : 0))
            }
            .padding(16)
            .background(Color.white)
            .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
        }
        .buttonStyle(.plain)
    }

    private func payColumn(first: Bool) {
        guard let detail = viewModel.detail else { return }
        let model = OrderPaymentSectionModel(payment: detail.payment)
        if first {
            payIfDue(model.advanceStage, model.advancePayableNow)
        } else if !model.advance.isPaid {
            // The final payment stays disabled until the advance payment is done.
            showToast("info.circle.fill", "Please pay the advance payment first.")
        } else {
            payIfDue(.balance, model.remainingPayableNow)
        }
    }

    /// An additional payment is started by its id alone; the server decides the amount.
    private func payAdditional(_ extra: AdditionalPayment) {
        if extra.payableNow {
            paymentFlow.pay(orderId: order.orderId, stage: .additional, additionalPaymentId: extra.id)
        } else {
            showToast("info.circle.fill", "This payment isn't due yet.")
        }
    }

    /// Advance / Final / Total Paid rows and the Additional Payment table (Figma 9461:1960).
    @ViewBuilder
    private func paymentRowsBlock(_ detail: OrderDetailData) -> some View {
        VStack(spacing: 0) {
            OrderPaymentRowsView(
                model: OrderPaymentSectionModel(payment: detail.payment),
                onPayAdvance: { payColumn(first: true) },
                onPayRemaining: { payColumn(first: false) }
            )
            OrderAdditionalPaymentsView(
                payments: AdditionalPayment.rows(detail.payment.additionalPayments ?? detail.additionalPayments),
                onPayTap: payAdditional
            )
        }
    }

    // Orders whose backend response includes `challan_info` (RTO-type orders with associated
    // traffic challans) show the redesigned challan/plan-upsell/payment layout (Figma node
    // 8514:2172) instead of the plain City/Delivery/Visit/Price-Breakup rows — orders without
    // challan data (e.g. the passport reference order) keep the original layout, since that's real,
    // already-fetched data that would otherwise just disappear.
    @ViewBuilder
    private var orderDetailsExpandedContent: some View {
        if let detail = viewModel.detail {
            VStack(spacing: 0) {
                if let challanInfo = detail.challanInfo, !challanInfo.challans.isEmpty {
                    challanOrderDetailsContent(detail: detail, challanInfo: challanInfo)
                } else {
                    normalOrderDetailsContent(detail)
                }
                paymentRowsBlock(detail)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color(red: 0.961, green: 0.961, blue: 0.969))
                .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
        }
    }

    // MARK: - Regular Order Details (Figma 9461:1514)
    // A grey two-column table (City / Estimated Delivery Time / Visit, a white gap, then Price Breakup
    // and Total price) and the plan card on a grey strip. The payment rows follow (paymentRowsBlock).

    private func normalOrderDetailsContent(_ detail: OrderDetailData) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                // Only what the API sent: an empty value has no row.
                let rows = orderRows(detail)
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { infoSeparator() }
                    infoRow(label: row.label, value: row.value)
                }
                if !rows.isEmpty { infoSeparator(height: 8) }

                let hasPriceLines = !detail.details.priceBreakup.isEmpty || detail.details.totalPrice > 0
                if hasPriceLines {
                    priceBreakupRows(detail)
                }
                if detail.details.totalPrice > 0 {
                    infoSeparator()
                    infoRow(label: "Total price", values: ["₹\(detail.details.totalPrice)"], bold: true)
                }
                if hasPriceLines { infoSeparator(height: 8) }
            }
            .background(orderTableGray)

            // PlanCardRules (PaymentColumnRules.swift) decides who sees the card and its button. The
            // price and benefits are always the API's.
            if detail.showsPlanCard, let plan = detail.cardPlan {
                PlanInclusionLedgerCard(
                    planName: plan.name.isEmpty ? plan.code : plan.name,
                    inclusions: plan.benefits,
                    isPurchasable: plan.purchasable,
                    price: "₹\(plan.price)",
                    showsBuyButton: detail.canBuyPlan,
                    onBuyPlan: { paymentFlow.pay(orderId: order.orderId, stage: .premium) }
                )
                .padding(.horizontal, 11)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(orderTableGray)
            }
        }
    }

    /// City, delivery time and visit, then what was booked. A server that does not send the
    /// attestation with the order yet is asked separately (see OrderDetailViewModel).
    private func orderRows(_ detail: OrderDetailData) -> [BookingRow] {
        var booked = detail.bookingRows
        if detail.attestation == nil, let info = viewModel.attestation {
            booked = attestationRows(AttestationOrderInfo(
                destinationCountry: info.destinationCountry, purpose: info.purpose,
                pickupCity: info.pickupCity, pickupLabel: info.pickupLabel, documentLabel: info.documentLabel
            ))
        }
        let all = [
            BookingRow(label: "City", value: detail.details.city),
            BookingRow(label: "Estimated Delivery Time", value: detail.details.estimatedDelivery),
            BookingRow(label: "Visit", value: detail.details.visit)
        ] + booked
        var seen = Set<BookingRow>()
        return all.filter { !$0.value.isEmpty && seen.insert($0).inserted }
    }

    /// One price line when the order has a single price item, as drawn ("Duplicate RC : ₹4500"); an
    /// order with several price items lists each of them in full in the value column.
    @ViewBuilder
    private func priceBreakupRows(_ detail: OrderDetailData) -> some View {
        let items = detail.details.priceBreakup
        if items.count > 1 {
            infoRow(label: "Price Breakup", values: items.map { "\($0.label) : ₹\($0.amount)" })
        } else {
            infoRow(
                label: "Price Breakup",
                value: items.first.map { "\($0.label) : ₹\($0.amount)" }
                    ?? "\(order.displayServiceName) : ₹\(detail.details.totalPrice)"
            )
        }
    }

    private func infoRow(label: String, value: String) -> some View {
        infoRow(label: label, values: [value])
    }

    /// One row of the Order Details table: a regular label cell and a bold value cell, split by a
    /// white line, in the design's 135 : 225 proportions.
    private func infoRow(label: String, values: [String], bold: Bool = false) -> some View {
        WeightedColumnsLayout(weights: [135.19, 226]) {
            Text(label)
                .font(Font.custom(bold ? "Inter-Bold" : "Inter", size: 12))
                .foregroundColor(Color(red: 0.216, green: 0.255, blue: 0.318))      // #374151
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.leading, 8)
                .padding(.trailing, 9)
                .padding(.top, 8)
                .padding(.bottom, bold ? 16 : 8)
                .overlay(Rectangle().fill(Color.white).frame(width: 1), alignment: .trailing)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                    Text(value)
                        .font(Font.custom("Inter-Bold", size: 12))
                        .foregroundColor(Color(red: 0.067, green: 0.094, blue: 0.153))  // #111827
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(8)
        }
        .frame(minHeight: 32)
    }

    /// The white line (or wider gap) between the grey Order Details rows.
    private func infoSeparator(height: CGFloat = 1) -> some View {
        Rectangle().fill(Color.white).frame(height: height)
    }

    // MARK: - Challan-based Order Details (Figma node 8514:2172)

    private func challanOrderDetailsContent(detail: OrderDetailData, challanInfo: ChallanInfo) -> some View {
        VStack(spacing: 8) {
            challanTable(challanInfo.challans)

            if detail.showsPlanCard, let plan = detail.cardPlan {
                planUpsellCard(plan)
            }

            challanTotalRow(challanInfo.totalChallanAmount)

            challanPaymentFooter(challanInfo.priceToPayIncludingChallan, detail: detail)
        }
        .padding(.bottom, 8)
        .background(Color(red: 0.961, green: 0.961, blue: 0.969))
        .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
    }

    // No horizontal padding here, deliberately — accordionList already insets its whole box 16pt
    // from the screen edge, and these 3 fixed column widths (149 + 115 + 93 + 2×2pt spacing = 361)
    // are sized to exactly fill what's left inside that. Adding another .padding(.horizontal, 16)
    // around this HStack (as an earlier version did) demanded 393pt in a 361pt-wide space — the
    // overflow that pushed the whole screen's content sideways. Matches Figma's own edge-to-edge
    // table (no extra margin inside "order-details-mobile" beyond the section's own).
    private func challanTable(_ challans: [ChallanEntry]) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                challanHeaderCell("Challan No", width: 149, leading: 12, trailing: 8, alignTrailing: false)
                challanHeaderCell("City", width: 115, leading: 10, trailing: 8, alignTrailing: false)
                challanHeaderCell("Fine Amount", width: 93, leading: 8, trailing: 12, alignTrailing: true)
            }
            .clipShape(RoundedCorner(radius: 8, corners: [.topLeft, .topRight]))

            ForEach(challans) { challan in
                HStack(spacing: 2) {
                    Text(challan.challanNo)
                        .font(Font.custom("PlusJakartaSans-SemiBold", size: 11))
                        .foregroundColor(challanValueDark)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 12)
                        .padding(.trailing, 8)
                        .padding(.vertical, 12)
                        .frame(width: 149, alignment: .leading)
                        .background(challanCellFill)

                    Text(challan.city)
                        .font(Font.custom("PlusJakartaSans-Medium", size: 11))
                        .foregroundColor(challanValueMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 10)
                        .padding(.trailing, 8)
                        .padding(.vertical, 12)
                        .frame(width: 115, alignment: .leading)
                        .background(challanCellFill)

                    Text("₹ \(challan.fineAmount)")
                        .font(Font.custom("PlusJakartaSans-SemiBold", size: 11))
                        .foregroundColor(challanValueDark)
                        .padding(.leading, 8)
                        .padding(.trailing, 12)
                        .padding(.vertical, 12)
                        .frame(width: 93, alignment: .trailing)
                        .background(challanCellFill)
                }
            }
        }
        .padding(.top, 8)
    }

    private func challanHeaderCell(_ title: String, width: CGFloat, leading: CGFloat, trailing: CGFloat, alignTrailing: Bool) -> some View {
        Text(title)
            .font(Font.custom("PlusJakartaSans-Bold", size: 12))
            .foregroundColor(challanHeaderText)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.leading, leading)
            .padding(.trailing, trailing)
            .padding(.vertical, 10)
            .frame(width: width, alignment: alignTrailing ? .trailing : .leading)
            .background(challanCellFill)
    }

    // Figma shows one highlighted plan card (Premium) rather than the full 3-plan list — picks the
    // `most_popular` plan from the already-fetched `detail.plans`, falling back to the first plan if
    // none is flagged. Name, price, benefits and purchasable are all the API's. This flat row is the
    // challan layout's plan card; the regular layout uses PlanInclusionLedgerCard.
    private func planUpsellCardContent(_ plan: OrderPlan) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(plan.name.uppercased())
                    .font(Font.custom("Inter-Bold", size: 9))
                    .tracking(0.45)
                    .foregroundColor(brandRed)
                Text("₹\(plan.price)")
                    .font(Font.custom("Inter-Bold", size: 14))
                    .tracking(-0.42)
                    .foregroundColor(planNameText)
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach(plan.benefits, id: \.self) { benefit in
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(checkmarkGreen)
                        Text(benefit)
                            .font(Font.custom("Inter", size: 10))
                            .foregroundColor(featureText)
                    }
                }
            }

            Spacer(minLength: 0)

            if plan.purchasable {
                Button(action: showComingSoon) {
                    Text("Buy Plan")
                        .font(Font.custom("Inter-Semi_Bold", size: 10))
                        .foregroundColor(.white)
                        .frame(width: 59, height: 26)
                        .background(brandRed)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 17)
        .frame(height: 68)
        .frame(maxWidth: .infinity)
    }

    // Challan layout (Figma node 8514:2172): flat gray row, edge-to-edge like the challan table
    // above it — no rounding, no margin.
    private func planUpsellCard(_ plan: OrderPlan) -> some View {
        planUpsellCardContent(plan)
            .background(challanCellFill)
    }

    private func challanTotalRow(_ total: Int) -> some View {
        HStack(spacing: 0) {
            Text("Total Challan Amount")
                .font(Font.custom("PlusJakartaSans-Bold", size: 12))
                .foregroundColor(challanTotalText)
                .padding(12)
                .frame(width: 200, alignment: .leading)
                .background(challanCellFill)
                .clipShape(RoundedCorner(radius: 8, corners: [.bottomLeft]))

            Text("₹ \(total)")
                .font(Font.custom("PlusJakartaSans-ExtraBold", size: 12))
                .foregroundColor(challanTotalText)
                .padding(.leading, 12)
                .padding(.trailing, 38)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .background(challanCellFill)
                .clipShape(RoundedCorner(radius: 8, corners: [.bottomRight]))
        }
    }

    private func challanPaymentFooter(_ priceToPay: Int, detail: OrderDetailData) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text("Price to pay including challan")
                    .font(Font.custom("PlusJakartaSans-Medium", size: 12))
                    .foregroundColor(challanValueMuted)
                Spacer()
                Text("(₹ \(priceToPay))")
                    .font(Font.custom("PlusJakartaSans-ExtraBold", size: 14))
                    .foregroundColor(darkText)
            }

            Button(action: { payDue(detail) }) {
                HStack {
                    Text(detail.payment.isFullyPaid ? "Paid ✓" : "Pay now")
                        .font(Font.custom("PlusJakartaSans-Bold", size: 14))
                        .foregroundColor(.white)
                    Spacer()
                    if !detail.payment.isFullyPaid {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(detail.payment.isFullyPaid ? paidGreen : brandRed)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .disabled(detail.payment.isFullyPaid)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .background(challanCellFill)
    }

    /// The general "Pay Now": whatever the order is waiting for (the backend decides the amount).
    private func payDue(_ detail: OrderDetailData) {
        paymentFlow.pay(orderId: order.orderId, stage: detail.payment.dueStage(amountDueType: detail.amountDueType))
    }

    // MARK: - Segmented control

    private var infoSegmentedControl: some View {
        HStack(spacing: 4) {
            segmentButton(title: "How Itzeazy Works", isSelected: infoTab == .howItWorks) { infoTab = .howItWorks }
            segmentButton(title: "Facilities Included", isSelected: infoTab == .facilities) { infoTab = .facilities }
        }
        .padding(4)
        .background(Color.white)
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
        .padding(.horizontal, 16)
    }

    private func segmentButton(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Font.custom("Inter-Bold", size: 15))
                .foregroundColor(isSelected ? .white : darkText)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(isSelected ? brandRed : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - How Itzeazy Works

    private struct WorkStep {
        let number: Int
        let title: String
    }

    private let howItWorksSteps: [WorkStep] = [
        WorkStep(number: 1, title: "Choose Location"),
        WorkStep(number: 2, title: "Book Service"),
        WorkStep(number: 3, title: "Upload Documents"),
        WorkStep(number: 4, title: "Sit back & Relax")
    ]

    private var howItWorksContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("How Itzeazy Works")
                .font(Font.custom("PlusJakartaSans-Bold", size: 18))
                .foregroundColor(darkText)
                .overlay(Rectangle().fill(brandRed).frame(height: 2), alignment: .bottom)
                .fixedSize()

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(howItWorksSteps.enumerated()), id: \.element.number) { index, step in
                    HStack(alignment: .top, spacing: 24) {
                        VStack(spacing: 0) {
                            Circle()
                                .fill(brandRed)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Text("\(step.number)")
                                        .font(Font.custom("Inter", size: 12).weight(.semibold))
                                        .foregroundColor(.white)
                                )

                            if index < howItWorksSteps.count - 1 {
                                Rectangle()
                                    .fill(brandRed.opacity(0.3))
                                    .frame(width: 2)
                            }
                        }

                        Text(step.title)
                            .font(Font.custom("PlusJakartaSans-Bold", size: 16))
                            .foregroundColor(darkText)
                            .padding(.bottom, index < howItWorksSteps.count - 1 ? 24 : 0)

                        Spacer(minLength: 0)
                    }
                }
            }

            Image("order_how_it_works")
                .resizable()
                .scaledToFill()
                .frame(height: 192)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(24)
        .background(Color(red: 0.961, green: 0.961, blue: 0.969))
        .clipShape(RoundedRectangle(cornerRadius: 40))
    }

    // MARK: - Facilities Included

    private struct FacilityStep {
        let icon: String
        let label: String
        let title: String
    }

    private let facilitySteps: [FacilityStep] = [
        FacilityStep(icon: "order_phone_call_icon", label: "Step 1", title: "Free Consultation"),
        FacilityStep(icon: "order_truck_icon", label: "Step 2", title: "Free Pickup & Dispatch"),
        FacilityStep(icon: "order_handshake_icon", label: "Step 3", title: "Dedicated Relationship Manager"),
        FacilityStep(icon: "order_file_signature_icon", label: "Step 4", title: "Proper Documentation Support"),
        FacilityStep(icon: "order_refresh_icon", label: "Step 5", title: "Update at Each Stage of Process")
    ]

    private var facilitiesIncludedContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(facilitySteps.enumerated()), id: \.element.title) { index, step in
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(brandRed)
                            .frame(width: 32, height: 32)
                            .overlay(
                                Image(step.icon)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 20, height: 20)
                            )

                        if index < facilitySteps.count - 1 {
                            Rectangle()
                                .fill(brandRed)
                                .frame(width: 2)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(step.label.uppercased())
                            .font(Font.custom("Inter-Bold", size: 10))
                            .foregroundColor(brandRed)
                        Text(step.title)
                            .font(Font.custom("Inter-Bold", size: 14))
                            .foregroundColor(Color(red: 0.067, green: 0.094, blue: 0.153))
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(red: 0.961, green: 0.961, blue: 0.969))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.bottom, index < facilitySteps.count - 1 ? 32 : 0)
                }
            }
        }
    }

    private static let placedDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM yy  hh:mm a"
        return formatter
    }()
}

#Preview {
    NavigationView {
        OrderDetailsView(order: previewOrderSummary)
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
    }
}
