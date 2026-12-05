import Foundation
import Combine

/// What the payment screen shows. These are app states, not backend statuses.
enum PaymentScreenState: Equatable {
    /// No payment screen.
    case hidden
    case starting(orderId: String)
    case checkout(PaymentCheckout)
    /// Asking the backend what happened: the verify call, then polling.
    case confirming(orderId: String, paymentId: String)
    case succeeded(orderId: String, paymentId: String, amount: Int?, orderUpdated: Bool)
    /// No final answer yet. The user must not pay again.
    case pending(orderId: String, checking: Bool = false, note: String? = nil)
    /// A checkout was opened earlier, nothing is known to be paid, and another stage was asked for.
    case unfinished(orderId: String, amount: Int?)
    case failed(orderId: String, expired: Bool, message: String?)
    case problem(orderId: String, message: String, canRetry: Bool)
    case sessionExpired(orderId: String)
}

struct PaymentCheckout: Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let orderId: String
    let paymentId: String
    let url: String
    let returnURLPrefix: String
    let amount: Int?
    let stage: PaymentStage?

    // The URL carries a checkout token, so it never goes into a log or crash report.
    var description: String { "Checkout(orderId: \(orderId))" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: ["orderId": orderId]) }
}

/// Tells the order screens to reload. `revision` changes every time.
struct OrderPaymentChange: Equatable {
    let orderId: String
    let revision: Int
}

/// Shown when the user is taken back after a checkout in which nothing was paid.
let paymentNotReceivedMessage = "No payment received. If you have already paid, don't pay again."

/// The whole payment flow of an order: start, checkout, verify, poll, recover.
///
/// Rules it keeps (the same as the Android app):
/// - success only when the backend says `paid`;
/// - closing the checkout, a time-out or a network error never means "failed";
/// - a checkout closed while the backend still says `created` (nothing paid or in progress) takes the
///   user back to where they were; the payment stays remembered and is checked again later;
/// - one Pay tap = one idempotency key, reused until the backend answers;
/// - an order with an unresolved payment never gets a second one started automatically.
@MainActor
final class PaymentFlowController: ObservableObject {

    static let pollWindowMillis: Int64 = 120_000
    /// How long after the gateway sends the user back we wait for `created` to change.
    static let unpaidGraceMillis: Int64 = 7_000
    static let defaultPollSeconds = 3
    static let maxPollSeconds = 15
    private static let orderUpdateCheckSeconds: [Int64] = [3, 6, 12]

    /// The backend's hint, or 3 s when it sends none or something unusable. Never over 15 s.
    static func waitMillis(_ serverSeconds: Int?) -> Int64 {
        let seconds = serverSeconds.flatMap { $0 > 0 ? $0 : nil } ?? defaultPollSeconds
        return Int64(min(seconds, maxPollSeconds)) * 1000
    }

    /// Backs off by half each time, never faster than the backend asks, never over 15 s.
    static func nextDelay(_ previousMillis: Int64, _ serverSeconds: Int?) -> Int64 {
        min(max(previousMillis * 3 / 2, waitMillis(serverSeconds)), Int64(maxPollSeconds) * 1000)
    }

    @Published private(set) var state: PaymentScreenState = .hidden
    /// Orders of the signed-in user that have a payment still being confirmed (not merely opened).
    @Published private(set) var pendingOrders: Set<String> = []
    @Published private(set) var orderChange: OrderPaymentChange?
    /// A short message to show once; call `noticeShown()` afterwards.
    @Published private(set) var notice: String?

    private let gateway: PaymentsGateway
    private let store: PendingPaymentStore
    private let tokenProvider: () -> String?
    private let now: () -> Int64
    private let sleep: (Int64) async throws -> Void
    private let newIdempotencyKey: () -> String

    private final class Polling {
        let orderId: String
        let paymentId: String
        let deadline: Int64
        /// From this time on, a payment still only `created` counts as left without paying.
        let unpaidDeadline: Int64
        var delayMillis: Int64

        init(orderId: String, paymentId: String, deadline: Int64, unpaidDeadline: Int64, delayMillis: Int64) {
            self.orderId = orderId
            self.paymentId = paymentId
            self.deadline = deadline
            self.unpaidDeadline = unpaidDeadline
            self.delayMillis = delayMillis
        }
    }

    private var flowTask: Task<Void, Never>?
    private var flowGeneration = 0
    private var flowRunning = false
    private var pollingTask: Task<Void, Never>?
    private var polling: Polling?
    private var orderUpdateTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?
    private var recoveryGeneration = 0
    private var recoveryRunning = false
    private var inForeground = true
    /// The user and Pay request the visible screen belongs to.
    private var flowAccount: String?
    private var lastRequest: (orderId: String, stage: PaymentStage?, additionalPaymentId: Int?)?
    private var revision = 0

    init(
        gateway: PaymentsGateway,
        store: PendingPaymentStore,
        tokenProvider: @escaping () -> String?,
        now: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) },
        sleep: @escaping (Int64) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
        newIdempotencyKey: @escaping () -> String = { UUID().uuidString.lowercased() }
    ) {
        self.gateway = gateway
        self.store = store
        self.tokenProvider = tokenProvider
        self.now = now
        self.sleep = sleep
        self.newIdempotencyKey = newIdempotencyKey
    }

    private var currentToken: String? {
        tokenProvider().flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: - Starting a payment

    /// A Pay tap. `stage` is the stage the screen showed, or nil if it doesn't know. An additional
    /// payment also names which one with `additionalPaymentId`.
    func pay(orderId: String, stage: PaymentStage?, additionalPaymentId: Int? = nil) {
        if orderId.isEmpty || isBusy { return }
        let extraId = stage == .additional ? additionalPaymentId : nil
        if stage == .additional && extraId == nil { return }
        guard let token = currentToken else {
            state = .sessionExpired(orderId: orderId)
            return
        }
        stopPolling()
        orderUpdateTask?.cancel()
        cancelRecovery()
        let account = paymentAccountKey(for: token)
        flowAccount = account
        lastRequest = (orderId, stage, extraId)
        // Set before any suspension, so a second tap is already refused.
        state = .starting(orderId: orderId)

        launchFlow {
            guard let existing = self.store.payment(account: account, orderId: orderId) else {
                await self.start(token, self.newRecord(account, orderId, stage, extraId))
                return
            }
            if existing.paymentId != nil {
                await self.resolveKnown(token, existing, requested: stage, requestedId: extraId)
            } else if existing.stage == stage?.rawValue && existing.additionalPaymentId == extraId {
                // The earlier request's answer never arrived. Same action: same key.
                await self.start(token, existing)
            } else {
                await self.resolveUncertain(token, existing, startAfter: stage, startAfterId: extraId)
            }
        }
    }

    /// "Try again" after a recoverable problem. Re-uses the same idempotency key.
    func retry() {
        guard case .problem(_, _, let canRetry) = state, canRetry, let request = lastRequest else { return }
        pay(orderId: request.orderId, stage: request.stage, additionalPaymentId: request.additionalPaymentId)
    }

    /// "Continue payment": asks for the same checkout again with the same key.
    func continueUnfinished() {
        guard case .unfinished(let orderId, _) = state else { return }
        guard let token = currentToken else { return expireSession(orderId) }
        guard let record = store.payment(account: paymentAccountKey(for: token), orderId: orderId) else { return dismiss() }
        state = .starting(orderId: orderId)
        launchFlow { await self.start(token, record) }
    }

    private var isBusy: Bool {
        if flowRunning { return true }
        switch state {
        case .starting, .checkout, .confirming: return true
        default: return false
        }
    }

    private func launchFlow(_ work: @escaping () async -> Void) {
        flowTask?.cancel()
        flowGeneration += 1
        let generation = flowGeneration
        flowRunning = true
        flowTask = Task {
            await work()
            if generation == self.flowGeneration { self.flowRunning = false }
        }
    }

    private func cancelFlow() {
        flowTask?.cancel()
        flowTask = nil
        flowGeneration += 1
        flowRunning = false
    }

    private func newRecord(
        _ account: String, _ orderId: String, _ stage: PaymentStage?, _ additionalPaymentId: Int?
    ) -> PendingPayment {
        PendingPayment(
            accountKey: account,
            orderId: orderId,
            paymentId: nil,
            stage: stage?.rawValue,
            idempotencyKey: newIdempotencyKey(),
            createdAt: now(),
            additionalPaymentId: additionalPaymentId
        )
    }

    private func start(_ token: String, _ record: PendingPayment) async {
        // Saved before the request, so the key survives if the app is closed while waiting.
        save(record)
        let orderId = record.orderId
        let result = await gateway.start(
            token: token, orderId: orderId,
            stage: PaymentStage(wire: record.stage), idempotencyKey: record.idempotencyKey,
            additionalPaymentId: record.additionalPaymentId
        )
        if Task.isCancelled { return }
        switch result {
        case .success(let payment):
            guard payment.orderId == orderId else {
                problem(orderId, "The payment service answered for a different order. Please try again.", canRetry: true)
                return
            }
            // A server that ignored the additional payment id would answer with the order's own
            // payment: never open a checkout for something else than what was tapped.
            if record.stage == PaymentStage.additional.rawValue && !payment.pays(record.additionalPaymentId) {
                remove(record)
                orderChanged(orderId)
                problem(orderId, "We couldn't open this additional payment safely. Please contact support.", canRetry: false)
                return
            }
            var saved = record
            saved.paymentId = payment.paymentId
            saved.lastStatus = payment.status.rawValue
            save(saved)
            openCheckout(payment.asRequested(by: record))

        case .failure(let error):
            await startFailed(token, record, error)
        }
    }

    private func startFailed(_ token: String, _ record: PendingPayment, _ error: PaymentError) async {
        let orderId = record.orderId
        // With a payment id already known, a refusal says nothing about that payment: look it up.
        switch error {
        case .notDue, .stageChanged, .badRequest, .notFound:
            if let paymentId = record.paymentId {
                await checkOnce(token, orderId, paymentId)
                orderChanged(orderId)
                return
            }
        default:
            break
        }

        switch error {
        case .unauthorized:
            expireSession(orderId)
        case .notDue:
            remove(record)
            orderChanged(orderId)
            let fallback: String
            switch PaymentStage(wire: record.stage) {
            case .premium: fallback = "The Premium plan is already active or not available for this order."
            case .additional: fallback = "This additional payment is already paid."
            default: fallback = "No payment is due on this order right now."
            }
            problem(orderId, error.serverMessage ?? fallback, canRetry: false)
        case .stageChanged:
            remove(record)
            orderChanged(orderId)
            problem(
                orderId,
                error.serverMessage ?? "The payment due on this order has changed. Please check the new amount, then tap Pay again.",
                canRetry: false
            )
        case .badRequest:
            remove(record)
            problem(orderId, error.serverMessage ?? "This payment request was not accepted.", canRetry: false)
        case .notFound:
            remove(record)
            var fallback = "This order is not available for payment."
            if record.stage == PaymentStage.additional.rawValue {
                orderChanged(orderId)
                fallback = "This additional payment is no longer available."
            }
            problem(orderId, error.serverMessage ?? fallback, canRetry: false)
        case .keyReused:
            await resolveUncertain(token, record, startAfter: nil, startAfterId: nil, retryIfNothingOpen: false)
        case .gateway:
            problem(orderId, error.serverMessage ?? "The payment gateway is not responding. Please try again in a moment.", canRetry: true)
        case .unavailable:
            problem(orderId, error.serverMessage ?? "Payments are temporarily unavailable. Please try again later.", canRetry: false)
        case .network:
            problem(orderId, "We couldn't reach the server. Check your internet connection and try again.", canRetry: true)
        case .server, .invalidResponse:
            problem(orderId, error.serverMessage ?? "We couldn't start the payment. Please try again.", canRetry: true)
        }
    }

    private func openCheckout(_ payment: Payment) {
        if payment.isSettled { return settle(payment) }
        let stillOpen = payment.status == .created || payment.status == .pending
        guard stillOpen, let url = payment.checkoutURL else {
            state = .pending(orderId: payment.orderId)
            return
        }
        guard PaymentURLPolicy.isAllowedCheckoutURL(url),
              let prefix = payment.returnURLPrefix, PaymentURLPolicy.isAllowedReturnPrefix(prefix)
        else {
            problem(payment.orderId, "We couldn't open the payment page safely. Please contact support.", canRetry: false)
            return
        }
        state = .checkout(PaymentCheckout(
            orderId: payment.orderId,
            paymentId: payment.paymentId,
            url: url,
            returnURLPrefix: prefix,
            amount: payment.amount,
            stage: payment.stage
        ))
    }

    /// The order already has a payment we know the id of: find out how it stands before anything else.
    private func resolveKnown(
        _ token: String, _ record: PendingPayment, requested: PaymentStage?, requestedId: Int?
    ) async {
        guard let paymentId = record.paymentId else { return }
        let result = await gateway.status(token: token, paymentId: paymentId)
        if Task.isCancelled { return }
        switch result {
        case .success(let payment):
            if payment.isPaid {
                settle(payment)
            } else if payment.isSettled {
                // Failed or expired for good, and the user just tapped Pay: a new attempt.
                remove(record)
                await start(token, newRecord(record.accountKey, record.orderId, requested, requestedId))
            } else if payment.status == .created {
                continueExisting(record, payment.asRequested(by: record), requested: requested, requestedId: requestedId)
            } else {
                state = .pending(orderId: record.orderId)
            }

        case .failure(let error):
            if error == .unauthorized {
                expireSession(record.orderId)
            } else {
                state = .pending(orderId: record.orderId, note: "We couldn't check your earlier payment just now.")
            }
        }
    }

    /// The earlier checkout is still open and nothing was paid in it. For the same stage it opens again
    /// straight away; no new payment is created. If the user asked for another stage, they are asked
    /// first, so a different amount never opens unannounced.
    private func continueExisting(
        _ record: PendingPayment, _ payment: Payment, requested: PaymentStage?, requestedId: Int?
    ) {
        save(adopting(record, payment))
        // Buy Plan, additional payments and the order's own payments never stand in for each other:
        // a Pay button that names no stage doesn't open their checkouts, and they don't open a stage
        // checkout. One additional payment never opens another's.
        let ownCheckout: [PaymentStage?] = [.premium, .additional]
        let sameStage: Bool
        if ownCheckout.contains(requested) || ownCheckout.contains(payment.stage) {
            sameStage = requested == payment.stage && (requested != .additional || payment.pays(requestedId))
        } else {
            sameStage = requested == nil || payment.stage == nil || requested == payment.stage
        }
        if sameStage && payment.checkoutURL != nil {
            openCheckout(payment)
        } else {
            state = .unfinished(orderId: record.orderId, amount: payment.amount)
        }
    }

    /// We don't know what became of an earlier request. The order's payment list tells whether a
    /// checkout is still open; only if none is can a new one be started (`startAfter`).
    private func resolveUncertain(
        _ token: String, _ record: PendingPayment,
        startAfter: PaymentStage?, startAfterId: Int?, retryIfNothingOpen: Bool = true
    ) async {
        let orderId = record.orderId
        let result = await gateway.attempts(token: token, orderId: orderId)
        if Task.isCancelled { return }
        switch result {
        case .success(let list):
            if let open = list.first(where: { $0.orderId == orderId && !$0.isSettled }) {
                save(adopting(record, open))
                state = open.status == .created
                    ? .unfinished(orderId: orderId, amount: open.amount)
                    : .pending(orderId: orderId)
            } else if retryIfNothingOpen {
                remove(record)
                await start(token, newRecord(record.accountKey, orderId, startAfter, startAfterId))
            } else {
                remove(record)
                orderChanged(orderId)
                problem(orderId, "Your earlier payment request is closed. Please check the order, then tap Pay again.", canRetry: false)
            }

        case .failure(let error):
            if error == .unauthorized {
                expireSession(orderId)
            } else {
                problem(orderId, "We couldn't check your earlier payment. Please try again.", canRetry: true)
            }
        }
    }

    // MARK: - After the checkout

    /// The checkout closed: by returning to Itzeazy, or because the user left it (`leftByUser`).
    /// Verifies once. Repeated callbacks find the state already changed and do nothing.
    func checkoutClosed(paymentId: String, leftByUser: Bool = false) {
        guard case .checkout(let checkout) = state, checkout.paymentId == paymentId else { return }
        let orderId = checkout.orderId
        state = .confirming(orderId: orderId, paymentId: paymentId)
        // Until the backend answers, we don't know what happened in the checkout.
        markUnverified(orderId, paymentId)

        guard let token = currentToken else { return expireSession(orderId) }
        launchFlow {
            let result = await self.gateway.verify(token: token, paymentId: paymentId)
            if Task.isCancelled { return }
            switch result {
            case .success(let payment):
                if payment.isSettled {
                    self.settle(payment)
                } else if leftByUser && payment.status == .created {
                    self.returnUnpaid(payment)
                } else {
                    self.remember(payment)
                    self.beginPolling(orderId, paymentId, payment.pollAfterSeconds)
                }

            case .failure(let error):
                if error == .unauthorized {
                    self.expireSession(orderId)
                } else {
                    self.beginPolling(orderId, paymentId, nil)
                }
            }
        }
    }

    private func beginPolling(_ orderId: String, _ paymentId: String, _ serverSeconds: Int?) {
        let start = now()
        polling = Polling(
            orderId: orderId,
            paymentId: paymentId,
            deadline: start + Self.pollWindowMillis,
            unpaidDeadline: start + Self.unpaidGraceMillis,
            delayMillis: Self.waitMillis(serverSeconds)
        )
        // If the app went to the background meanwhile, enteredForeground() starts it.
        if inForeground { runPolling(checkNow: false) }
    }

    /// One loop at a time, one request at a time.
    private func runPolling(checkNow: Bool) {
        pollingTask?.cancel()
        pollingTask = Task {
            guard let current = self.polling else { return }
            var immediately = checkNow
            while true {
                if !immediately {
                    if self.now() >= current.deadline { break }
                    let wait = min(current.delayMillis, max(current.deadline - self.now(), 0))
                    do { try await self.sleep(wait) } catch { return }
                    if Task.isCancelled { return }
                }
                immediately = false
                guard let token = self.currentToken else { return self.expireSession(current.orderId) }
                let result = await self.gateway.status(token: token, paymentId: current.paymentId)
                if Task.isCancelled { return }
                switch result {
                case .success(let payment):
                    if payment.isSettled { return self.settle(payment) }
                    if payment.status == .created && self.now() >= current.unpaidDeadline {
                        return self.returnUnpaid(payment)
                    }
                    self.remember(payment)
                    current.delayMillis = Self.nextDelay(current.delayMillis, payment.pollAfterSeconds)

                case .failure(let error):
                    if error == .unauthorized { return self.expireSession(current.orderId) }
                    // No answer is not a "no": wait longer and ask again.
                    current.delayMillis = Self.nextDelay(current.delayMillis, nil)
                }
                if self.now() >= current.deadline { break }
            }
            self.polling = nil
            self.pollingTask = nil
            self.state = .pending(orderId: current.orderId)
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        polling = nil
    }

    /// Opens the pending screen for an order with a remembered payment and checks it.
    func showPending(orderId: String) {
        if isBusy { return }
        guard let token = currentToken else { return expireSession(orderId) }
        flowAccount = paymentAccountKey(for: token)
        cancelRecovery()
        state = .pending(orderId: orderId)
        checkStatus()
    }

    /// "Check payment status" on the pending and unfinished screens.
    func checkStatus() {
        let orderId: String
        switch state {
        case .pending(let id, let checking, _):
            if checking { return }
            orderId = id
        case .unfinished(let id, _):
            orderId = id
        default:
            return
        }
        guard let token = currentToken else { return expireSession(orderId) }
        guard let paymentId = store.payment(account: paymentAccountKey(for: token), orderId: orderId)?.paymentId
        else { return dismiss() }
        state = .pending(orderId: orderId, checking: true)
        launchFlow { await self.checkOnce(token, orderId, paymentId) }
    }

    private func checkOnce(_ token: String, _ orderId: String, _ paymentId: String) async {
        let result = await gateway.status(token: token, paymentId: paymentId)
        if Task.isCancelled { return }
        switch result {
        case .success(let payment):
            if payment.isSettled {
                settle(payment)
            } else {
                remember(payment)
                state = .pending(orderId: orderId, note: "Your payment is still being confirmed.")
            }

        case .failure(let error):
            if error == .unauthorized {
                expireSession(orderId)
            } else {
                state = .pending(orderId: orderId, note: "We couldn't check it just now. Please try again.")
            }
        }
    }

    private func settle(_ payment: Payment) {
        stopPolling()
        forget(payment)
        orderChanged(payment.orderId)
        if payment.isPaid {
            state = .succeeded(
                orderId: payment.orderId, paymentId: payment.paymentId,
                amount: payment.amount, orderUpdated: payment.orderUpdated
            )
            if !payment.orderUpdated { awaitOrderUpdate(payment) }
        } else {
            state = .failed(orderId: payment.orderId, expired: payment.status == .expired, message: payment.message)
        }
    }

    /// Nothing was paid: close the payment screen so the user is where they started. The payment can
    /// still be continued, and is checked again when the order is opened or the app comes back.
    private func returnUnpaid(_ payment: Payment) {
        stopPolling()
        remember(payment)
        state = .hidden
        notice = paymentNotReceivedMessage
    }

    func noticeShown() {
        notice = nil
    }

    /// Paid, but the order doesn't show it yet: look a few more times, then leave it to the backend.
    private func awaitOrderUpdate(_ paid: Payment) {
        orderUpdateTask?.cancel()
        orderUpdateTask = Task {
            for seconds in Self.orderUpdateCheckSeconds {
                do { try await self.sleep(seconds * 1000) } catch { return }
                guard !Task.isCancelled, let token = self.currentToken else { return }
                let result = await self.gateway.status(token: token, paymentId: paid.paymentId)
                if Task.isCancelled { return }
                if case .success(let latest) = result, latest.orderUpdated {
                    if case .succeeded(let orderId, let paymentId, let amount, _) = self.state, paymentId == paid.paymentId {
                        self.state = .succeeded(orderId: orderId, paymentId: paymentId, amount: amount, orderUpdated: true)
                    }
                    self.orderChanged(paid.orderId)
                    return
                }
            }
        }
    }

    // MARK: - Screen and app lifecycle

    /// Closes the payment screen. An unresolved payment stays remembered.
    func dismiss() {
        switch state {
        // A request is in flight, or the checkout is open (it closes through checkoutClosed).
        case .starting, .checkout: return
        default: break
        }
        cancelFlow()
        stopPolling()
        state = .hidden
        refreshPendingOrders()
    }

    /// The app went to the background: stop asking until it is visible again.
    func enteredBackground() {
        inForeground = false
        pollingTask?.cancel()
        pollingTask = nil
        cancelRecovery()
    }

    func enteredForeground() {
        inForeground = true
        let account = currentToken.map { paymentAccountKey(for: $0) }
        // Another user signed in: nothing of the previous one's stays on screen.
        if let flowAccount, let account, account != flowAccount {
            cancelFlow()
            stopPolling()
            orderUpdateTask?.cancel()
            self.flowAccount = nil
            state = .hidden
        }
        // Past the two minutes: one last check, then "pending".
        if polling != nil && pollingTask == nil { runPolling(checkNow: true) }
        refreshPendingOrders()
        recover()
    }

    /// Looks again at remembered payments (after a restart, or on opening an order). Quiet unless one
    /// turns out to be paid. `orderId` limits it to one order.
    func recover(orderId: String? = nil) {
        guard state == .hidden, !recoveryRunning, let token = currentToken else { return }
        let account = paymentAccountKey(for: token)
        let records = store.all(account: account).filter { orderId == nil || $0.orderId == orderId }
        refreshPendingOrders()
        if records.isEmpty { return }

        recoveryGeneration += 1
        let generation = recoveryGeneration
        recoveryRunning = true
        recoveryTask = Task {
            defer { if generation == self.recoveryGeneration { self.recoveryRunning = false } }
            for record in records {
                let found = await self.findPayment(token, record)
                if Task.isCancelled { return }
                guard let payment = found else { continue }
                // The user may have started something while we were waiting.
                if self.state != .hidden { return }
                if payment.isSettled {
                    if payment.isPaid {
                        self.flowAccount = account
                        self.settle(payment)
                        return
                    }
                    self.remove(record)
                    self.orderChanged(record.orderId)
                } else {
                    self.save(self.adopting(record, payment))
                }
            }
        }
    }

    private func cancelRecovery() {
        recoveryTask?.cancel()
        recoveryTask = nil
        recoveryGeneration += 1
        recoveryRunning = false
    }

    private func findPayment(_ token: String, _ record: PendingPayment) async -> Payment? {
        if let paymentId = record.paymentId {
            return try? await gateway.status(token: token, paymentId: paymentId).get()
        }
        // The id never arrived: adopt an open checkout for this order if there is one.
        let list = try? await gateway.attempts(token: token, orderId: record.orderId).get()
        return list?.first { $0.orderId == record.orderId && !$0.isSettled }
    }

    // MARK: - Small helpers

    /// The record, now pointing at a payment the backend reported. A key belongs to one request: if
    /// that payment is for another stage than the request asked for, it gets a fresh key.
    private func adopting(_ record: PendingPayment, _ payment: Payment) -> PendingPayment {
        var updated = record
        let answer = payment.asRequested(by: record)
        if let reported = answer.stage {
            // An additional payment is always named, so that "continue" can never turn it into the
            // order's own payment.
            let otherStage = reported == .additional
                ? record.stage != reported.rawValue || record.additionalPaymentId != answer.additionalPaymentId
                : record.stage != nil && reported.rawValue != record.stage
            updated.additionalPaymentId = reported == .additional ? answer.additionalPaymentId : nil
            if otherStage {
                updated.stage = reported.rawValue
                updated.idempotencyKey = newIdempotencyKey()
            }
        }
        updated.paymentId = payment.paymentId
        updated.lastStatus = payment.status.rawValue
        return updated
    }

    private func save(_ record: PendingPayment) {
        store.save(record)
        refreshPendingOrders()
    }

    private func remove(_ record: PendingPayment) {
        store.remove(account: record.accountKey, orderId: record.orderId)
        refreshPendingOrders()
    }

    private func remember(_ payment: Payment) {
        guard let flowAccount, var record = store.payment(account: flowAccount, orderId: payment.orderId),
              record.paymentId == payment.paymentId
        else { return }
        record.lastStatus = payment.status.rawValue
        save(record)
    }

    private func markUnverified(_ orderId: String, _ paymentId: String) {
        guard let flowAccount, var record = store.payment(account: flowAccount, orderId: orderId),
              record.paymentId == paymentId
        else { return }
        record.lastStatus = PaymentStatus.unknown.rawValue
        save(record)
    }

    /// Drops the record of a payment that has its final answer.
    private func forget(_ payment: Payment) {
        guard let account = flowAccount ?? currentToken.map({ paymentAccountKey(for: $0) }),
              let record = store.payment(account: account, orderId: payment.orderId)
        else { return }
        if record.paymentId == nil || record.paymentId == payment.paymentId { remove(record) }
    }

    private func refreshPendingOrders() {
        guard let token = currentToken else {
            pendingOrders = []
            return
        }
        pendingOrders = Set(
            store.all(account: paymentAccountKey(for: token))
                // `created` means nothing was paid or started, so nothing is being verified.
                .filter { $0.paymentId != nil && $0.lastStatus != PaymentStatus.created.rawValue }
                .map(\.orderId)
        )
    }

    private func orderChanged(_ orderId: String) {
        revision += 1
        orderChange = OrderPaymentChange(orderId: orderId, revision: revision)
    }

    private func problem(_ orderId: String, _ message: String, canRetry: Bool) {
        state = .problem(orderId: orderId, message: message, canRetry: canRetry)
    }

    private func expireSession(_ orderId: String) {
        // The remembered payment is kept: it is checked again after signing in.
        stopPolling()
        state = .sessionExpired(orderId: orderId)
    }

    /// Called when the user chooses to sign in again from the session-expired screen.
    func sessionExpiredAcknowledged() {
        state = .hidden
    }
}
