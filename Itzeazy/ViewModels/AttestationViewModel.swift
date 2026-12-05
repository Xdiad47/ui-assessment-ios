import Foundation
import Combine

/// Backs one attestation order, from the first screen to "Place Order": the server's countries,
/// questions and prices, and what the user has entered. Leaving the flow throws it away.
final class AttestationViewModel: ObservableObject {

    // MARK: - Server lists and prices

    @Published private(set) var catalogue: AttestationCatalogue? = nil
    @Published private(set) var pricing: AttestationPricing? = nil
    @Published private(set) var loadError: String? = nil
    private(set) var countryOptions: [CountryInfo] = []
    private var isLoading = false

    // MARK: - What the user entered

    @Published private(set) var country: AttestationCountry? = nil
    @Published private(set) var documents: [DocumentRef] = []
    @Published private var answers: [String: String] = [:]
    @Published var purpose = ""
    @Published var pickupCity = ""

    // MARK: - Placing the order

    @Published private(set) var isSubmitting = false
    @Published private(set) var createdOrderId: String? = nil
    @Published var orderMessage: String? = nil
    @Published var needsLogin = false

    private let gateway: BookingGateway
    private let token: () -> String?
    private let submitter = OrderSubmitter()

    init(
        gateway: BookingGateway = BookingService(baseURL: AppEnvironment.current.baseURL),
        token: @escaping () -> String? = { AuthSessionStorage.shared.getToken() }
    ) {
        self.gateway = gateway
        self.token = token
    }

    /// Fetches the countries, questions and prices. Does nothing once loaded.
    func load() {
        guard !isLoading, catalogue == nil || pricing == nil else { return }
        isLoading = true
        loadError = nil
        Task {
            defer { isLoading = false }
            let lists = await gateway.attestationCatalogue()
            let prices = await gateway.attestationPrices()
            let loadedCatalogue = (try? lists.get())?.catalogue
            countryOptions = (loadedCatalogue?.countries ?? []).map {
                CountryInfo(name: $0.name, isoCode: $0.code, phoneCode: "")
            }
            catalogue = loadedCatalogue
            pricing = (try? prices.get())?.pricing
            if catalogue == nil || pricing == nil {
                var message = BookingError.unreadableAnswer
                if case .failure(let error) = lists {
                    message = error.message
                } else if case .failure(let error) = prices {
                    message = error.message
                }
                loadError = message
            }
        }
    }

    /// Why the first screen cannot continue, or nil once the documents are taken over.
    func startDetails(country: AttestationCountry, documents ticked: [DocumentRef]) -> String? {
        guard let catalogue, let pricing else {
            let message = loadError ?? AttestationRules.stillLoading
            load()
            return message
        }
        let unique = AttestationRules.unique(ticked)
        if let problem = AttestationRules.selectionProblem(
            countryCode: country.code, documents: unique, catalogue: catalogue, maxDocuments: pricing.maxDocuments
        ) {
            return problem
        }
        self.country = country
        documents = unique
        return nil
    }

    // MARK: - Document questions

    func fields(for ref: DocumentRef) -> [AttestationField] {
        catalogue?.questions[ref] ?? []
    }

    func answer(_ ref: DocumentRef, _ fieldId: String) -> String {
        answers[AttestationRules.answerKey(ref, fieldId)] ?? ""
    }

    func setAnswer(_ value: String, _ ref: DocumentRef, _ fieldId: String) {
        answers[AttestationRules.answerKey(ref, fieldId)] = value
    }

    func documentProblem(_ ref: DocumentRef) -> String? {
        AttestationRules.documentProblem(ref, fields: fields(for: ref), answers: answers)
    }

    // MARK: - Summary

    var quote: AttestationQuote? {
        pricing.flatMap { AttestationRules.quote(documents, $0) }
    }

    var purposeOptions: [String] {
        if let purposes = pricing?.purposes, !purposes.isEmpty { return purposes }
        return catalogue?.purposeOptions ?? []
    }

    var orderProblem: String? {
        guard let catalogue, let pricing else { return AttestationRules.stillLoading }
        if let problem = AttestationRules.orderProblem(
            countryCode: country?.code ?? "", documents: documents, catalogue: catalogue,
            maxDocuments: pricing.maxDocuments, answers: answers, purpose: purpose, pickupCity: pickupCity
        ) {
            return problem
        }
        return quote == nil ? "A price is not available for one of these documents." : nil
    }

    /// Creates the order. Nothing is charged here; the user pays from the order screen.
    func placeOrder() {
        guard !isSubmitting, createdOrderId == nil else { return }
        if let problem = orderProblem {
            orderMessage = problem
            return
        }
        guard let country, let catalogue else { return }
        guard let token = token() else {
            needsLogin = true
            return
        }
        let body = BookingService.encode(AttestationRules.request(
            country: country, purpose: purpose, pickupCity: pickupCity,
            documents: documents, catalogue: catalogue, answers: answers
        ))
        isSubmitting = true
        orderMessage = nil
        Task {
            defer { isSubmitting = false }
            let result = await submitter.submit(token: token, body: body) { token, key, body in
                await gateway.createAttestation(token: token, key: key, body: body)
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
