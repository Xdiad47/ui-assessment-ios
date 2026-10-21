import SwiftUI

// MARK: - OrderTimelineView
// Figma: "Order Timeline" (node 8190:4181) — pushed from Order Details' "Order Timeline" row. A
// read-only journey log, now backed by GET /orders/{id}/timeline (OrderTimelineViewModel) instead of
// a hardcoded 12-step mock. Unlike Current Status, timeline events carry a real timestamp (`at`) and
// an optional `message` when the backend has one — both are shown when present, since that's genuine
// data the old Figma mock never had a slot for.
struct OrderTimelineView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = OrderTimelineViewModel()

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let darkText = Color(red: 0.102, green: 0.102, blue: 0.102)
    private let mutedText = Color(red: 0.557, green: 0.557, blue: 0.576)
    private let activeRed = Color(red: 1.0, green: 0.231, blue: 0.188)
    private let lineColor = Color(red: 0.898, green: 0.898, blue: 0.918)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)

    private func goBack() { presentationMode.wrappedValue.dismiss() }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageFill.ignoresSafeArea()

                VStack(spacing: 0) {
                    OrdersFlowHeader(title: "Order Timeline", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

                    ScrollView(showsIndicators: false) {
                        content
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .navigationBarHidden(true)
        .onAppear {
            if viewModel.timeline == nil { viewModel.load(orderId: order.orderId) }
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })

            summaryCard

            journeyCard
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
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

                Text(order.displayServiceName)
                    .font(Font.custom("Inter-Bold", size: 16))
                    .foregroundColor(.white)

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
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private var journeyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Order Journey")
                .font(Font.custom("Inter-Bold", size: 17))
                .foregroundColor(darkText)
                .padding(16)

            Rectangle()
                .fill(strokeColor.opacity(0.4))
                .frame(height: 1)

            Group {
                if let events = viewModel.timeline?.events {
                    VStack(spacing: 0) {
                        ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                            timelineRow(event, isLast: index == events.count - 1)
                        }
                    }
                    .padding(16)
                } else if let errorMessage = viewModel.errorMessage {
                    VStack(spacing: 12) {
                        Text(errorMessage)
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
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(40)
                }
            }
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(strokeColor.opacity(0.53), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private func timelineRow(_ event: TimelineEvent, isLast: Bool) -> some View {
        let isCurrent = event.state == "current"
        let eventDate = event.at.flatMap { ISO8601DateFormatter().date(from: $0) }

        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(isCurrent ? "order_timeline_dot_active" : "order_timeline_dot_inactive")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)

                if !isLast {
                    Rectangle()
                        .fill(lineColor)
                        .frame(width: 2, height: 20)
                }
            }
            .frame(width: 36)

            VStack(alignment: .leading, spacing: 6) {
                Text(event.label)
                    .font(Font.custom("Inter-Semi_Bold", size: 15))
                    .foregroundColor(isCurrent ? darkText : mutedText)

                HStack(spacing: 6) {
                    if isCurrent {
                        Text("Current")
                            .font(Font.custom("Inter-Semi_Bold", size: 11))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(activeRed)
                            .clipShape(Capsule())
                    } else {
                        // The badge above already says "Current" for that one event — repeating
                        // the same word as plain text next to it would read as a typo, not status.
                        Text(event.state.capitalized)
                            .font(Font.custom("Inter", size: 11))
                            .foregroundColor(darkText)
                    }
                }

                if let eventDate {
                    Text(Self.eventDateFormatter.string(from: eventDate))
                        .font(Font.custom("Inter", size: 11))
                        .foregroundColor(mutedText)
                }

                if let message = event.message, !message.isEmpty {
                    Text(message)
                        .font(Font.custom("Inter", size: 12))
                        .foregroundColor(mutedText)
                }
            }
            .padding(.bottom, isLast ? 0 : 20)

            Spacer(minLength: 0)
        }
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

    private static let eventDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, yyyy · hh:mm a"
        return formatter
    }()
}

#Preview {
    NavigationView {
        OrderTimelineView(order: previewOrderSummary)
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
    }
}
