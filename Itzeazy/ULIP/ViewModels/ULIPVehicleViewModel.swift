import Foundation
import Combine

class ULIPVehicleViewModel: ObservableObject {

    // Inputs — forced to uppercase as the user types. ULIP no longer allows a lookup by
    // vehicle number, so both chassis and engine number are required together.
    @Published var chassisNumber: String = "" {
        didSet {
            let uppercased = chassisNumber.uppercased()
            if chassisNumber != uppercased { chassisNumber = uppercased }
        }
    }
    @Published var engineNumber: String = "" {
        didSet {
            let uppercased = engineNumber.uppercased()
            if engineNumber != uppercased { engineNumber = uppercased }
        }
    }

    // Output states
    @Published var searchResult: VehicleSearchResult? = nil
    @Published var isLoading: Bool = false
    @Published var errorMessage: String? = nil
    @Published var selectedChallanIDs: Set<String> = []
    // Non-blocking note from the challan lookup (e.g. "No Records Found!") — the
    // vehicle lookup itself still succeeds, this is just shown alongside it.
    @Published var challanInfoMessage: String? = nil
    @Published var isGeneratingPDF: Bool = false
    // Kept separate from isGeneratingPDF (the per-challan one) so downloading the full
    // certificate and downloading one challan's PDF never fight over the same loading flag.
    @Published var isGeneratingRegistrationPDF: Bool = false

    // Keyed by challan number — the PDF needs raw fields (department, dl_no, driver_name,
    // court/offence detail, etc.) that the slimmer `Challan` UI model doesn't carry.
    private var rawEntries: [String: ULIPChallanEntry] = [:]

    // pendingChallans stores ALL challans (pending + disposed); filter for counts/sums
    var pendingChallanCount: Int {
        searchResult?.pendingChallans.filter { $0.status.lowercased() == "pending" }.count ?? 0
    }
    // Total of ALL pending — used in the summary header badge
    var totalDue: Int {
        searchResult?.pendingChallans
            .filter { $0.status.lowercased() == "pending" }
            .reduce(0) { $0 + $1.amount } ?? 0
    }
    // Selected-only count and total — used in the bottom pay bar
    var selectedChallansCount: Int { selectedChallanIDs.count }
    var selectedTotal: Int {
        searchResult?.pendingChallans
            .filter { selectedChallanIDs.contains($0.id) }
            .reduce(0) { $0 + $1.amount } ?? 0
    }

    func toggleSelection(_ id: String) {
        if selectedChallanIDs.contains(id) {
            selectedChallanIDs.remove(id)
        } else {
            selectedChallanIDs.insert(id)
        }
    }

    func search() {
        let chassis = chassisNumber.trimmingCharacters(in: .whitespaces)
        let engine  = engineNumber.trimmingCharacters(in: .whitespaces)
        guard !chassis.isEmpty, !engine.isEmpty else {
            errorMessage = "Please enter both the chassis number and the engine number"
            return
        }

        Task { @MainActor in
            isLoading          = true
            errorMessage       = nil
            searchResult       = nil
            challanInfoMessage = nil

            do {
                // TODO: placeholder until the backend's combined chassis + engine lookup contract is
                //  confirmed (request path and fields not decided yet). For now this still uses the
                //  existing chassis-only call (ulip/vahan/05), so `engine` is validated above but
                //  NOT sent to the server.
                let envelope = try await ULIPChassisService.shared.getChassisDetails(chassisNumber: chassis)

                if let item = envelope.response?.first,
                   item.responseStatus == "SUCCESS",
                   let data = item.response {

                    var result = mapToVehicleSearchResult(data)

                    // Use registration number from response for challan lookup
                    // (needed because searching by chassis/engine — the reg no differs from input)
                    let regNo = nonEmpty(data.rcRegnNo) ?? chassis
                    if let challans = try? await fetchChallans(vehicleNumber: regNo) {
                        result = VehicleSearchResult(
                            registrationDetails: result.registrationDetails,
                            ownerDetails:        result.ownerDetails,
                            insuranceDetail:     result.insuranceDetail,
                            pucDetail:           result.pucDetail,
                            financeDetail:       result.financeDetail,
                            pendingChallans:     challans
                        )
                    }

                    searchResult = result
                } else {
                    let msg = envelope.response?.first?.message ?? envelope.message
                    errorMessage = (msg.isEmpty == false) ? msg : "No vehicle data found."
                }
            } catch {
                errorMessage = error.localizedDescription
            }

            isLoading = false
        }
    }

    func reset() {
        chassisNumber      = ""
        engineNumber       = ""
        searchResult       = nil
        errorMessage       = nil
        selectedChallanIDs = []
        challanInfoMessage = nil
    }

    // MARK: - Challan fetch + mapping

    private func fetchChallans(vehicleNumber: String) async throws -> [Challan] {
        let envelope = try await ULIPChallanService.shared.getChallanDetails(vehicleNumber: vehicleNumber)
        guard let item = envelope.response?.first,
              item.responseStatus == "SUCCESS",
              let innerData = item.response?.data else {
            // Same doubly-nested message shape as the standalone Challan screen —
            // e.g. "No Records Found!" lives on the inner response, not the outer
            // item or envelope. Non-blocking: the vehicle lookup itself still
            // succeeded, so surface this as an informational note, not an error.
            challanInfoMessage = envelope.response?.first?.response?.message
                ?? envelope.response?.first?.message
            return []
        }
        challanInfoMessage = nil
        let pending  = innerData.pendingData  ?? []
        let disposed = innerData.disposedData ?? []
        let challans = pending.compactMap  { ChallanMapper.map($0, isPending: true) }
                     + disposed.compactMap { ChallanMapper.map($0, isPending: false) }
        rawEntries = Dictionary(
            (pending + disposed).compactMap { entry -> (String, ULIPChallanEntry)? in
                guard let no = ChallanMapper.cleaned(entry.challan_no) else { return nil }
                return (no, entry)
            },
            uniquingKeysWith: { first, _ in first }
        )
        return challans
    }

    // MARK: - PDF

    /// Renders the challan identified by [id] and hands it to the system share sheet.
    func downloadPDF(for id: String) {
        guard !isGeneratingPDF, let entry = rawEntries[id] else { return }
        let rc = searchResult?.registrationDetails
        let vehicle = ChallanPDFVehicleContext(
            vehicleNumber: rc.flatMap { ChallanMapper.cleaned($0.vehicleNo) },
            ownerName: ChallanMapper.cleaned(searchResult?.ownerDetails.name),
            model: rc.flatMap { ChallanMapper.cleaned($0.model) },
            rto: rc.flatMap { ChallanMapper.cleaned($0.registeredAt) },
            vehicleClass: rc.flatMap { ChallanMapper.cleaned($0.vehicleClass) },
            chassisNo: rc.flatMap { ChallanMapper.cleaned($0.chassisNo) },
            engineNo: rc.flatMap { ChallanMapper.cleaned($0.engineNo) }
        )
        isGeneratingPDF = true
        Task { @MainActor in
            defer { isGeneratingPDF = false }
            let data = ChallanPDFService.generate(challan: entry, vehicle: vehicle)
            let fileName = "Itzeazy_Challan_\(id.filter { $0.isLetter || $0.isNumber }).pdf"
            guard let url = createTemporaryFileURL(fileName: fileName, data: data) else { return }
            presentShareSheet(items: [url])
        }
    }

    /// Renders the current vehicle's profile (registration, owner, insurance/PUC, other details —
    /// no challans, those get their own per-challan PDF) and hands it to the system share sheet.
    func downloadRegistrationPDF() {
        guard !isGeneratingRegistrationPDF, let result = searchResult else { return }
        isGeneratingRegistrationPDF = true
        Task { @MainActor in
            defer { isGeneratingRegistrationPDF = false }
            let data = RegistrationPDFService.generate(result: result)
            let fileName = "Itzeazy_RC_\(result.registrationDetails.vehicleNo.filter { $0.isLetter || $0.isNumber }).pdf"
            guard let url = createTemporaryFileURL(fileName: fileName, data: data) else { return }
            presentShareSheet(items: [url])
        }
    }

    // MARK: - Vehicle RC mapping

    private func mapToVehicleSearchResult(_ d: ULIPVehicleRCData) -> VehicleSearchResult {
        let vehicleClass    = nonEmpty(d.rcVhClassDesc)    ?? nonEmpty(d.rcVchCatgDesc) ?? nonEmpty(d.rcVhCatg) ?? "N/A"
        let ccDisplay: String = {
            if let cap = nonEmpty(d.rcCubicCap) { return "\(cap) CC" }
            return "N/A"
        }()
        let fitnessUpto     = nonEmpty(d.rcFitUpto)         ?? nonEmpty(d.rcRegnUpto) ?? "N/A"
        let financeStatus   = nonEmpty(d.rcFinancer)        ?? "N/A"
        let blacklistStatus = nonEmpty(d.rcBlacklistStatus) ?? "NONE"
        let nocDetails      = nonEmpty(d.rcNocDetails)      ?? "Not Available"

        return VehicleSearchResult(
            registrationDetails: VehicleRegistrationDetails(
                vehicleNo:    nonEmpty(d.rcRegnNo)       ?? chassisNumber,
                vehicleClass: vehicleClass,
                maker:        nonEmpty(d.rcMakerDesc)    ?? "N/A",
                model:        nonEmpty(d.rcMakerModel)   ?? "N/A",
                regDate:      nonEmpty(d.rcRegnDt)       ?? "N/A",
                fitnessUpto:  fitnessUpto,
                colour:       nonEmpty(d.rcColor)        ?? "N/A",
                registeredAt: nonEmpty(d.rcRegisteredAt) ?? "N/A",
                fuel:         nonEmpty(d.rcFuelDesc)     ?? "N/A",
                cc:           ccDisplay,
                chassisNo:    nonEmpty(d.rcChasiNo)      ?? "N/A",
                engineNo:     nonEmpty(d.rcEngNo)        ?? "N/A",
                status:       nonEmpty(d.rcStatus)       ?? "N/A"
            ),
            ownerDetails: OwnerDetails(
                name:     nonEmpty(d.rcOwnerName)   ?? "N/A",
                serialNo: nonEmpty(d.rcOwnerSr)     ?? "1",
                type:     nonEmpty(d.rcOwnerCdDesc) ?? "Individual"
            ),
            insuranceDetail: InsuranceDetail(
                provider:   nonEmpty(d.rcInsuranceComp) ?? "N/A",
                expiryDate: nonEmpty(d.rcInsuranceUpto) ?? "N/A"
            ),
            pucDetail: PUCDetail(
                validStatus: nonEmpty(d.rcPuccUpto) ?? "N/A"
            ),
            financeDetail: FinanceDetail(
                financeStatus:   financeStatus,
                blacklistStatus: blacklistStatus,
                nocDetails:      nocDetails
            ),
            pendingChallans: []
        )
    }

    private func nonEmpty(_ s: String?) -> String? {
        guard let s = s, !s.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return s
    }
}
