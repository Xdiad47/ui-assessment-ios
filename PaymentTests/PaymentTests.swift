import Foundation
import Combine

// Tests of the iOS payment code, run on the Mac with PaymentTests/run.sh. No Simulator, no phone and
// no real payment: the backend is faked and time is simulated. They mirror the Android tests.

// MARK: - A very small test runner

var checksFailed = 0
var testsRun = 0
var currentTest = ""

func expect(_ condition: Bool, _ what: String = "", line: Int = #line) {
    if !condition {
        checksFailed += 1
        print("  FAILED [\(currentTest)] line \(line) \(what)")
    }
}

func equal<T: Equatable>(_ actual: T, _ expected: T, _ what: String = "", line: Int = #line) {
    expect(actual == expected, "\(what) expected \(expected), got \(actual)", line: line)
}

func test(_ name: String, _ body: () async -> Void) async {
    currentTest = name
    testsRun += 1
    await body()
}

// MARK: - Simulated time

/// Lets every task that is ready to run do so.
func settleTasks() async {
    for _ in 0..<60 { await Task.yield() }
}

final class VirtualClock {
    private(set) var now: Int64 = 1_000_000
    private var nextId = 0
    private var sleepers: [Int: (due: Int64, continuation: CheckedContinuation<Void, Error>)] = [:]

    func sleep(_ millis: Int64) async throws {
        nextId += 1
        let id = nextId
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    sleepers[id] = (now + millis, continuation)
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.sleepers.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
            }
        }
    }

    /// Moves time forward, waking sleepers in order.
    func advance(_ millis: Int64) async {
        let target = now + millis
        await settleTasks()
        while let next = sleepers.min(by: { $0.value.due < $1.value.due }), next.value.due <= target {
            sleepers.removeValue(forKey: next.key)
            now = max(now, next.value.due)
            next.value.continuation.resume()
            await settleTasks()
        }
        now = target
        await settleTasks()
    }

    func advanceUntilIdle() async {
        await settleTasks()
        while let next = sleepers.values.map(\.due).min() {
            await advance(max(next - now, 0))
        }
    }
}

// MARK: - Fakes

let order = "ORDER1"

func payment(
    _ status: PaymentStatus = .created, id: String = "P1", orderId: String = order,
    isFinal: Bool? = nil, orderUpdated: Bool = true,
    url: String? = "https://api.pluralpay.in/c?token=t",
    prefix: String? = "https://app.itzeazy.in/api/v1/payments/return",
    pollAfter: Int? = 3, stage: PaymentStage? = .advance
) -> Payment {
    Payment(
        paymentId: id, orderId: orderId, amount: 1, stage: stage, status: status, isFinal: isFinal,
        orderUpdated: orderUpdated, checkoutURL: url, returnURLPrefix: prefix,
        pollAfterSeconds: pollAfter, message: nil
    )
}

final class FakeGateway: PaymentsGateway {
    struct Start: Equatable { let orderId: String; let stage: PaymentStage?; let key: String; var additionalId: Int? = nil }

    var starts: [Start] = []
    var verifies: [String] = []
    /// Simulated time of every status request.
    var statusTimes: [Int64] = []
    var attemptCalls = 0
    var clock: VirtualClock

    var onStart: (Start) -> PaymentResult<Payment> = { _ in .success(payment()) }
    var onVerify: () -> PaymentResult<Payment> = { .success(payment(.pending)) }
    var onStatus: () -> PaymentResult<Payment> = { .success(payment(.pending)) }
    var onAttempts: () -> PaymentResult<[Payment]> = { .success([]) }

    init(clock: VirtualClock) { self.clock = clock }

    func start(
        token: String, orderId: String, stage: PaymentStage?, idempotencyKey: String, additionalPaymentId: Int?
    ) async -> PaymentResult<Payment> {
        let call = Start(orderId: orderId, stage: stage, key: idempotencyKey, additionalId: additionalPaymentId)
        starts.append(call)
        return onStart(call)
    }

    func attempts(token: String, orderId: String) async -> PaymentResult<[Payment]> {
        attemptCalls += 1
        return onAttempts()
    }

    func verify(token: String, paymentId: String) async -> PaymentResult<Payment> {
        verifies.append(paymentId)
        return onVerify()
    }

    func status(token: String, paymentId: String) async -> PaymentResult<Payment> {
        statusTimes.append(clock.now)
        return onStatus()
    }
}

final class MemoryStorage: PaymentStorage {
    var value: Data?
    init(_ value: Data? = nil) { self.value = value }
    func read() -> Data? { value }
    func write(_ data: Data) { value = data }
}

/// Everything one flow test needs.
final class World {
    let clock = VirtualClock()
    lazy var gateway = FakeGateway(clock: clock)
    let storage = MemoryStorage()
    lazy var store = JSONPendingPaymentStore(storage: storage)
    var token: String? = "token-of-user-a"
    var keys = 0

    func newFlow() -> PaymentFlowController {
        PaymentFlowController(
            gateway: gateway,
            store: store,
            tokenProvider: { self.token },
            now: { self.clock.now },
            sleep: { try await self.clock.sleep($0) },
            newIdempotencyKey: {
                self.keys += 1
                return "idempotency-key-\(self.keys)"
            }
        )
    }

    var saved: PendingPayment? { store.payment(account: paymentAccountKey(for: token!), orderId: order) }

    /// Starts a payment and leaves the checkout open.
    func openCheckout(_ flow: PaymentFlowController) async {
        flow.pay(orderId: order, stage: .advance)
        await settleTasks()
        expect(isCheckout(flow), "checkout should be open, state \(flow.state)")
    }

    func leaveWithoutPaying(_ flow: PaymentFlowController) async {
        await openCheckout(flow)
        gateway.onVerify = { .success(payment(.created)) }
        gateway.onStatus = { .success(payment(.created)) }
        flow.checkoutClosed(paymentId: "P1", leftByUser: true)
        await settleTasks()
    }

    func leaveUnfinished() async -> PaymentFlowController {
        let flow = newFlow()
        await openCheckout(flow)
        flow.checkoutClosed(paymentId: "P1")
        await settleTasks()
        flow.dismiss()
        gateway.statusTimes.removeAll()
        return flow
    }
}

func isCheckout(_ flow: PaymentFlowController) -> Bool { if case .checkout = flow.state { return true }; return false }
func isPending(_ flow: PaymentFlowController) -> Bool { if case .pending = flow.state { return true }; return false }
func isConfirming(_ flow: PaymentFlowController) -> Bool { if case .confirming = flow.state { return true }; return false }
func isSucceeded(_ flow: PaymentFlowController) -> Bool { if case .succeeded = flow.state { return true }; return false }
func isUnfinished(_ flow: PaymentFlowController) -> Bool { if case .unfinished = flow.state { return true }; return false }
func isProblem(_ flow: PaymentFlowController) -> Bool { if case .problem = flow.state { return true }; return false }
func canRetry(_ flow: PaymentFlowController) -> Bool? { if case .problem(_, _, let value) = flow.state { return value }; return nil }

// MARK: - Flow

func flowTests() async {
    await test("pay opens the checkout and remembers the payment") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        equal(world.gateway.starts, [.init(orderId: order, stage: .advance, key: "idempotency-key-1")])
        equal(world.saved?.paymentId, "P1")
        expect(flow.pendingOrders.isEmpty, "only opened: nothing to verify")
    }

    await test("rapid taps start one checkout") {
        let world = World(); let flow = world.newFlow()
        for _ in 0..<5 { flow.pay(orderId: order, stage: .advance) }
        await settleTasks()
        flow.pay(orderId: order, stage: .advance)
        await settleTasks()
        equal(world.gateway.starts.count, 1)
    }

    await test("a network failure keeps the key and retry sends the same one") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.network) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        equal(canRetry(flow), true)
        world.gateway.onStart = { _ in .success(payment()) }
        flow.retry(); await settleTasks()
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-1"])
        expect(isCheckout(flow))
    }

    await test("the key survives an app restart") {
        let world = World()
        world.gateway.onStart = { _ in .failure(.network) }
        world.newFlow().pay(orderId: order, stage: .advance); await settleTasks()
        world.gateway.onStart = { _ in .success(payment()) }
        world.newFlow().pay(orderId: order, stage: .advance); await settleTasks()
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-1"])
    }

    await test("payments unavailable offers no retry and does not loop") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.unavailable(nil)) }
        flow.pay(orderId: order, stage: .advance); await world.clock.advanceUntilIdle()
        equal(canRetry(flow), false)
        flow.retry(); await settleTasks()
        equal(world.gateway.starts.count, 1)
    }

    await test("not due and stage changed refresh the order and forget the request") {
        for error in [PaymentError.notDue(nil), .stageChanged(nil), .badRequest(nil), .notFound(nil)] {
            let world = World(); let flow = world.newFlow()
            world.gateway.onStart = { _ in .failure(error) }
            flow.pay(orderId: order, stage: .advance); await settleTasks()
            expect(isProblem(flow), "\(error)")
            expect(world.saved == nil, "\(error)")
            if case .notDue = error { equal(flow.orderChange?.orderId, order) }
            if case .stageChanged = error { equal(flow.orderChange?.orderId, order) }
        }
    }

    await test("a reused key adopts the open checkout instead of starting another") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.keyReused(nil)) }
        world.gateway.onAttempts = { .success([payment(.created, id: "P5")]) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        expect(isUnfinished(flow))
        equal(world.saved?.paymentId, "P5")
        equal(world.gateway.starts.count, 1)
    }

    await test("a reused key with nothing open waits for the user") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.keyReused(nil)) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        equal(canRetry(flow), false)
        equal(world.gateway.starts.count, 1)
        expect(world.saved == nil)
    }

    await test("an expired session keeps the payment for later") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.unauthorized) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        equal(flow.state, .sessionExpired(orderId: order))
        expect(world.saved != nil)
        flow.sessionExpiredAcknowledged()
        equal(flow.state, .hidden)
    }

    await test("signed out shows sign in without any request") {
        let world = World(); let flow = world.newFlow()
        world.token = nil
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        equal(flow.state, .sessionExpired(orderId: order))
        expect(world.gateway.starts.isEmpty)
    }

    await test("an answer for another order is refused") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .success(payment(orderId: "OTHER")) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        expect(isProblem(flow))
    }

    await test("unsafe checkout or return addresses are never opened") {
        let bad: [(String?, String?)] = [
            ("https://attacker.com/c", "https://app.itzeazy.in/api/v1/payments/return"),
            ("http://api.pluralpay.in/c", "https://app.itzeazy.in/api/v1/payments/return"),
            ("https://api.pluralpay.in/c", "https://attacker.com/return"),
            ("https://api.pluralpay.in/c", nil)
        ]
        for (url, prefix) in bad {
            let world = World(); let flow = world.newFlow()
            world.gateway.onStart = { _ in .success(payment(url: url, prefix: prefix)) }
            flow.pay(orderId: order, stage: .advance); await settleTasks()
            expect(isProblem(flow), "\(url ?? "nil") \(prefix ?? "nil")")
        }
    }

    await test("no checkout address means pending") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .success(payment(url: nil)) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        expect(isPending(flow))
    }

    await test("closing the checkout verifies exactly once") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .success(payment(.paid)) }
        for _ in 0..<4 { flow.checkoutClosed(paymentId: "P1") }
        await world.clock.advanceUntilIdle()
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advanceUntilIdle()
        equal(world.gateway.verifies, ["P1"])
        expect(isSucceeded(flow))
        expect(world.gateway.statusTimes.isEmpty)
        expect(world.saved == nil)
        equal(flow.orderChange?.orderId, order)
    }

    await test("a callback for another payment is ignored") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        flow.checkoutClosed(paymentId: "OLD"); await settleTasks()
        expect(world.gateway.verifies.isEmpty)
        expect(isCheckout(flow))
    }

    await test("the checkout cannot be dismissed without verifying") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        flow.dismiss()
        expect(isCheckout(flow))
    }

    await test("polling backs off, stops after two minutes and ends as pending, not failed") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        let closedAt = world.clock.now
        world.gateway.onVerify = { .success(payment(.created, isFinal: true)) }
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advanceUntilIdle()
        let times = [closedAt] + world.gateway.statusTimes
        let gaps = zip(times, times.dropFirst()).map { $1 - $0 }
        equal(Array(gaps.prefix(5)), [3_000, 4_500, 6_750, 10_125, 15_000])
        expect(gaps.allSatisfy { $0 <= 15_000 })
        expect((world.gateway.statusTimes.last ?? 0) - closedAt <= 120_000)
        expect(isPending(flow))
        equal(world.saved?.paymentId, "P1")
        equal(world.gateway.verifies.count, 1)
    }

    await test("a delayed confirmation is picked up by polling") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        var asked = 0
        world.gateway.onStatus = { asked += 1; return .success(payment(asked < 3 ? .pending : .paid)) }
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advanceUntilIdle()
        expect(isSucceeded(flow))
        equal(world.gateway.statusTimes.count, 3)
    }

    await test("network errors during verify and polling are not failures") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .failure(.network) }
        var asked = 0
        world.gateway.onStatus = {
            asked += 1
            if asked == 1 { return .failure(.network) }
            if asked == 2 { return .failure(.notFound(nil)) }
            return .success(payment(.paid))
        }
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advanceUntilIdle()
        expect(isSucceeded(flow))
    }

    await test("failed and expired are shown only when final") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .success(payment(.failed, isFinal: false)) }
        world.gateway.onStatus = { .success(payment(.expired, isFinal: true)) }
        flow.checkoutClosed(paymentId: "P1"); await settleTasks()
        expect(isConfirming(flow))
        await world.clock.advanceUntilIdle()
        equal(flow.state, .failed(orderId: order, expired: true, message: nil))
        expect(world.saved == nil)
    }

    await test("an unknown status stays unresolved") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .success(payment(.unknown, isFinal: true)) }
        world.gateway.onStatus = { .success(payment(.unknown, isFinal: true)) }
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advanceUntilIdle()
        expect(isPending(flow))
        expect(world.saved != nil)
    }

    await test("polling stops in the background and resumes in the foreground") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advance(4_000)
        flow.enteredBackground()
        let before = world.gateway.statusTimes.count
        await world.clock.advance(30_000)
        equal(world.gateway.statusTimes.count, before)
        flow.enteredForeground(); await settleTasks()
        equal(world.gateway.statusTimes.count, before + 1)
    }

    await test("coming back after the window checks once and shows pending") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        flow.checkoutClosed(paymentId: "P1"); await settleTasks()
        flow.enteredBackground()
        await world.clock.advance(600_000)
        flow.enteredForeground()
        await world.clock.advanceUntilIdle()
        equal(world.gateway.statusTimes.count, 1)
        expect(isPending(flow))
    }

    await test("leaving the confirming screen cancels polling but keeps the payment") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advance(4_000)
        flow.dismiss()
        let before = world.gateway.statusTimes.count
        await world.clock.advanceUntilIdle()
        equal(world.gateway.statusTimes.count, before)
        equal(flow.state, .hidden)
        equal(world.saved?.paymentId, "P1")
    }

    await test("a paid order that is not updated yet is checked again") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .success(payment(.paid, orderUpdated: false)) }
        world.gateway.onStatus = { .success(payment(.paid, orderUpdated: true)) }
        flow.checkoutClosed(paymentId: "P1"); await settleTasks()
        equal(flow.state, .succeeded(orderId: order, paymentId: "P1", amount: 1, orderUpdated: false))
        let first = flow.orderChange?.revision ?? 0
        await world.clock.advanceUntilIdle()
        equal(flow.state, .succeeded(orderId: order, paymentId: "P1", amount: 1, orderUpdated: true))
        expect((flow.orderChange?.revision ?? 0) > first)
    }

    // Leaving without paying

    await test("leaving the checkout with nothing paid goes straight back") {
        let world = World(); let flow = world.newFlow()
        await world.leaveWithoutPaying(flow)
        equal(flow.state, .hidden)
        equal(flow.notice, paymentNotReceivedMessage)
        await world.clock.advanceUntilIdle()
        equal(world.gateway.verifies, ["P1"])
        expect(world.gateway.statusTimes.isEmpty)
        equal(world.saved?.paymentId, "P1")
        expect(flow.pendingOrders.isEmpty)
        flow.noticeShown()
        expect(flow.notice == nil)
    }

    await test("leaving while a payment is in progress still confirms it") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        flow.checkoutClosed(paymentId: "P1", leftByUser: true); await settleTasks()
        expect(isConfirming(flow))
        equal(flow.pendingOrders, [order])
    }

    await test("a return from the gateway with nothing paid goes back after a short wait") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        let closedAt = world.clock.now
        world.gateway.onVerify = { .success(payment(.created)) }
        world.gateway.onStatus = { .success(payment(.created)) }
        flow.checkoutClosed(paymentId: "P1"); await settleTasks()
        expect(isConfirming(flow))
        await world.clock.advanceUntilIdle()
        equal(flow.state, .hidden)
        equal(world.gateway.statusTimes.map { $0 - closedAt }, [3_000, 7_500])
        expect(flow.pendingOrders.isEmpty)
    }

    await test("a confirmation arriving just after the return is still shown") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .success(payment(.created)) }
        world.gateway.onStatus = { .success(payment(.paid)) }
        flow.checkoutClosed(paymentId: "P1")
        await world.clock.advanceUntilIdle()
        expect(isSucceeded(flow))
    }

    await test("paying again after leaving reopens the same checkout at once") {
        let world = World(); let flow = world.newFlow()
        await world.leaveWithoutPaying(flow)
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        expect(isCheckout(flow))
        equal(world.gateway.statusTimes.count, 1)
        equal(world.gateway.starts.count, 1)
    }

    await test("a button with no stage also reopens the open checkout") {
        let world = World(); let flow = world.newFlow()
        await world.leaveWithoutPaying(flow)
        flow.pay(orderId: order, stage: nil); await settleTasks()
        expect(isCheckout(flow))
        equal(world.gateway.starts.count, 1)
    }

    await test("an untouched checkout found after a restart shows no pending notice") {
        let world = World()
        await world.openCheckout(world.newFlow())
        world.gateway.onStatus = { .success(payment(.created)) }
        let restarted = world.newFlow()
        restarted.recover(orderId: order); await settleTasks()
        equal(world.saved?.paymentId, "P1")
        expect(restarted.pendingOrders.isEmpty)
    }

    await test("a checkout that could not be checked still shows the pending notice") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .failure(.network) }
        world.gateway.onStatus = { .failure(.network) }
        flow.checkoutClosed(paymentId: "P1", leftByUser: true)
        await world.clock.advanceUntilIdle()
        expect(isPending(flow))
        equal(flow.pendingOrders, [order])
    }

    await test("a payment that succeeds after the user left is announced later") {
        let world = World(); let flow = world.newFlow()
        await world.leaveWithoutPaying(flow)
        world.gateway.onStatus = { .success(payment(.paid)) }
        flow.enteredForeground(); await settleTasks()
        expect(isSucceeded(flow))
        expect(world.saved == nil)
    }

    // An earlier payment exists

    await test("another stage asks first, then continues with the same key") {
        let world = World(); let flow = await world.leaveUnfinished()
        world.gateway.onStatus = { .success(payment(.created)) }
        flow.pay(orderId: order, stage: .balance); await settleTasks()
        expect(isUnfinished(flow))
        equal(world.gateway.starts.count, 1)
        flow.continueUnfinished(); await settleTasks()
        expect(isCheckout(flow))
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-1"])
    }

    await test("a pending payment blocks a second one") {
        let world = World(); let flow = await world.leaveUnfinished()
        world.gateway.onStatus = { .success(payment(.pending)) }
        flow.pay(orderId: order, stage: .balance); await settleTasks()
        expect(isPending(flow))
        equal(world.gateway.starts.count, 1)
    }

    await test("an unreachable status also blocks a second payment") {
        let world = World(); let flow = await world.leaveUnfinished()
        world.gateway.onStatus = { .failure(.network) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        expect(isPending(flow))
        equal(world.gateway.starts.count, 1)
    }

    await test("after a final failure a new attempt gets a new key") {
        let world = World(); let flow = await world.leaveUnfinished()
        world.gateway.onStatus = { .success(payment(.expired, isFinal: true)) }
        world.gateway.onStart = { _ in .success(payment(id: "P2")) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-2"])
        expect(isCheckout(flow))
    }

    await test("an already paid payment shows success without starting again") {
        let world = World(); let flow = await world.leaveUnfinished()
        world.gateway.onStatus = { .success(payment(.paid)) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        expect(isSucceeded(flow))
        equal(world.gateway.starts.count, 1)
    }

    await test("the balance is paid separately after the advance") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.gateway.onVerify = { .success(payment(.paid)) }
        flow.checkoutClosed(paymentId: "P1"); await settleTasks()
        flow.dismiss()
        world.gateway.onStart = { _ in .success(payment(id: "P2", stage: .balance)) }
        flow.pay(orderId: order, stage: .balance); await settleTasks()
        equal(world.gateway.starts.map(\.stage), [.advance, .balance])
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-2"])
    }

    await test("a different stage after an unanswered request checks the order first") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.network) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        flow.dismiss()
        world.gateway.onStart = { _ in .success(payment(id: "P2", stage: .balance)) }
        flow.pay(orderId: order, stage: .balance); await settleTasks()
        equal(world.gateway.attemptCalls, 1)
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-2"])
    }

    await test("adopting a checkout of another stage does not reuse the old key") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.network) }
        flow.pay(orderId: order, stage: .advance); await settleTasks()
        flow.dismiss()
        world.gateway.onAttempts = { .success([payment(.created, id: "P9", stage: .balance)]) }
        flow.pay(orderId: order, stage: .full); await settleTasks()
        expect(isUnfinished(flow))
        equal(world.saved?.stage, "balance")
        equal(world.saved?.idempotencyKey, "idempotency-key-2")
    }

    // Buy Plan

    await test("buy plan reopens its own checkout even when the backend calls it full") {
        let world = World(); let flow = world.newFlow()
        let asFull = payment(stage: .full)
        world.gateway.onStart = { _ in .success(asFull) }
        world.gateway.onStatus = { .success(asFull) }
        world.gateway.onVerify = { .success(asFull) }
        flow.pay(orderId: order, stage: .premium); await settleTasks()
        expect(isCheckout(flow))
        flow.checkoutClosed(paymentId: "P1", leftByUser: true); await settleTasks()
        flow.pay(orderId: order, stage: .premium); await settleTasks()
        expect(isCheckout(flow), "state \(flow.state)")
        equal(world.saved?.stage, "premium")
        equal(world.gateway.starts.count, 1)
    }

    await test("an open plan checkout is not opened by another pay button without asking") {
        let world = World()
        let asFull = payment(stage: .full)
        world.gateway.onStart = { _ in .success(asFull) }
        world.gateway.onStatus = { .success(asFull) }
        world.newFlow().pay(orderId: order, stage: .premium); await settleTasks()
        for stage in [PaymentStage.advance, .full, nil] {
            let flow = world.newFlow()
            flow.pay(orderId: order, stage: stage); await settleTasks()
            expect(isUnfinished(flow), "\(String(describing: stage))")
        }
        let flow = world.newFlow()
        flow.pay(orderId: order, stage: nil); await settleTasks()
        flow.continueUnfinished(); await settleTasks()
        equal(world.gateway.starts.last, .init(orderId: order, stage: .premium, key: "idempotency-key-1"))
    }

    await test("buy plan does not open an unfinished advance checkout without asking") {
        let world = World()
        await world.openCheckout(world.newFlow())
        let restarted = world.newFlow()
        world.gateway.onStatus = { .success(payment()) }
        restarted.pay(orderId: order, stage: .premium); await settleTasks()
        expect(isUnfinished(restarted))
        equal(world.gateway.starts.count, 1)
    }

    await test("a buy plan request with no answer is retried as buy plan") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .failure(.network) }
        flow.pay(orderId: order, stage: .premium); await settleTasks()
        world.gateway.onStart = { _ in .success(payment(stage: .full)) }
        flow.retry(); await settleTasks()
        equal(world.gateway.starts.map(\.stage), [.premium, .premium])
        equal(world.gateway.starts.map(\.key), ["idempotency-key-1", "idempotency-key-1"])
        equal(world.saved?.stage, "premium")
    }

    // Additional payments

    func extra(_ id: Int) -> Payment {
        var value = payment(id: "X\(id)", stage: .additional)
        value.additionalPaymentId = id
        return value
    }

    func remembered(_ world: World, stage: String, paymentId: String, additionalId: Int? = nil) {
        world.store.save(PendingPayment(
            accountKey: paymentAccountKey(for: world.token!), orderId: order, paymentId: paymentId, stage: stage,
            idempotencyKey: "old-key", createdAt: 0, additionalPaymentId: additionalId
        ))
    }

    await test("an additional payment is started with its id and remembered") {
        let world = World(); let flow = world.newFlow()
        world.gateway.onStart = { _ in .success(extra(7)) }
        flow.pay(orderId: order, stage: .additional, additionalPaymentId: 7); await settleTasks()
        equal(world.gateway.starts, [.init(orderId: order, stage: .additional, key: "idempotency-key-1", additionalId: 7)])
        expect(isCheckout(flow))
        equal(world.saved?.additionalPaymentId, 7)
    }

    await test("an additional payment without an id starts nothing") {
        let world = World(); let flow = world.newFlow()
        flow.pay(orderId: order, stage: .additional); await settleTasks()
        expect(world.gateway.starts.isEmpty)
        equal(flow.state, .hidden)
    }

    await test("a checkout for something else is never opened for an additional payment") {
        let world = World(); let flow = world.newFlow()
        // What a server that ignores the id would do: answer with the order's advance payment.
        world.gateway.onStart = { _ in .success(payment()) }
        flow.pay(orderId: order, stage: .additional, additionalPaymentId: 7); await settleTasks()
        expect(isProblem(flow))
        expect(world.saved == nil)
        world.gateway.onStart = { _ in .success(extra(8)) }
        flow.dismiss()
        flow.pay(orderId: order, stage: .additional, additionalPaymentId: 7); await settleTasks()
        expect(isProblem(flow))
    }

    await test("an open advance checkout is not replaced by an additional payment") {
        let world = World(); let flow = world.newFlow()
        remembered(world, stage: "advance", paymentId: "P1")
        world.gateway.onStatus = { .success(payment()) }
        flow.pay(orderId: order, stage: .additional, additionalPaymentId: 7); await settleTasks()
        expect(isUnfinished(flow))
        expect(world.gateway.starts.isEmpty)
    }

    await test("one additional payment never opens another's checkout") {
        let world = World()
        remembered(world, stage: "additional", paymentId: "X7", additionalId: 7)
        world.gateway.onStatus = { .success(extra(7)) }
        let other = world.newFlow()
        other.pay(orderId: order, stage: .additional, additionalPaymentId: 8); await settleTasks()
        expect(isUnfinished(other))
        let same = world.newFlow()
        same.pay(orderId: order, stage: .additional, additionalPaymentId: 7); await settleTasks()
        expect(isCheckout(same))
        expect(world.gateway.starts.isEmpty)
    }

    await test("a general pay now never opens an additional payment's checkout") {
        let world = World(); let flow = world.newFlow()
        remembered(world, stage: "additional", paymentId: "X7", additionalId: 7)
        world.gateway.onStatus = { .success(extra(7)) }
        flow.pay(orderId: order, stage: nil); await settleTasks()
        expect(isUnfinished(flow))
        world.gateway.onStart = { _ in .success(extra(7)) }
        flow.continueUnfinished(); await settleTasks()
        equal(world.gateway.starts, [.init(orderId: order, stage: .additional, key: "old-key", additionalId: 7)])
    }

    // Recovery

    await test("after a restart a paid payment is announced and forgotten") {
        let world = World()
        await world.openCheckout(world.newFlow())
        world.gateway.onStatus = { .success(payment(.paid)) }
        let restarted = world.newFlow()
        restarted.recover(); await settleTasks()
        expect(isSucceeded(restarted))
        expect(world.saved == nil)
    }

    await test("after a restart a payment in progress is kept quietly") {
        let world = World()
        await world.openCheckout(world.newFlow())
        let restarted = world.newFlow()
        restarted.recover(orderId: order); await settleTasks()
        equal(restarted.state, .hidden)
        equal(restarted.pendingOrders, [order])
    }

    await test("after a restart a failed payment is dropped and the order refreshed") {
        let world = World()
        await world.openCheckout(world.newFlow())
        world.gateway.onStatus = { .success(payment(.failed, isFinal: true)) }
        let restarted = world.newFlow()
        restarted.recover(); await settleTasks()
        expect(world.saved == nil)
        equal(restarted.orderChange?.orderId, order)
    }

    await test("recovery finds the checkout when its id never arrived") {
        let world = World()
        world.gateway.onStart = { _ in .failure(.network) }
        world.newFlow().pay(orderId: order, stage: .advance); await settleTasks()
        world.gateway.onAttempts = { .success([payment(.pending, id: "P7")]) }
        world.newFlow().recover(); await settleTasks()
        equal(world.saved?.paymentId, "P7")
    }

    await test("another user's payments are left alone") {
        let world = World()
        await world.openCheckout(world.newFlow())
        world.token = "token-of-user-b"
        let other = world.newFlow()
        other.recover(); await settleTasks()
        expect(world.gateway.statusTimes.isEmpty)
        expect(other.pendingOrders.isEmpty)
    }

    await test("another user signing in closes the previous user's screen") {
        let world = World(); let flow = world.newFlow()
        await world.openCheckout(flow)
        world.token = "token-of-user-b"
        flow.enteredForeground(); await settleTasks()
        equal(flow.state, .hidden)
    }
}

// MARK: - Rules

func ruleTests() async {
    await test("statuses map exactly and anything else is unknown") {
        equal(PaymentStatus(wire: "created"), .created)
        equal(PaymentStatus(wire: "PAID "), .paid)
        for text in [nil, "", "success", "captured", "string"] { equal(PaymentStatus(wire: text), .unknown) }
    }

    await test("only paid is success, and final alone settles nothing") {
        expect(payment(.paid, isFinal: false).isPaid)
        expect(payment(.failed, isFinal: true).isSettled)
        expect(payment(.expired).isSettled)
        expect(!payment(.failed, isFinal: false).isSettled)
        for status in [PaymentStatus.created, .pending, .unknown] { expect(!payment(status, isFinal: true).isSettled) }
        for status in PaymentStatus.allCases where status != .paid { expect(!payment(status, isFinal: true).isPaid) }
    }

    await test("polling waits follow the server, back off and stay bounded") {
        equal(PaymentFlowController.waitMillis(nil), 3_000)
        equal(PaymentFlowController.waitMillis(-5), 3_000)
        equal(PaymentFlowController.waitMillis(600), 15_000)
        equal(PaymentFlowController.nextDelay(3_000, 3), 4_500)
        equal(PaymentFlowController.nextDelay(3_000, 10), 10_000)
        equal(PaymentFlowController.nextDelay(14_000, nil), 15_000)
    }

    await test("descriptions never contain the checkout address") {
        let value = payment(url: "https://api.pluralpay.in/c?token=SECRET")
        let checkout = PaymentCheckout(orderId: "O", paymentId: "P", url: value.checkoutURL!, returnURLPrefix: "x", amount: 1, stage: nil)
        for text in ["\(value)", String(reflecting: value), "\(checkout)", String(reflecting: PaymentScreenState.checkout(checkout))] {
            expect(!text.contains("SECRET"), text)
        }
        var dumped = ""
        dump(PaymentScreenState.checkout(checkout), to: &dumped)
        expect(!dumped.contains("SECRET"), dumped)
    }

    func leg(_ amount: Int, paid: Bool, payable: Bool) -> [String: Any] {
        ["amount": amount, "paid": paid, "paid_at": NSNull(), "receipt_no": NSNull(), "receipt_url": NSNull(), "payable_now": payable]
    }
    func orderPayment(mode: String = "full", paid: Int = 0, status: String = "not_paid", _ legs: [String: Any]) -> OrderPaymentInfo {
        var object: [String: Any] = ["status": status, "total": 2399, "paid": paid, "wallet_used": 0, "mode": mode]
        legs.forEach { object[$0] = $1 }
        let data = try! JSONSerialization.data(withJSONObject: object)
        return try! JSONDecoder().decode(OrderPaymentInfo.self, from: data)
    }

    await test("when only the full amount is payable the first column pays it") {
        let live = orderPayment([
            "advance": leg(1199, paid: false, payable: false),
            "balance": leg(1200, paid: false, payable: false),
            "full": leg(2399, paid: false, payable: true)
        ])
        equal(live.columnParts.first?.amount, 2399)
        equal(live.columnParts.firstStage, .full)
        expect(live.columnParts.second == nil)
        equal(live.dueStage(amountDueType: "full"), .full)
        equal(live.dueStage(amountDueType: nil), .full)
        expect(!live.isFullyPaid)
    }

    await test("an order paid in one go shows the full amount once") {
        let done = leg(2399, paid: true, payable: false)
        let value = orderPayment(paid: 2399, status: "paid", ["advance": done, "balance": done, "full": done])
        equal(value.columnParts.firstStage, .full)
        expect(value.columnParts.second == nil)
        expect(value.isFullyPaid)
        expect(value.dueStage(amountDueType: nil) == nil)
    }

    await test("advance and balance keep their own columns") {
        let advanceDue = orderPayment(mode: "advance", [
            "advance": leg(1199, paid: false, payable: true),
            "balance": leg(1200, paid: false, payable: false),
            "full": leg(2399, paid: false, payable: true)
        ])
        let balanceDue = orderPayment(paid: 1199, [
            "advance": leg(1199, paid: true, payable: false),
            "balance": leg(1200, paid: false, payable: true),
            "full": leg(2399, paid: false, payable: false)
        ])
        for value in [advanceDue, balanceDue] {
            equal(value.columnParts.firstStage, .advance)
            equal(value.columnParts.first?.amount, 1199)
            equal(value.columnParts.second?.amount, 1200)
        }
        equal(balanceDue.dueStage(amountDueType: nil), .balance)
        equal(balanceDue.dueStage(amountDueType: "balance"), .balance)
    }

    await test("an order with only a full part, or nothing, still works") {
        let onlyFull = orderPayment(["full": leg(1, paid: false, payable: false)])
        equal(onlyFull.columnParts.firstStage, .full)
        equal(onlyFull.columnParts.first?.amount, 1)
        let nothing = orderPayment([:])
        expect(nothing.columnParts.first == nil && nothing.columnParts.second == nil)
        expect(nothing.dueStage(amountDueType: nil) == nil)
    }

    await test("records survive a new store and are kept per user and order") {
        let storage = MemoryStorage()
        func record(_ account: String, _ orderId: String, _ id: String?) -> PendingPayment {
            PendingPayment(accountKey: account, orderId: orderId, paymentId: id, stage: "advance", idempotencyKey: "key", createdAt: 1)
        }
        let first = JSONPendingPaymentStore(storage: storage)
        first.save(record("user:1", "A", nil))
        first.save(record("user:1", "A", "P-A"))
        first.save(record("user:1", "B", "P-B"))
        first.save(record("user:2", "A", "P-OTHER"))
        let reopened = JSONPendingPaymentStore(storage: storage)
        equal(reopened.payment(account: "user:1", orderId: "A")?.paymentId, "P-A")
        equal(reopened.all(account: "user:1").count, 2)
        reopened.remove(account: "user:1", orderId: "A")
        expect(reopened.payment(account: "user:1", orderId: "A") == nil)
        equal(reopened.payment(account: "user:2", orderId: "A")?.paymentId, "P-OTHER")
        let text = String(data: storage.value!, encoding: .utf8)!
        for secret in ["checkout", "Bearer", "http"] { expect(!text.contains(secret), secret) }
        expect(JSONPendingPaymentStore(storage: MemoryStorage(Data("{broken".utf8))).all(account: "user:1").isEmpty)
    }

    await test("the file storage writes and reads back") {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let file = folder.appending(path: "sub/pending.json")
        let storage = FilePaymentStorage(file: file)
        expect(storage.read() == nil)
        storage.write(Data("[]".utf8))
        equal(storage.read(), Data("[]".utf8))
        try? FileManager.default.removeItem(at: folder)
    }

    await test("the account label comes from the token's user and never contains the token") {
        func jwt(_ payload: String) -> String {
            let encoded = Data(payload.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            return "h.\(encoded).s"
        }
        equal(paymentAccountKey(for: jwt(#"{"user_id":90547,"exp":1}"#)), "user:90547")
        equal(paymentAccountKey(for: jwt(#"{"user_id":90547,"exp":2}"#)), "user:90547")
        let opaque = paymentAccountKey(for: "opaque-secret-token")
        expect(opaque.hasPrefix("token:") && !opaque.contains("opaque-secret-token"))
    }
}

// MARK: - Addresses

func addressTests() async {
    let prefix = "https://app.itzeazy.in/api/v1/payments/return"

    await test("gateway checkout addresses are accepted") {
        for address in [
            "https://api.pluralpay.in/api/v3/checkout-bff/redirect/checkout?token=abc%3D",
            "https://pluraluat.v2.pinepg.in/checkout?token=abc",
            "https://plural.v2.pinepg.in/checkout?token=abc",
            "https://api.pluralonline.com:443/api/v3/checkout?token=abc",
            "https://checkout.pinelabsonline.com/?token=abc"
        ] { expect(PaymentURLPolicy.isAllowedCheckoutURL(address), address) }
    }

    await test("unsafe or foreign checkout addresses are rejected") {
        for address in [
            nil, "", "not a url", "http://api.pluralpay.in/checkout",
            "https://pluralpay.in.attacker.com/checkout", "https://attacker.com/api.pluralpay.in",
            "https://evilpluralpay.in/checkout", "https://evilpinelabsonline.com/checkout",
            "https://pinelabsonline.com.attacker.com/checkout",
            "https://api.pluralpay.in@attacker.com/checkout", "https://user:pass@api.pluralpay.in/checkout",
            "https://@api.pluralpay.in/checkout", "https://api.pluralpay.in:8443/checkout",
            "https://attacker.com%2f.pluralpay.in/checkout", "https://attacker.com\\@api.pluralpay.in/c",
            "file:///var/page.html", "javascript:alert(1)", "data:text/html,hi", "upi://pay?pa=someone@bank"
        ] as [String?] { expect(!PaymentURLPolicy.isAllowedCheckoutURL(address), address ?? "nil") }
    }

    await test("return prefix must be a secure itzeazy path") {
        expect(PaymentURLPolicy.isAllowedReturnPrefix(prefix))
        expect(PaymentURLPolicy.isAllowedReturnPrefix("https://dev.itzeazy.in/api/v1/payments/return"))
        for address in [
            nil, "http://app.itzeazy.in/api/v1/payments/return", "https://itzeazy.in.attacker.com/return",
            "https://attacker.com/return", "https://app.itzeazy.in/", "https://app.itzeazy.in"
        ] as [String?] { expect(!PaymentURLPolicy.isAllowedReturnPrefix(address), address ?? "nil") }
    }

    await test("return address matches the prefix and anything below it") {
        for address in [
            prefix, "\(prefix)?payment_id=IEZYP-1&status=whatever", "\(prefix)/", "\(prefix)/IEZYP-1",
            "\(prefix)#done", "https://APP.ITZEAZY.IN:443/api/v1/payments/return?x=1"
        ] { expect(PaymentURLPolicy.isReturnURL(address, prefix: prefix), address) }
    }

    await test("look-alike return addresses do not match") {
        for address in [
            nil, "\(prefix)ed", "\(prefix).attacker.com", "\(prefix)/../../orders",
            "\(prefix)/%2e%2e/%2e%2e/orders", "http://app.itzeazy.in/api/v1/payments/return",
            "https://app.itzeazy.in:8443/api/v1/payments/return", "https://dev.itzeazy.in/api/v1/payments/return",
            "https://app.itzeazy.in.attacker.com/api/v1/payments/return",
            "https://app.itzeazy.in@attacker.com/api/v1/payments/return",
            "https://attacker.com/?u=\(prefix)", "https://app.itzeazy.in/api/v1/payments"
        ] as [String?] { expect(!PaymentURLPolicy.isReturnURL(address, prefix: prefix), address ?? "nil") }
    }

    await test("navigation allows secure pages and payment apps only") {
        func check(_ address: String?, _ expected: PaymentURLPolicy.Navigation, main: Bool = true) {
            equal(PaymentURLPolicy.navigation(for: address, isMainFrame: main), expected, address ?? "nil")
        }
        check("https://netbanking.examplebank.com/otp", .load)
        check("https://bank.example.com/a?x=a|b c", .load)
        check("about:blank", .load)
        check("about:srcdoc", .load, main: false)
        check("data:text/html,x", .load, main: false)
        check("upi://pay?pa=x@y&pn=Itz Eazy&am=1", .openPaymentApp)
        check("phonepe://pay?x=1", .openPaymentApp)
        check("tez://upi/pay?x=1", .openPaymentApp)
        check("gpay://upi/pay?x=1", .openPaymentApp)
        check("paytmmp://pay?x=1", .openPaymentApp, main: false)
        for address in [
            nil, "http://bank.example.com", "file:///etc/hosts", "javascript:alert(1)", "data:text/html,x",
            "about:srcdoc", "itms-apps://x", "tel:123", "sms:123", "intent://pay", "myapp://x",
            "https://bank.example.com@attacker.com/"
        ] as [String?] { check(address, .block) }
    }
}

// MARK: - The API calls, against a fake server

nonisolated final class FakeServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var replies: [(Int, String)] = []
    nonisolated(unsafe) static var requests: [(URLRequest, String)] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(buffer, count: count)
            }
            stream.close()
        }
        Self.requests.append((request, String(data: body, encoding: .utf8) ?? ""))
        guard !Self.replies.isEmpty else {
            client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
            return
        }
        let (code, text) = Self.replies.removeFirst()
        let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

func serviceTests() async {
    var logged: [String] = []
    func service(logging: Bool = true) -> PaymentsService {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return PaymentsService(
            baseURL: "https://app.itzeazy.in/api/v1/", configuration: configuration,
            log: logging ? { logged.append($0) } : nil
        )
    }
    func reply(_ code: Int, _ body: String) {
        FakeServer.requests.removeAll()
        FakeServer.replies = [(code, body)]
        logged.removeAll()
    }
    func body(_ status: String = "created") -> String {
        """
        {"data":{"amount":2500,"checkout_url":"https://api.pluralpay.in/c?token=SECRET-TOKEN","currency":"INR",
        "final":false,"order_id":"BLRRTOT13017","order_updated":false,"paid_at":null,"payment_id":"IEZYP-1",
        "poll_after_seconds":3,"return_url_prefix":"https://app.itzeazy.in/api/v1/payments/return",
        "status":"\(status)","type":"advance"},"message":"ok","status_code":200}
        """
    }
    func value(_ result: PaymentResult<Payment>) -> Payment? { try? result.get() }
    func error(_ result: PaymentResult<Payment>) -> PaymentError? {
        if case .failure(let error) = result { return error }
        return nil
    }

    await test("start sends the order, headers and stage, and no amount") {
        reply(201, body())
        let result = await service().start(token: "TOKEN", orderId: "BLRRTOT13017", stage: .advance, idempotencyKey: "key-12345678", additionalPaymentId: nil)
        let (request, sent) = FakeServer.requests[0]
        equal(request.httpMethod, "POST")
        equal(request.url?.absoluteString, "https://app.itzeazy.in/api/v1/orders/BLRRTOT13017/payments")
        equal(request.value(forHTTPHeaderField: "Authorization"), "Bearer TOKEN")
        equal(request.value(forHTTPHeaderField: "Idempotency-Key"), "key-12345678")
        equal(request.value(forHTTPHeaderField: "X-Platform"), "ios")
        equal(sent, #"{"type":"advance"}"#)
        equal(value(result)?.amount, 2500)
        equal(value(result)?.stage, .advance)
        equal(value(result)?.status, .created)
    }

    await test("an unknown stage sends an empty body") {
        reply(200, body())
        _ = await service().start(token: "T", orderId: "O", stage: nil, idempotencyKey: "key-12345678", additionalPaymentId: nil)
        equal(FakeServer.requests[0].1, "{}")
    }

    await test("buy plan sends only the plan, an additional payment only its id") {
        reply(201, body())
        _ = await service().start(token: "T", orderId: "O", stage: .premium, idempotencyKey: "key-12345678", additionalPaymentId: nil)
        equal(FakeServer.requests[0].1, #"{"plan":"premium"}"#)
        reply(201, body())
        _ = await service().start(token: "T", orderId: "O", stage: .additional, idempotencyKey: "key-12345678", additionalPaymentId: 7)
        equal(FakeServer.requests[0].1, #"{"additional_payment_id":7}"#)
    }

    await test("an additional payment without an id sends no request") {
        reply(201, body())
        let result = await service().start(token: "T", orderId: "O", stage: .additional, idempotencyKey: "key-12345678", additionalPaymentId: nil)
        expect(value(result) == nil)
        expect(FakeServer.requests.isEmpty)
    }

    await test("verify posts only the payment id and status reads it") {
        reply(200, body("paid"))
        let verified = await service().verify(token: "T", paymentId: "IEZYP-1")
        equal(FakeServer.requests[0].0.url?.path, "/api/v1/payments/verify")
        equal(FakeServer.requests[0].1, #"{"payment_id":"IEZYP-1"}"#)
        expect(value(verified)?.isPaid == true)
        reply(200, body("pending"))
        let status = await service().status(token: "T", paymentId: "IEZYP-1")
        equal(FakeServer.requests[0].0.httpMethod, "GET")
        equal(FakeServer.requests[0].0.url?.path, "/api/v1/payments/IEZYP-1")
        equal(value(status)?.status, .pending)
    }

    await test("an answer about another payment is not accepted") {
        reply(200, body("paid"))
        equal(error(await service().status(token: "T", paymentId: "IEZYP-OTHER")), .invalidResponse)
    }

    await test("attempts reads the order's payment list") {
        reply(200, #"{"data":[{"payment_id":"P2","order_id":"O","status":"created"},{"payment_id":"P1","order_id":"O","status":"paid"},{"status":"paid"}],"status_code":200}"#)
        let list = try? await service().attempts(token: "T", orderId: "O").get()
        equal(list?.map(\.paymentId), ["P2", "P1"])
    }

    await test("missing, null and wrongly typed fields do not break reading") {
        reply(200, #"{"data":{"payment_id":"P1","order_id":"O","amount":"x","status":null,"final":null,"poll_after_seconds":null}}"#)
        let result = value(await service().status(token: "T", paymentId: "P1"))
        expect(result != nil && result?.amount == nil && result?.checkoutURL == nil && result?.status == .unknown)
    }

    await test("answers without the essentials are invalid") {
        for text in [#"{"status_code":200}"#, #"{"data":{"status":"paid"}}"#, "not json", ""] {
            reply(200, text)
            equal(error(await service().status(token: "T", paymentId: "P1")), .invalidResponse, text)
        }
    }

    await test("every documented error is mapped") {
        func text(_ code: String) -> String { #"{"error":"\#(code)","message":"Readable message"}"# }
        let cases: [(Int, String, PaymentError)] = [
            (400, text("BAD_REQUEST"), .badRequest("Readable message")),
            (401, text("UNAUTHORIZED"), .unauthorized),
            (404, text("NOT_FOUND"), .notFound("Readable message")),
            (409, text("PAYMENT_NOT_DUE"), .notDue("Readable message")),
            (409, text("PAYMENT_STAGE_CHANGED"), .stageChanged("Readable message")),
            (422, text("IDEMPOTENCY_KEY_REUSED"), .keyReused("Readable message")),
            (502, text("GATEWAY_ERROR"), .gateway("Readable message")),
            (503, text("PAYMENTS_UNAVAILABLE"), .unavailable("Readable message")),
            (500, "oops", .server(500, nil)),
            (302, "", .server(302, nil))
        ]
        for (code, reply_, expected) in cases {
            reply(code, reply_)
            equal(error(await service().start(token: "T", orderId: "O", stage: nil, idempotencyKey: "key-12345678", additionalPaymentId: nil)), expected)
        }
        equal(PaymentsService.mapHTTPError(409, body: Data(#"{"message":"PAYMENT_NOT_DUE"}"#.utf8)), .notDue(nil))
    }

    await test("no answer from the server is a network error, not a failed payment") {
        FakeServer.replies = []
        equal(error(await service().status(token: "T", paymentId: "P1")), .network)
    }

    await test("logs show the call and its data but never the token or the checkout address") {
        reply(201, body())
        let result = await service().start(token: "SESSION-TOKEN", orderId: "BLRRTOT13017", stage: .advance, idempotencyKey: "key-12345678", additionalPaymentId: nil)
        let all = logged.joined(separator: "\n")
        for part in ["--> POST orders/BLRRTOT13017/payments", "<-- 201 POST orders/BLRRTOT13017/payments",
                     "\"amount\" : 2500", "\"status\" : \"created\"", "\"checkout_url\" : \"[HIDDEN]\""] {
            expect(all.contains(part), "\(part) in \(all)")
        }
        for secret in ["SESSION-TOKEN", "SECRET-TOKEN", "pluralpay", "://", "key-12345678"] { expect(!all.contains(secret), secret) }
        expect(value(result)?.checkoutURL?.contains("SECRET-TOKEN") == true)
    }

    await test("without a logger nothing is logged") {
        reply(201, body())
        _ = await service(logging: false).start(token: "T", orderId: "O", stage: nil, idempotencyKey: "key-12345678", additionalPaymentId: nil)
        expect(logged.isEmpty)
    }
}

func planCardTests() async {
    func detail(_ service: String, _ code: String, paid: Int = 0, due: String = #""advance""#,
                purchasable: Bool = true, price: Int = 2500) -> OrderDetailData? {
        let json = """
        {"order":{"order_id":"O1","service":"\(service)","service_code":"\(code)",
          "status":{"key":"k","label":"l"},"placed_at":"2026-12-03T05:04:29+05:30"},
         "details":{"city":"","estimated_delivery":"","visit":"","price_breakup":[],"total_price":2500},
         "plans":[{"code":"basic","name":"Basic","price":199,"benefits":[],"most_popular":true,"purchasable":true},
                  {"code":"premium","name":"Premium","price":\(price),"benefits":[],"most_popular":false,"purchasable":\(purchasable)}],
         "quotation_required":false,
         "amount_due":{"type":\(due),"amount":1250},
         "payment":{"status":"not_paid","total":2500,"paid":\(paid),"wallet_used":0,"mode":"advance_and_balance"}}
        """
        return try? JSONDecoder().decode(OrderDetailData.self, from: Data(json.utf8))
    }

    await test("only attestation and dummy tickets can buy a plan, before any payment") {
        equal(detail("Document Attestation", "ATST")?.canBuyPlan, true)
        equal(detail("Dummy Ticket", "DMTK")?.canBuyPlan, true)
        equal(detail("Document Attestation", "ATST")?.cardPlan?.code, "premium")
        equal(detail("Duplicate RC", "RTDU")?.cardPlan?.code, "basic")
        equal(detail("Duplicate RC", "RTDU")?.canBuyPlan, false)
        equal(detail("Duplicate RC", "RTDU")?.showsPlanCard, true)
        equal(detail("Car Insurance", "INS")?.showsPlanCard, false)
        equal(detail("Document Attestation", "ATST", price: 0)?.showsPlanCard, false)
        equal(detail("Document Attestation", "ATST", paid: 1250, due: #""balance""#)?.canBuyPlan, false)
        equal(detail("Document Attestation", "ATST", due: "null")?.canBuyPlan, false)
        equal(detail("Document Attestation", "ATST", purchasable: false)?.canBuyPlan, false)
    }

    func payment(_ json: String) -> OrderPaymentInfo? {
        try? JSONDecoder().decode(OrderPaymentInfo.self, from: Data(json.utf8))
    }

    await test("additional payments become rows; one without an id or amount is left out") {
        let info = payment("""
        {"status":"partially_paid","total":5000,"paid":2500,"wallet_used":0,"mode":"advance_and_balance",
         "total_paid":2502,
         "additional_payments":[
           {"id":3,"name":"Additional Payment - 1","remarks":"Insurance","amount":1,"payable_now":true,"paid":false},
           {"id":4,"name":"","remarks":"Courier","amount":2,"payable_now":false,"paid":true,
            "paid_at":"2026-12-05T13:22:00+05:30","receipt_no":"R1"},
           {"name":"No id","amount":5},
           {"id":9,"name":"No amount","amount":0}]}
        """)
        let rows = AdditionalPayment.rows(info?.additionalPayments)
        equal(rows.map(\.id), [3, 4])
        equal(rows.map(\.name), ["Additional Payment - 1", "Additional Payment - 2"])
        equal(rows.first?.column.isPaid, false)
        equal(rows.last?.column.isPaid, true)
        equal(rows.last?.payableNow, false)
        equal(info.map { OrderPaymentSectionModel(payment: $0).totalPaid }, "₹2502")
        equal(AdditionalPayment.rows(nil).count, 0)
    }

    await test("the general pay now never picks an additional payment") {
        let info = payment(#"{"status":"paid","total":100,"paid":100,"wallet_used":0,"mode":"full"}"#)
        equal(info?.dueStage(amountDueType: "additional"), nil)
        equal(info?.dueStage(amountDueType: "balance"), .balance)
    }

    await test("booking rows show only what the API sends") {
        let attestation = attestationRows(AttestationOrderInfo(
            destinationCountry: "UAE", purpose: "", pickupCity: "Delhi", pickupLabel: "Doorstep Pickup : Delhi",
            documents: [
                AttestationDocumentDetail(document: "Degree", details: [AttestationAnswer(label: "Issued on", value: "2026-12-20")]),
                AttestationDocumentDetail(document: "Marksheet", details: [AttestationAnswer(label: "Board", value: "")])
            ]
        ))
        equal(attestation.map { "\($0.label)=\($0.value)" }, [
            "Document=Degree, Marksheet", "Destination=UAE", "Pickup=Doorstep Pickup : Delhi",
            "Document 1=Degree", "Issued on=20 Dec 2026", "Document 2=Marksheet"
        ])
        let ticket = dummyTicketRows(DummyTicketInfo(
            typeLabel: "Dummy Flight Ticket",
            flight: DummyFlight(routes: [DummyRoute(from: "Delhi", to: "Hyderabad", date: "2026-12-17")])
        ))
        equal(ticket.map { "\($0.label)=\($0.value)" }, [
            "Ticket Type=Dummy Flight Ticket", "Flight=Delhi → Hyderabad, 17 Dec 2026"
        ])
        let service = serviceRows(ServiceDetailsInfo(items: [LabelValue(label: "RTO", value: "KA-01"), LabelValue(label: "Empty", value: nil)]))
        equal(service.map(\.label), ["RTO"])
    }

    await test("my orders picture follows the ticket type, then the travel line") {
        func order(_ service: String, _ code: String, type: String? = nil, travel: String? = nil, label: String? = nil) -> OrderSummary {
            OrderSummary(
                orderId: "O", service: service, serviceCode: code, serviceImageURL: nil,
                status: OrderStatusInfo(key: "k", label: "l"), placedAt: "", totalPrice: nil, paymentStatus: nil,
                travel: travel, travelLabel: label, ticketType: type
            )
        }
        equal(orderThumbnailName(order("Dummy Ticket", "DMTK", type: "flight")), "flight_booking")
        equal(orderThumbnailName(order("Dummy Ticket", "DMTK", type: "hotel")), "hotel_booking")
        equal(orderThumbnailName(order("Dummy Ticket", "DMTK", type: "both")), "flight_hotel_booking")
        equal(orderThumbnailName(order("Dummy Ticket", "DMTK", travel: "Delhi", label: "Stay Dates")), "hotel_booking")
        equal(orderThumbnailName(order("Dummy Ticket", "DMTK", travel: "A → B + Hotel", label: "Travel")), "flight_hotel_booking")
        equal(orderThumbnailName(order("Dummy Ticket", "DMTK", travel: "A → B", label: "Travel")), "flight_booking")
        equal(orderThumbnailName(order("Document Attestation", "ATST")), "degree_certificate_attestation")
        equal(orderThumbnailName(order("passport", "PPNW")), "passport_orders")
        equal(orderThumbnailName(order("Ownership Transfer", "RTOT")), "duplicate_rc")
    }
}

@main
struct PaymentTestRunner {
    static func main() async {
        await ruleTests()
        await planCardTests()
        await addressTests()
        await serviceTests()
        await flowTests()
        await dummyTicketRuleTests()
        await attestationRuleTests()
        await orderStepTests()
        await bookingServiceTests()
        print("\(testsRun) tests, \(checksFailed) failed checks")
        exit(checksFailed == 0 ? 0 : 1)
    }
}
