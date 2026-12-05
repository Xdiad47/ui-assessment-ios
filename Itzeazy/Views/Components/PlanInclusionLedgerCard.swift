import SwiftUI

// MARK: - PlanInclusionLedgerCard
// Figma 9119:1453 ("Inclusion ledger"), inside the redesigned Order Details (node 9032:2891): a white
// rounded card with the plan's inclusions on the left (a green tick after each) and, on a light panel
// on the right, the plan name, its price and the red "Buy Plan" button. The inclusions are the plan's
// own `benefits` from the API, so the card grows with however many there are. Column widths follow the
// design's 220 : 120. Same card as on the Android app.
//
// Fonts: Figma uses Inter, which isn't bundled in the app, so the system font is used with the same
// sizes and weights.
struct PlanInclusionLedgerCard: View {
    let planName: String
    let inclusions: [String]
    /// The plan's own `purchasable` flag — the "Buy Plan" button is hidden when the plan can't be bought.
    let isPurchasable: Bool
    /// The plan's own price from the API.
    let price: String
    /// Figma 9461:1514 draws the card without the button; only services that can buy turn it on.
    var showsBuyButton = true
    let onBuyPlan: () -> Void

    private let borderColor = Color(red: 0.890, green: 0.890, blue: 0.890)        // #E3E3E3
    private let summaryFill = Color(red: 0.973, green: 0.976, blue: 0.980)        // #F8F9FA
    private let planTagFill = Color(red: 0.996, green: 0.949, blue: 0.949)        // #FEF2F2
    private let ledgerText = Color(red: 0.098, green: 0.110, blue: 0.114)         // #191C1D

    var body: some View {
        WeightedColumnsLayout(weights: [220, 120]) {
            inclusionsColumn
            summaryColumn
        }
        .frame(minHeight: 178)
        .frame(maxWidth: .infinity)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(borderColor, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.05), radius: 1, x: 0, y: 1)
    }

    private var inclusionsColumn: some View {
        VStack(spacing: 6) {
            ForEach(Array(inclusions.enumerated()), id: \.offset) { index, inclusion in
                if index > 0 {
                    Rectangle()
                        .fill(borderColor)
                        .frame(height: 1)
                }
                HStack(spacing: 8) {
                    Text(inclusion)
                        .font(.system(size: 13))
                        .foregroundColor(ledgerText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image("order_plan_included")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 28)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var summaryColumn: some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                Text(planName.uppercased())
                    .font(.system(size: 14))
                    .foregroundColor(.red)
                    .lineLimit(1)
                    .frame(height: 24)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(planTagFill)

                Text(price)
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundColor(ledgerText)
                    .lineLimit(1)
                    .frame(height: 40)
            }

            if isPurchasable && showsBuyButton {
                Button(action: onBuyPlan) {
                    Text("Buy Plan")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(Color.red)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(summaryFill)
    }
}

#Preview {
    PlanInclusionLedgerCard(
        planName: "Premium",
        inclusions: ["Expert Consultation", "Doorstep Pickup", "Govt. Office Submission", "Document Delivery"],
        isPurchasable: true,
        price: "₹4000",
        onBuyPlan: {}
    )
    .padding(10.5)
    .background(Color.white)
}
