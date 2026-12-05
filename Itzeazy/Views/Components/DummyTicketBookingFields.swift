import SwiftUI

// MARK: - Dummy Ticket shared pieces
// What several Dummy Ticket screens need: price loading notice, a message toast, a date sheet,
// place suggestions, the extra flight fields and what happens after "Process Payment".

private let dummyRed = Color(red: 1, green: 0, blue: 0)
private let dummyStroke = Color(red: 0.72, green: 0.72, blue: 0.72)
private let dummyDarkText = Color(red: 0.10, green: 0.11, blue: 0.11)
private let dummyGray = Color(red: 0.42, green: 0.447, blue: 0.502)

/// Shown only while prices are loading, or when they could not be loaded.
struct DummyLoadingNotice: View {
    @EnvironmentObject private var booking: DummyTicketBookingViewModel

    var body: some View {
        HStack(spacing: 12) {
            Text(booking.pricingError ?? "Loading prices…")
                .font(Font.custom("Inter", size: 12))
                .foregroundColor(Color(red: 0.373, green: 0.369, blue: 0.369))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if booking.pricingError != nil {
                Button("Retry") { booking.loadPricing() }
                    .font(Font.custom("Inter-Bold", size: 13))
                    .foregroundColor(dummyRed)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(red: 0.953, green: 0.957, blue: 0.961))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// A short message at the bottom of the screen that goes away by itself.
private struct DummyToastModifier: ViewModifier {
    @Binding var message: String?
    @EnvironmentObject private var tabBarState: TabBarState

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    ToastView(icon: "exclamationmark.circle", message: message)
                        // Above the tab bar, which is drawn over every screen.
                        .padding(.bottom, max(24, tabBarState.height + 16))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .task(id: message) {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            if !Task.isCancelled { self.message = nil }
                        }
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: message)
    }
}

extension View {
    func dummyToast(_ message: Binding<String?>) -> some View {
        modifier(DummyToastModifier(message: message))
    }
}

/// A calendar in a sheet. Done keeps the shown day, so today can be picked without tapping it.
struct DummyDateSheet: View {
    let title: String
    @Binding var date: Date?
    let range: ClosedRange<Date>

    @Environment(\.presentationMode) private var presentationMode
    @State private var picked: Date = Date()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { presentationMode.wrappedValue.dismiss() }
                    .foregroundColor(.secondary)
                Spacer()
                Text(title)
                    .font(Font.custom("PlusJakartaSans-Bold", size: 16))
                Spacer()
                Button("Done") {
                    date = picked
                    presentationMode.wrappedValue.dismiss()
                }
                .font(.body.bold())
                .foregroundColor(dummyRed)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            DatePicker(title, selection: $picked, in: range, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(dummyRed)
                .labelsHidden()
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
        }
        .presentationDetents([.height(420)])
        .onAppear {
            picked = min(max(date ?? Date(), range.lowerBound), range.upperBound)
        }
    }
}

extension DummyDateSheet {
    /// Passport expiry: any day after today.
    static var expiryRange: ClosedRange<Date> {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
        let last = calendar.date(byAdding: .year, value: 30, to: tomorrow) ?? tomorrow
        return tomorrow...last
    }
}

/// Lists places under a field while the user types in it. What the user types is kept as it is:
/// a place that is not in the list is accepted too.
private struct PlaceSuggestionsModifier: ViewModifier {
    @EnvironmentObject private var booking: DummyTicketBookingViewModel
    @Binding var text: String
    let isFocused: Bool
    let forHotel: Bool

    @State private var settled: String?
    @State private var suggestions: [String] = []

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            content
            if isFocused && !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button(action: {
                            settled = suggestion
                            suggestions = []
                            text = suggestion
                        }) {
                            Text(suggestion)
                                .font(Font.custom("Inter", size: 13))
                                .foregroundColor(dummyDarkText)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(dummyStroke, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .onAppear { if settled == nil { settled = text } }
        .task(id: "\(isFocused)|\(text)") {
            guard isFocused, text != settled, text.trimmingCharacters(in: .whitespaces).count >= 2 else {
                suggestions = []
                return
            }
            // Waits for a pause in typing.
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
            let found = await booking.searchPlaces(text, forHotel: forHotel)
            if !Task.isCancelled { suggestions = Array(found.prefix(6)) }
        }
    }
}

extension View {
    func placeSuggestions(_ text: Binding<String>, isFocused: Bool, forHotel: Bool) -> some View {
        modifier(PlaceSuggestionsModifier(text: text, isFocused: isFocused, forHotel: forHotel))
    }
}

/// Extra legs of a multi city trip, "Add More Routes" and the travel class. Shared by Flight's and
/// Both's Route Details screens. The first leg is the one entered on the booking card.
struct DummyFlightExtraFields: View {
    @EnvironmentObject private var booking: DummyTicketBookingViewModel

    private enum Field: Hashable {
        case from(DummyTicketLeg.ID)
        case to(DummyTicketLeg.ID)
    }

    private struct DatedLeg: Identifiable {
        let id: DummyTicketLeg.ID
    }

    @FocusState private var focused: Field?
    @State private var datedLeg: DatedLeg?
    @State private var showClassPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if booking.selectedTripType == .multiTrip {
                ForEach($booking.extraRoutes) { $leg in
                    legFields($leg)
                }
            }

            if booking.canAddRoute {
                Button(action: { booking.addRoute() }) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Add More Routes")
                            .font(Font.custom("PlusJakartaSans-Bold", size: 12))
                    }
                    .foregroundColor(dummyRed)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            labelled("TRAVEL CLASS") {
                Button(action: { showClassPicker = true }) {
                    box {
                        Text(booking.travelClass)
                            .font(Font.custom("PlusJakartaSans-Regular", size: 14))
                            .foregroundColor(dummyDarkText)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundColor(dummyGray)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(item: $datedLeg) { dated in
            DummyDateSheet(
                title: "Departure Date",
                date: Binding(
                    get: { booking.extraRoutes.first { $0.id == dated.id }?.date },
                    set: { value in
                        guard let index = booking.extraRoutes.firstIndex(where: { $0.id == dated.id }) else { return }
                        booking.extraRoutes[index].date = value
                    }
                ),
                range: DummyTicketRules.travelDates()
            )
        }
        .sheet(isPresented: $showClassPicker) {
            PickerSheetView(
                title: "Choose Travel Class",
                items: booking.choices.travelClasses.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                onSelect: { booking.travelClass = $0.value }
            )
        }
    }

    private func legFields(_ leg: Binding<DummyTicketLeg>) -> some View {
        let id = leg.wrappedValue.id
        let number = (booking.extraRoutes.firstIndex { $0.id == id } ?? 0) + 2
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Route \(number)")
                    .font(Font.custom("PlusJakartaSans-Bold", size: 13))
                    .foregroundColor(dummyDarkText)
                Spacer()
                Button("Remove") { booking.removeRoute(id) }
                    .font(Font.custom("PlusJakartaSans-SemiBold", size: 12))
                    .foregroundColor(dummyRed)
            }
            labelled("FROM") {
                box {
                    TextField("Enter City or Airport", text: leg.from)
                        .font(Font.custom("PlusJakartaSans-Regular", size: 14))
                        .foregroundColor(dummyDarkText)
                        .focused($focused, equals: .from(id))
                }
            }
            .placeSuggestions(leg.from, isFocused: focused == .from(id), forHotel: false)
            labelled("TO") {
                box {
                    TextField("Enter Destination City", text: leg.to)
                        .font(Font.custom("PlusJakartaSans-Regular", size: 14))
                        .foregroundColor(dummyDarkText)
                        .focused($focused, equals: .to(id))
                }
            }
            .placeSuggestions(leg.to, isFocused: focused == .to(id), forHotel: false)
            labelled("DEPARTURE DATE") {
                Button(action: { datedLeg = DatedLeg(id: id) }) {
                    box {
                        Text(booking.legDateText(leg.wrappedValue.date))
                            .font(Font.custom("PlusJakartaSans-Regular", size: 14))
                            .foregroundColor(leg.wrappedValue.date == nil ? dummyGray : dummyDarkText)
                        Spacer(minLength: 4)
                        Image(systemName: "calendar")
                            .font(.system(size: 14))
                            .foregroundColor(dummyGray)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func labelled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(Font.custom("PlusJakartaSans-Bold", size: 10))
                .tracking(0.5)
                .foregroundColor(dummyGray)
            content()
        }
    }

    private func box<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            content()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(dummyStroke, lineWidth: 0.8))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

/// For the review screens: shows why an order could not be created, and opens a created order,
/// where the user chooses to pay. The checkout is never opened for them.
private struct DummyOrderOutcomeModifier: ViewModifier {
    @EnvironmentObject private var booking: DummyTicketBookingViewModel
    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var authGate: AuthGateController

    func body(content: Content) -> some View {
        content
            .dummyToast($booking.orderMessage)
            .onAppear { booking.loadPricing() }
            .onChange(of: booking.createdOrderId) { _, orderId in
                if let orderId { tabBarState.openCreatedOrder(orderId) }
            }
            .onChange(of: booking.needsLogin) { _, needed in
                guard needed else { return }
                booking.needsLogin = false
                // A guest gets the usual login popup; a login without its token has expired.
                if authGate.requireAuth() {
                    NotificationCenter.default.post(name: .itzeazyUnauthorized, object: nil)
                }
            }
    }
}

extension View {
    func dummyOrderOutcome() -> some View {
        modifier(DummyOrderOutcomeModifier())
    }
}

/// Travel purpose and urgent processing are part of the order for hotels too.
struct DummyPurposeAndUrgent: View {
    @EnvironmentObject private var booking: DummyTicketBookingViewModel
    @State private var showPurposePicker = false

    var body: some View {
        VStack(spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text("TRAVEL PURPOSE")
                    .font(Font.custom("Inter-Bold", size: 12))
                    .tracking(1.2)
                    .foregroundColor(Color(red: 0.373, green: 0.369, blue: 0.369))

                Button(action: { showPurposePicker = true }) {
                    HStack {
                        Text(booking.travelPurpose)
                            .font(Font.custom("Inter", size: 16).weight(.medium))
                            .foregroundColor(dummyDarkText)
                        Spacer()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(dummyGray)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(dummyStroke, lineWidth: 0.6))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 16) {
                Toggle("", isOn: $booking.isUrgentProcessing)
                    .labelsHidden()
                    .tint(dummyRed)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Urgent Processing")
                        .font(Font.custom("PlusJakartaSans-Bold", size: 16))
                        .foregroundColor(dummyDarkText)
                    Text("FAST-TRACK DELIVERY")
                        .font(Font.custom("Inter-Bold", size: 10))
                        .tracking(0.5)
                        .foregroundColor(dummyRed)
                }

                Spacer(minLength: 8)

                Text("+\(rupees(booking.pricing?.urgentPrice))")
                    .font(Font.custom("PlusJakartaSans-ExtraBold", size: 16))
                    .foregroundColor(dummyRed)
            }
            .padding(.leading, 16)
            .padding(.trailing, 20)
            .padding(.vertical, 18)
            .background(Color(red: 1, green: 0.902, blue: 0.902))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(dummyRed.opacity(0.1), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .onAppear { booking.loadPricing() }
        .sheet(isPresented: $showPurposePicker) {
            PickerSheetView(
                title: "Choose Travel Purpose",
                items: booking.choices.purposes.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                onSelect: { booking.travelPurpose = $0.value }
            )
        }
    }
}

/// The legs after the first one, or the return date, listed under the flight on review screens.
struct DummyExtraLegsText: View {
    @EnvironmentObject private var booking: DummyTicketBookingViewModel

    private var lines: [String] {
        switch booking.selectedTripType {
        case .oneWay:
            return []
        case .roundTrip:
            return ["Return: \(booking.returnDateText)"]
        case .multiTrip:
            return booking.extraRoutes.map {
                "\(placeCity($0.from)) → \(placeCity($0.to)), \(booking.legDateText($0.date))"
            }
        }
    }

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Font.custom("Inter", size: 12))
                        .foregroundColor(Color(red: 0.373, green: 0.369, blue: 0.369))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
