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
// The row list below the service card is 7 rows: Current Status, Order Details, Contact Matrix,
// Raise Ticket, Order Timeline, Required Documents, Payment. In Figma every row shares the same
// "accordion-collapsed" component name, but only "Order Details" and "Payment" actually behave like
// an accordion (each has its own capture — nodes 8190:5247 and 8190:4063 — showing the collapsed row
// AND its expanded content together with no header/status-bar chrome of its own) — Current Status,
// Contact Matrix and Raise Ticket each have a full standalone screen capture with their own header,
// so those three push a real screen instead; Order Timeline and Required Documents do too.
//
// Payment: Figma's sample showed a fabricated "already paid" advance. Real data replaces that
// entirely — both the "Amount to Pay" button in the Order Details accordion and the Payment
// accordion itself read `OrderPaymentInfo.nextPayableLeg` (Models/OrdersAPIModels.swift), which only
// ever reports "Paid" when a leg's own `paid` flag says so, and only shows an active Pay button when
// `payable_now` says so — never inferred or assumed.
struct OrderDetailsView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = OrderDetailViewModel()

    @State private var isOrderDetailsExpanded = false
    @State private var isPaymentExpanded = false
    @State private var infoTab: InfoTab = .howItWorks
    @State private var showComingSoonToast = false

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
    private let challanHeaderText = Color(red: 0.098, green: 0.110, blue: 0.114)
    private let challanValueDark = Color(red: 0.176, green: 0.216, blue: 0.282)
    private let challanValueMuted = Color(red: 0.290, green: 0.335, blue: 0.406)
    private let challanTotalText = Color(red: 0.102, green: 0.125, blue: 0.173)
    private let planNameText = Color(red: 0.067, green: 0.094, blue: 0.153)
    private let featureText = Color(red: 0.294, green: 0.333, blue: 0.388)
    private let checkmarkGreen = Color(red: 0.020, green: 0.588, blue: 0.412)

    private func goBack() { presentationMode.wrappedValue.dismiss() }

    private func showComingSoon() {
        showComingSoonToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { showComingSoonToast = false }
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

                if showComingSoonToast {
                    VStack {
                        Spacer()
                        ToastView(icon: "hourglass", message: "Coming soon! We're working hard to bring this to you.")
                            .padding(.bottom, 24)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showComingSoonToast)
        }
        .navigationBarHidden(true)
        .onAppear {
            if viewModel.detail == nil { viewModel.load(orderId: order.orderId) }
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

    private var accordionList: some View {
        VStack(spacing: 0) {
            NavigationLink(
                destination: OrderCurrentStatusView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(title: "Current Status")
            }
            .buttonStyle(.plain)

            orderDetailsAccordionRow

            if isOrderDetailsExpanded {
                orderDetailsExpandedContent
            }

            NavigationLink(
                destination: OrderContactMatrixView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_ticket_icon", title: "Contact Matrix")
            }
            .buttonStyle(.plain)

            NavigationLink(
                destination: OrderRaiseTicketView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_ticket_icon", title: "Raise Ticket")
            }
            .buttonStyle(.plain)

            NavigationLink(
                destination: OrderTimelineView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_calendar_icon", title: "Order Timeline")
            }
            .buttonStyle(.plain)

            NavigationLink(
                destination: OrderRequiredDocumentsView(order: order)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
            ) {
                row(icon: "order_file_text_icon", title: "Required Documents")
            }
            .buttonStyle(.plain)

            paymentAccordionRow

            if isPaymentExpanded {
                paymentExpandedContent
            }
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(strokeColor.opacity(0.4), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 2)
        .padding(.horizontal, 16)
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
                    .rotationEffect(.degrees(isOrderDetailsExpanded ? 90 : 0))
            }
            .padding(16)
            .background(Color.white)
            .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
        }
        .buttonStyle(.plain)
    }

    // Orders whose backend response includes `challan_info` (RTO-type orders with associated
    // traffic challans) show the redesigned challan/plan-upsell/payment layout (Figma node
    // 8514:2172) instead of the plain City/Delivery/Visit/Price-Breakup rows — orders without
    // challan data (e.g. the passport reference order) keep the original layout, since that's real,
    // already-fetched data that would otherwise just disappear.
    @ViewBuilder
    private var orderDetailsExpandedContent: some View {
        if let detail = viewModel.detail {
            if let challanInfo = detail.challanInfo, !challanInfo.challans.isEmpty {
                challanOrderDetailsContent(detail: detail, challanInfo: challanInfo)
            } else {
                VStack(spacing: 0) {
                    expandedRow(label: "City", value: detail.details.city.isEmpty ? "—" : detail.details.city)
                    expandedRow(label: "Estimated Delivery Time", value: detail.details.estimatedDelivery)
                    expandedRow(label: "Visit", value: detail.details.visit)

                    ForEach(detail.details.priceBreakup) { item in
                        expandedRow(label: item.label, value: "₹\(item.amount)")
                    }

                    expandedRow(label: "Total Price", value: "₹\(detail.details.totalPrice)", emphasized: true)

                    payNextLegRow(detail.payment)
                }
                .background(Color(red: 0.961, green: 0.961, blue: 0.969))
                .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color(red: 0.961, green: 0.961, blue: 0.969))
                .overlay(Rectangle().frame(height: 1).foregroundColor(dividerColor), alignment: .bottom)
        }
    }

    // MARK: - Challan-based Order Details (Figma node 8514:2172)

    private func challanOrderDetailsContent(detail: OrderDetailData, challanInfo: ChallanInfo) -> some View {
        VStack(spacing: 8) {
            challanTable(challanInfo.challans)

            if let plan = detail.plans.first(where: { $0.mostPopular }) ?? detail.plans.first {
                planUpsellCard(plan)
            }

            challanTotalRow(challanInfo.totalChallanAmount)

            challanPaymentFooter(challanInfo.priceToPayIncludingChallan)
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
    // none is flagged. Per explicit instruction, the price shown is a fixed "₹ 4500", not
    // `plan.price` — everything else here (name, benefits, purchasable) is live from the API.
    private func planUpsellCard(_ plan: OrderPlan) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(plan.name.uppercased())
                    .font(Font.custom("Inter-Bold", size: 9))
                    .tracking(0.45)
                    .foregroundColor(brandRed)
                Text("₹ 4500")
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

    private func challanPaymentFooter(_ priceToPay: Int) -> some View {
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

            Button(action: showComingSoon) {
                HStack {
                    Text("Pay now")
                        .font(Font.custom("PlusJakartaSans-Bold", size: 14))
                        .foregroundColor(.white)
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(brandRed)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .background(challanCellFill)
    }

    @ViewBuilder
    private func payNextLegRow(_ payment: OrderPaymentInfo) -> some View {
        if let next = payment.nextPayableLeg {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Amount to Pay")
                        .font(Font.custom("Inter", size: 12))
                        .foregroundColor(mutedText)
                    Text("₹\(next.leg.amount) (\(next.label))")
                        .font(Font.custom("Inter-ExtraBold", size: 18))
                        .foregroundColor(darkText)
                }

                Spacer()

                if next.leg.payableNow {
                    Button(action: showComingSoon) {
                        HStack(spacing: 4) {
                            Text("Pay Now")
                            Image(systemName: "arrow.right")
                                .font(.system(size: 13, weight: .bold))
                        }
                        .font(Font.custom("Inter-Bold", size: 15))
                        .foregroundColor(.white)
                        .frame(width: 140, height: 48)
                        .background(brandRed)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("Not payable yet")
                        .font(Font.custom("Inter-Semi_Bold", size: 13))
                        .foregroundColor(mutedText)
                }
            }
            .padding(12)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(paidGreen)
                Text("Fully paid")
                    .font(Font.custom("Inter-Bold", size: 15))
                    .foregroundColor(paidGreen)
                Spacer()
            }
            .padding(12)
        }
    }

    private func expandedRow(label: String, value: String, emphasized: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(Font.custom("Inter", size: 13))
                .foregroundColor(mutedText)
            Spacer()
            Text(value)
                .font(Font.custom("Inter-Bold", size: emphasized ? 15 : 13))
                .foregroundColor(darkText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(Rectangle().frame(height: 1).foregroundColor(.white), alignment: .bottom)
    }

    private var paymentAccordionRow: some View {
        let payment = viewModel.detail?.payment
        let isPaid = payment?.nextPayableLeg == nil && payment != nil
        return Button(action: { withAnimation(.easeInOut(duration: 0.2)) { isPaymentExpanded.toggle() } }) {
            HStack(spacing: 12) {
                Image("order_credit_card_icon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .foregroundColor(darkText)

                Text("Payment")
                    .font(Font.custom("Inter-Bold", size: 15))
                    .foregroundColor(darkText)

                Text(isPaid ? "Paid" : "Pending")
                    .font(Font.custom("Inter", size: 10))
                    .foregroundColor(isPaid ? paidGreen : mutedText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(red: 0.961, green: 0.961, blue: 0.969))
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Spacer()

                Text("₹ \(payment?.total ?? 0)")
                    .font(Font.custom("Inter-Bold", size: 14))
                    .foregroundColor(darkText)

                Image(systemName: isPaymentExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(chevronGray)
            }
            .padding(16)
            .background(Color.white)
            .overlay(isPaymentExpanded ? Rectangle().frame(height: 1).foregroundColor(dividerColor) : nil, alignment: .bottom)
        }
        .buttonStyle(.plain)
    }

    // The old mock always rendered a 3-column Advance/Remaining/Total layout, since Figma's only
    // sample was a split-payment order. The real reference order is mode "full" — no advance/balance
    // split at all — so this renders differently depending on what the backend actually sent: a
    // single-leg summary for "full" mode, or the 3-column breakdown when advance/balance legs are
    // present. Paid/pending/payable states all come straight from PaymentLegInfo.paid /
    // .payableNow — never inferred.
    @ViewBuilder
    private var paymentExpandedContent: some View {
        if let payment = viewModel.detail?.payment {
            VStack(spacing: 16) {
                if payment.advance != nil || payment.balance != nil {
                    HStack {
                        columnHeader("Advance Payment")
                        columnHeader("Remaining Payment")
                        columnHeader("Total Paid")
                    }

                    HStack(alignment: .center) {
                        legColumn(label: "Advance Payment", leg: payment.advance)
                            .frame(maxWidth: .infinity)
                        legColumn(label: "Remaining Payment", leg: payment.balance)
                            .frame(maxWidth: .infinity)
                        Text("₹ \(payment.paid)")
                            .font(Font.custom("Inter-Bold", size: 12))
                            .foregroundColor(darkText)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    legColumn(label: "Full Payment", leg: payment.full)
                        .frame(maxWidth: .infinity)

                    HStack {
                        Text("Total Paid")
                            .font(Font.custom("Inter", size: 12))
                            .foregroundColor(mutedText)
                        Spacer()
                        Text("₹ \(payment.paid) / ₹ \(payment.total)")
                            .font(Font.custom("Inter-Bold", size: 13))
                            .foregroundColor(darkText)
                    }
                }
            }
            .padding(12)
            .background(Color(red: 0.973, green: 0.973, blue: 0.973))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(16)
            .background(Color.white)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(24)
                .background(Color.white)
        }
    }

    @ViewBuilder
    private func legColumn(label: String, leg: PaymentLegInfo?) -> some View {
        VStack(spacing: 8) {
            if let leg {
                if leg.paid {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(paidGreen)
                        Text("Paid")
                            .font(Font.custom("Inter-Bold", size: 12))
                            .foregroundColor(paidGreen)
                    }
                } else {
                    pendingBadge
                    if leg.payableNow {
                        Button(action: showComingSoon) {
                            Text("Pay ₹\(leg.amount)")
                                .font(Font.custom("Inter-Bold", size: 11))
                                .foregroundColor(.white)
                                .frame(width: 90, height: 36)
                                .background(brandRed)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("—")
                    .font(Font.custom("Inter", size: 12))
                    .foregroundColor(mutedText)
            }
        }
    }

    private var pendingBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(mutedText)
                .frame(width: 8, height: 8)
            Text("Pending")
                .font(Font.custom("Inter-Bold", size: 12))
                .foregroundColor(mutedText)
        }
    }

    private func columnHeader(_ title: String) -> some View {
        Text(title)
            .font(Font.custom("Inter", size: 11))
            .foregroundColor(mutedText)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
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
