import SwiftUI

/// The message shown while a payment has no final answer.
let paymentPendingMessage = "Your payment is being verified. Please do not make another payment for this order until we confirm its status."

/// The whole payment screen: the checkout, or one of the status screens. It sits in its own window
/// (PaymentWindowPresenter), so one checkout, verification and polling flow serves every Pay button.
struct PaymentFlowHostView: View {
    @ObservedObject var flow: PaymentFlowController
    let onSignInAgain: () -> Void

    var body: some View {
        switch flow.state {
        case .hidden:
            Color.clear
        case .checkout(let checkout):
            PineLabsCheckoutView(checkout: checkout) { leftByUser in
                flow.checkoutClosed(paymentId: checkout.paymentId, leftByUser: leftByUser)
            }
            .id(checkout.paymentId)
        default:
            PaymentStatusView(
                state: flow.state,
                onClose: { flow.dismiss() },
                onRetry: { flow.retry() },
                onContinue: { flow.continueUnfinished() },
                onCheckStatus: { flow.checkStatus() },
                onSignIn: {
                    flow.sessionExpiredAcknowledged()
                    onSignInAgain()
                }
            )
        }
    }
}

struct PaymentStatusView: View {
    let state: PaymentScreenState
    var onClose: () -> Void = {}
    var onRetry: () -> Void = {}
    var onContinue: () -> Void = {}
    var onCheckStatus: () -> Void = {}
    var onSignIn: () -> Void = {}

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                OrdersFlowHeader(title: "Secure Payment", safeAreaTop: proxy.safeAreaInsets.top, onBack: onClose)

                ScrollView {
                    VStack(spacing: 14) { content }
                        .padding(24)
                        .frame(maxWidth: 500)
                        .frame(maxWidth: .infinity)
                        // Centred while it fits, scrolling when it doesn't.
                        .frame(minHeight: max(0, proxy.size.height - 50))
                }
            }
            .background(Color(red: 0.961, green: 0.961, blue: 0.969))
            .ignoresSafeArea(.container, edges: .vertical)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .starting:
            spinner
            title("Starting secure payment…")

        case .confirming:
            spinner
            title("Confirming your payment…")
            text(paymentPendingMessage)
            PaymentSecondaryButton(title: "Back to order", action: onClose)

        case .succeeded(let orderId, let paymentId, let amount, let orderUpdated):
            Image("order_payment_tick")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            title("Payment successful")
            if let amount { text("₹\(amount) received for order \(orderId).") }
            if !orderUpdated { text("Your order will show this payment shortly.") }
            text("Payment ID: \(paymentId)")
            PaymentPrimaryButton(title: "Done", action: onClose)

        case .pending(_, let checking, let note):
            title("Payment being confirmed")
            text(paymentPendingMessage)
            if let note { text(note) }
            if checking {
                spinner
            } else {
                PaymentPrimaryButton(title: "Check payment status", action: onCheckStatus)
            }
            PaymentSecondaryButton(title: "Back to order", action: onClose)

        case .unfinished(_, let amount):
            title("Unfinished payment")
            text("You started a payment\(amount.map { " of ₹\($0)" } ?? "") for this order. If you have already paid, check its status. Otherwise continue the same payment.")
            PaymentPrimaryButton(title: "Check payment status", action: onCheckStatus)
            PaymentSecondaryButton(title: "Continue payment", action: onContinue)
            PaymentSecondaryButton(title: "Back to order", action: onClose)

        case .failed(_, let expired, let message):
            title(expired ? "Payment expired" : "Payment failed")
            text(message ?? (expired ? "This payment link has expired." : "The payment was not completed."))
            text("You can try again from the order.")
            PaymentPrimaryButton(title: "Back to order", action: onClose)

        case .problem(_, let message, let canRetry):
            title("Payment not started")
            text(message)
            if canRetry { PaymentPrimaryButton(title: "Try again", action: onRetry) }
            PaymentSecondaryButton(title: "Back to order", action: onClose)

        case .sessionExpired:
            title("Please sign in again")
            text("Your session has expired. Any payment you started is saved and will be checked after you sign in.")
            PaymentPrimaryButton(title: "Sign in", action: onSignIn)

        // Drawn elsewhere.
        case .hidden, .checkout:
            EmptyView()
        }
    }

    private var spinner: some View {
        ProgressView().controlSize(.large).tint(.red)
    }

    private func title(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 18, weight: .bold))
            .foregroundColor(Color(red: 0.102, green: 0.102, blue: 0.102))
            .multilineTextAlignment(.center)
    }

    private func text(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 14))
            .lineSpacing(3)
            .foregroundColor(Color(red: 0.275, green: 0.275, blue: 0.275))
            .multilineTextAlignment(.center)
    }
}

/// The notice on an order whose payment is still being confirmed.
struct PendingPaymentNotice: View {
    let onCheckStatus: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(paymentPendingMessage)
                .font(.system(size: 13))
                .foregroundColor(Color(red: 0.102, green: 0.102, blue: 0.102))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onCheckStatus) {
                Text("Check payment status")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.red)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 1.0, green: 0.969, blue: 0.902))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.961, green: 0.761, blue: 0.420), lineWidth: 1))
    }
}

struct PaymentPrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.red)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct PaymentSecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Color(red: 0.102, green: 0.102, blue: 0.102))
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.816, green: 0.835, blue: 0.867), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview("Pending") {
    PaymentStatusView(state: .pending(orderId: "ORDER123"))
}

#Preview("Success") {
    PaymentStatusView(state: .succeeded(orderId: "ORDER123", paymentId: "IEZYP-sample", amount: 1, orderUpdated: true))
}
