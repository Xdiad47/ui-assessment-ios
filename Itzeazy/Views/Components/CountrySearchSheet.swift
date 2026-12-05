import SwiftUI

// MARK: - CountrySearchSheet
// Figma: "country-selector" (node 7844:9975), with the full country list from node 7844:10031. The
// popup that opens from a "Search and select country" field. Callers present it as a sheet and set
// .presentationDetents on it (e.g. [.medium, .large]) so its height adapts to every screen size —
// the results panel fills whatever space the sheet gives it. Typing filters the list live, and each
// row shows the country's flag beside its name.
//
// Flags are emoji derived from each country's ISO code, not the Figma flag graphics. That's the same
// approach VisaViewModel already uses, so no per-country image assets are needed.

extension CountryInfo {
    static func flagEmoji(forISOCode isoCode: String) -> String {
        isoCode.uppercased().unicodeScalars
            .compactMap { UnicodeScalar(127397 + $0.value) }
            .map { String(Character($0)) }
            .joined()
    }

    var flagEmoji: String {
        Self.flagEmoji(forISOCode: isoCode)
    }
}

struct CountrySearchSheet: View {
    /// The countries listed; Attestation passes the ones the server offers.
    var options: [CountryInfo] = countries
    let onSelect: (CountryInfo) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""
    @FocusState private var isSearchFocused: Bool

    private let pageFill = Color(red: 0.976, green: 0.980, blue: 0.984)
    private let fieldBorder = Color(red: 0.898, green: 0.906, blue: 0.922)
    private let mutedText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let caretText = Color(red: 0.384, green: 0.408, blue: 0.431)
    private let darkText = Color(red: 0.098, green: 0.110, blue: 0.114)

    private var results: [CountryInfo] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return options }
        return options.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("WHERE WILL YOU USE YOUR DOCUMENT?")
                .font(Font.custom("Inter-Bold", size: 14))
                .tracking(0.5)
                .foregroundColor(mutedText)

            searchField

            resultsPanel
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(pageFill)
        .onAppear { isSearchFocused = true }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image("country_search_icon")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
                .foregroundColor(mutedText)

            TextField("Search and select country", text: $query)
                .font(Font.custom("Inter", size: 16))
                .foregroundColor(darkText)
                .focused($isSearchFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .submitLabel(.search)

            Button(action: { dismiss() }) {
                Image("country_caret_icon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 9, height: 6)
                    .foregroundColor(caretText)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(fieldBorder, lineWidth: 1))
    }

    private var resultsPanel: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(spacing: 0) {
                if results.isEmpty {
                    Text("No matching country")
                        .font(Font.custom("Inter", size: 14))
                        .foregroundColor(mutedText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    ForEach(results) { country in
                        countryRow(country)
                    }
                }
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(fieldBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func countryRow(_ country: CountryInfo) -> some View {
        Button(action: {
            onSelect(country)
            dismiss()
        }) {
            HStack(spacing: 12) {
                Text(country.flagEmoji)
                    .font(Font.custom("Inter", size: 16))
                    .frame(width: 24, alignment: .center)

                Text(country.name)
                    .font(Font.custom("Inter", size: 16))
                    .foregroundColor(darkText)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    CountrySearchSheet { _ in }
}
