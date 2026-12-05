import SwiftUI

// MARK: - AttestationSummaryView
// The last step of an attestation order: purpose, pickup city, the price, and creating the order.
// Not drawn in Figma; it uses the details page's own style. Placing the order charges nothing: the
// created order is opened, and the user pays from there.

struct AttestationSummaryView: View {
    @ObservedObject var order: AttestationViewModel

    @EnvironmentObject private var tabBarState: TabBarState
    @EnvironmentObject private var authGate: AuthGateController

    private var canPlace: Bool {
        !order.isSubmitting && order.quote != nil && !order.purpose.isEmpty
            && !order.pickupCity.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var bannerText: String {
        let count = order.documents.count
        return "\(count) document\(count == 1 ? "" : "s") · \(order.country?.name ?? "")"
    }

    var body: some View {
        AttestationFormPage(
            heading: "Review your order",
            subtitle: "Tell us why you need it and where we should collect the documents.",
            iconName: order.documents.first.map(attestationIconName) ?? "attestation_cap_icon",
            bannerText: bannerText,
            continueTitle: order.isSubmitting ? "Please wait…" : "Place Order",
            canContinue: canPlace,
            onContinue: { order.placeOrder() }
        ) {
            AttestationSelectField(
                label: "Purpose of attestation",
                value: $order.purpose,
                placeholder: "Select purpose",
                options: order.purposeOptions
            )

            AttestationSuggestField(
                label: "Doorstep pickup city",
                text: $order.pickupCity,
                placeholder: "e.g. Bengaluru",
                suggestions: order.catalogue?.pickupCitySuggestions ?? []
            )

            priceRows
        }
        .dummyToast($order.orderMessage)
        .onChange(of: order.createdOrderId) { _, orderId in
            if let orderId { tabBarState.openCreatedOrder(orderId) }
        }
        .onChange(of: order.needsLogin) { _, needed in
            guard needed else { return }
            order.needsLogin = false
            // A guest gets the usual login popup; a login without its token has expired.
            if authGate.requireAuth() {
                NotificationCenter.default.post(name: .itzeazyUnauthorized, object: nil)
            }
        }
    }

    @ViewBuilder
    private var priceRows: some View {
        if let quote = order.quote {
            VStack(spacing: 10) {
                ForEach(Array(quote.lines.enumerated()), id: \.offset) { _, line in
                    priceRow(line.document, rupees(line.price))
                }
                if quote.pickupPrice > 0 {
                    priceRow("Pickup", rupees(quote.pickupPrice))
                }
                Divider()
                priceRow("Total", rupees(quote.total), bold: true)
                priceRow("Pay now (\(order.pricing?.advancePercent ?? 0)% advance)", rupees(quote.advance), bold: true)
                priceRow("Pay later (balance)", rupees(quote.total - quote.advance))
            }
        } else {
            Text("A price is not available for one of these documents.")
                .font(Font.custom("Inter", size: 12))
                .foregroundColor(Color(red: 0.373, green: 0.369, blue: 0.369))
        }
    }

    private func priceRow(_ label: String, _ value: String, bold: Bool = false) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(Font.custom("Inter", size: 13).weight(bold ? .bold : .medium))
                .foregroundColor(Color(red: 0.216, green: 0.255, blue: 0.318))
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .font(Font.custom("Inter", size: 13).weight(bold ? .bold : .medium))
                .foregroundColor(Color(red: 0.067, green: 0.094, blue: 0.153))
        }
    }
}
