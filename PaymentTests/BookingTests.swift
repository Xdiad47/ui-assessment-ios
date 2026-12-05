import Foundation

// Tests of the iOS booking code (dummy tickets, attestation and order steps). Same cases as the Android tests. No network and no
// real order: the server is faked.

private func date(_ text: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: text)!
}

func dummyTicketRuleTests() async {
    let today = date("2026-12-04")
    let limits = DummyLimits()
    let pricing = DummyPricing(flightPrice: 500, hotelPrice: 400, urgentPrice: 200, gstPercent: 18)
    let traveller = DummyTicketPassenger(
        firstName: " Asha ", lastName: "Rao", dateOfBirth: date("1990-02-05"),
        passportNumber: "P1234567", passportExpiry: date("2030-01-01")
    )
    func flight() -> DummyTicketDraft {
        var draft = DummyTicketDraft()
        draft.from = "Pune"
        draft.to = "Dubai"
        draft.departureDate = date("2026-12-20")
        draft.mobile = "9876543210"
        draft.email = "a@b.co"
        draft.passengers = [traveller]
        return draft
    }

    await test("urgent processing is off until the user turns it on") {
        equal(DummyTicketDraft().urgent, false)
    }

    await test("a missing price means nothing is priced") {
        func dto(_ json: String) -> DummyPricesDTO? {
            try? JSONDecoder().decode(DummyPricesDTO.self, from: Data(json.utf8))
        }
        expect(dto(#"{"flight_price":1,"hotel_price":2,"urgent_price":3}"#)?.pricing == nil)
        let full = dto(#"{"flight_price":1,"hotel_price":2,"urgent_price":3,"gst_percent":18,"limits":{"routes":3},"options":{"titles":[],"nationalities":["Indian"]}}"#)?.pricing
        equal(full?.limits.routes, 3)
        equal(full?.limits.passengers, 9)
        equal(full?.choices.nationalities, ["Indian"])
        equal(full?.choices.titles, DummyChoices().titles)
    }

    await test("multi city counts every route for every passenger, with gst on the sum") {
        var draft = flight()
        draft.tripType = .multiTrip
        draft.extraRoutes = [DummyTicketLeg(from: "Dubai", to: "London", date: date("2026-12-25"))]
        draft.passengers = [traveller, traveller]
        draft.urgent = true
        let quote = DummyTicketRules.quote(draft, pricing)
        equal(quote.flightUnits, 4)
        equal(quote.flightFare, 2000)
        equal(quote.hotelFare, 0)
        equal(quote.gst, 396)
        equal(quote.total, 2596)
    }

    await test("the request carries api dates and trimmed names") {
        let draft = flight()
        expect(DummyTicketRules.bookingProblem(draft, limits, today: today) == nil)
        let request = DummyTicketRules.request(draft)
        equal(request.type, "flight")
        equal(request.flight?.routes?.map { $0.date }, ["2026-12-20"])
        expect(request.flight?.returnDate == nil)
        expect(request.hotel == nil)
        equal(request.passengers.first?.first, "Asha")
        equal(request.passengers.first?.dob, "1990-02-05")
        equal(request.passengers.first?.passportExpiry, "2030-01-01")
        let sent = String(data: BookingService.encode(request), encoding: .utf8) ?? ""
        expect(sent.contains("\"passport_expiry\":\"2030-01-01\""), sent)
        expect(sent.contains("\"email_pdf\":true"), sent)
        expect(sent.contains("\"travel_class\":\"Economy\""), sent)
        expect(!sent.contains("return_date") && !sent.contains("\"hotel\"") && !sent.contains("amount") && !sent.contains("price"), sent)
    }

    await test("past, backward and same-city trips are refused") {
        var past = flight()
        past.departureDate = date("2026-12-01")
        expect(DummyTicketRules.tripProblem(past, limits, today: today) != nil)
        var backwards = flight()
        backwards.tripType = .roundTrip
        backwards.returnDate = date("2026-12-19")
        equal(DummyTicketRules.tripProblem(backwards, limits, today: today), "The return date is before the departure date.")
        var same = flight()
        same.to = "pune "
        expect(DummyTicketRules.tripProblem(same, limits, today: today) != nil)
    }

    await test("a flight needs a passport that has not expired") {
        var noPassport = flight()
        noPassport.passengers[0].passportNumber = ""
        var expired = flight()
        expired.passengers[0].passportExpiry = date("2020-01-01")
        expect(DummyTicketRules.travellerProblem(noPassport, limits, today: today) != nil)
        expect(DummyTicketRules.travellerProblem(expired, limits, today: today) != nil)
    }

    await test("a hotel booking needs no passport and sends preferences as instructions") {
        var draft = flight()
        draft.serviceType = .hotel
        draft.hotelCity = "Goa"
        draft.checkInDate = date("2026-12-10")
        draft.checkOutDate = date("2026-12-12")
        draft.hotelSpecialRequests = "High floor"
        draft.passengers[0].passportNumber = ""
        draft.passengers[0].passportExpiry = nil
        expect(DummyTicketRules.bookingProblem(draft, limits, today: today) == nil)
        let request = DummyTicketRules.request(draft)
        expect(request.flight == nil)
        expect(request.passengers.first?.passport == nil)
        equal(request.hotel?.stays?.first?.checkOut, "2026-12-12")
        expect(request.extras.instructions.hasPrefix("High floor. Non-smoking room. King bed"), request.extras.instructions)
        expect(request.extras.instructions.hasSuffix("Estimated arrival: 02:00 PM"), request.extras.instructions)
    }

    await test("places give their city and code") {
        equal(placeCity("Mumbai, India (BOM)"), "Mumbai")
        equal(placeCode("Mumbai, India (BOM)"), "BOM")
        equal(placeCode("Guwahati"), "GUW")
        equal(placeCode(""), "---")
    }
}

func attestationRuleTests() async {
    let degree = DocumentRef(category: "Educational Certificate", document: "Degree Certificate")
    let birth = DocumentRef(category: "Personal Certificate", document: "Birth Certificate")
    let fields = [
        AttestationField(id: "state", label: "Issuing state", type: .select, options: ["Goa"]),
        AttestationField(id: "issued", label: "Date of issue", type: .date)
    ]
    let catalogue = AttestationCatalogue(
        countries: [AttestationCountry(name: "Qatar", code: "QA")], questions: [degree: fields]
    )
    let pricing = AttestationPricing(
        perCategory: ["Educational Certificate": 999, "Personal Certificate": 500],
        pickupPrice: 100, advancePercent: 50
    )
    func problem(_ code: String, _ documents: [DocumentRef]) -> String? {
        AttestationRules.selectionProblem(countryCode: code, documents: documents, catalogue: catalogue, maxDocuments: 10)
    }

    await test("the quote adds every document and pickup, and rounds the advance down") {
        let quote = AttestationRules.quote([degree, birth], pricing)
        equal(quote?.total, 1599)
        equal(quote?.advance, 799)
        expect(AttestationRules.quote([DocumentRef(category: "Unknown", document: "X")], pricing) == nil)
    }

    await test("a country and only known documents are needed to continue") {
        expect(problem("", [degree]) != nil)
        expect(problem("QA", []) != nil)
        expect(problem("QA", [birth]) != nil)
        expect(problem("QA", [degree]) == nil)
        equal(AttestationRules.unique([degree, birth, degree]), [degree, birth])
    }

    await test("every question needs an answer and a choice must be one of the choices") {
        var answers = [
            AttestationRules.answerKey(degree, "state"): "Goa",
            AttestationRules.answerKey(degree, "issued"): "2018-03-09"
        ]
        expect(AttestationRules.documentProblem(degree, fields: fields, answers: [:]) != nil)
        expect(AttestationRules.documentProblem(degree, fields: fields, answers: answers) == nil)

        let request = AttestationRules.request(
            country: AttestationCountry(name: "Qatar", code: "QA"), purpose: "Job", pickupCity: " Pune ",
            documents: [degree], catalogue: catalogue, answers: answers
        )
        let sent = String(data: BookingService.encode(request), encoding: .utf8) ?? ""
        expect(sent.contains("\"country_code\":\"QA\""), sent)
        expect(sent.contains("\"pickup_city\":\"Pune\""), sent)
        expect(sent.contains("\"value\":\"2018-03-09\""), sent)
        expect(!sent.contains("amount") && !sent.contains("price"), sent)

        answers[AttestationRules.answerKey(degree, "state")] = "Mars"
        expect(AttestationRules.documentProblem(degree, fields: fields, answers: answers) != nil)
    }

    await test("lists are read from the server and a missing price means nothing is priced") {
        let lists = """
        {"countries":[{"name":"Qatar","code":"QA"},{"name":""}],
         "categories":[{"label":"Educational Certificate","documents":[{"name":"Degree Certificate",
           "fields":[{"id":"state","label":"State","type":"select","options":["Goa"]},{"id":"u","type":"search"}]}]}],
         "common_fields":[{"common":"pickup_city","suggestions":["Pune"]}]}
        """
        let read = (try? JSONDecoder().decode(AttestationCatalogueDTO.self, from: Data(lists.utf8)))?.catalogue
        equal(read?.countries.map { $0.code }, ["QA"])
        equal(read?.questions[degree]?.map { $0.type }, [.select, .search])
        equal(read?.pickupCitySuggestions, ["Pune"])

        let prices = #"{"per_document":[{"category":"Educational Certificate","price":2500}],"advance_percent":50}"#
        expect((try? JSONDecoder().decode(AttestationPricesDTO.self, from: Data(prices.utf8)))?.pricing == nil)
    }
}

func orderStepTests() async {
    func target(_ type: String, _ key: String) -> OrderStepTarget { OrderStepTarget(actionType: type, stageKey: key) }
    func file(_ name: String = "a.pdf", _ size: Int = 100) -> PickedFile {
        PickedFile(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, size: size)
    }

    await test("each timeline action opens its own screen") {
        equal(target("pay", "book_order"), .pay)
        equal(target("schedule_pickup", "pick_up_scheduled"), .pickup)
        equal(target("share_address", "to_be_dispatched"), .deliveryAddress)
        equal(target("", "document_verification"), .uploadDocuments)
        equal(target("upload_documents", "other"), .uploadDocuments)
        equal(target("track", "dispatched"), .notBuilt)
    }

    await test("only listed file types up to 10 MB are taken") {
        expect(DocumentRules.fileProblem(file("Scan.PDF")) == nil)
        expect(DocumentRules.fileProblem(file("a.heic")) != nil)
        expect(DocumentRules.fileProblem(file("a.pdf", DocumentRules.maxFileBytes + 1)) != nil)
        expect(DocumentRules.uploadProblem(Array(repeating: file("a.pdf", DocumentRules.maxFileBytes), count: 7)) != nil)
    }

    await test("hand in needs a front for every document, sent now or before") {
        let slots = [DocumentSlot(code: "PAN", frontURL: "https://x/pan"), DocumentSlot(code: "AADHAAR", backSide: true)]
        let front = DocumentRules.partName("AADHAAR", .front)
        equal(front, "front[AADHAAR]")
        equal(DocumentRules.allFrontsPresent(slots, [:]), false)
        equal(DocumentRules.allFrontsPresent(slots, [front: file()]), true)
        equal(DocumentRules.allFrontsPresent([], [:]), false)
    }

    await test("a new address needs every field and a listed pickup city") {
        var form = AddressForm(name: "A", phone: "98765 43210", city: "Pune", pinCode: "411001", address: "1 Road")
        expect(AddressRules.problem(form, cities: ["Pune"]) == nil)
        expect(AddressRules.problem(form, cities: ["Mumbai"]) != nil)
        equal(AddressRules.input(form).phone, "9876543210")
        let sent = String(data: BookingService.encode(PickupRequest(date: "2026-12-07", timeSlot: "10-1", addressId: 7)), encoding: .utf8)
        equal(sent, #"{"address_id":7,"date":"2026-12-07","time_slot":"10-1"}"#)
        form.pinCode = "4110"
        expect(AddressRules.problem(form, cities: []) != nil)
    }

    await test("a saved address reads as street then place, skipping blanks") {
        let json = #"{"id":1,"uid":1,"user_name":"A","pin_code":411001,"flat_house":"12","area":"Baner","landmark":"","city":"Pune","state":null,"status":1,"default_set":0}"#
        let saved = try? JSONDecoder().decode(UserAddress.self, from: Data(json.utf8))
        equal(saved.map { AddressRules.describe($0) }, "12, Baner\nPune, 411001")
    }

    await test("an upload sends each file under its own name and the submit flag") {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("upload-test.txt")
        try? Data("HELLO".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let parts = [
            UploadPart(name: "front[PAN]", fileName: "my \"pan\".txt", file: url),
            UploadPart(name: "submit", value: "true")
        ]
        let body = UploadPart.body(parts, boundary: "B").flatMap { String(data: $0, encoding: .utf8) }
        equal(body, "--B\r\nContent-Disposition: form-data; name=\"front[PAN]\"; filename=\"my _pan_.txt\"\r\nContent-Type: application/octet-stream\r\n\r\nHELLO\r\n--B\r\nContent-Disposition: form-data; name=\"submit\"\r\n\r\ntrue\r\n--B--\r\n")
        expect(UploadPart.body([UploadPart(name: "x", file: url.appendingPathExtension("missing"))], boundary: "B") == nil)
    }
}

func bookingServiceTests() async {
    var logged: [String] = []
    func service() -> BookingService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return BookingService(
            baseURL: "https://dev.itzeazy.in/api/v1/", configuration: configuration, log: { logged.append($0) }
        )
    }
    func reply(_ code: Int, _ body: String) {
        FakeServer.requests.removeAll()
        FakeServer.replies = [(code, body)]
        logged.removeAll()
    }
    func error<Value>(_ result: BookingResult<Value>) -> BookingError? {
        if case .failure(let error) = result { return error }
        return nil
    }

    await test("a dummy order is posted with the token and its key, and logs hide personal details") {
        reply(200, #"{"status_code":200,"message":"ok","data":{"order_id":"TSTDMTK1"}}"#)
        let body = Data(#"{"contact":{"phone":"9876543210"},"passengers":[{"first":"Asha","passport":"P1234567"}],"type":"flight"}"#.utf8)
        let result = await service().createDummyTicket(token: "SECRET-LOGIN", key: "k1", body: body)
        equal((try? result.get())?.orderId, "TSTDMTK1")
        let sent = FakeServer.requests.first
        equal(sent?.0.url?.path, "/api/v1/dummy-tickets")
        equal(sent?.0.value(forHTTPHeaderField: "Authorization"), "Bearer SECRET-LOGIN")
        equal(sent?.0.value(forHTTPHeaderField: "Idempotency-Key"), "k1")
        let log = logged.joined(separator: "\n")
        for private_ in ["SECRET-LOGIN", "9876543210", "Asha", "P1234567"] {
            expect(!log.contains(private_), "logged \(private_)")
        }
    }

    await test("prices need no login and an order without an id is not a success") {
        reply(200, #"{"status_code":200,"data":{"flight_price":500,"hotel_price":400,"urgent_price":200,"gst_percent":18}}"#)
        let prices = await service().dummyPrices()
        equal((try? prices.get())?.pricing?.flightPrice, 500)
        expect(FakeServer.requests.first?.0.value(forHTTPHeaderField: "Authorization") == nil)
        reply(200, #"{"status_code":200,"data":{}}"#)
        let order = await service().createDummyTicket(token: "T", key: "k", body: Data("{}".utf8))
        equal(error(order)?.message, BookingError.unreadableAnswer)
    }

    await test("an attestation order is posted to its own address with the token and its key") {
        reply(200, #"{"status_code":200,"data":{"order_id":"TSTATT1"}}"#)
        let result = await service().createAttestation(token: "SECRET-LOGIN", key: "k2", body: Data(#"{"country":"Qatar"}"#.utf8))
        equal((try? result.get())?.orderId, "TSTATT1")
        let sent = FakeServer.requests.first
        equal(sent?.0.url?.path, "/api/v1/attestations")
        equal(sent?.0.value(forHTTPHeaderField: "Idempotency-Key"), "k2")
        expect(!logged.joined(separator: "\n").contains("SECRET-LOGIN"))
    }

    await test("an unavailable upload says so, and neither files nor links are logged") {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("upload-log-test.txt")
        try? Data("PRIVATE-FILE-TEXT".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        reply(503, #"{"error":"STORAGE"}"#)
        let result = await service().uploadDocuments(
            token: "SECRET-LOGIN", orderId: "TST1", parts: [UploadPart(name: "front[PAN]", fileName: "a.txt", file: url)]
        )
        equal(error(result)?.message, BookingService.uploadsUnavailable)
        equal(FakeServer.requests.first?.0.url?.path, "/api/v1/orders/TST1/documents")
        let log = logged.joined(separator: "\n")
        expect(!log.contains("PRIVATE-FILE-TEXT") && !log.contains("SECRET-LOGIN"), log)

        reply(200, #"{"status_code":200,"data":{"can_upload":true,"slots":[{"code":"PAN","front_url":"https://files/secret"}]}}"#)
        let slots = await service().documentSlots(token: "T", orderId: "TST1")
        equal((try? slots.get())?.slots?.first?.frontURL, "https://files/secret")
        expect(!logged.joined(separator: "\n").contains("files/secret"))
    }

    await test("only 401 ends the session") {
        equal(BookingError.fromHTTP(401, body: nil).isSessionExpired, true)
        equal(BookingError.fromHTTP(500, body: nil).isSessionExpired, false)
    }

    await test("server sentences are shown, bare codes are not") {
        let said = BookingError.fromHTTP(422, body: Data(#"{"message":"Bad PIN","field":"address.pin_code"}"#.utf8))
        equal(said.message, "Bad PIN")
        equal(said.field, "address.pin_code")
        let coded = BookingError.fromHTTP(409, body: Data(#"{"error":"ORDER_STAGE"}"#.utf8))
        equal(coded.message, "This step is not available for this order right now.")
        equal(BookingError.fromHTTP(503, body: nil).message, BookingError.serviceUnavailable)
    }

    await test("a retried order keeps its key and a changed one does not") {
        var made = 0
        let keys = IdempotencyKeys { made += 1; return "k\(made)" }
        let a = Data("a".utf8), b = Data("b".utf8)
        equal(keys.key(for: a), "k1")
        equal(keys.key(for: a), "k1")
        equal(keys.key(for: b), "k2")
        keys.clear()
        equal(keys.key(for: b), "k3")
    }

    await test("a second tap while an order is on its way sends nothing") {
        let submitter = OrderSubmitter()
        var sent = 0
        var answer: CheckedContinuation<BookingResult<CreatedOrder>, Never>?
        let first = Task {
            await submitter.submit(token: "T", body: Data("order".utf8)) { _, _, _ in
                sent += 1
                return await withCheckedContinuation { answer = $0 }
            }
        }
        await settleTasks()
        let second = await submitter.submit(token: "T", body: Data("order".utf8)) { _, _, _ in
            sent += 1
            return .success(CreatedOrder(orderId: "SECOND"))
        }
        expect(second == nil)
        equal(sent, 1)
        equal(submitter.isSubmitting, true)
        answer?.resume(returning: .success(CreatedOrder(orderId: "IZ9")))
        let result = await first.value
        equal(result.flatMap { try? $0.get() }?.orderId, "IZ9")
        equal(submitter.isSubmitting, false)
    }
}
