import SwiftUI

// MARK: - Payment rows inside "Order Details" (My Order Detail)
// Figma 9461:1960 (rows 9461:1962, Additional Payment table 9461:1975).
//
// The bottom of the "Order Details" dropdown: Advance Payment, Final Payment and Total Paid as stacked
// rows, then the Additional Payment table. A part the order doesn't have gets no row. The Pay button is
// red when due and grey when the backend says it isn't payable yet; a paid part shows its amount, when
// it was paid and the payment ID. Everything comes from GET /orders/{id} → `payment`
// (OrderPaymentSectionModel); no Figma sample value is used as data. Same as the Android app.
// Profile -> Payment keeps the three-column OrderPaymentSection.

private enum RowPalette {
    static let title = Color(red: 0.098, green: 0.110, blue: 0.114)          // #191C1D
    static let line = Color(red: 0.898, green: 0.906, blue: 0.922)           // #E5E7EB
    static let payRed = Color(red: 1, green: 0, blue: 0)                      // #FF0000
    static let payGrey = Color(red: 0.600, green: 0.576, blue: 0.576)        // #999393
    static let smallPayRed = Color(red: 0.980, green: 0.216, blue: 0.216)    // #FA3737
    static let tableHeader = Color(red: 0.878, green: 0.878, blue: 0.878)    // #E0E0E0
    static let tableText = Color(red: 0.275, green: 0.275, blue: 0.275)      // #464646
    static let paidGreen = Color(red: 0.106, green: 0.557, blue: 0.294)      // #1B8E4B
}

struct OrderPaymentRowsView: View {
    let model: OrderPaymentSectionModel
    let onPayAdvance: () -> Void
    let onPayRemaining: () -> Void

    private var advanceTitle: String {
        model.advanceStage == .full ? "Full Payment" : "Advance Payment"
    }

    var body: some View {
        VStack(spacing: 0) {
            partRow(title: advanceTitle, column: model.advance, payableNow: model.advancePayableNow, onPay: onPayAdvance)
            partRow(title: "Final Payment", column: model.remaining, payableNow: model.remainingPayableNow && model.advance.isPaid, onPay: onPayRemaining)
            totalRow
        }
        .padding(.top, 1)
        .frame(maxWidth: .infinity)
        .background(Color.white)
    }

    @ViewBuilder
    private func partRow(title: String, column: OrderPaymentColumn, payableNow: Bool, onPay: @escaping () -> Void) -> some View {
        if case .notApplicable = column {
            EmptyView()
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(RowPalette.title)
                    Spacer(minLength: 8)
                    switch column {
                    case .due(let payLabel):
                        Button(action: onPay) {
                            Text(payLabel)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 82)
                                .frame(height: 38)
                                .background(payableNow ? RowPalette.payRed : RowPalette.payGrey)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    case .paid(let amount, let date, let time, let payId):
                        paidSummary(amount: amount, date: date, time: time, payId: payId)
                    case .notApplicable:
                        EmptyView()
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 65)

                RowPalette.line.frame(height: 1)
            }
        }
    }

    private func paidSummary(amount: String, date: String?, time: String?, payId: String?) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 6) {
                Image("order_payment_tick")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .accessibilityHidden(true)
                Text("\(amount) Paid")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(RowPalette.paidGreen)
            }
            let whenPaid = [date, time].compactMap { $0 }.joined(separator: "  ")
            if !whenPaid.isEmpty { paidDetail(whenPaid) }
            if let payId { paidDetail("PayID: \(payId)") }
        }
    }

    private func paidDetail(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundColor(RowPalette.tableText)
            .multilineTextAlignment(.trailing)
    }

    private var totalRow: some View {
        HStack {
            Text("Total Paid")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(RowPalette.title)
            Spacer()
            Text(model.totalPaid)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(RowPalette.title)
                .lineLimit(1)
                .frame(width: 120)
        }
        .padding(.leading, 16)
        .frame(height: 65)
    }
}

/// Additional Payment / Remarks / Amount (Figma 9461:1975): a grey header over white 50pt rows, each
/// with its remark and a small red Pay button. Columns follow the design's 142 : 118 : 106 proportions.
/// Draws nothing without additional payments.
struct OrderAdditionalPaymentsView: View {
    let payments: [AdditionalPayment]
    let onPayTap: (AdditionalPayment) -> Void

    private static let weights: [CGFloat] = [142, 118, 106]

    var body: some View {
        if !payments.isEmpty {
            VStack(spacing: 3) {
                WeightedColumnsLayout(weights: Self.weights) {
                    headerCell("Additional Payment")
                    headerCell("Remarks")
                    headerCell("Amount")
                }
                .background(RowPalette.tableHeader)

                ForEach(payments) { row($0) }
            }
            .frame(maxWidth: .infinity)
            .background(Color.white)
        }
    }

    private func headerCell(_ title: String) -> some View {
        Text(title)
            .font(Font.custom("Inter", size: 12).weight(.medium))
            .foregroundColor(RowPalette.tableText)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .frame(height: 40)
    }

    private func row(_ payment: AdditionalPayment) -> some View {
        WeightedColumnsLayout(weights: Self.weights) {
            // Non-breaking spaces keep "Payment - 1" together.
            Text(payment.name.replacingOccurrences(of: " - ", with: "\u{00A0}-\u{00A0}"))
                .font(Font.custom("Inter", size: 12).weight(.medium))
                .foregroundColor(RowPalette.tableText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(payment.remarks)
                .font(Font.custom("Inter", size: 10).weight(.medium))
                .foregroundColor(RowPalette.tableText)
                .padding(.leading, 18)
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            amountCell(payment)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 50)
    }

    @ViewBuilder
    private func amountCell(_ payment: AdditionalPayment) -> some View {
        switch payment.column {
        case .due(let payLabel):
            Button(action: { onPayTap(payment) }) {
                Text(payLabel)
                    .font(Font.custom("Inter", size: 10).weight(.bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(height: 31)
                    .background(payment.payableNow ? RowPalette.smallPayRed : RowPalette.payGrey)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        case .paid(let amount, let date, let time, let payId):
            AdditionalPaidSummary(amount: amount, date: date, time: time, payId: payId)
        case .notApplicable:
            EmptyView()
        }
    }
}

#Preview("Nothing paid") {
    VStack(spacing: 0) {
        OrderPaymentRowsView(
            model: OrderPaymentSectionModel(
                advance: .due(payLabel: "Pay ₹1500"),
                remaining: .due(payLabel: "Pay ₹1500"),
                totalPaid: "₹0",
                remainingPayableNow: false
            ),
            onPayAdvance: {},
            onPayRemaining: {}
        )
        OrderAdditionalPaymentsView(payments: previewAdditionalPayments, onPayTap: { _ in })
    }
    .background(Color(red: 0.961, green: 0.961, blue: 0.969))
}

#Preview("Advance paid") {
    OrderPaymentRowsView(
        model: OrderPaymentSectionModel(
            advance: .paid(amount: "₹1500", date: "10 May, 2022", time: "1:22 PM", payId: "MOJO1294845040N381"),
            remaining: .due(payLabel: "Pay ₹1500"),
            totalPaid: "₹1500"
        ),
        onPayAdvance: {},
        onPayRemaining: {}
    )
}
