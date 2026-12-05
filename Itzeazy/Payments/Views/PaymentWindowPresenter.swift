import SwiftUI
import UIKit
import Combine

extension Notification.Name {
    /// The user chose "Sign in" after the session expired during a payment.
    static let itzeazyPaymentSignInRequested = Notification.Name("itzeazy.paymentSignInRequested")
}

extension PaymentFlowController {
    /// The one payment flow shared by every screen with a Pay button.
    static let shared = PaymentFlowController(
        gateway: PaymentsService(baseURL: AppEnvironment.current.baseURL),
        store: JSONPendingPaymentStore(storage: FilePaymentStorage()),
        tokenProvider: { AuthSessionStorage.shared.getToken() }
    )
}

/// Shows the payment screen in a window of its own, above whatever is on screen — tabs, pushed
/// screens and full-screen covers alike. The same flow can then be started from anywhere.
final class PaymentWindowPresenter {
    static let shared = PaymentWindowPresenter()

    private var paymentWindow: UIWindow?
    private var noticeWindow: UIWindow?
    private weak var appWindow: UIWindow?
    private var noticeTask: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    private init() {}

    /// Call once, when the app starts.
    func attach(to flow: PaymentFlowController) {
        guard subscriptions.isEmpty else { return }
        flow.$state
            .map { $0 != .hidden }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak flow] visible in
                guard let self, let flow else { return }
                if visible { self.show(flow) } else { self.hide() }
            }
            .store(in: &subscriptions)
        flow.$notice
            .compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak flow] message in
                self?.showNotice(message)
                flow?.noticeShown()
            }
            .store(in: &subscriptions)
    }

    private var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private func show(_ flow: PaymentFlowController) {
        guard paymentWindow == nil, let scene else { return }
        // Closes any keyboard of the screen underneath.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        appWindow = scene.windows.first { $0.isKeyWindow }

        let host = PaymentFlowHostView(flow: flow) {
            // Signs the app out the same way an expired session elsewhere does, then opens login.
            NotificationCenter.default.post(name: .itzeazyUnauthorized, object: nil)
            NotificationCenter.default.post(name: .itzeazyPaymentSignInRequested, object: nil)
        }
        .preferredColorScheme(.light)

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = LightStatusBarHostingController(rootView: host)
        window.makeKeyAndVisible()
        paymentWindow = window
    }

    private func hide() {
        guard let window = paymentWindow else { return }
        window.isHidden = true
        window.rootViewController = nil
        paymentWindow = nil
        appWindow?.makeKey()
    }

    /// A short message at the bottom of the screen that never blocks taps.
    private func showNotice(_ message: String) {
        guard let scene else { return }
        noticeTask?.cancel()
        noticeWindow?.isHidden = true

        let toast = VStack {
            Spacer()
            ToastView(icon: "info.circle.fill", message: message)
                .padding(.bottom, 100)
        }
        let controller = UIHostingController(rootView: toast)
        controller.view.backgroundColor = .clear

        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 2
        window.overrideUserInterfaceStyle = .light
        window.isUserInteractionEnabled = false
        window.rootViewController = controller
        window.isHidden = false
        noticeWindow = window

        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.noticeWindow?.isHidden = true
            self?.noticeWindow = nil
        }
    }
}

/// White status bar text over the dark header.
private final class LightStatusBarHostingController<Content: View>: UIHostingController<Content> {
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
}
