import Foundation

// How an order's payment data decides what can be paid. Shared by the order detail screen and the
// All Payment screen, so both always agree. Same rules as the Android app.

extension OrderDetailData {
    /// The plan the card shows: the most popular one, else Premium, else the first.
    var featuredPlan: OrderPlan? {
        plans.first(where: { $0.mostPopular })
            ?? plans.first(where: { $0.code.lowercased() == "premium" })
            ?? plans.first
    }

    /// The plan on the card. Where it can be bought it is Premium, the only plan the payment API sells.
    var cardPlan: OrderPlan? {
        let premium = order.isBuyPlanService ? plans.first(where: { $0.isPremium }) : nil
        return premium ?? featuredPlan
    }

    /// The card shows only a plan the API priced, and never on Challan, Degree or Insurance.
    var showsPlanCard: Bool {
        !order.isPlanExcludedService && (cardPlan?.price ?? 0) > 0
    }

    /// Buy Plan (Attestation and Dummy Tickets) pays the Premium price. It shows only while nothing has
    /// been paid and the order still has a payment due. After the first payment the Final Payment row
    /// takes over.
    var canBuyPlan: Bool {
        guard showsPlanCard, order.isBuyPlanService, let plan = cardPlan, plan.isPremium, plan.purchasable
        else { return false }
        return !payment.isFullyPaid && payment.paid <= 0
            && payment.dueStage(amountDueType: amountDueType) != nil
    }
}

extension OrderPlan {
    var isPremium: Bool { code.lowercased() == PaymentStage.premium.rawValue }
}

extension OrderPaymentInfo {
    /// True when nothing is left to pay on the order.
    var isFullyPaid: Bool {
        status.lowercased() == "paid" || (total > 0 && paid >= total) || full?.paid == true
    }

    /// The parts shown in the two Payment columns, and the stage the first column's button pays.
    ///
    /// An order can carry `advance`, `balance` and `full` all at once. When it is to be paid in one go
    /// (only `full` is payable now), or already was, the full amount takes the first column and the
    /// second has nothing to show. Otherwise the columns are advance and balance.
    var columnParts: (first: PaymentLegInfo?, second: PaymentLegInfo?, firstStage: PaymentStage) {
        if let full {
            let onlyFullIsPayable = full.payableNow && !full.paid && advance?.payableNow != true
                && advance?.paid != true && balance?.payableNow != true
            let wasPaidInFull = full.paid && mode.lowercased() == "full"
            if onlyFullIsPayable || wasPaidInFull { return (full, nil, .full) }
            if advance == nil { return (full, balance, .full) }
        }
        return (advance, balance, .advance)
    }

    func leg(_ stage: PaymentStage) -> PaymentLegInfo? {
        switch stage {
        case .advance: return advance
        case .full: return full
        case .balance: return balance
        case .premium, .additional: return nil
        }
    }

    /// The stage a general "Pay Now" button is for: what `amount_due.type` names, otherwise the unpaid
    /// part marked payable now. Nil when unclear — the backend then decides.
    func dueStage(amountDueType: String?) -> PaymentStage? {
        // An additional payment is never what the general "Pay Now" button pays: it needs its id.
        if let named = PaymentStage(wire: amountDueType), named != .additional { return named }
        return [PaymentStage.full, .advance, .balance].first { stage in
            guard let part = leg(stage) else { return false }
            return part.payableNow && !part.paid
        }
    }
}
