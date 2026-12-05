import SwiftUI

// MARK: - Payment section (My Order Detail)
// Figma: 9042:1933 (nothing paid), 9042:1842 (advance paid, remaining due), 9042:1870 (all paid);
// placement in the whole screen: 8190:3762.
//
// The payment tables shown by the "Payment" dropdown on Order Details (see
// OrderDetailsView.paymentAccordionRow, Figma 8190:3762) and by each card on Profile -> Payment
// (PaymentsView): a white block with a header strip and three columns —
// Advance Payment, Remaining Payment, Total Paid — in the design's 142 : 142 : 82 proportions. A part
// that is not paid yet shows a red "Pay ₹X" button; a paid part shows a green tick, "₹X Paid", the date
// and time it was paid, and "PayID : …". Everything shown comes from GET /orders/{id} → `payment`
// (OrderPaymentInfo); no Figma sample value is used as data. Same as the Android app.
//
// Fonts: the Figma uses Inter and Montserrat, but neither is bundled in the app (only
// PlusJakartaSans is), so the system font is used with the same sizes and weights.

// MARK: - Model

/// What one of the two part columns (Advance / Remaining) shows.
enum OrderPaymentColumn {
    /// The order has no such part (e.g. no remaining part on a single full payment) — shows "—".
    case notApplicable
    /// Not paid yet — shows a red button with this text, e.g. "Pay ₹1500".
    case due(payLabel: String)
    /// Paid — tick, amount, date, time and payment ID. Date/time/ID are nil when the backend sent none.
    case paid(amount: String, date: String?, time: String?, payId: String?)

    var isPaid: Bool {
        if case .paid = self { return true }
        return false
    }
}

struct OrderPaymentSectionModel {
    let advance: OrderPaymentColumn
    let remaining: OrderPaymentColumn
    /// Total paid so far, e.g. "₹1500".
    let totalPaid: String
    // What each Pay button would pay, and whether the backend says that part can be paid now.
    var advanceStage: PaymentStage = .advance
    var advancePayableNow = true
    var remainingPayableNow = true
}

extension OrderPaymentSectionModel {
    /// Maps the API payment object onto the three columns. The advance column shows `advance`, or the
    /// `full` payment when the order is paid in one go; the remaining column shows `balance`
    /// (see `OrderPaymentInfo.columnParts`).
    /// A part is "Paid" when its own `paid` flag says so, or when the whole order is already paid.
    init(payment: OrderPaymentInfo) {
        let orderFullyPaid = payment.isFullyPaid
        let parts = payment.columnParts

        advance = Self.column(for: parts.first, orderFullyPaid: orderFullyPaid)
        remaining = Self.column(for: parts.second, orderFullyPaid: orderFullyPaid)
        // Includes the paid additional payments; an older server sends only the stage payments.
        totalPaid = "₹\(payment.totalPaid ?? payment.paid)"
        advanceStage = parts.firstStage
        advancePayableNow = parts.first?.payableNow != false
        remainingPayableNow = parts.second?.payableNow != false
    }

    static func column(for leg: PaymentLegInfo?, orderFullyPaid: Bool) -> OrderPaymentColumn {
        guard let leg else { return .notApplicable }
        if !leg.paid && !orderFullyPaid { return .due(payLabel: "Pay ₹\(leg.amount)") }

        let payId = leg.receiptNo.flatMap { id -> String? in
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            // "string" is the placeholder the API docs use for an unset value.
            return trimmed.isEmpty || trimmed == "string" ? nil : trimmed
        }
        let paidDate = parseDate(leg.paidAt)
        return .paid(
            amount: "₹\(leg.amount)",
            date: paidDate.map { dateFormatter.string(from: $0) },
            time: paidDate.map { timeFormatter.string(from: $0) },
            payId: payId
        )
    }

    // MARK: Date handling — "2022-05-10T13:22:00+05:30" → "10 May, 2022" and "1:22 PM"

    private static let inputPatterns = [
        "yyyy-MM-dd'T'HH:mm:ssXXX",
        "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
        "yyyy-MM-dd'T'HH:mm:ss",
        "yyyy-MM-dd HH:mm:ss"
    ]

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        for pattern in inputPatterns {
            parser.dateFormat = pattern
            if let date = parser.date(from: raw) { return date }
        }
        return nil
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd MMM, yyyy"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        return formatter
    }()
}

// MARK: - View

struct OrderPaymentSection: View {
    /// nil while the order detail is still loading — the columns show a small spinner.
    let model: OrderPaymentSectionModel?
    let onPayAdvance: () -> Void
    let onPayRemaining: () -> Void
    /// Look of the "Total Paid" value — the Payments screen shows it bigger once something is paid.
    var totalFontSize: CGFloat = 14
    var totalColor = Color(red: 0.118, green: 0.118, blue: 0.118)            // #1E1E1E

    private let grayText = Color(red: 0.275, green: 0.275, blue: 0.275)     // #464646
    private let payRed = Color(red: 0.980, green: 0.216, blue: 0.216)       // #FA3737

    private var hasPaidPart: Bool {
        (model?.advance.isPaid ?? false) || (model?.remaining.isPaid ?? false)
    }

    var body: some View {
        // Column widths follow the design's 142 : 142 : 82 proportions, with thin lines between the
        // columns so they are easy to tell apart.
        VStack(spacing: 0) {
            WeightedColumnsLayout(weights: Self.columnWeights) {
                PaymentHeaderCell(title: "Advance Payment")
                PaymentHeaderCell(title: "Remaining Payment")
                PaymentHeaderCell(title: "Total Paid")
            }

            WeightedColumnsLayout(weights: Self.columnWeights) {
                partContent(column: model?.advance, onPay: onPayAdvance)
                partContent(column: model?.remaining, onPay: onPayRemaining)
                totalContent
            }
            .padding(.vertical, 18)
            .background(ColumnDividers(weights: Self.columnWeights))
        }
        .frame(maxWidth: .infinity)
        .background(Color.white)
    }

    private static let columnWeights: [CGFloat] = [142, 142, 82]

    // MARK: Columns

    @ViewBuilder
    private func partContent(column: OrderPaymentColumn?, onPay: @escaping () -> Void) -> some View {
        switch column {
        case .none:
            loadingCell
        case .some(.notApplicable):
            dashCell
        case .some(.due(let payLabel)):
            payButton(payLabel, action: onPay)
        case .some(.paid(let amount, let date, let time, let payId)):
            paidDetails(amount: amount, date: date, time: time, payId: payId)
        }
    }

    @ViewBuilder
    private var totalContent: some View {
        if let model {
            // As tall as the tick row once something is paid, otherwise as tall as a Pay button, so
            // the total sits on the same line as what is beside it.
            Text(model.totalPaid)
                .font(.system(size: totalFontSize, weight: .bold))
                .foregroundColor(totalColor)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .frame(height: hasPaidPart ? 24 : 43)
        } else {
            loadingCell
        }
    }

    private var loadingCell: some View {
        ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .frame(height: 43)
    }

    private var dashCell: some View {
        Text("—")
            .font(.system(size: 14))
            .foregroundColor(grayText)
            .frame(maxWidth: .infinity)
            .frame(height: 43)
    }

    private func payButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
                .frame(width: 96, height: 43)
                .background(payRed)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    private func paidLine(_ amount: String) -> AttributedString {
        var amountPart = AttributedString(amount + " ")
        amountPart.font = .system(size: 16, weight: .bold)
        var paidPart = AttributedString("Paid")
        paidPart.font = .system(size: 16, weight: .regular)
        return amountPart + paidPart
    }

    private func paidDetails(amount: String, date: String?, time: String?, payId: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image("order_payment_tick")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)

                Text(paidLine(amount))
                    .foregroundColor(grayText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            VStack(alignment: .leading, spacing: 6) {
                if let date { Text(date) }
                if let time { Text(time) }
                if let payId {
                    Text("PayID :\n\(payId)")
                        .padding(.top, 2)
                }
            }
            .font(.system(size: 13))
            .foregroundColor(grayText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 10)
        .padding(.trailing, 4)
    }
}

// MARK: - Additional Payment table (Figma 9349:6178)

/// One row of the "Additional Payment" table: an extra charge the server lists on the order.
struct AdditionalPayment: Identifiable {
    /// The server's id; paying sends only this, never an amount.
    let id: Int
    let name: String
    let remarks: String
    /// `.due` with its Pay button, or `.paid`.
    let column: OrderPaymentColumn
    /// False greys the Pay button: the backend says it can't be paid now.
    var payableNow = true
}

extension AdditionalPayment {
    /// Only orders the server lists charges for have rows. A row without an id or an amount could not
    /// be paid or shown truthfully, so it is left out.
    static func rows(_ list: [AdditionalPaymentInfo]?) -> [AdditionalPayment] {
        (list ?? []).enumerated().compactMap { index, extra in
            guard let id = extra.id, let amount = extra.amount, amount > 0 else { return nil }
            let leg = PaymentLegInfo(
                amount: amount, paid: extra.paid == true, paidAt: extra.paidAt,
                receiptNo: extra.receiptNo, receiptURL: nil, payableNow: extra.payableNow != false
            )
            let name = extra.name?.trimmingCharacters(in: .whitespaces) ?? ""
            return AdditionalPayment(
                id: id,
                name: name.isEmpty ? "Additional Payment - \(index + 1)" : name,
                remarks: extra.remarks ?? "",
                // Its own flag only: a fully paid order can still carry an unpaid extra charge.
                column: OrderPaymentSectionModel.column(for: leg, orderFullyPaid: false),
                payableNow: extra.payableNow != false
            )
        }
    }
}

/// A paid additional payment in the narrow Amount column: amount, when it was paid and the ID.
struct AdditionalPaidSummary: View {
    let amount: String
    let date: String?
    let time: String?
    let payId: String?

    var body: some View {
        VStack(spacing: 2) {
            Text("\(amount) Paid")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(Color(red: 0.106, green: 0.557, blue: 0.294))      // #1B8E4B
            ForEach([date, time, payId.map { "PayID: \($0)" }].compactMap { $0 }, id: \.self) { line in
                Text(line)
                    .font(.system(size: 9))
                    .foregroundColor(Color(red: 0.275, green: 0.275, blue: 0.275))   // #464646
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 4)
    }
}

/// Rows for previews only; the screens show what the server sends.
let previewAdditionalPayments = [
    AdditionalPayment(id: 1, name: "Additional Payment - 1", remarks: "Visa Fees", column: .due(payLabel: "Pay ₹2500")),
    AdditionalPayment(id: 2, name: "Additional Payment - 2", remarks: "Dummy Tickets Fee", column: .due(payLabel: "Pay ₹2500"), payableNow: false)
]

/// Additional Payment / Remarks / Amount, one row per extra charge with its own red Pay button. A grey
/// gap sets it apart from the columns above, and thin lines separate the rows. Draws nothing when the
/// order has no additional payments.
struct AdditionalPaymentTable: View {
    let payments: [AdditionalPayment]
    let onPayTap: (AdditionalPayment) -> Void

    private static let columnWeights: [CGFloat] = [160, 104, 102]
    private let grayText = Color(red: 0.275, green: 0.275, blue: 0.275)      // #464646
    private let payRed = Color(red: 0.980, green: 0.216, blue: 0.216)        // #FA3737

    var body: some View {
        if !payments.isEmpty {
            VStack(spacing: 0) {
                Color(red: 0.961, green: 0.961, blue: 0.969)
                    .frame(height: 10)

                WeightedColumnsLayout(weights: Self.columnWeights) {
                    PaymentHeaderCell(title: "Additional Payment", alignment: .leading, leadingPadding: 12)
                    PaymentHeaderCell(title: "Remarks", alignment: .leading, leadingPadding: 8)
                    PaymentHeaderCell(title: "Amount")
                }

                ForEach(Array(payments.enumerated()), id: \.element.id) { index, payment in
                    if index > 0 {
                        PaymentPalette.divider
                            .frame(height: 1)
                            .padding(.horizontal, 12)
                    }
                    row(payment)
                }
            }
            .background(Color.white)
        }
    }

    private func row(_ payment: AdditionalPayment) -> some View {
        WeightedColumnsLayout(weights: Self.columnWeights) {
            // Non-breaking spaces keep "Payment - 1" together.
            Text(payment.name.replacingOccurrences(of: " - ", with: "\u{00A0}-\u{00A0}"))
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(grayText)
                .minimumScaleFactor(0.85)
                .padding(.leading, 12)
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            Text(payment.remarks)
                .font(.system(size: 11))
                .foregroundColor(grayText)
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            amountCell(payment)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, 12)
        .frame(minHeight: 60)
    }

    @ViewBuilder
    private func amountCell(_ payment: AdditionalPayment) -> some View {
        switch payment.column {
        case .due(let payLabel):
            Button(action: { onPayTap(payment) }) {
                Text(payLabel)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 74)
                    .frame(height: 34)
                    .background(payment.payableNow ? payRed : Color(red: 0.600, green: 0.576, blue: 0.576))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        case .paid(let amount, let date, let time, let payId):
            AdditionalPaidSummary(amount: amount, date: date, time: time, payId: payId)
        case .notApplicable:
            EmptyView()
        }
    }
}

// MARK: - Shared pieces

private enum PaymentPalette {
    static let headerFill = Color(red: 0.878, green: 0.878, blue: 0.878)     // #E0E0E0
    static let divider = Color(red: 0.918, green: 0.918, blue: 0.918)        // #EAEAEA
}

/// 14pt titles (Figma's 12 was made bigger on request). A fixed height, so all headers are the same
/// size; on a narrow phone a long title shrinks slightly to stay on one line.
private struct PaymentHeaderCell: View {
    let title: String
    var alignment: Alignment = .center
    var leadingPadding: CGFloat = 4

    var body: some View {
        Text(title)
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(Color(red: 0.275, green: 0.275, blue: 0.275))    // #464646
            .multilineTextAlignment(alignment == .center ? .center : .leading)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // Left-aligned headers start where the text in their rows starts.
            .padding(.leading, leadingPadding)
            .padding(.trailing, 4)
            .frame(maxWidth: .infinity, alignment: alignment)
            .frame(height: 44)
            .background(PaymentPalette.headerFill)
    }
}

/// Thin vertical lines between columns that share the width in the given proportions.
private struct ColumnDividers: View {
    let weights: [CGFloat]

    var body: some View {
        GeometryReader { geometry in
            let total = weights.reduce(0, +)
            ForEach(0..<max(weights.count - 1, 0), id: \.self) { index in
                PaymentPalette.divider
                    .frame(width: 1, height: max(geometry.size.height - 24, 0))
                    .position(
                        x: geometry.size.width * weights.prefix(index + 1).reduce(0, +) / total,
                        y: geometry.size.height / 2
                    )
            }
        }
    }
}

// MARK: - Layout

/// Lays its subviews out side by side, splitting the width in the given proportions and making each
/// column as tall as the tallest one. (A plain HStack can't hold exact ratios like 142 : 142 : 82.)
/// Also used by PlanInclusionLedgerCard.
struct WeightedColumnsLayout: Layout {
    let weights: [CGFloat]

    private func columnWidths(total: CGFloat, count: Int) -> [CGFloat] {
        let used = Array(weights.prefix(count))
        let sum = used.reduce(0, +)
        guard sum > 0 else { return Array(repeating: total / CGFloat(max(count, 1)), count: count) }
        return used.map { total * $0 / sum }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 358
        let widths = columnWidths(total: total, count: subviews.count)
        var height: CGFloat = 0
        for (index, subview) in subviews.enumerated() where index < widths.count {
            height = max(height, subview.sizeThatFits(ProposedViewSize(width: widths[index], height: nil)).height)
        }
        return CGSize(width: total, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columnWidths(total: bounds.width, count: subviews.count)
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() where index < widths.count {
            subview.place(
                at: CGPoint(x: x, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: widths[index], height: bounds.height)
            )
            x += widths[index]
        }
    }
}

// MARK: - Previews (sample values only for Xcode previews; the app always uses real API data)

#Preview("Nothing paid") {
    OrderPaymentSection(
        model: OrderPaymentSectionModel(advance: .due(payLabel: "Pay ₹1500"), remaining: .due(payLabel: "Pay ₹1500"), totalPaid: "₹0"),
        onPayAdvance: {},
        onPayRemaining: {}
    )
    .padding(16)
    .background(Color(red: 0.961, green: 0.961, blue: 0.969))
}

#Preview("Advance paid") {
    OrderPaymentSection(
        model: OrderPaymentSectionModel(
            advance: .paid(amount: "₹1500", date: "10 May, 2022", time: "1:22 PM", payId: "MOJO1294845040N381"),
            remaining: .due(payLabel: "Pay ₹1500"),
            totalPaid: "₹1500"
        ),
        onPayAdvance: {},
        onPayRemaining: {}
    )
    .padding(16)
    .background(Color(red: 0.961, green: 0.961, blue: 0.969))
}

#Preview("All paid") {
    OrderPaymentSection(
        model: OrderPaymentSectionModel(
            advance: .paid(amount: "₹1500", date: "10 May, 2022", time: "1:22 PM", payId: "MOJO1294845040N381"),
            remaining: .paid(amount: "₹1500", date: "10 May, 2022", time: "1:22 PM", payId: "MOJO1294845040N381"),
            totalPaid: "₹3000"
        ),
        onPayAdvance: {},
        onPayRemaining: {}
    )
    .padding(16)
    .background(Color(red: 0.961, green: 0.961, blue: 0.969))
}
