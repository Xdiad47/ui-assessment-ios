import Foundation

// The extra rows of Order Details (attestation, dummy ticket and other services): label and value,
// where a value may run over several lines. Only what the API sends is shown. Same as the Android app.

struct BookingRow: Hashable {
    let label: String
    let value: String
}

private func rows(_ pairs: [(String, String?)]) -> [BookingRow] {
    pairs.compactMap { label, value in
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return BookingRow(label: label, value: value)
    }
}

private func present(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return value
}

private func lines(_ values: [String?]) -> String? {
    let kept = values.compactMap(present)
    return kept.isEmpty ? nil : kept.joined(separator: "\n")
}

private func dayFormatter(_ format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = format
    formatter.isLenient = false
    return formatter
}

/// "2026-12-20" -> "20 Dec 2026"; anything else is shown as sent.
func readableBookingDate(_ raw: String?) -> String? {
    guard let raw = present(raw) else { return nil }
    guard raw.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
          let date = dayFormatter("yyyy-MM-dd").date(from: raw)
    else { return raw }
    return dayFormatter("d MMM yyyy").string(from: date)
}

/// Same order as the website: Document, Destination, Purpose, Pickup, then one row per answer.
func attestationRows(_ info: AttestationOrderInfo) -> [BookingRow] {
    let documents = info.documents ?? []
    let summary = rows([
        ("Document", present(info.documentLabel) ?? documents.compactMap(\.document).joined(separator: ", ")),
        ("Destination", info.destinationCountry),
        ("Purpose", info.purpose),
        ("Pickup", present(info.pickupLabel) ?? info.pickupCity)
    ])
    let answers = documents.enumerated().flatMap { index, document -> [BookingRow] in
        // With several documents, a row naming the document comes before its answers.
        let heading = documents.count > 1 ? rows([("Document \(index + 1)", document.document)]) : []
        return heading + (document.details ?? []).compactMap { answer in
            guard let label = answer.label ?? answer.id, let value = readableBookingDate(answer.value) else { return nil }
            return BookingRow(label: label, value: value)
        }
    }
    return summary + answers
}

func dummyTicketRows(_ info: DummyTicketInfo) -> [BookingRow] {
    let flight = info.flight
    let routes = (flight?.routes ?? []).map { route -> String in
        let places = route.from != nil || route.to != nil ? "\(route.from ?? "") → \(route.to ?? "")" : nil
        return [places, readableBookingDate(route.date)].compactMap { $0 }.joined(separator: ", ")
    }
    let hotel = info.hotel
    let stays = (hotel?.stays ?? []).map { stay -> String in
        let nights = [readableBookingDate(stay.checkIn), readableBookingDate(stay.checkOut)]
            .compactMap { $0 }.joined(separator: " to ")
        return [stay.city, present(nights)].compactMap { $0 }.joined(separator: ", ")
    }
    func count(_ number: Int?, _ word: String) -> String? {
        guard let number, number > 0 else { return nil }
        return "\(number) \(word)\(number == 1 ? "" : "s")"
    }
    let room = lines([hotel?.category, count(hotel?.rooms, "room"), count(hotel?.guests, "guest")])
    let returning = readableBookingDate(flight?.returnDate).map { "Return: \($0)" }

    return rows([
        ("Ticket Type", info.typeLabel),
        (present(info.travelLabel) ?? "Travel", info.travel),
        ("Flight", lines(routes + [returning])),
        ("Travel Class", flight?.travelClass),
        ("Hotel Stay", lines(stays)),
        ("Hotel", room),
        ("Passengers", lines(info.passengers ?? [])),
        ("Purpose", info.purpose),
        ("Contact Email", info.contactEmail),
        ("Urgent", info.urgent == true ? "Yes" : nil)
    ])
}

/// Passport, RTO, PAN and the other services: the labels and answers exactly as the server sends them.
func serviceRows(_ info: ServiceDetailsInfo) -> [BookingRow] {
    (info.items ?? []).compactMap { item in
        guard let label = present(item.label), let value = present(item.value) else { return nil }
        return BookingRow(label: label, value: readableBookingDate(value) ?? value)
    }
}

extension OrderDetailData {
    /// The booking answers of this order, from whichever block the API filled.
    var bookingRows: [BookingRow] {
        if let attestation { return attestationRows(attestation) }
        if let dummyTicket { return dummyTicketRows(dummyTicket) }
        if let serviceDetails { return serviceRows(serviceDetails) }
        return []
    }
}

/// The My Orders picture of an order: the asset name, or nil when there is none for the service.
///
/// As on the website, all attestation orders share one picture. A dummy ticket's kind comes from the
/// list's `ticket_type`; a server that doesn't send it yet is read from the travel line: "Stay Dates"
/// is a hotel, a line ending "+ Hotel" is flight and hotel, any other travel line is a flight.
func orderThumbnailName(_ order: OrderSummary) -> String? {
    if order.isAttestation { return "degree_certificate_attestation" }

    if order.isDummyTicket {
        switch (order.ticketType ?? "").trimmingCharacters(in: .whitespaces).lowercased() {
        case "flight": return "flight_booking"
        case "hotel": return "hotel_booking"
        case "both": return "flight_hotel_booking"
        default: break
        }
        let line = (order.travel ?? "").trimmingCharacters(in: .whitespaces)
        if (order.travelLabel ?? "").trimmingCharacters(in: .whitespaces).lowercased() == "stay dates" {
            return "hotel_booking"
        }
        if line.lowercased().hasSuffix("+ hotel") { return "flight_hotel_booking" }
        if !line.isEmpty { return "flight_booking" }
    }

    let service = order.service.lowercased()
    let code = order.serviceCode.uppercased()
    if service.contains("passport") || code.contains("PP") { return "passport_orders" }
    if service.contains("visa") || code.contains("VISA") { return "visa" }
    if service.contains("ownership") || service.contains("rc") || code.contains("RC") || code.contains("RT") {
        return "duplicate_rc"
    }
    if service.contains("dl") || service.contains("driving") || code.contains("DL") { return "dl_icon" }
    if service.contains("pan") || code.contains("PAN") { return "pan_card" }
    return nil
}
