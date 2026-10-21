import SwiftUI

// MARK: - OrderContactMatrixView
// Figma: "Contact Matrix" (node 8190:4549) — pushed from Order Details' "Contact Matrix" row. A
// table of who's handling each stage of the order, now backed by GET /orders/{id}/contacts
// (OrderContactsViewModel) instead of a hardcoded Figma-matched sample. `assigned: false` entries
// show "Yet to assign" with blank email/phone, same as the old static version — that was already the
// correct real-world default for a freshly placed order, it just comes from the API now instead of
// being hand-typed.
struct OrderContactMatrixView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = OrderContactsViewModel()

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let darkText = Color(red: 0.067, green: 0.094, blue: 0.153)
    private let mutedText = Color(red: 0.557, green: 0.557, blue: 0.576)
    private let sectionFill = Color(red: 0.878, green: 0.878, blue: 0.878)
    private let borderColor = Color(red: 0.898, green: 0.906, blue: 0.922)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let linkBlue = Color(red: 0.149, green: 0.388, blue: 0.922)

    private func goBack() { presentationMode.wrappedValue.dismiss() }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageFill.ignoresSafeArea()

                VStack(spacing: 0) {
                    OrdersFlowHeader(title: "Contact Matrix", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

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
            if viewModel.contacts.isEmpty { viewModel.load(orderId: order.orderId) }
        }
    }

    private var content: some View {
        VStack(spacing: 20) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })

            if viewModel.isLoading && viewModel.contacts.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
            } else if let errorMessage = viewModel.errorMessage, viewModel.contacts.isEmpty {
                VStack(spacing: 12) {
                    Text(errorMessage)
                        .font(Font.custom("Inter", size: 13))
                        .foregroundColor(mutedText)
                        .multilineTextAlignment(.center)
                    Button(action: { viewModel.load(orderId: order.orderId) }) {
                        Text("Retry")
                            .font(Font.custom("Inter-Bold", size: 13))
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
            } else {
                tableCard
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
    }

    private var tableCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tableHeaderCell("CONTACT MATRIX", width: 149, alignLeft: true)
                tableHeaderCell("EMAIL ID", width: 110)
                tableHeaderCell("CONTACT NO.", width: 90)
            }
            .frame(height: 44)
            .background(darkCard)

            ForEach(viewModel.contacts) { contact in
                VStack(spacing: 0) {
                    Text(contact.roleLabel)
                        .font(Font.custom("Inter-Bold", size: 12))
                        .foregroundColor(darkText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(sectionFill)

                    HStack(alignment: .top, spacing: 0) {
                        Text(contact.name ?? "Yet to assign")
                            .font(Font.custom("Inter", size: 12))
                            .foregroundColor(darkText)
                            .padding(12)
                            .frame(width: 149, alignment: .leading)

                        if let email = contact.email {
                            Text(email)
                                .font(Font.custom("Inter", size: 12))
                                .foregroundColor(linkBlue)
                                .underline()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(8)
                                .frame(width: 110, alignment: .leading)
                                .overlay(Rectangle().frame(width: 1).foregroundColor(borderColor), alignment: .leading)
                        } else {
                            Color.clear.frame(width: 110, height: 1)
                                .overlay(Rectangle().frame(width: 1).foregroundColor(borderColor), alignment: .leading)
                        }

                        if let phone = contact.phone {
                            Text(phone)
                                .font(Font.custom("Inter", size: 12))
                                .foregroundColor(darkText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(8)
                                .frame(width: 90, alignment: .leading)
                                .overlay(Rectangle().frame(width: 1).foregroundColor(borderColor), alignment: .leading)
                        } else {
                            Color.clear.frame(width: 90, height: 1)
                                .overlay(Rectangle().frame(width: 1).foregroundColor(borderColor), alignment: .leading)
                        }
                    }
                    .background(Color.white)
                    .overlay(Rectangle().frame(height: 1).foregroundColor(borderColor), alignment: .bottom)
                }
            }
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(strokeColor, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .shadow(color: Color(red: 0.275, green: 0.275, blue: 0.275).opacity(0.25), radius: 24, x: 0, y: 6)
    }

    private func tableHeaderCell(_ title: String, width: CGFloat, alignLeft: Bool = false) -> some View {
        Text(title)
            .font(Font.custom("Inter-Bold", size: 10))
            .foregroundColor(.white)
            .padding(.leading, alignLeft ? 12 : 8)
            .frame(width: width, alignment: .leading)
    }
}

#Preview {
    NavigationView {
        OrderContactMatrixView(order: previewOrderSummary)
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
    }
}
