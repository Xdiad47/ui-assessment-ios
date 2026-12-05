import Foundation

// MARK: - Attestation rules
// Pure rules of the attestation order (no views, no network), so they can be tested.
// The questions, their choices and the prices all come from the server.

// MARK: What the server sends

struct AttestationPricesDTO: Decodable {
    struct CategoryPrice: Decodable {
        var category: String?
        var price: Int?
    }

    var perDocument: [CategoryPrice]?
    var pickupPrice: Int?
    var advancePercent: Int?
    var maxDocuments: Int?
    var purposes: [String]?

    enum CodingKeys: String, CodingKey {
        case perDocument = "per_document"
        case pickupPrice = "pickup_price"
        case advancePercent = "advance_percent"
        case maxDocuments = "max_documents"
        case purposes
    }
}

struct AttestationCatalogueDTO: Decodable {
    struct Country: Decodable {
        var name: String?
        var code: String?
    }

    struct Category: Decodable {
        var label: String?
        var documents: [Document]?
    }

    struct Document: Decodable {
        var name: String?
        var fields: [Field]?
    }

    struct Field: Decodable {
        var id: String?
        var label: String?
        var type: String?
        var options: [String]?
        var suggestions: [String]?
        var placeholder: String?
        /// Set only on the questions every order has, e.g. "purpose".
        var common: String?
    }

    var countries: [Country]?
    var popularCountries: [Country]?
    var categories: [Category]?
    var commonFields: [Field]?

    enum CodingKeys: String, CodingKey {
        case countries
        case popularCountries = "popular_countries"
        case categories
        case commonFields = "common_fields"
    }
}

// MARK: What the screens use

struct AttestationCountry: Equatable {
    let name: String
    let code: String
}

/// One ticked document, e.g. "Educational Certificate" / "Degree Certificate".
struct DocumentRef: Hashable {
    let category: String
    let document: String
}

enum AttestationFieldType {
    case text, select, search, date
}

struct AttestationField: Equatable, Identifiable {
    let id: String
    let label: String
    let type: AttestationFieldType
    var options: [String] = []
    var suggestions: [String] = []
    var placeholder: String = ""
}

struct AttestationCatalogue {
    var countries: [AttestationCountry]
    var popularCountries: [AttestationCountry] = []
    var questions: [DocumentRef: [AttestationField]]
    var pickupCitySuggestions: [String] = []
    var purposeOptions: [String] = []
}

struct AttestationPricing {
    /// Price of one document, by category.
    var perCategory: [String: Int]
    var pickupPrice: Int
    var advancePercent: Int
    var maxDocuments: Int = 10
    var purposes: [String] = []
}

struct AttestationQuoteLine: Equatable {
    let document: String
    let price: Int
}

struct AttestationQuote: Equatable {
    let lines: [AttestationQuoteLine]
    let pickupPrice: Int
    let total: Int
    let advance: Int
}

extension AttestationCatalogueDTO {
    /// Nil when there is nothing to choose from.
    var catalogue: AttestationCatalogue? {
        func list(_ countries: [Country]?) -> [AttestationCountry] {
            (countries ?? []).compactMap { country in
                guard let name = country.name, !name.isEmpty, let code = country.code, !code.isEmpty else { return nil }
                return AttestationCountry(name: name, code: code)
            }
        }
        var questions: [DocumentRef: [AttestationField]] = [:]
        for category in categories ?? [] {
            guard let label = category.label else { continue }
            for document in category.documents ?? [] {
                guard let name = document.name else { continue }
                questions[DocumentRef(category: label, document: name)] = (document.fields ?? []).compactMap { $0.formField }
            }
        }
        let all = list(countries)
        guard !all.isEmpty, !questions.isEmpty else { return nil }

        func common(_ key: String) -> Field? { commonFields?.first { $0.common == key } }
        return AttestationCatalogue(
            countries: all,
            popularCountries: list(popularCountries),
            questions: questions,
            pickupCitySuggestions: common("pickup_city")?.suggestions ?? [],
            purposeOptions: common("purpose")?.options ?? []
        )
    }
}

extension AttestationCatalogueDTO.Field {
    var formField: AttestationField? {
        guard let id, !id.isEmpty else { return nil }
        let kind: AttestationFieldType
        switch type {
        case "select": kind = .select
        case "search": kind = .search
        case "date": kind = .date
        default: kind = .text
        }
        return AttestationField(
            id: id, label: label ?? id, type: kind,
            options: options ?? [], suggestions: suggestions ?? [], placeholder: placeholder ?? ""
        )
    }
}

extension AttestationPricesDTO {
    /// Nil when any price is missing: nothing is guessed.
    var pricing: AttestationPricing? {
        var prices: [String: Int] = [:]
        for entry in perDocument ?? [] {
            if let category = entry.category, let price = entry.price { prices[category] = price }
        }
        guard !prices.isEmpty, let pickupPrice, let advancePercent else { return nil }
        return AttestationPricing(
            perCategory: prices, pickupPrice: pickupPrice, advancePercent: advancePercent,
            maxDocuments: maxDocuments ?? 10, purposes: purposes ?? []
        )
    }
}

// MARK: What is sent to create an order

struct CreateAttestationRequest: Encodable {
    struct Document: Encodable {
        let category: String
        let document: String
        let details: [AttestationAnswer]
    }

    let country: String
    let countryCode: String
    let purpose: String
    let pickupCity: String
    let documents: [Document]

    enum CodingKeys: String, CodingKey {
        case country
        case countryCode = "country_code"
        case purpose
        case pickupCity = "pickup_city"
        case documents
    }
}

// MARK: Rules

enum AttestationRules {

    static let stillLoading = "Still loading, please try again in a moment."

    static func answerKey(_ ref: DocumentRef, _ fieldId: String) -> String {
        "\(ref.category)|\(ref.document)|\(fieldId)"
    }

    /// Each ticked document once, in the order it was ticked on the first screen.
    static func unique(_ documents: [DocumentRef]) -> [DocumentRef] {
        var seen = Set<DocumentRef>()
        return documents.filter { seen.insert($0).inserted }
    }

    /// Why the user cannot continue from the first screen, or nil.
    static func selectionProblem(
        countryCode: String, documents: [DocumentRef], catalogue: AttestationCatalogue, maxDocuments: Int
    ) -> String? {
        if countryCode.isEmpty { return "Please select the country." }
        if documents.isEmpty { return "Please select a document." }
        if documents.count > maxDocuments { return "You can select up to \(maxDocuments) documents." }
        if let missing = documents.first(where: { catalogue.questions[$0] == nil }) {
            return "\"\(missing.document)\" is not available right now. Please untick it."
        }
        return nil
    }

    /// Every question of the document needs an answer; a choice must be one of the choices.
    static func documentProblem(_ ref: DocumentRef, fields: [AttestationField], answers: [String: String]) -> String? {
        for field in fields {
            let value = (answers[answerKey(ref, field.id)] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if value.isEmpty { return "Please fill in \"\(field.label)\"." }
            if field.type == .select && !field.options.contains(value) {
                return "Please select \"\(field.label)\" again."
            }
        }
        return nil
    }

    static func quote(_ documents: [DocumentRef], _ pricing: AttestationPricing) -> AttestationQuote? {
        guard !documents.isEmpty else { return nil }
        var lines: [AttestationQuoteLine] = []
        for ref in documents {
            guard let price = pricing.perCategory[ref.category] else { return nil }
            lines.append(AttestationQuoteLine(document: ref.document, price: price))
        }
        let total = lines.reduce(0) { $0 + $1.price } + pricing.pickupPrice
        // Whole rupees, rounded down.
        return AttestationQuote(
            lines: lines, pickupPrice: pricing.pickupPrice, total: total,
            advance: total * pricing.advancePercent / 100
        )
    }

    /// Why the order cannot be placed yet, or nil.
    static func orderProblem(
        countryCode: String, documents: [DocumentRef], catalogue: AttestationCatalogue,
        maxDocuments: Int, answers: [String: String], purpose: String, pickupCity: String
    ) -> String? {
        if let problem = selectionProblem(
            countryCode: countryCode, documents: documents, catalogue: catalogue, maxDocuments: maxDocuments
        ) {
            return problem
        }
        for ref in documents {
            if let problem = documentProblem(ref, fields: catalogue.questions[ref] ?? [], answers: answers) {
                return "\(ref.document): \(problem)"
            }
        }
        if purpose.isEmpty { return "Please select the purpose of attestation." }
        if pickupCity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Please enter the pickup city." }
        return nil
    }

    /// Call only after `orderProblem` returned nil.
    static func request(
        country: AttestationCountry, purpose: String, pickupCity: String,
        documents: [DocumentRef], catalogue: AttestationCatalogue, answers: [String: String]
    ) -> CreateAttestationRequest {
        CreateAttestationRequest(
            country: country.name,
            countryCode: country.code,
            purpose: purpose,
            pickupCity: pickupCity.trimmingCharacters(in: .whitespacesAndNewlines),
            documents: documents.map { ref in
                CreateAttestationRequest.Document(
                    category: ref.category,
                    document: ref.document,
                    details: (catalogue.questions[ref] ?? []).map { field in
                        AttestationAnswer(
                            id: field.id,
                            label: field.label,
                            value: (answers[answerKey(ref, field.id)] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                    }
                )
            }
        )
    }
}
