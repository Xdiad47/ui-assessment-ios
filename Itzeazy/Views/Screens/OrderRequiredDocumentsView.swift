import SwiftUI

// MARK: - OrderRequiredDocumentsView
// Figma: "Required Documents" with the RTO Forms tab selected (node 8190:4352) and with the Sample
// Forms tab selected (node 8190:4639) — pushed from Order Details' "Required Documents" row. Now
// backed by GET /orders/{id}/required-documents (OrderRequiredDocumentsViewModel) instead of a
// hardcoded Figma-matched sample:
//  - The document checklist comes from `documents` — always empty in every sample response seen
//    (see OrderRequiredDocumentsData's defensive decode in Models/OrdersAPIModels.swift), so it shows a
//    plain "no documents listed" line rather than the old Figma mock's 5 RTO-specific rows, which
//    would misrepresent a non-RTO order.
//  - RTO Forms' "View Audio Aided Form"/"View Blank Form" buttons are now REAL links: each form
//    carries its own blank_url/audio_aided_url, opened through the same generate-web-login-token +
//    CitizenServicesWebView flow already used by ItzEazyWalletView (WebLoginViewModel). A form with
//    no audio_aided_url (most of them, per the reference) only shows the Blank Form button.
//  - Sample Forms' "View" button still shows the coming-soon toast — the reference's sample_forms
//    entries only carry a `name`, no URL at all, so there's nothing real to open yet.
struct OrderRequiredDocumentsView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @EnvironmentObject private var authGate: AuthGateController
    @StateObject private var viewModel = OrderRequiredDocumentsViewModel()
    @StateObject private var webLoginVM = WebLoginViewModel()

    @State private var docsTab: DocsTab = .rtoForms
    @State private var showComingSoonToast = false

    private enum DocsTab { case rtoForms, sampleForms }

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let darkText = Color(red: 0.102, green: 0.102, blue: 0.102)
    private let mutedText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let dividerColor = Color(red: 0.941, green: 0.941, blue: 0.941)
    private let chevronGray = Color(red: 0.6, green: 0.6, blue: 0.6)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let fieldBorder = Color(red: 0.898, green: 0.898, blue: 0.918)
    private let brandRed = Color.red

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
                    OrdersFlowHeader(title: "Required Documents", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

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
            if viewModel.documents == nil { viewModel.load(orderId: order.orderId) }
        }
        .fullScreenCover(isPresented: Binding(
            get: { webLoginVM.generatedURL != nil },
            set: { if !$0 { webLoginVM.reset() } }
        )) {
            if let url = webLoginVM.generatedURL {
                CitizenServicesWebView(
                    url: url,
                    title: webLoginVM.generatedTitle,
                    onBack: { webLoginVM.reset() },
                    showGovDisclaimer: true,
                    disclaimerServiceKey: "rto-forms"
                )
                .environmentObject(tabBarState)
                .environmentObject(authGate)
            }
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { webLoginVM.errorMessage != nil },
            set: { if !$0 { webLoginVM.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(webLoginVM.errorMessage ?? "")
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })

            summaryWithChecklistCard

            if let errorMessage = viewModel.errorMessage, viewModel.documents == nil {
                requiredDocsErrorCard(errorMessage)
            }

            segmentedControl

            Group {
                switch docsTab {
                case .rtoForms: rtoFormsContent
                case .sampleForms: sampleFormsContent
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
    }

    private func requiredDocsErrorCard(_ message: String) -> some View {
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

    // MARK: - Summary + checklist card

    private var summaryWithChecklistCard: some View {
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

            Group {
                if let documents = viewModel.documents?.documents {
                    if documents.isEmpty {
                        Text("No additional documents listed for this order.")
                            .font(Font.custom("Inter", size: 13))
                            .foregroundColor(mutedText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(documents.enumerated()), id: \.element.id) { index, doc in
                                docRow(number: index + 1, title: doc.name, showsDivider: index < documents.count - 1)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(24)
                }
            }
        }
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private func docRow(number: Int, title: String, showsDivider: Bool) -> some View {
        Button(action: showComingSoon) {
            HStack(alignment: .top, spacing: 12) {
                Text("\(number).")
                    .font(Font.custom("Inter-Semi_Bold", size: 14))
                    .foregroundColor(darkText)

                Text(title)
                    .font(Font.custom("Inter-Semi_Bold", size: 14))
                    .foregroundColor(darkText)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(chevronGray)
            }
            .padding(.vertical, 16)
            .overlay(showsDivider ? Rectangle().frame(height: 1).foregroundColor(dividerColor) : nil, alignment: .bottom)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Segmented control

    private var segmentedControl: some View {
        HStack(spacing: 4) {
            segmentButton(title: "RTO Forms", isSelected: docsTab == .rtoForms) { docsTab = .rtoForms }
            segmentButton(title: "Sample Forms", isSelected: docsTab == .sampleForms) { docsTab = .sampleForms }
        }
        .padding(4)
        .background(Color.white)
        .clipShape(Capsule())
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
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

    // MARK: - RTO Forms tab

    private var rtoFormsContent: some View {
        VStack(spacing: 0) {
            sectionHeader(title: "RTO and DL Forms")

            Group {
                if let forms = viewModel.documents?.rtoForms {
                    VStack(spacing: 0) {
                        ForEach(Array(forms.enumerated()), id: \.element.id) { index, form in
                            rtoFormCard(form, showsDivider: index < forms.count - 1)
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(24)
                }
            }
            .background(Color.white)
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(strokeColor.opacity(0.53), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.13), radius: 2, x: 0, y: 4)
    }

    private func sectionHeader(title: String) -> some View {
        HStack(spacing: 8) {
            Image("order_globe_icon")
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)

            Text(title)
                .font(Font.custom("Inter-Bold", size: 16))
                .foregroundColor(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(darkCard)
    }

    private func rtoFormCard(_ form: RTOFormEntry, showsDivider: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(form.name)
                .font(Font.custom("Inter-Bold", size: 15))
                .foregroundColor(darkText)

            HStack(spacing: 8) {
                if let audioAidedURL = form.audioAidedURL {
                    formButton(title: "View Audio Aided Form") {
                        webLoginVM.generateToken(urlString: audioAidedURL, title: "\(form.name) — Audio Aided")
                    }
                }
                if let blankURL = form.blankURL {
                    formButton(title: "View Blank Form") {
                        webLoginVM.generateToken(urlString: blankURL, title: form.name)
                    }
                } else {
                    formButton(title: "View Blank Form", action: showComingSoon)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(showsDivider ? Rectangle().frame(height: 1).foregroundColor(strokeColor.opacity(0.53)) : nil, alignment: .bottom)
    }

    private func formButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Font.custom("Inter", size: 13).weight(.medium))
                .foregroundColor(darkText)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(fieldBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sample Forms tab

    private var sampleFormsContent: some View {
        VStack(spacing: 0) {
            sectionHeader(title: "Sample Forms of RTO")

            Group {
                if let forms = viewModel.documents?.sampleForms {
                    VStack(spacing: 0) {
                        ForEach(Array(forms.enumerated()), id: \.element.id) { index, form in
                            sampleFormRow(form.name, showsDivider: index < forms.count - 1)
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(24)
                }
            }
            .background(Color.white)
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(strokeColor.opacity(0.53), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private func sampleFormRow(_ title: String, showsDivider: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(Font.custom("Inter-Bold", size: 15))
                    .foregroundColor(darkText)

                Spacer()

                Button(action: showComingSoon) {
                    HStack(spacing: 8) {
                        Text("View")
                            .font(Font.custom("Inter-Semi_Bold", size: 13))
                            .foregroundColor(brandRed)

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(brandRed)
                    }
                    .frame(width: 100, height: 36)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(brandRed, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
            }
            .padding(16)

            if showsDivider {
                Rectangle().frame(height: 1).foregroundColor(strokeColor.opacity(0.53))
            }
        }
    }
}

#Preview {
    NavigationView {
        OrderRequiredDocumentsView(order: previewOrderSummary)
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
            .environmentObject(AuthGateController())
    }
}
