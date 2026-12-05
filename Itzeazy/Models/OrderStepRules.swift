import Foundation

// MARK: - Order step rules
// What the Current Status actions open, and the rules of the document upload, pickup and delivery
// address forms. No views and no network, so they can be tested. Same rules as the Android app.

// MARK: Timeline actions

/// What tapping an action on the Current Status timeline opens.
nonisolated enum OrderStepTarget: Equatable, Sendable {
    case pay, pickup, deliveryAddress, uploadDocuments, notBuilt

    private static let uploadStageKeys: Set<String> = ["document_verification", "share_documents", "document_upload"]

    init(actionType: String, stageKey: String) {
        let type = actionType.lowercased()
        let key = stageKey.lowercased()
        if type == "pay" {
            self = .pay
        } else if type == "schedule_pickup" || key == "schedule_pickup" {
            self = .pickup
        } else if type == "share_address" || key == "delivery_details_required" {
            self = .deliveryAddress
        } else if type.contains("upload") || type == "share_documents" || Self.uploadStageKeys.contains(key) {
            self = .uploadDocuments
        } else {
            self = .notBuilt
        }
    }
}

// MARK: Documents to upload

struct DocumentSlot: Decodable, Equatable {
    var code: String? = nil
    var label: String? = nil
    var required: Bool? = nil
    var backSide: Bool? = nil
    var frontURL: String? = nil
    var backURL: String? = nil

    enum CodingKeys: String, CodingKey {
        case code, label, required
        case backSide = "back_side"
        case frontURL = "front_url"
        case backURL = "back_url"
    }
}

struct DocumentSlotsDTO: Decodable {
    var canUpload: Bool?
    var slots: [DocumentSlot]?

    enum CodingKeys: String, CodingKey {
        case canUpload = "can_upload"
        case slots
    }
}

/// The server's answer to an upload, a pickup or a delivery address.
struct OrderStepResult: Decodable, Equatable {
    var message: String? = nil
    var status: String? = nil
}

nonisolated enum DocumentSide: String, Sendable {
    case front, back
}

/// A file the user picked for one side of a document, already copied into the app.
nonisolated struct PickedFile: Equatable, Sendable {
    let url: URL
    let name: String
    let size: Int
}

enum DocumentRules {
    static let allowedExtensions: Set<String> = ["gif", "jpeg", "jpg", "png", "doc", "pdf", "txt", "docx"]
    static let maxFileBytes = 10 * 1024 * 1024
    static let maxTotalBytes = 60 * 1024 * 1024
    static let maxFiles = 30

    /// The multipart field of one side of a document, e.g. "front[AADHAAR]".
    static func partName(_ code: String, _ side: DocumentSide) -> String {
        "\(side.rawValue)[\(code)]"
    }

    static func hasAllowedEnding(_ name: String) -> Bool {
        allowedExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    static func fileProblem(_ file: PickedFile) -> String? {
        if !hasAllowedEnding(file.name) { return "Only PDF, image, Word or text files can be uploaded." }
        if file.size <= 0 { return "This file is empty or cannot be read." }
        if file.size > maxFileBytes { return "Each file must be 10 MB or smaller." }
        return nil
    }

    static func uploadProblem(_ files: [PickedFile]) -> String? {
        if files.count > maxFiles { return "You can upload up to \(maxFiles) files at a time." }
        if files.reduce(0, { $0 + $1.size }) > maxTotalBytes {
            return "These files are over 60 MB together. Please upload fewer at a time."
        }
        return nil
    }

    /// The server only takes the hand-in when every listed document has its front side.
    static func allFrontsPresent(_ slots: [DocumentSlot], _ picked: [String: PickedFile]) -> Bool {
        !slots.isEmpty && slots.allSatisfy { slot in
            !(slot.frontURL ?? "").isEmpty || picked[partName(slot.code ?? "", .front)] != nil
        }
    }
}

// MARK: Pickup and delivery address

struct PickupOptionsDTO: Decodable {
    var dates: [String]?
    var timeSlots: [String]?
    var cities: [String]?
    var rules: String?

    enum CodingKeys: String, CodingKey {
        case dates
        case timeSlots = "time_slots"
        case cities, rules
    }
}

struct AddressInput: Encodable, Equatable {
    let name: String
    let phone: String
    let city: String
    let pinCode: String
    let address: String
    let save: Bool

    enum CodingKeys: String, CodingKey {
        case name, phone, city
        case pinCode = "pin_code"
        case address, save
    }
}

/// Either a saved address (`addressId`) or a new one (`address`) is sent.
struct PickupRequest: Encodable {
    let date: String
    let timeSlot: String
    var addressId: Int? = nil
    var address: AddressInput? = nil

    enum CodingKeys: String, CodingKey {
        case date
        case timeSlot = "time_slot"
        case addressId = "address_id"
        case address
    }
}

struct DeliveryAddressRequest: Encodable {
    var addressId: Int? = nil
    var address: AddressInput? = nil

    enum CodingKeys: String, CodingKey {
        case addressId = "address_id"
        case address
    }
}

/// The new-address form shared by pickup and delivery.
struct AddressForm: Equatable {
    var name = ""
    var phone = ""
    var city = ""
    var pinCode = ""
    var address = ""
    var save = false
}

enum AddressRules {
    private static func digits(_ text: String) -> String {
        text.filter { $0.isASCII && $0.isNumber }
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func problem(_ form: AddressForm, cities: [String]) -> String? {
        if trimmed(form.name).isEmpty { return "Please enter the name." }
        if !(10...15).contains(digits(form.phone).count) { return "Please enter a valid mobile number." }
        if trimmed(form.city).isEmpty { return "Please enter the city." }
        if !cities.isEmpty && !cities.contains(form.city) { return "Please select a city from the list." }
        if form.pinCode.count != 6 || digits(form.pinCode) != form.pinCode { return "Please enter the 6-digit PIN code." }
        if trimmed(form.address).isEmpty { return "Please enter the address." }
        return nil
    }

    static func input(_ form: AddressForm) -> AddressInput {
        AddressInput(
            name: trimmed(form.name),
            phone: digits(form.phone),
            city: trimmed(form.city),
            pinCode: form.pinCode,
            address: trimmed(form.address),
            save: form.save
        )
    }

    /// One readable block for a saved address: street, then place.
    static func describe(_ saved: UserAddress) -> String {
        let street = [saved.flatHouse, saved.address, saved.area, saved.landmark]
        let place = [saved.city, saved.state, saved.pinCode > 0 ? String(saved.pinCode) : ""]
        return [street, place]
            .map { parts in
                // Some old records hold the word "string" where nothing was entered.
                parts.filter { !trimmed($0).isEmpty && $0 != "string" }.joined(separator: ", ")
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
