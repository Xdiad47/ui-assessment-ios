import SwiftUI

// MARK: - MyOrdersView
// Figma: "My Orders" (node 8190:2594, file VCIzJueKf3MF0lXiV8nvGP) — the main order list, reached
// from the bottom tab bar's "My Orders" tab, Profile's "My Orders" row, and the hamburger drawer.
//
// Previously a thin wrapper around the live itzeazy.in orders page, loaded through a signed SSO
// WebView (CitizenServicesWebView + WebLoginViewModel) — replaced with a native screen backed by
// mock data, now backed by the real Orders List API (GET /orders?page=&limit=) via
// OrdersListViewModel / OrdersAPIService. Paginated: scrolling near the bottom of the list loads
// the next page; pulling down re-fetches page 1.
//
// `onBackToHome` keeps its original meaning/signature from the WebView version: when this screen is
// shown as a MainTabView tab or a hamburger-drawer full-screen cover, tapping back switches back to
// Home rather than literally popping a navigation stack (there often isn't one to pop). When pushed
// from Profile via NavigationLink, onBackToHome is nil and the back chevron falls back to a normal
// dismiss().
//
// "Book Service" is different: it always jumps straight to the Home tab via `tabBarState.goHome`
// (set once by MainTabView), regardless of how this screen — or any screen pushed from it, arbitrarily
// deep — was reached. That one shared property lets every "Book Service" button in the My Orders flow
// land on Home without threading a callback through every initializer in the push chain.
struct MyOrdersView: View {
    var onBackToHome: (() -> Void)? = nil

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = OrdersListViewModel()
    @ObservedObject private var paymentFlow = PaymentFlowController.shared
    @State private var seenPaymentRevision = 0
    /// An order just created from a booking screen, opened so the user can pay for it.
    @State private var createdOrder: OrderSummary? = nil
    @State private var createdOrderMessage: String? = nil

    private let pageFill = Color(red: 0.96, green: 0.96, blue: 0.96)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let darkText = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let mutedText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let brandRed = Color.red

    private func goBack() {
        if let onBackToHome {
            onBackToHome()
        } else {
            presentationMode.wrappedValue.dismiss()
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
                    .refreshable { await viewModel.refresh() }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .navigationBarHidden(true)
        .navigationDestination(isPresented: Binding(
            get: { createdOrder != nil },
            set: { if !$0 { createdOrder = nil } }
        )) {
            if let createdOrder {
                OrderDetailsView(order: createdOrder)
                    .environmentObject(tabBarState)
                    .environmentObject(userSession)
                    .dummyToast($createdOrderMessage)
            }
        }
        .dummyToast($createdOrderMessage)
        .onAppear {
            if viewModel.orders.isEmpty { viewModel.loadFirstPage() }
            openNewOrder()
        }
        .onReceive(paymentFlow.$orderChange) { change in
            guard let change, change.revision != seenPaymentRevision else { return }
            seenPaymentRevision = change.revision
            if !viewModel.orders.isEmpty { Task { await viewModel.refresh() } }
        }
    }

    private func openNewOrder() {
        guard let orderId = tabBarState.orderToOpen else { return }
        tabBarState.orderToOpen = nil
        Task {
            // If this fails the order is still at the top of the list.
            if let detail = try? await OrdersAPIService.shared.fetchOrderDetail(orderId: orderId) {
                createdOrder = detail.order
            }
            createdOrderMessage = "Order created. Tap Pay Now to pay."
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })

            allOrdersLabel

            if viewModel.isLoading && viewModel.orders.isEmpty {
                loadingState
            } else if let errorMessage = viewModel.errorMessage, viewModel.orders.isEmpty {
                errorState(errorMessage)
            } else if viewModel.orders.isEmpty {
                emptyState
            } else {
                ForEach(viewModel.orders) { order in
                    NavigationLink(
                        destination: OrderDetailsView(order: order)
                            .environmentObject(tabBarState)
                            .environmentObject(userSession)
                    ) {
                        orderCard(order)
                    }
                    .buttonStyle(.plain)
                    .onAppear { viewModel.loadNextPageIfNeeded(currentItem: order) }
                }

                if viewModel.isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
    }

    private var loadingState: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text(message)
                .font(Font.custom("Inter", size: 14))
                .foregroundColor(mutedText)
                .multilineTextAlignment(.center)

            Button(action: { viewModel.loadFirstPage() }) {
                Text("Retry")
                    .font(Font.custom("Inter-Bold", size: 14))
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

    private var emptyState: some View {
        Text("No orders yet.")
            .font(Font.custom("Inter", size: 14))
            .foregroundColor(mutedText)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
    }

    private var allOrdersLabel: some View {
        Text("All Orders")
            .font(Font.custom("PlusJakartaSans-Bold", size: 16))
            .foregroundColor(darkText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(strokeColor, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func orderCard(_ order: OrderSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                orderThumbnail(order)

                VStack(alignment: .leading, spacing: 6) {
                    Text(order.displayServiceName)
                        .font(Font.custom("Inter-Bold", size: 18))
                        .foregroundColor(darkText)

                    (
                        Text("Order ID : ")
                            .font(Font.custom("Inter", size: 14))
                        + Text(order.orderId)
                            .font(Font.custom("Inter-Bold", size: 14))
                    )
                    .foregroundColor(darkText)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                // Dummy ticket orders: the route or the stay dates, as the API words it.
                if let travel = order.travel, !travel.isEmpty {
                    orderInfoRow(label: order.travelLabel.flatMap { $0.isEmpty ? nil : $0 } ?? "Travel", value: travel)
                }
                orderInfoRow(label: "Order Status", value: order.status.label)
                orderInfoRow(label: "Order Placed", value: order.placedAtDate.map(Self.cardDateFormatter.string(from:)) ?? order.placedAt)
                orderInfoRow(label: "Total Price", value: "₹\(order.totalPrice ?? 0)")
            }

            HStack(spacing: 8) {
                Text("Get Order Details")
                    .font(Font.custom("Inter-Bold", size: 13))
                    .foregroundColor(.white)

                Spacer(minLength: 0)

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 14)
            .frame(width: 169, height: 40)
            .background(brandRed)
            .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .shadow(color: Color.black.opacity(0.08), radius: 4, x: 0, y: 0)
    }

    // The server's `service_image_url` wins. Without one, the app's own picture for the service (as on
    // Android), and the grey file icon for a service that has no picture.
    private func orderThumbnail(_ order: OrderSummary) -> some View {
        Group {
            if let urlString = order.serviceImageURL, urlString.hasPrefix("http"), let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        bundledThumbnail(order)
                    }
                }
            } else {
                bundledThumbnail(order)
            }
        }
        .frame(width: 110, height: 71)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    @ViewBuilder
    private func bundledThumbnail(_ order: OrderSummary) -> some View {
        if let name = orderThumbnailName(order) {
            // The overlay keeps a filled picture from changing the box's size.
            Color(red: 0.937, green: 0.937, blue: 0.937)
                .overlay(Image(name).resizable().scaledToFill())
                .clipped()
        } else {
            thumbnailPlaceholder
        }
    }

    private var thumbnailPlaceholder: some View {
        Rectangle()
            .fill(Color(red: 0.62, green: 0.62, blue: 0.62))
            .overlay(
                Image("order_file_icon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
            )
    }

    private func orderInfoRow(label: String, value: String) -> some View {
        (
            Text("\(label) : ")
                .font(Font.custom("Inter", size: 13))
            + Text(value)
                .font(Font.custom("Inter-Bold", size: 13))
        )
        .foregroundColor(darkText)
    }

    private static let cardDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, yyyy HH:mm:ss"
        return formatter
    }()
}

#Preview {
    NavigationView {
        MyOrdersView()
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
    }
}
