import Foundation
import Combine
import UIKit
import UniformTypeIdentifiers

// MARK: - Order step view models
// "Upload Documents", "Schedule Pick Up" and "Share Address" of an existing order.

private func signOut() {
    NotificationCenter.default.post(name: .itzeazyUnauthorized, object: nil)
}

// MARK: Upload Documents

final class OrderDocumentsViewModel: ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String? = nil
    @Published private(set) var canUpload = false
    @Published private(set) var slots: [DocumentSlot] = []
    /// Chosen but not yet sent, keyed by `DocumentRules.partName`.
    @Published private(set) var picked: [String: PickedFile] = [:]
    @Published private(set) var isSubmitting = false
    @Published var message: String? = nil
    /// Set once the documents were handed in, so the screen can close.
    @Published private(set) var handedInMessage: String? = nil

    private let orderId: String
    private let gateway: OrderStepGateway
    private let token: () -> String?
    /// Copies of the picked files; removed with this view model.
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upload-\(UUID().uuidString)")

    init(
        orderId: String,
        gateway: OrderStepGateway = BookingService(baseURL: AppEnvironment.current.baseURL),
        token: @escaping () -> String? = { AuthSessionStorage.shared.getToken() }
    ) {
        self.orderId = orderId
        self.gateway = gateway
        self.token = token
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    var allFrontsPresent: Bool { DocumentRules.allFrontsPresent(slots, picked) }

    func load() {
        guard !isLoading, !isSubmitting else { return }
        guard let token = token() else {
            signOut()
            return
        }
        isLoading = true
        loadError = nil
        Task {
            defer { isLoading = false }
            switch await gateway.documentSlots(token: token, orderId: orderId) {
            case .success(let data):
                canUpload = data.canUpload == true
                slots = (data.slots ?? []).filter { !($0.code ?? "").isEmpty }
            case .failure(let error):
                if error.isSessionExpired { signOut() } else { loadError = error.message }
            }
        }
    }

    // MARK: Choosing files

    /// A file from the Files app.
    func pickFile(at url: URL, code: String, side: DocumentSide) {
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            message = "This file cannot be read."
            return
        }
        let name = url.lastPathComponent
        let isImage = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        if isImage && !DocumentRules.hasAllowedEnding(name) {
            // E.g. an iPhone HEIC picture, which the server does not take.
            pickImage(data, code: code, side: side)
        } else {
            keep(data, name: name, code: code, side: side)
        }
    }

    /// A picture from the photo library, sent as a JPEG.
    func pickImage(_ data: Data?, code: String, side: DocumentSide) {
        guard let data, let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) else {
            message = "This file cannot be read."
            return
        }
        keep(jpeg, name: "\(code)-\(side.rawValue).jpg", code: code, side: side)
    }

    private func keep(_ data: Data, name: String, code: String, side: DocumentSide) {
        // Its own folder, so two files with the same name do not overwrite each other.
        let place = folder.appendingPathComponent(UUID().uuidString)
        let copy = PickedFile(url: place.appendingPathComponent(name), name: name, size: data.count)
        if let problem = DocumentRules.fileProblem(copy) {
            message = problem
            return
        }
        do {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            try data.write(to: copy.url, options: [.atomic, .completeFileProtection])
        } catch {
            message = "This file cannot be read."
            return
        }
        picked[DocumentRules.partName(code, side)] = copy
    }

    func removeFile(_ partName: String) {
        if let file = picked.removeValue(forKey: partName) {
            try? FileManager.default.removeItem(at: file.url)
        }
    }

    // MARK: Sending

    /// Sends the chosen files, and hands the documents in when every one has its front side.
    func upload() {
        guard !isSubmitting, canUpload else { return }
        guard let token = token() else {
            signOut()
            return
        }
        let handIn = allFrontsPresent
        if !handIn && picked.isEmpty {
            message = "Please choose a file first."
            return
        }
        if let problem = DocumentRules.uploadProblem(Array(picked.values)) {
            message = problem
            return
        }
        var parts = picked.sorted { $0.key < $1.key }.map { name, file in
            UploadPart(name: name, fileName: file.name, file: file.url)
        }
        parts.append(UploadPart(name: "submit", value: handIn ? "true" : "false"))

        isSubmitting = true
        message = nil
        Task {
            switch await gateway.uploadDocuments(token: token, orderId: orderId, parts: parts) {
            case .success(let result):
                picked.keys.forEach { removeFile($0) }
                isSubmitting = false
                let said = result.message ?? ""
                let text = said.isEmpty ? (handIn ? "Documents submitted." : "Files saved.") : said
                if handIn {
                    handedInMessage = text
                } else {
                    message = text
                    load()
                }
            case .failure(let error):
                isSubmitting = false
                if error.isSessionExpired { signOut() } else { message = error.message }
            }
        }
    }
}

// MARK: Schedule Pick Up / Share Address

enum OrderAddressPurpose {
    case pickup, delivery
}

final class OrderAddressViewModel: ObservableObject {
    @Published private(set) var isLoading = false
    @Published private(set) var loadError: String? = nil
    /// Dates, time slots and cities; pickup only.
    @Published private(set) var options: PickupOptionsDTO? = nil
    @Published private(set) var savedAddresses: [UserAddress] = []
    /// Nil means the new address in `form` is used.
    @Published var selectedAddressId: Int? = nil
    @Published var form = AddressForm()
    @Published var date = ""
    @Published var timeSlot = ""
    @Published private(set) var isSubmitting = false
    @Published var message: String? = nil
    /// Set once the server accepted it, so the screen can close.
    @Published private(set) var doneMessage: String? = nil

    let purpose: OrderAddressPurpose
    private let orderId: String
    private let gateway: OrderStepGateway
    private let token: () -> String?
    private var loaded = false

    init(
        orderId: String,
        purpose: OrderAddressPurpose,
        gateway: OrderStepGateway = BookingService(baseURL: AppEnvironment.current.baseURL),
        token: @escaping () -> String? = { AuthSessionStorage.shared.getToken() }
    ) {
        self.orderId = orderId
        self.purpose = purpose
        self.gateway = gateway
        self.token = token
    }

    var cities: [String] { purpose == .pickup ? options?.cities ?? [] : [] }

    func load() {
        guard !loaded, !isLoading else { return }
        guard let token = token() else {
            signOut()
            return
        }
        isLoading = true
        loadError = nil
        Task {
            defer { isLoading = false }
            if purpose == .pickup {
                switch await gateway.pickupOptions(token: token, orderId: orderId) {
                case .success(let found):
                    options = found
                case .failure(let error):
                    if error.isSessionExpired { signOut() } else { loadError = error.message }
                    return
                }
            }
            // Without the saved addresses the user can still type one.
            switch await gateway.savedAddresses(token: token) {
            case .success(let saved):
                savedAddresses = saved
                selectedAddressId = (saved.first { $0.isDefault } ?? saved.first)?.id
            case .failure(let error):
                if error.isSessionExpired {
                    signOut()
                    return
                }
            }
            loaded = true
        }
    }

    var problem: String? {
        if purpose == .pickup {
            if date.isEmpty { return "Please select the pickup date." }
            if timeSlot.isEmpty { return "Please select the time slot." }
        }
        if selectedAddressId != nil { return nil }
        return AddressRules.problem(form, cities: cities)
    }

    func submit() {
        guard !isSubmitting, doneMessage == nil else { return }
        guard let token = token() else {
            signOut()
            return
        }
        if let problem {
            message = problem
            return
        }
        let newAddress = selectedAddressId == nil ? AddressRules.input(form) : nil

        isSubmitting = true
        message = nil
        Task {
            defer { isSubmitting = false }
            let result: BookingResult<OrderStepResult>
            switch purpose {
            case .pickup:
                result = await gateway.schedulePickup(token: token, orderId: orderId, request: PickupRequest(
                    date: date, timeSlot: timeSlot, addressId: selectedAddressId, address: newAddress
                ))
            case .delivery:
                result = await gateway.setDeliveryAddress(token: token, orderId: orderId, request: DeliveryAddressRequest(
                    addressId: selectedAddressId, address: newAddress
                ))
            }
            switch result {
            case .success(let answer):
                let said = answer.message ?? ""
                doneMessage = said.isEmpty ? (purpose == .pickup ? "Pickup scheduled." : "Address shared.") : said
            case .failure(let error):
                if error.isSessionExpired { signOut() } else { message = error.message }
            }
        }
    }
}
