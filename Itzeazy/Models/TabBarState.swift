import Foundation
import Combine

/// Shared state that publishes the measured height of the custom tab bar.
/// Injected at the root via .environmentObject() so any screen can read it
/// without hardcoding pixel values.
final class TabBarState: ObservableObject {
    @Published var height: CGFloat = 0
    @Published var isHidden: Bool = false

    /// Set once by MainTabView (it owns `selectedTab`/`homeDrawerDestination`) so any screen
    /// nested arbitrarily deep in a pushed stack — My Orders, Order Details, Current Status, etc. —
    /// can jump straight to the Home tab without threading a callback through every initializer.
    /// Used by every "Book Service" button in the My Orders flow.
    var goHome: () -> Void = {}

    /// Same idea as `goHome`, for the My Orders tab — used by the Dummy Tickets confirmation
    /// screens' "My Bookings" button. Asks for login first, like tapping the My Orders tab does.
    var goOrders: () -> Void = {}

    /// Overview's "My Order" card: the My Orders tab, whose Back returns to Profile (as on Android).
    var openOrdersFromOverview: () -> Void = {}

    /// A newly created order: MainTabView switches to My Orders, which opens it.
    var openCreatedOrder: (String) -> Void = { _ in }
    @Published var orderToOpen: String? = nil
}
