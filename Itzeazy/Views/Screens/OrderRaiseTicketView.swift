import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - OrderRaiseTicketView
// Figma: "Raise Ticket" (node 8190:4107, Issue dropdown 8190:5197) and "Tickets Raised" (populated
// 8190:4891, empty 8190:4810) — pushed from Order Details' "Raise Ticket" row. One screen with a
// segmented control, matching how Figma presents it.
//
// Now backed by 3 real endpoints via OrderTicketsViewModel: GET /tickets/issues (the Issue dropdown's
// options), GET /tickets?order_id= (Tickets Raised), POST /tickets (Submit Ticket). The Issue field
// is its own Figma component with a collapsed state (just the trigger row) and an expanded state
// showing the options inline, directly below the trigger — not a modal picker sheet like the
// dropdowns built elsewhere in this app — so it's built here as an in-place expand/collapse to match
// that specific interaction, the same treatment as Order Details' accordion row.
//
// Tickets Raised now shows real tickets for *this* order instead of the permanent empty state the
// old mock used (that was a deliberate choice because Figma's populated sample used fake unrelated
// orders and there was no submission backend — both reasons are gone now). The attachment zone opens
// the system file picker (JPG / PNG / PDF, max 10 MB) and the chosen file is sent with the ticket in
// the multipart field `attachment` — the same as the Android app. A raised ticket that has an
// attachment shows a "View Attachment" link in its table.
struct OrderRaiseTicketView: View {
    let order: OrderSummary

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var userSession: UserSessionViewModel
    @StateObject private var viewModel = OrderTicketsViewModel()
    @FocusState private var isDescriptionFocused: Bool

    @State private var selectedTab: RaiseTicketTab = .raiseTicket
    @State private var selectedIssue: TicketIssueOption?
    @State private var isIssueExpanded = false
    @State private var descriptionText = ""
    @State private var attachment: TicketAttachment?
    @State private var showFileImporter = false
    @State private var attachmentErrorMessage: String?
    @State private var showSubmittedToast = false

    private enum RaiseTicketTab { case raiseTicket, ticketsRaised }

    private let pageFill = Color(red: 0.961, green: 0.961, blue: 0.969)
    private let darkText = Color(red: 0.10, green: 0.10, blue: 0.10)
    private let placeholderGray = Color(red: 0.557, green: 0.557, blue: 0.576)
    private let fieldFill = Color(red: 0.949, green: 0.949, blue: 0.969)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let darkCard = Color(red: 0.067, green: 0.067, blue: 0.067)
    private let tableStroke = Color(red: 0.718, green: 0.718, blue: 0.718)
    private let statusStripFill = Color(red: 0.961, green: 0.961, blue: 0.961)
    private let brandRed = Color.red

    private var canSubmit: Bool {
        selectedIssue != nil && !descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !viewModel.isSubmitting
    }

    private func goBack() { presentationMode.wrappedValue.dismiss() }

    private static let maxAttachmentBytes = 10 * 1024 * 1024

    /// Reads the picked file right away (while the picker's temporary access is still open), checks
    /// the 10 MB limit the screen promises, and keeps the bytes until the ticket is submitted.
    private func handleFileImport(_ result: Result<URL, Error>) {
        let url: URL
        switch result {
        case .success(let picked):
            url = picked
        case .failure(let error):
            if (error as? CocoaError)?.code != .userCancelled {
                attachmentErrorMessage = "Couldn't open that file. Please choose another one."
            }
            return
        }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.maxAttachmentBytes else {
            attachmentErrorMessage = "That file is larger than 10 MB. Please choose a smaller one."
            return
        }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            attachmentErrorMessage = "Couldn't read that file. Please choose another one."
            return
        }
        guard data.count <= Self.maxAttachmentBytes else {
            attachmentErrorMessage = "That file is larger than 10 MB. Please choose a smaller one."
            return
        }

        let mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        attachment = TicketAttachment(name: url.lastPathComponent, data: data, mimeType: mimeType)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageFill.ignoresSafeArea()

                VStack(spacing: 0) {
                    OrdersFlowHeader(title: "Raise Ticket", safeAreaTop: proxy.safeAreaInsets.top, onBack: goBack)

                    ScrollView(showsIndicators: false) {
                        content
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { isDescriptionFocused = false }
                }

                if showSubmittedToast {
                    VStack {
                        Spacer()
                        ToastView(icon: "checkmark.circle", message: "Ticket raised successfully.")
                            .padding(.bottom, 24)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showSubmittedToast)
        }
        .navigationBarHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            tabBarState.isHidden = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            tabBarState.isHidden = false
        }
        .onDisappear {
            tabBarState.isHidden = false
        }
        .onAppear {
            viewModel.loadIssues()
            if viewModel.tickets.isEmpty { viewModel.loadTickets(orderId: order.orderId) }
        }
        .onChange(of: viewModel.didSubmit) { _, didSubmit in
            guard didSubmit else { return }
            viewModel.didSubmit = false
            selectedIssue = nil
            descriptionText = ""
            attachment = nil
            isDescriptionFocused = false
            showSubmittedToast = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { showSubmittedToast = false }
            withAnimation { selectedTab = .ticketsRaised }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image, .pdf]) { result in
            handleFileImport(result)
        }
        .alert("Attachment", isPresented: Binding(
            get: { attachmentErrorMessage != nil },
            set: { if !$0 { attachmentErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(attachmentErrorMessage ?? "")
        }
        .alert("Couldn't raise ticket", isPresented: Binding(
            get: { viewModel.submitErrorMessage != nil },
            set: { if !$0 { viewModel.submitErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.submitErrorMessage ?? "")
        }
    }

    private var content: some View {
        VStack(spacing: 16) {
            OrdersWelcomeBar(name: ordersWelcomeName(userSession), onBookService: { tabBarState.goHome() })

            segmentedControl

            switch selectedTab {
            case .raiseTicket: raiseTicketForm
            case .ticketsRaised: ticketsRaisedContent
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, max(24, tabBarState.height + 16))
    }

    private var segmentedControl: some View {
        HStack(spacing: 4) {
            segmentButton(title: "Raise Ticket", isSelected: selectedTab == .raiseTicket) { selectedTab = .raiseTicket }
            segmentButton(title: "Tickets Raised", isSelected: selectedTab == .ticketsRaised) { selectedTab = .ticketsRaised }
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

    // MARK: - Raise Ticket form

    private var raiseTicketForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Raise Support Ticket")
                    .font(Font.custom("Inter-Bold", size: 18))
                    .foregroundColor(darkText)
                Text("Submit your issue and our support team will get back to you shortly.")
                    .font(Font.custom("Inter", size: 13))
                    .foregroundColor(placeholderGray)
                    .lineSpacing(3)
            }

            fieldBlock(label: "Order ID") {
                HStack {
                    Text(order.orderId)
                        .font(Font.custom("Inter", size: 15))
                        .foregroundColor(darkText)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(fieldFill)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Issue")
                    .font(Font.custom("Inter-Semi_Bold", size: 13))
                    .foregroundColor(darkText)
                issueAccordion
            }

            fieldBlock(label: "Description") {
                descriptionField
            }

            fieldBlock(label: "Attachment") {
                attachmentZone
            }

            submitButton
        }
        .padding(20)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(strokeColor, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private func fieldBlock<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Font.custom("Inter-Semi_Bold", size: 13))
                .foregroundColor(darkText)
            content()
        }
    }

    private var issueAccordion: some View {
        VStack(spacing: 0) {
            Button(action: { withAnimation(.easeInOut(duration: 0.2)) { isIssueExpanded.toggle() } }) {
                HStack {
                    Text(selectedIssue?.label ?? "Choose Issue")
                        .font(Font.custom("Inter", size: 15))
                        .foregroundColor(selectedIssue == nil ? placeholderGray : darkText)
                    Spacer()
                    if viewModel.isLoadingIssues {
                        ProgressView()
                    } else {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(placeholderGray)
                            .rotationEffect(.degrees(isIssueExpanded ? 180 : 0))
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(fieldFill)
            }
            .buttonStyle(.plain)

            if isIssueExpanded {
                VStack(spacing: 0) {
                    ForEach(viewModel.issues) { option in
                        Button(action: {
                            selectedIssue = option
                            withAnimation(.easeInOut(duration: 0.2)) { isIssueExpanded = false }
                        }) {
                            Text(option.label)
                                .font(Font.custom("Inter", size: 15))
                                .foregroundColor(placeholderGray)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .frame(height: 52)
                                .background(Color.white)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var descriptionField: some View {
        ZStack(alignment: .bottomTrailing) {
            TextEditor(text: $descriptionText)
                .font(Font.custom("Inter", size: 15))
                .foregroundColor(darkText)
                .focused($isDescriptionFocused)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(height: 140)
                .overlay(
                    Group {
                        if descriptionText.isEmpty {
                            Text("Let us know about your issue in detail.")
                                .font(Font.custom("Inter", size: 15))
                                .foregroundColor(placeholderGray)
                                .padding(.horizontal, 16)
                                .padding(.top, 16)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .allowsHitTesting(false)
                        }
                    }
                )
                .onChange(of: descriptionText) { _, newValue in
                    if newValue.count > 500 { descriptionText = String(newValue.prefix(500)) }
                }

            Text("\(descriptionText.count) / 500")
                .font(Font.custom("Inter", size: 11))
                .foregroundColor(placeholderGray)
                .padding(.trailing, 16)
                .padding(.bottom, 10)
        }
        .frame(height: 140)
        .background(fieldFill)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var attachmentZone: some View {
        if let attachment {
            attachedFileRow(attachment)
        } else {
            attachButton
        }
    }

    private func attachedFileRow(_ attachment: TicketAttachment) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "paperclip")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(brandRed)

                VStack(alignment: .leading, spacing: 2) {
                    Text(attachment.name)
                        .font(Font.custom("Inter-Semi_Bold", size: 13))
                        .foregroundColor(darkText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Button(action: { showFileImporter = true }) {
                        Text("Tap to change file")
                            .font(Font.custom("Inter", size: 11))
                            .foregroundColor(placeholderGray)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 8)

            Button(action: { self.attachment = nil }) {
                Text("✕ Remove")
                    .font(Font.custom("Inter-Bold", size: 12))
                    .foregroundColor(brandRed)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.949, green: 0.957, blue: 0.969))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.816, green: 0.835, blue: 0.867), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var attachButton: some View {
        Button(action: { showFileImporter = true }) {
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(darkText)
                    Text("Tap to Attach File")
                        .font(Font.custom("Inter-Semi_Bold", size: 14))
                        .foregroundColor(darkText)
                }
                Text("JPG, PNG or PDF · Max 10 MB")
                    .font(Font.custom("Inter", size: 11))
                    .foregroundColor(placeholderGray)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 72)
            .background(Color(red: 0.980, green: 0.980, blue: 0.980))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color(red: 0.78, green: 0.78, blue: 0.8), style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            )
        }
        .buttonStyle(.plain)
    }

    private var submitButton: some View {
        Button(action: {
            guard let selectedIssue else { return }
            viewModel.submit(orderId: order.orderId, issueCode: selectedIssue.code, description: descriptionText, attachment: attachment)
        }) {
            HStack(spacing: 8) {
                if viewModel.isSubmitting {
                    ProgressView().tint(.white)
                }
                Text(viewModel.isSubmitting ? "Submitting…" : "Submit Ticket")
                    .font(Font.custom("Inter-Bold", size: 16))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(canSubmit ? brandRed : brandRed.opacity(0.4))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .shadow(color: brandRed.opacity(canSubmit ? 0.35 : 0), radius: 8, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(!canSubmit)
    }

    // MARK: - Tickets Raised

    @ViewBuilder
    private var ticketsRaisedContent: some View {
        if viewModel.isLoadingTickets && viewModel.tickets.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        } else if viewModel.tickets.isEmpty {
            ticketsRaisedEmptyState
        } else {
            VStack(spacing: 12) {
                ForEach(viewModel.tickets) { ticket in
                    ticketCard(ticket)
                }
            }
        }
    }

    private func ticketCard(_ ticket: TicketEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image("order_ticket_user_icon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                Text(humanize(ticket.service))
                    .font(Font.custom("PlusJakartaSans-Bold", size: 14))
                    .foregroundColor(.white)
                Spacer()
                (
                    Text("Ticket ID : ")
                    + Text(ticket.ticketId).font(Font.custom("PlusJakartaSans-Bold", size: 11))
                )
                .font(Font.custom("PlusJakartaSans-Regular", size: 11))
                .foregroundColor(.white.opacity(0.8))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(darkCard)

            HStack {
                (
                    Text("Ticket Status : ")
                    + Text(ticket.status).font(Font.custom("PlusJakartaSans-Bold", size: 11))
                )
                Spacer()
                (
                    Text("Ticket Raised : ")
                    + Text(ticket.raisedAtDate.map(Self.ticketDateFormatter.string(from:)) ?? ticket.raisedAt)
                        .font(Font.custom("PlusJakartaSans-Bold", size: 11))
                )
            }
            .font(Font.custom("PlusJakartaSans-Regular", size: 11))
            .foregroundColor(placeholderGray)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(statusStripFill)
            .overlay(Rectangle().frame(height: 1).foregroundColor(tableStroke), alignment: .bottom)

            VStack(spacing: 0) {
                ticketRow(label: "Order ID", value: order.orderId, showsDivider: true)
                ticketRow(label: "Issue", value: ticket.issueLabel, showsDivider: true)
                ticketRow(label: "Issue Description", value: ticket.description, showsDivider: true)
                ticketRow(label: "Itzeazy Remarks", value: ticket.itzeazyRemarks ?? "—", showsDivider: attachmentLink(for: ticket) != nil)
                if let link = attachmentLink(for: ticket) {
                    ticketAttachmentRow(link)
                }
            }
        }
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.878, green: 0.886, blue: 0.894), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    /// The ticket's uploaded file, only when the backend sent a real web link for it.
    private func attachmentLink(for ticket: TicketEntry) -> URL? {
        guard let raw = ticket.attachmentURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.lowercased().hasPrefix("http") else { return nil }
        return URL(string: raw)
    }

    private func ticketAttachmentRow(_ url: URL) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text("Attachment")
                .font(Font.custom("PlusJakartaSans-SemiBold", size: 11))
                .foregroundColor(placeholderGray)
                .frame(width: 120, alignment: .leading)
                .padding(12)
                .overlay(Rectangle().frame(width: 1).foregroundColor(tableStroke), alignment: .trailing)

            Link(destination: url) {
                Text("View Attachment ↗")
                    .font(Font.custom("PlusJakartaSans-Bold", size: 12))
                    .foregroundColor(brandRed)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }

    private func ticketRow(label: String, value: String, showsDivider: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label)
                .font(Font.custom("PlusJakartaSans-SemiBold", size: 11))
                .foregroundColor(placeholderGray)
                .frame(width: 120, alignment: .leading)
                .padding(12)
                .overlay(Rectangle().frame(width: 1).foregroundColor(tableStroke), alignment: .trailing)

            Text(value)
                .font(Font.custom("PlusJakartaSans-Medium", size: 12))
                .foregroundColor(darkText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .overlay(showsDivider ? Rectangle().frame(height: 1).foregroundColor(tableStroke) : nil, alignment: .bottom)
    }

    private func humanize(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "_", with: " ")
            .split(separator: " ")
            .map { $0.isEmpty ? "" : $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private var ticketsRaisedEmptyState: some View {
        VStack(spacing: 0) {
            Image("order_empty_tickets_illustration")
                .resizable()
                .scaledToFit()
                .frame(width: 313, height: 220)

            VStack(spacing: 12) {
                Text("No Tickets Raised")
                    .font(Font.custom("Inter-Bold", size: 22))
                    .foregroundColor(brandRed)

                Text("If you have any issues you would like us to address, go to \"Raise Ticket\" to submit your request.")
                    .font(Font.custom("Inter", size: 15))
                    .foregroundColor(placeholderGray)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
            .padding(.top, 24)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: 400)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
    }

    private static let ticketDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM, yyyy HH:mm:ss"
        return formatter
    }()
}

#Preview {
    NavigationView {
        OrderRaiseTicketView(order: previewOrderSummary)
            .environmentObject(TabBarState())
            .environmentObject(UserSessionViewModel())
    }
}
