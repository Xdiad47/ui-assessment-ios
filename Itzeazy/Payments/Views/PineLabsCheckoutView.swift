import SwiftUI
import UIKit
import WebKit

/// Pine Labs' hosted checkout, shown inside the app. The page is Pine Labs' own: nothing is injected
/// into it, no sign-in token is sent to it, and the app never sees card numbers, OTPs or UPI PINs.
///
/// The checkout ends when it navigates to the backend's return address. That page is allowed to reach
/// the server before the web view closes. The caller then asks the backend what happened.
struct PineLabsCheckoutView: View {
    let checkout: PaymentCheckout
    let onClosed: (_ leftByUser: Bool) -> Void

    @State private var progress = 0.0
    @State private var loadFailed = false
    @State private var returning = false
    @State private var showExitAlert = false
    @State private var showAppMissingAlert = false
    @State private var reloadCount = 0

    private let grayText = Color(red: 0.275, green: 0.275, blue: 0.275)

    /// The amount and stage come from the backend's answer for this checkout.
    private var summary: String {
        [checkout.stage?.label, checkout.amount.map { "₹\($0)" }, "Order \(checkout.orderId)"]
            .compactMap { $0 }
            .joined(separator: "  •  ")
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                OrdersFlowHeader(title: "Secure Payment", safeAreaTop: proxy.safeAreaInsets.top) {
                    if !returning { showExitAlert = true }
                }

                Text(summary)
                    .font(.system(size: 12))
                    .foregroundColor(grayText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                ZStack(alignment: .top) {
                    CheckoutWebView(
                        checkout: checkout,
                        reloadCount: reloadCount,
                        onProgress: { progress = $0 },
                        onLoadFailed: { loadFailed = $0 },
                        onReturning: { returning = true },
                        onFinished: { onClosed(false) },
                        onAppMissing: { showAppMissingAlert = true }
                    )

                    if progress > 0 && progress < 1 && !returning {
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                            .tint(.red)
                    }

                    if returning {
                        cover {
                            ProgressView().controlSize(.large).tint(.red)
                            Text("Returning to Itzeazy…")
                                .font(.system(size: 14))
                                .foregroundColor(grayText)
                        }
                    } else if loadFailed {
                        cover {
                            Text("The payment page couldn't be loaded.")
                                .font(.system(size: 15, weight: .bold))
                                .multilineTextAlignment(.center)
                            Text("Check your internet connection. If you have already paid, leave this page and we will check your payment.")
                                .font(.system(size: 13))
                                .foregroundColor(grayText)
                                .multilineTextAlignment(.center)
                            // Opening the same checkout again is safe; re-sending a form may not be.
                            PaymentPrimaryButton(title: "Try again") {
                                loadFailed = false
                                reloadCount += 1
                            }
                            PaymentSecondaryButton(title: "Leave payment") { showExitAlert = true }
                        }
                    }
                }
            }
            // The bottom stays inside the safe area, so the page sits above the keyboard.
            .ignoresSafeArea(.container, edges: .top)
        }
        .background(Color.white.ignoresSafeArea())
        .alert("Leave payment?", isPresented: $showExitAlert) {
            Button("Leave", role: .destructive) { onClosed(true) }
            Button("Stay", role: .cancel) {}
        } message: {
            Text("If you have already paid, don't pay again. We will check the status now.")
        }
        .alert("Payment app not available", isPresented: $showAppMissingAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Choose another app or payment method.")
        }
    }

    private func cover<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 14) { content() }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white)
    }
}

// MARK: - Web view

private struct CheckoutWebView: UIViewRepresentable {
    let checkout: PaymentCheckout
    /// Raised by "Try again": the checkout is loaded once more.
    let reloadCount: Int
    let onProgress: (Double) -> Void
    let onLoadFailed: (Bool) -> Void
    let onReturning: () -> Void
    let onFinished: () -> Void
    let onAppMissing: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Bank authentication pages inside the checkout rely on their own cookies.
        configuration.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        #if DEBUG
        webView.isInspectable = true
        #endif
        context.coordinator.attach(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.reloadIfAsked(reloadCount)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        /// If the return page hangs, close the checkout anyway after this long.
        private static let returnPageTimeoutSeconds: UInt64 = 8

        var parent: CheckoutWebView
        private weak var webView: WKWebView?
        private var progressObservation: NSKeyValueObservation?
        private var timeoutTask: Task<Void, Never>?
        private var returnSeen = false
        private var finished = false
        private var loadedReloadCount = 0

        init(_ parent: CheckoutWebView) {
            self.parent = parent
        }

        func attach(_ webView: WKWebView) {
            self.webView = webView
            progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, change in
                let value = change.newValue ?? 0
                let coordinator = self
                Task { @MainActor in coordinator?.parent.onProgress(value) }
            }
            load()
        }

        func detach() {
            timeoutTask?.cancel()
            progressObservation?.invalidate()
            progressObservation = nil
            webView?.stopLoading()
            webView?.navigationDelegate = nil
            webView?.uiDelegate = nil
        }

        func reloadIfAsked(_ count: Int) {
            guard count != loadedReloadCount else { return }
            loadedReloadCount = count
            load()
        }

        private func load() {
            guard let url = URL(string: parent.checkout.url) else {
                parent.onLoadFailed(true)
                return
            }
            webView?.load(URLRequest(url: url))
        }

        private func finishOnce() {
            guard !finished else { return }
            finished = true
            timeoutTask?.cancel()
            parent.onFinished()
        }

        private func noteReturn() {
            guard !returnSeen else { return }
            returnSeen = true
            parent.onReturning()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.returnPageTimeoutSeconds * 1_000_000_000)
                if !Task.isCancelled { self?.finishOnce() }
            }
        }

        private func isReturn(_ url: URL?) -> Bool {
            PaymentURLPolicy.isReturnURL(url?.absoluteString, prefix: parent.checkout.returnURLPrefix)
        }

        // MARK: Navigation

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if finished { return .cancel }
            guard let url = navigationAction.request.url else { return .cancel }
            // No target frame means a new window, which loads in this view.
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true

            // Let the return address load, so the backend receives it.
            if isMainFrame && isReturn(url) {
                noteReturn()
                return .allow
            }
            // The backend has the return request and is sending the page elsewhere: done.
            if returnSeen && isMainFrame {
                finishOnce()
                return .cancel
            }

            switch PaymentURLPolicy.navigation(for: url.absoluteString, isMainFrame: isMainFrame) {
            case .load:
                return .allow
            case .openPaymentApp:
                openPaymentApp(url)
                return .cancel
            case .block:
                // Debug builds only, and only the scheme: shows which payment app link was refused.
                PaymentsService.debugLog?("checkout blocked a link of type \(url.scheme ?? "?")")
                return .cancel
            }
        }

        /// Starts the payment app. Its result is ignored on purpose: only the backend says whether
        /// money moved, and the checkout page stays open to finish its own flow.
        private func openPaymentApp(_ url: URL) {
            Task { [weak self] in
                let opened = await UIApplication.shared.open(url, options: [:])
                if !opened { self?.parent.onAppMissing() }
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.onLoadFailed(false)
            if isReturn(webView.url) { noteReturn() }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if returnSeen { finishOnce() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            failed(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            failed(error)
        }

        private func failed(_ error: Error) {
            let error = error as NSError
            // A navigation replaced by another, or one we refused above, is not a failure.
            if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled { return }
            if error.domain == "WebKitErrorDomain" && error.code == 102 { return }
            // A bad certificate also arrives here: web views never accept one by themselves.
            if returnSeen { finishOnce() } else { parent.onLoadFailed(true) }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            if returnSeen { finishOnce() } else { parent.onLoadFailed(true) }
        }

        // MARK: Windows and page dialogs

        /// Bank pages may ask for a new window: it opens in this one.
        func webView(
            _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
            return nil
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async {
            _ = await ask(message, in: webView, cancellable: false)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo) async -> Bool {
            await ask(message, in: webView, cancellable: true)
        }

        private func ask(_ message: String, in webView: WKWebView, cancellable: Bool) async -> Bool {
            guard var presenter = webView.window?.rootViewController else { return false }
            while let next = presenter.presentedViewController { presenter = next }
            return await withCheckedContinuation { continuation in
                let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
                if cancellable {
                    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) })
                }
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in continuation.resume(returning: true) })
                presenter.present(alert, animated: true)
            }
        }
    }
}
