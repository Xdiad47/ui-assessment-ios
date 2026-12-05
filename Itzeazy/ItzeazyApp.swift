import SwiftUI

extension Notification.Name {
    static let itzeazyUnauthorized = Notification.Name("itzeazy.unauthorizedAccess")
}

@main
struct ItzeazyApp: App {
    @State private var showSplash = true
    @AppStorage("hasSeenOnboarding") var hasSeenOnboarding: Bool = false
    @AppStorage("isLoggedIn") var isLoggedIn: Bool = false
    @StateObject private var tabBarState = TabBarState()
    @StateObject private var userSession = UserSessionViewModel()
    @State private var showSessionToast = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UIScrollView.appearance().keyboardDismissMode = .onDrag

        // iOS Keychain items survive app deletion — UserDefaults does not. So on a
        // genuinely fresh install (this flag is gone, wiped along with everything
        // else in UserDefaults), any leftover Keychain token from a previous
        // install (e.g. an App Review reviewer session) is stale and must be
        // purged, or it would silently resurrect that old session on next launch.
        if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") {
            AuthSessionStorage.shared.clearAll()
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
        }
    }

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottom) {
                if showSplash {
                    SplashScreenView {
                        showSplash = false
                    }
                } else if !hasSeenOnboarding {
                    OnboardingView()
                } else {
                    // Login/registration is no longer a blocking gate — guests land on Home and
                    // only hit the AuthGatePopupView when they tap an action that needs an account.
                    MainTabView()
                        .environmentObject(tabBarState)
                        .environmentObject(userSession)
                        .task {
                            if isLoggedIn {
                                userSession.fetchUserProfile()
                            }
                        }
                }

                if showSessionToast {
                    ToastView(
                        icon: "lock.slash.fill",
                        message: "Your session has expired. Please sign in again."
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, 48)
                    .zIndex(999)
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showSessionToast)
            // The app's screens are designed against one fixed light palette — without this,
            // SwiftUI otherwise lets system-provided chrome (sheets, alerts, the share sheet,
            // the keyboard) and any semantic/system colors follow the device's Dark Mode
            // setting, so a phone switched to Dark Mode would silently flip parts of the app to
            // a black background / white text that was never designed for. Locking to `.light`
            // keeps the whole app looking identical regardless of the device's appearance setting.
            .preferredColorScheme(.light)
            .onChange(of: isLoggedIn) { _, loggedIn in
                if loggedIn {
                    userSession.fetchUserProfile()
                    // Payments the signed-in user started earlier are checked again.
                    PaymentFlowController.shared.enteredForeground()
                } else {
                    userSession.clearUser()
                }
            }
            .task {
                PaymentWindowPresenter.shared.attach(to: PaymentFlowController.shared)
                PaymentFlowController.shared.enteredForeground()
            }
            // The payment flow only asks the server while the app is visible.
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .active: PaymentFlowController.shared.enteredForeground()
                case .background: PaymentFlowController.shared.enteredBackground()
                default: break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .itzeazyUnauthorized)) { _ in
                isLoggedIn = false
                showSessionToast = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    showSessionToast = false
                }
            }
        }
    }
}
