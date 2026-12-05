import SwiftUI
import UIKit

// MARK: - OrderAddressFormView
// "Schedule Pick Up" (date, time and address) or "Share Address" (delivery address) of an order,
// opened from its Current Status. Not drawn in Figma.

struct OrderAddressFormView: View {
    /// Called with the server's message once it is accepted.
    let onDone: (String) -> Void

    @StateObject private var model: OrderAddressViewModel
    @Environment(\.presentationMode) private var presentationMode

    private enum Choice: String, Identifiable {
        case date, time, city
        var id: String { rawValue }
    }

    @State private var choice: Choice? = nil

    private let darkText = Color(red: 0.098, green: 0.110, blue: 0.114)
    private let grayText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)

    init(orderId: String, purpose: OrderAddressPurpose, onDone: @escaping (String) -> Void) {
        self.onDone = onDone
        _model = StateObject(wrappedValue: OrderAddressViewModel(orderId: orderId, purpose: purpose))
    }

    private var isPickup: Bool { model.purpose == .pickup }

    var body: some View {
        OrderStepPage(
            title: isPickup ? "Schedule Pick Up" : "Share Address",
            isLoading: model.isLoading,
            loadError: model.loadError,
            onRetry: { model.load() },
            message: $model.message
        ) {
            form
        }
        .onAppear { model.load() }
        .onChange(of: model.doneMessage) { _, text in
            guard let text else { return }
            onDone(text)
            presentationMode.wrappedValue.dismiss()
        }
        .sheet(item: $choice) { picker($0) }
    }

    @ViewBuilder
    private var form: some View {
        if isPickup {
            select("PICKUP DATE", value: model.date.isEmpty ? "Select date" : readableDay(model.date)) { choice = .date }
            select("TIME SLOT", value: model.timeSlot.isEmpty ? "Select time" : model.timeSlot) { choice = .time }
            if let rules = model.options?.rules, !rules.isEmpty {
                Text(rules)
                    .font(Font.custom("Inter", size: 12))
                    .foregroundColor(grayText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }

        Text(isPickup ? "Pickup address" : "Delivery address")
            .font(Font.custom("Inter-Bold", size: 15))
            .foregroundColor(darkText)

        ForEach(model.savedAddresses) { saved in
            addressChoice(
                title: saved.userName.isEmpty ? saved.addressType : saved.userName,
                detail: AddressRules.describe(saved),
                selected: model.selectedAddressId == saved.id
            ) { model.selectedAddressId = saved.id }
        }
        if !model.savedAddresses.isEmpty {
            addressChoice(title: "Use a new address", detail: "", selected: model.selectedAddressId == nil) {
                model.selectedAddressId = nil
            }
        }

        if model.selectedAddressId == nil {
            newAddress
        }

        OrderStepButton(
            title: model.isSubmitting ? "Please wait…" : (isPickup ? "Schedule Pick Up" : "Share Address"),
            enabled: !model.isSubmitting,
            action: { model.submit() }
        )
    }

    @ViewBuilder
    private var newAddress: some View {
        field("NAME", text: $model.form.name)
        field("MOBILE NUMBER", text: $model.form.phone, keyboard: .phonePad)
        if model.cities.isEmpty {
            field("CITY", text: $model.form.city)
        } else {
            select("CITY", value: model.form.city.isEmpty ? "Select city" : model.form.city) { choice = .city }
        }
        field("PIN CODE", text: Binding(
            get: { model.form.pinCode },
            set: { model.form.pinCode = String($0.filter { $0.isASCII && $0.isNumber }.prefix(6)) }
        ), keyboard: .numberPad)
        field("ADDRESS", text: $model.form.address)

        Button(action: { model.form.save.toggle() }) {
            HStack(spacing: 10) {
                Image(systemName: model.form.save ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundColor(model.form.save ? .red : grayText)
                Text("Save to my addresses")
                    .font(Font.custom("Inter", size: 13))
                    .foregroundColor(darkText)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(model.form.save ? .isSelected : [])
    }

    // MARK: - Pieces

    private func labelled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Font.custom("Inter-Bold", size: 11))
                .tracking(0.5)
                .foregroundColor(grayText)
            content()
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(strokeColor, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private func field(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        labelled(label) {
            TextField("", text: text)
                .font(Font.custom("Inter", size: 14))
                .foregroundColor(darkText)
                .keyboardType(keyboard)
                .submitLabel(.done)
        }
    }

    private func select(_ label: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            labelled(label) {
                HStack {
                    Text(value)
                        .font(Font.custom("Inter", size: 14))
                        .foregroundColor(darkText)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(grayText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addressChoice(title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 18))
                    .foregroundColor(selected ? .red : grayText)
                VStack(alignment: .leading, spacing: 2) {
                    if !title.isEmpty {
                        Text(title)
                            .font(Font.custom("Inter", size: 13).weight(.semibold))
                            .foregroundColor(darkText)
                    }
                    if !detail.isEmpty {
                        Text(detail)
                            .font(Font.custom("Inter", size: 12))
                            .foregroundColor(Color(red: 0.373, green: 0.369, blue: 0.369))
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(selected ? Color.red : strokeColor, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func picker(_ choice: Choice) -> some View {
        switch choice {
        case .date:
            // The server wants the date exactly as it listed it.
            PickerSheetView(
                title: "Pickup Date",
                items: (model.options?.dates ?? []).map { IdentifiableString(value: $0) },
                displayText: { readableDay($0.value) },
                onSelect: { model.date = $0.value }
            )
        case .time:
            PickerSheetView(
                title: "Time Slot",
                items: (model.options?.timeSlots ?? []).map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                onSelect: { model.timeSlot = $0.value }
            )
        case .city:
            PickerSheetView(
                title: "City",
                items: model.cities.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                isSearchable: model.cities.count > 10,
                onSelect: { model.form.city = $0.value }
            )
        }
    }

    /// "2026-12-07" -> "Mon, 7 Dec 2026"; anything else is shown as sent.
    private func readableDay(_ raw: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard raw.count == 10, let date = formatter.date(from: raw) else { return raw }
        formatter.dateFormat = "EEE, d MMM yyyy"
        return formatter.string(from: date)
    }
}
