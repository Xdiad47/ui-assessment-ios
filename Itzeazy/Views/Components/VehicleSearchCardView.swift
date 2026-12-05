import SwiftUI

/// The dark search panel on Vehicle Info. ULIP no longer allows a lookup by vehicle number, so the
/// card is two stacked fields (Chassis No + Engine No) that are both required — no tabs.
struct VehicleSearchCardView: View {
    @Binding var chassisNo: String
    @Binding var engineNo: String
    var onCheckStatus: (() -> Void)? = nil
    var onReset: (() -> Void)? = nil
    var isEmbedded: Bool = false

    private enum Field { case chassis, engine }
    @FocusState private var focusedField: Field?

    // Figma's primary red.
    private let brandRed = Color(red: 1.0, green: 0.0, blue: 0.0)

    private var canSearch: Bool {
        !chassisNo.trimmingCharacters(in: .whitespaces).isEmpty
            && !engineNo.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(spacing: 18) {
            inputGroup(
                label: "CHASSIS NO",
                placeholder: "e.g. MBJTYKL1SP188136",
                text: $chassisNo,
                field: .chassis
            )

            inputGroup(
                label: "ENGINE NO",
                placeholder: "e.g. 62242",
                text: $engineNo,
                field: .engine
            )

            // Action buttons
            HStack(spacing: 16) {

                Button(action: {
                    focusedField = nil
                    chassisNo = ""
                    engineNo = ""
                    onReset?()
                }) {
                    Text("Reset")
                        .font(Font.custom("Inter", size: 12).weight(.semibold))
                        .foregroundColor(Color(red: 0.10, green: 0.11, blue: 0.11))
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                }
                .frame(width: 115.33)
                .background(Color(red: 0.88, green: 0.89, blue: 0.89))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .inset(by: 0.5)
                        .stroke(Color(red: 0.88, green: 0.89, blue: 0.89).opacity(0.30), lineWidth: 1)
                )

                Button(action: {
                    focusedField = nil
                    onCheckStatus?()
                }) {
                    Text("Check Status")
                        .font(Font.custom("Inter", size: 12).weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                }
                .background(canSearch ? brandRed : brandRed.opacity(0.45))
                .clipShape(Capsule())
                .shadow(
                    color: Color(red: 0.93, green: 0.13, blue: 0.14).opacity(0.20),
                    radius: 6, y: 4
                )
                .disabled(!canSearch)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, isEmbedded ? 16 : 60)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity)
        .background(isEmbedded ? Color.clear : Color(red: 0.10, green: 0.11, blue: 0.11))
        .cornerRadius(isEmbedded ? 0 : 20)
        .padding(.horizontal, isEmbedded ? 0 : 16)
    }

    // MARK: - Input group

    private func inputGroup(
        label: String,
        placeholder: String,
        text: Binding<String>,
        field: Field
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(Font.custom("Inter", size: 12).weight(.semibold))
                .tracking(0.45)
                .foregroundColor(.white)

            ZStack(alignment: .leading) {
                if text.wrappedValue.isEmpty {
                    Text(placeholder)
                        .font(Font.custom("Inter", size: 14))
                        .foregroundColor(Color(red: 0.42, green: 0.45, blue: 0.50))
                        .padding(.leading, 10)
                }
                TextField("", text: text)
                    .font(Font.custom("Inter", size: 14))
                    .foregroundColor(Color(red: 0.10, green: 0.11, blue: 0.11))
                    .textInputAutocapitalization(.characters)
                    .disableAutocorrection(true)
                    .submitLabel(field == .chassis ? .next : .done)
                    .focused($focusedField, equals: field)
                    .onSubmit {
                        if field == .chassis {
                            focusedField = .engine
                        } else {
                            focusedField = nil
                            if canSearch { onCheckStatus?() }
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 17)
                    .onChange(of: text.wrappedValue) { newValue in
                        let uppercased = newValue.uppercased()
                        if newValue != uppercased { text.wrappedValue = uppercased }
                    }
            }
            .frame(height: 46)
            .background(Color.white)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .inset(by: 0.5)
                    .stroke(Color(red: 0.72, green: 0.72, blue: 0.72), lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Previews

/// Holds the two inputs as @State so typing works in the canvas, not just a frozen `.constant`.
private struct VehicleSearchCardPreviewHost: View {
    @State var chassisNo: String
    @State var engineNo: String

    var body: some View {
        ZStack {
            Color(red: 0.10, green: 0.11, blue: 0.11).edgesIgnoringSafeArea(.all)
            VehicleSearchCardView(chassisNo: $chassisNo, engineNo: $engineNo)
        }
    }
}

struct VehicleSearchCardView_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            VehicleSearchCardPreviewHost(chassisNo: "", engineNo: "")
                .previewDisplayName("Empty — Check Status disabled")

            VehicleSearchCardPreviewHost(chassisNo: "MBJTYKL1SP188136", engineNo: "62242")
                .previewDisplayName("Filled — ready to search")
        }
        .previewLayout(.sizeThatFits)
        .padding(.vertical)
    }
}
