import Foundation
import Combine

// MARK: - DummyTicketBookingViewModel
// Single shared source of truth for the whole 5-step Dummy Tickets flow (Initial -> Route Details
// -> Personal Details -> Additional Details -> Review Booking -> Payment), created once in
// DummyTicketInitialView and handed down via .environmentObject() so every pushed screen reads
// and writes the SAME fields instead of a private copy.
//
// This replaces the old approach of each screen owning local @State and passing a snapshot of it
// forward as init parameters to the next screen — that worked for a linear "keep going forward"
// flow, but it meant an edit made after going back could never be reflected on a screen further
// along, and "Edit" had nowhere real to send the user. Also owns the flow's own navigation state
// (the showXxx flags below) for the same reason: with every NavigationLink's isActive bound to a
// flag on this one shared object, "Edit" can collapse the whole stack back to a specific earlier
// screen in one synchronous change, instead of needing a chain of dismiss() calls threaded through
// every intermediate screen (which the legacy NavigationLink(isActive:) API can't do on its own).
@MainActor
final class DummyTicketBookingViewModel: ObservableObject {
    // MARK: Navigation (drives every screen's NavigationLink(isActive:) in the flow)
    @Published var showRouteDetails = false
    @Published var showPersonalDetails = false
    @Published var showAdditionalDetails = false
    @Published var showReviewBooking = false

    /// Collapses the stack back to Route Details — used by Review Booking's "Route Information" Edit.
    func editRoute() {
        popStack([\.showReviewBooking, \.showAdditionalDetails, \.showPersonalDetails])
    }

    /// Collapses the stack back to Personal Details — used by Review Booking's "Passenger
    /// Information" and "Contact Details" Edit links (both live on that same screen).
    func editPersonal() {
        popStack([\.showReviewBooking, \.showAdditionalDetails])
    }

    /// Collapses the stack back to Additional Details — used by Review Booking's "Preferences" Edit links.
    func editAdditional() {
        popStack([\.showReviewBooking])
    }

    /// Flips each flag to false one at a time, current screen first, with a short delay between
    /// steps — not all at once. The legacy `NavigationLink(isActive:)` pop mechanism this whole
    /// flow relies on turned out to only reliably pop ONE level when several isActive bindings
    /// flip to false in the same instant: editPersonal()'s 2-level unwind (Additional Details +
    /// Review Booking) worked, but editRoute()'s 3-level unwind (+ Personal Details) silently
    /// stalled after the first pop. Staggering each flip gives the previous pop's transition time
    /// to actually settle before the next one is triggered, which is the standard workaround for
    /// this exact limitation. The delay roughly matches a standard push/pop transition duration.
    private func popStack(_ flags: [ReferenceWritableKeyPath<DummyTicketBookingViewModel, Bool>]) {
        for (index, flag) in flags.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.45) { [weak self] in
                self?[keyPath: flag] = false
            }
        }
    }

    // MARK: Route Details (step 1) — Flight fields
    @Published var fromLocation: String = ""
    @Published var toLocation: String = ""
    @Published var departureDate: Date? = nil
    @Published var selectedServiceType: DummyTicketServiceType = .flight
    @Published var selectedTripType: DummyTicketTripType = .oneWay
    @Published var returnDate: Date? = nil
    /// Legs after the first one, used only for multi city.
    @Published var extraRoutes: [DummyTicketLeg] = []
    @Published var travelClass: String = "Economy"

    // MARK: Route Details (step 1) — Hotel fields (Figma nodes 3497:6908, 3497:6972)
    @Published var hotelCity: String = ""
    @Published var checkInDate: Date? = nil
    @Published var checkOutDate: Date? = nil
    @Published var selectedStayType: DummyTicketStayType = .single
    @Published var hotelCategory: String = "3 Star"
    @Published var roomsCount: Int = 1
    @Published var guestsCount: Int = 2

    // MARK: Personal Details (step 2)
    @Published var mobileCode: String = "+91"
    @Published var mobileNumber: String = ""
    @Published var emailAddress: String = ""
    @Published var title: String = "Mr."
    @Published var firstName: String = ""
    @Published var lastName: String = ""
    @Published var dateOfBirth: Date? = nil
    @Published var gender: String = "Male"
    @Published var passportNumber: String = ""
    @Published var passportExpiry: Date? = nil
    @Published var nationality: String = "Indian"

    /// Travellers 2+, added via "+ Add Passenger" / "Add Guest +". Each renders as its own card
    /// below the first traveller's card.
    @Published var additionalPassengers: [DummyTicketPassenger] = []

    var canAddPassenger: Bool { additionalPassengers.count + 1 < limits.passengers }

    func addPassenger() {
        guard canAddPassenger else { return }
        additionalPassengers.append(DummyTicketPassenger())
    }

    func removePassenger(_ id: DummyTicketPassenger.ID) {
        additionalPassengers.removeAll { $0.id == id }
    }

    // MARK: Personal Details (step 2) — Hotel fields (Figma node 3497:7146)
    // "Guest 1 (Primary)" reuses the fields directly above; guests 2+ are additionalPassengers.
    @Published var smokingPreference: DummyTicketSmokingPreference = .nonSmoking
    @Published var bedConfiguration: DummyTicketBedConfiguration = .kingBed

    // MARK: Additional Details (step 3)
    @Published var travelPurpose: String = "Tourist Visa"
    @Published var specialInstructions: String = ""
    @Published var sendWhatsAppCopy: Bool = false
    @Published var sendEmailPDFCopy: Bool = true
    /// Off unless the user turns it on: it adds to a real payment.
    @Published var isUrgentProcessing: Bool = false

    // MARK: Additional Details (step 3) — Hotel fields (Figma node 3497:7346)
    @Published var hotelWantsFreeBreakfast: Bool = true
    @Published var hotelWantsHighSpeedWiFi: Bool = true
    @Published var hotelWantsRefundable: Bool = false
    @Published var hotelWantsNearCenter: Bool = false
    @Published var estimatedArrivalTime: Date = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date()) ?? Date()
    @Published var deliveryMethod: DummyTicketDeliveryMethod = .email
    @Published var hotelSpecialRequests: String = ""
    @Published var agreedToHotelTerms: Bool = false

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter
    }()

    var estimatedArrivalTimeText: String {
        Self.timeFormatter.string(from: estimatedArrivalTime)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM yyyy"
        return formatter
    }()

    var departureDateText: String {
        guard let departureDate else { return "Departure Date" }
        return Self.dateFormatter.string(from: departureDate)
    }

    var returnDateText: String {
        guard let returnDate else { return "Return Date" }
        return Self.dateFormatter.string(from: returnDate)
    }

    func legDateText(_ date: Date?) -> String {
        guard let date else { return "Departure Date" }
        return Self.dateFormatter.string(from: date)
    }

    var checkInDateText: String {
        guard let checkInDate else { return "Check In Date" }
        return Self.dateFormatter.string(from: checkInDate)
    }

    var checkOutDateText: String {
        guard let checkOutDate else { return "Check Out Date" }
        return Self.dateFormatter.string(from: checkOutDate)
    }

    private static let stayRangeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    private static let stayRangeYearFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy"
        return formatter
    }()

    /// "May 22 - May 26, 2026" — used by the Hotel Summary card.
    var stayDateRangeText: String {
        guard let checkInDate, let checkOutDate else { return "—" }
        let year = Self.stayRangeYearFormatter.string(from: checkOutDate)
        return "\(Self.stayRangeFormatter.string(from: checkInDate)) - \(Self.stayRangeFormatter.string(from: checkOutDate)), \(year)"
    }

    /// "May 22 - May 26" — same as stayDateRangeText but without the year, for the Hotel Review
    /// Booking card, which shows dates without a year (matching Route Details' own shorter style).
    var stayDateRangeShortText: String {
        guard let checkInDate, let checkOutDate else { return "—" }
        return "\(Self.stayRangeFormatter.string(from: checkInDate)) - \(Self.stayRangeFormatter.string(from: checkOutDate))"
    }

    /// Nights between check-in and check-out — used by Review Booking's "Base Fare (N Nights)" line.
    var stayNights: Int {
        guard let checkInDate, let checkOutDate else { return 0 }
        return max(0, Calendar.current.dateComponents([.day], from: checkInDate, to: checkOutDate).day ?? 0)
    }

    /// "2 adults" — used by the Hotel Details card's Guests field and the Hotel Summary card.
    var guestsText: String {
        "\(guestsCount) adult\(guestsCount == 1 ? "" : "s")"
    }

    var isRouteDetailsSubmitEnabled: Bool {
        switch selectedServiceType {
        case .flight:
            return !fromLocation.trimmingCharacters(in: .whitespaces).isEmpty
                && !toLocation.trimmingCharacters(in: .whitespaces).isEmpty
                && departureDate != nil
        case .hotel:
            return !hotelCity.trimmingCharacters(in: .whitespaces).isEmpty
                && checkInDate != nil
                && checkOutDate != nil
        case .both:
            // BOTH's initial-screen card (Figma node 3497:8105) collects Flight's FROM/TO/
            // DEPARTURE and Hotel's CITY/CHECK IN/CHECK OUT together, so submit needs all six.
            return !fromLocation.trimmingCharacters(in: .whitespaces).isEmpty
                && !toLocation.trimmingCharacters(in: .whitespaces).isEmpty
                && departureDate != nil
                && !hotelCity.trimmingCharacters(in: .whitespaces).isEmpty
                && checkInDate != nil
                && checkOutDate != nil
        }
    }

    var passengerName: String {
        "\(firstName) \(lastName)".trimmingCharacters(in: .whitespaces)
    }

    var phoneNumber: String {
        "\(mobileCode) \(mobileNumber)"
    }

    // MARK: - Server prices and choices

    @Published private(set) var pricing: DummyPricing? = nil
    @Published private(set) var pricingError: String? = nil
    private var isLoadingPrices = false

    private let gateway: BookingGateway
    private let submitter = OrderSubmitter()

    init(gateway: BookingGateway? = nil) {
        self.gateway = gateway ?? BookingService(baseURL: AppEnvironment.current.baseURL)
    }

    var limits: DummyLimits { pricing?.limits ?? DummyLimits() }
    var choices: DummyChoices { pricing?.choices ?? DummyChoices() }

    /// The total for what is entered now; nil until the prices have loaded.
    var quote: DummyQuote? { pricing.map { DummyTicketRules.quote(draft, $0) } }

    /// Fetches prices and choice lists. Called by the screens; does nothing once loaded.
    func loadPricing() {
        guard !isLoadingPrices, pricing == nil else { return }
        isLoadingPrices = true
        pricingError = nil
        Task {
            defer { isLoadingPrices = false }
            switch await gateway.dummyPrices() {
            case .success(let dto):
                pricing = dto.pricing
                if pricing == nil { pricingError = BookingError.unreadableAnswer }
            case .failure(let error):
                pricingError = error.message
            }
        }
    }

    /// City / airport suggestions for what has been typed; empty when there are none.
    func searchPlaces(_ query: String, forHotel: Bool) async -> [String] {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .success(let places) = await gateway.searchPlaces(words) else { return [] }
        var seen = Set<String>()
        return places.compactMap { forHotel ? $0.hotelValue : $0.flightValue }.filter { seen.insert($0).inserted }
    }

    // MARK: - Routes

    /// Choosing multi city shows the second leg straight away.
    func selectTripType(_ type: DummyTicketTripType) {
        selectedTripType = type
        if type == .multiTrip && extraRoutes.isEmpty { extraRoutes = [DummyTicketLeg(from: toLocation)] }
    }

    var canAddRoute: Bool { extraRoutes.count + 1 < limits.routes }

    /// "Add More Routes": a trip with several legs is a multi city trip.
    func addRoute() {
        guard canAddRoute else { return }
        // The next leg usually starts where the previous one ended.
        let from = extraRoutes.last?.to ?? toLocation
        selectedTripType = .multiTrip
        extraRoutes.append(DummyTicketLeg(from: from))
    }

    func removeRoute(_ id: DummyTicketLeg.ID) {
        extraRoutes.removeAll { $0.id == id }
    }

    // MARK: - Checks

    var draft: DummyTicketDraft {
        let first = DummyTicketPassenger(
            title: title, firstName: firstName, lastName: lastName, dateOfBirth: dateOfBirth,
            gender: gender, passportNumber: passportNumber, passportExpiry: passportExpiry,
            nationality: nationality
        )
        return DummyTicketDraft(
            serviceType: selectedServiceType, tripType: selectedTripType,
            from: fromLocation, to: toLocation, departureDate: departureDate, returnDate: returnDate,
            extraRoutes: extraRoutes, travelClass: travelClass,
            hotelCity: hotelCity, checkInDate: checkInDate, checkOutDate: checkOutDate,
            stayType: selectedStayType, hotelCategory: hotelCategory, rooms: roomsCount, guests: guestsCount,
            smoking: smokingPreference, bed: bedConfiguration,
            freeBreakfast: hotelWantsFreeBreakfast, highSpeedWiFi: hotelWantsHighSpeedWiFi,
            refundable: hotelWantsRefundable, nearCenter: hotelWantsNearCenter,
            estimatedArrival: DummyTicketRules.arrivalText(estimatedArrivalTime),
            deliveryMethod: deliveryMethod, hotelSpecialRequests: hotelSpecialRequests,
            mobileCode: mobileCode, mobile: mobileNumber, email: emailAddress,
            passengers: [first] + additionalPassengers,
            purpose: travelPurpose, specialInstructions: specialInstructions,
            sendWhatsAppCopy: sendWhatsAppCopy, sendEmailPDFCopy: sendEmailPDFCopy,
            urgent: isUrgentProcessing
        )
    }

    /// The entry screen has no extra legs yet, so only its own fields are checked there.
    func entryProblem() -> String? {
        var entry = draft
        if entry.tripType == .multiTrip { entry.tripType = .oneWay }
        return DummyTicketRules.tripProblem(entry, limits)
    }

    func tripProblem() -> String? { DummyTicketRules.tripProblem(draft, limits) }

    func travellerProblem() -> String? { DummyTicketRules.travellerProblem(draft, limits) }

    // MARK: - Creating the order

    @Published private(set) var isSubmitting = false
    /// Set once the server has created the order; the review screen then opens it.
    @Published var createdOrderId: String? = nil
    /// A sentence to show when the order could not be created.
    @Published var orderMessage: String? = nil
    /// Set when there is no login to order with; the review screen then asks for one.
    @Published var needsLogin = false

    /// Creates the order. Nothing is charged here; the user pays from the order screen.
    func placeOrder() {
        guard !isSubmitting, createdOrderId == nil else { return }
        // Never order at a price the user has not seen.
        guard pricing != nil else {
            loadPricing()
            orderMessage = "Prices are still loading."
            return
        }
        if let problem = DummyTicketRules.bookingProblem(draft, limits) {
            orderMessage = problem
            return
        }
        guard let token = AuthSessionStorage.shared.getToken() else {
            needsLogin = true
            return
        }
        let body = BookingService.encode(DummyTicketRules.request(draft))
        isSubmitting = true
        orderMessage = nil
        Task {
            defer { isSubmitting = false }
            let result = await submitter.submit(token: token, body: body) { token, key, body in
                await gateway.createDummyTicket(token: token, key: key, body: body)
            }
            switch result {
            case .success(let order):
                createdOrderId = order.orderId
            case .failure(let error):
                if error.isSessionExpired {
                    NotificationCenter.default.post(name: .itzeazyUnauthorized, object: nil)
                } else {
                    orderMessage = error.message
                }
            case nil:
                break
            }
        }
    }
}
