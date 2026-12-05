import SwiftUI

// MARK: - OrderCurrentStatusView
// Figma: "Current Status" (node 8190:3921) — pushed from Order Details' "Current Status" row. Shows
// the order's full stage list with per-stage action buttons, now backed by GET /orders/{id}/status
// (OrderStatusViewModel) instead of a hardcoded 13-step mock — the stage list, which stage is
// "current", each stage's button label, and whether that button is actually tappable right now
// (`action.enabled`) all come straight from the API. An enabled "pay" action starts the payment flow;
// document upload, pickup and delivery address actions open their own screens (OrderStepTarget); any
// other shows the coming-soon toast. A disabled action renders as plain text, not a button, so it
// doesn't imply it's tappable.
struct OrderCurrentStatusView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @StateObject private var viewModel = OrderStatusViewModel()
    @ObservedObject private var paymentFlow = PaymentFlowController.shared
    @State private var seenPaymentRevision = 0
    @State private var showComingSoonToast = false
    @State private var step: OrderStepTarget = .notBuilt
    @State private var showStep = false
    @State private var stepMessage: String? = nil

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let darkText = Color(red: 0.102, green: 0.102, blue: 0.102)
    private let mutedText = Color(red: 0.557, green: 0.557, blue: 0.576)
    private let activeRed = Color(red: 1.0, green: 0.231, blue: 0.188)
    private let activeGreenFill = Color(red: 0.878, green: 1.0, blue: 0.886)
    private let inactivePillFill = Color(red: 0.949, green: 0.949, blue: 0.969)
    private let inactivePillText = Color(red: 0.235, green: 0.235, blue: 0.263)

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
                    OrdersFlowHeader(title: "Current Status", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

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
        .dummyToast($stepMessage)
        .background(
            NavigationLink(destination: stepScreen, isActive: $showStep) { EmptyView() }
                .hidden()
        )
        .onChange(of: showStep) { _, shown in
            // Coming back from a step: the order may have moved on.
            if !shown { viewModel.reload(orderId: order.orderId) }
        }
        .onAppear {
            if viewModel.status == nil { viewModel.load(orderId: order.orderId) }
        }
        .onReceive(paymentFlow.$orderChange) { change in
            guard let change, change.orderId == order.orderId, change.revision != seenPaymentRevision else { return }
            seenPaymentRevision = change.revision
            viewModel.reload(orderId: order.orderId)
        }
    }

    @ViewBuilder
    private var stepScreen: some View {
        switch step {
        case .uploadDocuments:
            OrderUploadDocumentsView(orderId: order.orderId) { stepMessage = $0 }
                .environmentObject(tabBarState)
        case .pickup:
            OrderAddressFormView(orderId: order.orderId, purpose: .pickup) { stepMessage = $0 }
                .environmentObject(tabBarState)
        case .deliveryAddress:
            OrderAddressFormView(orderId: order.orderId, purpose: .delivery) { stepMessage = $0 }
                .environmentObject(tabBarState)
        case .pay, .notBuilt:
            EmptyView()
        }
    }

    private func open(_ target: OrderStepTarget) {
        switch target {
        case .pay:
            // The backend decides which stage is due.
            paymentFlow.pay(orderId: order.orderId, stage: nil)
        case .notBuilt:
            showComingSoon()
        case .uploadDocuments, .pickup, .deliveryAddress:
            step = target
            showStep = true
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            summaryCard
                .padding(.horizontal, 16)

            VStack(spacing: 0) {
                Text("All Status of my order")
                    .font(Font.custom("Inter", size: 15).weight(.medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .frame(height: 43)
                    .background(Color(red: 0.275, green: 0.275, blue: 0.275))

                Group {
                    if let stages = viewModel.status?.stages {
                        VStack(spacing: 12) {
                            ForEach(stages) { stage in
                                stepRow(stage)
                            }
                        }
                        .padding(16)
                    } else if let errorMessage = viewModel.errorMessage {
                        statusErrorState(errorMessage)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(40)
                    }
                }
                .background(pageFill)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
    }

    private func statusErrorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text(message)
                .font(Font.custom("Inter", size: 13))
                .foregroundColor(mutedText)
                .multilineTextAlignment(.center)
            Button(action: { viewModel.load(orderId: order.orderId) }) {
                Text("Retry")
                    .font(Font.custom("Inter-Bold", size: 13))
                    .foregroundColor(activeRed)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }

    private var summaryCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(red: 0.62, green: 0.62, blue: 0.62))
                    .frame(width: 32, height: 32)
                    .overlay(
                        Image("order_id_card_icon")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(order.displayServiceName)
                        .font(Font.custom("Inter-Bold", size: 16))
                        .foregroundColor(.white)
                }

                Spacer(minLength: 8)

                (
                    Text("Order ID: ")
                    + Text(order.orderId).font(Font.custom("Inter-Bold", size: 12))
                )
                .font(Font.custom("Inter", size: 12))
                .foregroundColor(.white)
            }
            .padding(16)
            .background(darkCard)

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Current Status")
                        .font(Font.custom("Inter", size: 11))
                        .foregroundColor(mutedText)
                    Text(order.status.label)
                        .font(Font.custom("Inter-Semi_Bold", size: 13))
                        .foregroundColor(activeRed)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 4) {
                    Text("Order Date")
                        .font(Font.custom("Inter", size: 11))
                        .foregroundColor(mutedText)
                    Text(order.placedAtDate.map(Self.dateOnlyFormatter.string(from:)) ?? order.placedAt)
                        .font(Font.custom("Inter-Bold", size: 13))
                        .foregroundColor(darkText)
                    if let date = order.placedAtDate {
                        Text(Self.timeOnlyFormatter.string(from: date))
                            .font(Font.custom("Inter", size: 12))
                            .foregroundColor(mutedText)
                    }
                }
            }
            .padding(16)
        }
        .background(Color.white)
        .overlay(Rectangle().frame(height: 1).foregroundColor(Color(red: 0.72, green: 0.72, blue: 0.72)), alignment: .bottom)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private func stepRow(_ stage: OrderStage) -> some View {
        let isCurrent = stage.state == "current"
        let isCompleted = stage.state == "completed"
        let isDone = isCurrent || isCompleted

        return HStack(spacing: 12) {
            Image(isDone ? "order_step_check_icon" : "order_step_circle_icon")
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)

            Text(stage.label)
                .font(Font.custom("Inter-Semi_Bold", size: 14))
                .foregroundColor(isCurrent ? activeRed : (isCompleted ? darkText : mutedText))
                .frame(maxWidth: .infinity, alignment: .leading)

            if let action = stage.action {
                if action.enabled {
                    Button(action: {
                        open(OrderStepTarget(actionType: action.type, stageKey: stage.key))
                    }) {
                        Text(action.label)
                            .font(Font.custom("Inter-Semi_Bold", size: 13))
                            .foregroundColor(isCurrent ? .white : inactivePillText)
                            .frame(width: 110, height: 36)
                            .background(isCurrent ? activeRed : inactivePillFill)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(action.label)
                        .font(Font.custom("Inter-Semi_Bold", size: 13))
                        .foregroundColor(mutedText)
                        .frame(width: 110, height: 36)
                        .background(inactivePillFill.opacity(0.5))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(16)
        .frame(minHeight: 64)
        .background(isCurrent ? activeGreenFill : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private static let dateOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, yyyy"
        return formatter
    }()

    private static let timeOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "hh:mm a"
        return formatter
    }()
}

#Preview {
    NavigationView {
        OrderCurrentStatusView(order: previewOrderSummary)
            .environmentObject(TabBarState())
    }
}
