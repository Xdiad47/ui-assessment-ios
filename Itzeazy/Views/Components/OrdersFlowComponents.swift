import SwiftUI

// MARK: - Shared chrome for the My Orders flow
// Figma shows the same dark header + "Welcome, {name}" bar at the top of every screen in this flow
// (My Orders list, Order Details, Current Status, Contact Matrix, Raise Ticket) — one shared
// implementation here instead of copy-pasting it into each screen file.

struct OrdersFlowHeader: View {
    let title: String
    let safeAreaTop: CGFloat
    let onBack: () -> Void

    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)

    var body: some View {
        VStack(spacing: 0) {
            darkCard.frame(height: safeAreaTop)

            HStack(spacing: 6) {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                }

                Text(title)
                    .font(Font.custom("PlusJakartaSans-ExtraBold", size: 18))
                    .tracking(-0.9)
                    .foregroundColor(.white)
                    .lineLimit(1)

                Spacer()
            }
            .padding(.horizontal, 24)
            .frame(height: 50)
        }
        .background(darkCard)
        .clipShape(RoundedCorner(radius: 20, corners: [.bottomLeft, .bottomRight]))
    }
}

struct OrdersWelcomeBar: View {
    let name: String
    let onBookService: () -> Void

    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)

    var body: some View {
        HStack {
            Text("Welcome, \(name)")
                .font(Font.custom("PlusJakartaSans-SemiBold", size: 16))
                .foregroundColor(.white)
                .lineLimit(1)

            Spacer(minLength: 12)

            Button(action: onBookService) {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    Text("Book Service")
                        .font(Font.custom("PlusJakartaSans-Bold", size: 12))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.red)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(darkCard)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 4)
    }
}

// Reused as the "My Orders" screen's own welcome-name fallback, and by every pushed sub-screen that
// also shows the welcome bar — no UserSessionViewModel.user means no real name yet, so this falls
// back to a generic greeting rather than showing an empty string.
func ordersWelcomeName(_ userSession: UserSessionViewModel) -> String {
    let name = userSession.displayFullName.trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? "there" : name
}
