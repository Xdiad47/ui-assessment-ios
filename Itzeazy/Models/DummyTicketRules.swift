import Foundation

// MARK: - Dummy Ticket rules
// Pure rules of the Dummy Ticket booking (no UI, no network), so they can be tested on the Mac.
// Kept the same as the Android app's DummyTicketRules.kt.

enum DummyTicketServiceType: String, CaseIterable, Identifiable {
    case flight = "FLIGHT"
    case hotel = "HOTEL"
    case both = "BOTH"

    var id: String { rawValue }

    var includesFlight: Bool { self != .hotel }
    var includesHotel: Bool { self != .flight }
}

enum DummyTicketTripType: String, CaseIterable, Identifiable {
    case oneWay = "ONE WAY"
    case roundTrip = "ROUND TRIP"
    case multiTrip = "MULTI TRIP"

    var id: String { rawValue }
}

/// Hotel's own "Select Trip Type" equivalent (Figma node 3497:6972) — a hotel stay has no
/// one-way/round-trip/multi-trip concept, so this is a separate enum from DummyTicketTripType
/// rather than a repurposing of it.
enum DummyTicketStayType: String, CaseIterable, Identifiable {
    case single = "Single Stay"
    case couple = "Couple Stay"
    case family = "Family Stay"

    var id: String { rawValue }
}

/// Hotel Personal Details' own "Stay Preferences" section (Figma node 3497:7146) — has no Flight
/// equivalent.
enum DummyTicketSmokingPreference: String, CaseIterable, Identifiable {
    case nonSmoking = "Non-Smoking"
    case smoking = "Smoking"

    var id: String { rawValue }
}

enum DummyTicketBedConfiguration: String, CaseIterable, Identifiable {
    case kingBed = "King Bed"
    case twinBeds = "Twin Beds"

    var id: String { rawValue }
}

/// Hotel Additional Details' own "Delivery Method" section (Figma node 3497:7346) — has no Flight
/// equivalent (Flight has separate WhatsApp/Email PDF copy toggles instead of one exclusive choice).
enum DummyTicketDeliveryMethod: String, CaseIterable, Identifiable {
    case email = "Email"
    case whatsapp = "WhatsApp"

    var id: String { rawValue }
}

/// One traveller. The first one is kept as separate fields on DummyTicketBookingViewModel; this
/// models travellers 2+ of every flow (flight passengers and hotel guests are sent the same way).
struct DummyTicketPassenger: Identifiable, Equatable {
    let id = UUID()
    var title: String = "Mr."
    var firstName: String = ""
    var lastName: String = ""
    var dateOfBirth: Date? = nil
    var gender: String = "Male"
    var passportNumber: String = ""
    var passportExpiry: Date? = nil
    var nationality: String = "Indian"
}

/// One extra leg of a multi city trip.
struct DummyTicketLeg: Identifiable, Equatable {
    let id = UUID()
    var from: String = ""
    var to: String = ""
    var date: Date? = nil
}

struct DummyLimits: Equatable {
    var passengers = 9
    var routes = 5
    var rooms = 5
    var guests = 10
    var maxNights = 90
}

/// The choice lists of GET dummy-tickets/prices; the defaults only show until it has loaded.
struct DummyChoices: Equatable {
    var travelClasses = ["Economy", "Premium Economy", "Business", "First"]
    var hotelCategories = ["5 Star", "4 Star", "3 Star", "Budget"]
    var titles = ["Mr.", "Mrs.", "Ms.", "Master", "Miss"]
    var genders = ["Male", "Female", "Other"]
    var purposes = [
        "Tourist Visa", "Business Visa", "Student Visa", "Work Visa", "Visit Family / Friends",
        "Medical", "Proof of Onward Travel", "Passport Renewal", "Other"
    ]
    var phoneCodes = ["+91"]
    var nationalities = ["Indian", "Other"]
}

/// Prices always come from the server; nothing is priced until they have loaded.
struct DummyPricing: Equatable {
    let flightPrice: Int
    let hotelPrice: Int
    let urgentPrice: Int
    let gstPercent: Int
    var limits = DummyLimits()
    var choices = DummyChoices()
}

struct DummyPricesDTO: Decodable {
    struct Limits: Decodable {
        var passengers: Int?
        var routes: Int?
        var rooms: Int?
        var guests: Int?
        var maxNights: Int?

        enum CodingKeys: String, CodingKey {
            case passengers, routes, rooms, guests
            case maxNights = "max_nights"
        }
    }

    struct Options: Decodable {
        var travelClasses: [String]?
        var hotelCategories: [String]?
        var titles: [String]?
        var genders: [String]?
        var purposes: [String]?
        var phoneCodes: [String]?
        var nationalities: [String]?

        enum CodingKeys: String, CodingKey {
            case titles, genders, purposes, nationalities
            case travelClasses = "travel_classes"
            case hotelCategories = "hotel_categories"
            case phoneCodes = "phone_codes"
        }
    }

    var flightPrice: Int?
    var hotelPrice: Int?
    var urgentPrice: Int?
    var gstPercent: Int?
    var limits: Limits?
    var options: Options?

    enum CodingKeys: String, CodingKey {
        case limits, options
        case flightPrice = "flight_price"
        case hotelPrice = "hotel_price"
        case urgentPrice = "urgent_price"
        case gstPercent = "gst_percent"
    }

    /// Nil unless the server sent every price.
    var pricing: DummyPricing? {
        guard let flightPrice, let hotelPrice, let urgentPrice, let gstPercent else { return nil }
        let defaultLimits = DummyLimits()
        let base = DummyChoices()
        func list(_ sent: [String]?, _ fallback: [String]) -> [String] {
            guard let sent, !sent.isEmpty else { return fallback }
            return sent
        }
        return DummyPricing(
            flightPrice: flightPrice,
            hotelPrice: hotelPrice,
            urgentPrice: urgentPrice,
            gstPercent: gstPercent,
            limits: DummyLimits(
                passengers: limits?.passengers ?? defaultLimits.passengers,
                routes: limits?.routes ?? defaultLimits.routes,
                rooms: limits?.rooms ?? defaultLimits.rooms,
                guests: limits?.guests ?? defaultLimits.guests,
                maxNights: limits?.maxNights ?? defaultLimits.maxNights
            ),
            choices: DummyChoices(
                travelClasses: list(options?.travelClasses, base.travelClasses),
                hotelCategories: list(options?.hotelCategories, base.hotelCategories),
                titles: list(options?.titles, base.titles),
                genders: list(options?.genders, base.genders),
                purposes: list(options?.purposes, base.purposes),
                phoneCodes: list(options?.phoneCodes, base.phoneCodes),
                nationalities: list(options?.nationalities, base.nationalities)
            )
        )
    }
}

struct DummyQuote: Equatable {
    let flightFare: Int
    let hotelFare: Int
    let urgentFee: Int
    let gst: Int
    let gstPercent: Int
    /// How many fares make up `flightFare`: passengers, times routes for multi city.
    let flightUnits: Int
    let rooms: Int

    var total: Int { flightFare + hotelFare + urgentFee + gst }
}

/// A server price for display; "—" until the prices have loaded.
func rupees(_ amount: Int?) -> String {
    guard let amount else { return "—" }
    return "₹\(amount)"
}

/// Everything the user has entered.
struct DummyTicketDraft: Equatable {
    var serviceType: DummyTicketServiceType = .flight
    var tripType: DummyTicketTripType = .oneWay
    var from = ""
    var to = ""
    var departureDate: Date? = nil
    var returnDate: Date? = nil
    /// Legs after the first one, used only for multi city.
    var extraRoutes: [DummyTicketLeg] = []
    var travelClass = "Economy"
    var hotelCity = ""
    var checkInDate: Date? = nil
    var checkOutDate: Date? = nil
    var stayType: DummyTicketStayType = .single
    var hotelCategory = "3 Star"
    var rooms = 1
    var guests = 2
    var smoking: DummyTicketSmokingPreference = .nonSmoking
    var bed: DummyTicketBedConfiguration = .kingBed
    var freeBreakfast = true
    var highSpeedWiFi = true
    var refundable = false
    var nearCenter = false
    var estimatedArrival = "02:00 PM"
    var deliveryMethod: DummyTicketDeliveryMethod = .email
    var hotelSpecialRequests = ""
    var mobileCode = "+91"
    var mobile = ""
    var email = ""
    var passengers: [DummyTicketPassenger] = [DummyTicketPassenger()]
    var purpose = "Tourist Visa"
    var specialInstructions = ""
    var sendWhatsAppCopy = false
    var sendEmailPDFCopy = true
    /// Off unless the user turns it on: it adds to a real payment.
    var urgent = false

    /// The first leg, plus the extra legs of a multi city trip.
    var routes: [DummyTicketLeg] {
        let first = DummyTicketLeg(from: from, to: to, date: departureDate)
        return tripType == .multiTrip ? [first] + extraRoutes : [first]
    }
}

struct DummyTicketRequest: Encodable, Equatable {
    struct Contact: Encodable, Equatable {
        let code: String
        let phone: String
        let email: String
    }

    struct Passenger: Encodable, Equatable {
        let title: String
        let first: String
        let last: String
        let dob: String
        let nationality: String
        let gender: String
        let passport: String?
        let passportExpiry: String?

        enum CodingKeys: String, CodingKey {
            case title, first, last, dob, nationality, gender, passport
            case passportExpiry = "passport_expiry"
        }
    }

    struct Extras: Encodable, Equatable {
        let purpose: String
        let instructions: String
        let whatsapp: Bool
        let emailPdf: Bool
        let urgent: Bool

        enum CodingKeys: String, CodingKey {
            case purpose, instructions, whatsapp, urgent
            case emailPdf = "email_pdf"
        }
    }

    let type: String
    let contact: Contact
    let flight: DummyFlight?
    let hotel: DummyHotel?
    let passengers: [Passenger]
    let extras: Extras
}

enum DummyTicketRules {

    /// Same formula as the server's pricing note.
    static func quote(_ draft: DummyTicketDraft, _ pricing: DummyPricing) -> DummyQuote {
        let flightUnits = draft.serviceType.includesFlight
            ? draft.passengers.count * (draft.tripType == .multiTrip ? draft.routes.count : 1)
            : 0
        let rooms = draft.serviceType.includesHotel ? draft.rooms : 0
        let flight = pricing.flightPrice * flightUnits
        let hotel = pricing.hotelPrice * rooms
        let urgent = draft.urgent ? pricing.urgentPrice : 0
        let gst = Int((Double((flight + hotel + urgent) * pricing.gstPercent) / 100).rounded())
        return DummyQuote(
            flightFare: flight, hotelFare: hotel, urgentFee: urgent, gst: gst,
            gstPercent: pricing.gstPercent, flightUnits: flightUnits, rooms: rooms
        )
    }

    // MARK: Dates

    /// Dates are picked on this phone, so they are read back in its own time zone.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter
    }

    static func apiDate(_ date: Date?) -> String? {
        date.map { formatter("yyyy-MM-dd").string(from: $0) }
    }

    /// "02:00 PM", as sent with a hotel's special requests.
    static func arrivalText(_ time: Date) -> String {
        formatter("hh:mm a").string(from: time)
    }

    private static func day(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    /// Travel dates the server accepts: today up to one year ahead.
    static func travelDates(from today: Date = Date()) -> ClosedRange<Date> {
        let first = day(today)
        let last = calendar.date(byAdding: .year, value: 1, to: first) ?? first
        return first...(calendar.date(bySettingHour: 23, minute: 59, second: 59, of: last) ?? last)
    }

    private static func travelDateProblem(_ date: Date?, _ name: String, _ today: Date) -> String? {
        guard let date else { return "Please select the \(name)." }
        let limit = calendar.date(byAdding: .year, value: 1, to: day(today)) ?? today
        if day(date) < day(today) { return "The \(name) is in the past." }
        if day(date) > limit { return "The \(name) must be within one year." }
        return nil
    }

    // MARK: Checks, in the order of the screens

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func tripProblem(_ draft: DummyTicketDraft, _ limits: DummyLimits, today: Date = Date()) -> String? {
        if draft.serviceType.includesFlight, let problem = flightProblem(draft, limits, today) { return problem }
        if draft.serviceType.includesHotel { return hotelProblem(draft, limits, today) }
        return nil
    }

    private static func flightProblem(_ draft: DummyTicketDraft, _ limits: DummyLimits, _ today: Date) -> String? {
        let legs = draft.routes
        if draft.tripType == .multiTrip && legs.count < 2 { return "Please add the second route." }
        if legs.count > limits.routes { return "You can add up to \(limits.routes) routes." }
        for (index, leg) in legs.enumerated() {
            let name = legs.count > 1 ? " for route \(index + 1)" : ""
            if isBlank(leg.from) { return "Please enter the origin city\(name)." }
            if isBlank(leg.to) { return "Please enter the destination city\(name)." }
            if trimmed(leg.from).caseInsensitiveCompare(trimmed(leg.to)) == .orderedSame {
                return "Origin and destination cannot be the same\(name)."
            }
            if let problem = travelDateProblem(leg.date, "departure date\(name)", today) { return problem }
        }
        if draft.tripType == .roundTrip {
            if let problem = travelDateProblem(draft.returnDate, "return date", today) { return problem }
            if let back = draft.returnDate, let out = draft.departureDate, day(back) < day(out) {
                return "The return date is before the departure date."
            }
        }
        return nil
    }

    private static func hotelProblem(_ draft: DummyTicketDraft, _ limits: DummyLimits, _ today: Date) -> String? {
        if isBlank(draft.hotelCity) { return "Please enter the hotel city." }
        if let problem = travelDateProblem(draft.checkInDate, "check-in date", today) { return problem }
        if let problem = travelDateProblem(draft.checkOutDate, "check-out date", today) { return problem }
        guard let checkIn = draft.checkInDate, let checkOut = draft.checkOutDate else { return nil }
        let nights = calendar.dateComponents([.day], from: day(checkIn), to: day(checkOut)).day ?? 0
        if nights < 1 { return "Check-out must be after check-in." }
        if nights > limits.maxNights { return "A stay can be at most \(limits.maxNights) nights." }
        if draft.rooms > limits.rooms { return "You can book up to \(limits.rooms) rooms." }
        if draft.guests > limits.guests { return "You can add up to \(limits.guests) guests." }
        return nil
    }

    private static func phoneDigits(_ raw: String) -> String { raw.filter { $0.isASCII && $0.isNumber } }

    static func travellerProblem(_ draft: DummyTicketDraft, _ limits: DummyLimits, today: Date = Date()) -> String? {
        let phone = phoneDigits(draft.mobile)
        let phoneOK = draft.mobileCode == "+91" ? phone.count == 10 : (6...15).contains(phone.count)
        if !phoneOK { return "Please enter a valid mobile number." }
        if trimmed(draft.email).range(of: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", options: .regularExpression) == nil {
            return "Please enter a valid email address."
        }
        if draft.passengers.count > limits.passengers { return "You can add up to \(limits.passengers) travellers." }

        let needsPassport = draft.serviceType.includesFlight
        for (index, person) in draft.passengers.enumerated() {
            let who = draft.passengers.count > 1 ? " of traveller \(index + 1)" : ""
            if isBlank(person.firstName) { return "Please enter the first name\(who)." }
            if isBlank(person.lastName) { return "Please enter the last name\(who)." }
            guard let birth = person.dateOfBirth, day(birth) <= day(today) else {
                return "Please select a valid date of birth\(who)."
            }
            if needsPassport && isBlank(person.passportNumber) { return "Please enter the passport number\(who)." }
            if needsPassport || person.passportExpiry != nil {
                guard let expiry = person.passportExpiry else {
                    return "Please select the passport expiry date\(who)."
                }
                if day(expiry) <= day(today) { return "The passport\(who) has expired." }
            }
        }
        return nil
    }

    static func bookingProblem(_ draft: DummyTicketDraft, _ limits: DummyLimits, today: Date = Date()) -> String? {
        tripProblem(draft, limits, today: today) ?? travellerProblem(draft, limits, today: today)
    }

    // MARK: Request

    /// Call only when `bookingProblem` is nil.
    static func request(_ draft: DummyTicketDraft) -> DummyTicketRequest {
        let type = draft.serviceType
        let hotelFlow = type != .flight
        let typeName: String
        switch type {
        case .flight: typeName = "flight"
        case .hotel: typeName = "hotel"
        case .both: typeName = "both"
        }
        return DummyTicketRequest(
            type: typeName,
            contact: .init(code: draft.mobileCode, phone: phoneDigits(draft.mobile), email: trimmed(draft.email)),
            flight: type.includesFlight ? flight(draft) : nil,
            hotel: type.includesHotel ? hotel(draft) : nil,
            passengers: draft.passengers.map { person in
                let passport = trimmed(person.passportNumber)
                return .init(
                    title: person.title,
                    first: trimmed(person.firstName),
                    last: trimmed(person.lastName),
                    dob: apiDate(person.dateOfBirth) ?? "",
                    nationality: person.nationality,
                    gender: person.gender,
                    passport: passport.isEmpty ? nil : passport,
                    passportExpiry: apiDate(person.passportExpiry)
                )
            },
            extras: .init(
                purpose: draft.purpose,
                instructions: hotelFlow ? hotelInstructions(draft) : trimmed(draft.specialInstructions),
                whatsapp: hotelFlow ? draft.deliveryMethod == .whatsapp : draft.sendWhatsAppCopy,
                emailPdf: hotelFlow ? draft.deliveryMethod == .email : draft.sendEmailPDFCopy,
                urgent: draft.urgent
            )
        )
    }

    private static func flight(_ draft: DummyTicketDraft) -> DummyFlight {
        let trip: String
        switch draft.tripType {
        case .oneWay: trip = "oneway"
        case .roundTrip: trip = "round"
        case .multiTrip: trip = "multi"
        }
        return DummyFlight(
            trip: trip,
            routes: draft.routes.map { DummyRoute(from: trimmed($0.from), to: trimmed($0.to), date: apiDate($0.date)) },
            returnDate: draft.tripType == .roundTrip ? apiDate(draft.returnDate) : nil,
            travelClass: draft.travelClass
        )
    }

    private static func hotel(_ draft: DummyTicketDraft) -> DummyHotel {
        let stay: String
        switch draft.stayType {
        case .single: stay = "single"
        case .couple: stay = "couple"
        case .family: stay = "family"
        }
        return DummyHotel(
            category: draft.hotelCategory,
            stay: stay,
            rooms: draft.rooms,
            guests: draft.guests,
            stays: [DummyStay(
                city: trimmed(draft.hotelCity),
                checkIn: apiDate(draft.checkInDate),
                checkOut: apiDate(draft.checkOutDate)
            )]
        )
    }

    /// The API has no fields for room preferences, so they travel with the special requests.
    private static func hotelInstructions(_ draft: DummyTicketDraft) -> String {
        let wanted = [
            draft.freeBreakfast ? "Free breakfast" : nil,
            draft.highSpeedWiFi ? "High-speed WiFi" : nil,
            draft.refundable ? "Refundable" : nil,
            draft.nearCenter ? "Near center" : nil
        ].compactMap { $0 }
        let requests = trimmed(draft.hotelSpecialRequests)
        return [
            requests.isEmpty ? nil : requests,
            draft.smoking == .smoking ? "Smoking room" : "Non-smoking room",
            draft.bed == .kingBed ? "King bed" : "Twin beds",
            wanted.isEmpty ? nil : "Preferences: " + wanted.joined(separator: ", "),
            "Estimated arrival: \(draft.estimatedArrival)"
        ].compactMap { $0 }.joined(separator: ". ")
    }
}

/// "Mumbai, India (BOM)" → "Mumbai"; "---" when nothing is entered.
func placeCity(_ input: String) -> String {
    let beforeCode = input.prefix { $0 != "(" }.trimmingCharacters(in: .whitespacesAndNewlines)
    let city = beforeCode.prefix { $0 != "," }.trimmingCharacters(in: .whitespacesAndNewlines)
    return city.isEmpty ? "---" : city
}

/// The "(BOM)" code if the place carries one, else the first three letters of the city.
func placeCode(_ input: String) -> String {
    if let start = input.firstIndex(of: "("), let end = input.firstIndex(of: ")"), start < end {
        let explicit = input[input.index(after: start)..<end].trimmingCharacters(in: .whitespacesAndNewlines)
        if !explicit.isEmpty { return explicit.uppercased() }
    }
    let letters = String(placeCity(input).filter(\.isLetter).prefix(3))
    return letters.isEmpty ? "---" : letters.uppercased()
}
