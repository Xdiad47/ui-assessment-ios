import SwiftUI

/// Small red "NEW" tag for recently uploaded videos — mirrors Android's `NewBadge`.
struct NewBadge: View {
    var body: some View {
        Text("NEW")
            .font(Font.custom("PlusJakartaSans-Bold", size: 7))
            .foregroundColor(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Color.red)
            .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

#Preview {
    NewBadge().padding().background(Color.black)
}
