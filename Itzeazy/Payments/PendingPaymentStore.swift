import Foundation
import CryptoKit

/// Where unresolved payments are remembered. At most one per user and order.
protocol PendingPaymentStore {
    func payment(account: String, orderId: String) -> PendingPayment?
    func all(account: String) -> [PendingPayment]
    func save(_ payment: PendingPayment)
    func remove(account: String, orderId: String)
}

/// The one blob the store reads and writes; separated so tests don't touch the disk.
protocol PaymentStorage {
    func read() -> Data?
    func write(_ data: Data)
}

final class JSONPendingPaymentStore: PendingPaymentStore {
    private let storage: PaymentStorage

    init(storage: PaymentStorage) {
        self.storage = storage
    }

    func payment(account: String, orderId: String) -> PendingPayment? {
        load().first { $0.accountKey == account && $0.orderId == orderId }
    }

    func all(account: String) -> [PendingPayment] {
        load().filter { $0.accountKey == account }
    }

    func save(_ payment: PendingPayment) {
        var records = load().filter { !($0.accountKey == payment.accountKey && $0.orderId == payment.orderId) }
        records.append(payment)
        write(records)
    }

    func remove(account: String, orderId: String) {
        let records = load()
        let left = records.filter { !($0.accountKey == account && $0.orderId == orderId) }
        if left.count != records.count { write(left) }
    }

    private func load() -> [PendingPayment] {
        guard let data = storage.read() else { return [] }
        return (try? JSONDecoder().decode([PendingPayment].self, from: data)) ?? []
    }

    private func write(_ records: [PendingPayment]) {
        if let data = try? JSONEncoder().encode(records) { storage.write(data) }
    }
}

/// A file of its own, left out of backups. Written at once and atomically, because the record has to
/// survive the app being closed the moment after a payment starts.
final class FilePaymentStorage: PaymentStorage {
    private let file: URL

    init(file: URL = URL.applicationSupportDirectory.appending(path: "Payments/pending_payments.json")) {
        self.file = file
    }

    func read() -> Data? {
        try? Data(contentsOf: file)
    }

    func write(_ data: Data) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        var excluded = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
    }
}

/// A stable label for the signed-in user, taken from the session token's `user_id` (or email). Falls
/// back to a hash of the token. The token itself is never stored.
func paymentAccountKey(for token: String) -> String {
    if let id = paymentUserID(in: token) { return "user:\(id)" }
    let digest = SHA256.hash(data: Data(token.utf8))
    return "token:" + digest.map { String(format: "%02x", $0) }.joined()
}

private func paymentUserID(in token: String) -> String? {
    let parts = token.replacingOccurrences(of: "Bearer ", with: "").split(separator: ".")
    guard parts.count > 1 else { return nil }
    var payload = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
    guard let data = Data(base64Encoded: payload),
          let claims = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return nil }
    for key in ["user_id", "id", "sub", "email"] {
        if let text = claims[key] as? String, !text.isEmpty { return text }
        if let number = claims[key] as? NSNumber { return number.stringValue }
    }
    return nil
}
