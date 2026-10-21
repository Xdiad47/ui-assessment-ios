import SwiftUI

// MARK: - AttestationInitialView
// Figma: "attestation-landing-iphone-16-mobile" (node 7844:9647) — the Attestation service's entry
// screen, reached from the home screen's Attestation tile. Hero heading over the Figma background
// photo, then a white search card (destination search, popular destination chips, the two document
// dropdowns, Continue), then a trust strip.
//
// Nothing is selected by default. Continue stays disabled until a country is chosen, then opens
// AttestationDocumentDetailsView with the chosen document, need and country.
//
// The search field and the popular destination chips drive the same selectedCountry, and the field
// shows that country's name once one is selected.

private struct PopularDestination: Identifiable {
    let label: String
    let isoCode: String
    var id: String { isoCode }
}

private let popularDestinations: [PopularDestination] = [
    PopularDestination(label: "UAE", isoCode: "AE"),
    PopularDestination(label: "Saudi Arabia", isoCode: "SA"),
    PopularDestination(label: "Qatar", isoCode: "QA"),
    PopularDestination(label: "USA", isoCode: "US"),
    PopularDestination(label: "Germany", isoCode: "DE"),
    PopularDestination(label: "Australia", isoCode: "AU")
]

// Figma nodes 7844:9159/9210/9176/9193 — same 4 options in every one of the "WHAT DO YOU NEED?"
// dropdowns regardless of which need is currently selected. The second option reads "Personal
// Certificate" in that dropdown's own Figma node, but all 6 of the Personal document-details screens
// (Birth/Marriage/Death/Medical/Police Clearance/Migration Certificate, see
// AttestationDocumentDetailsView.swift) show "Citizen Certificate" in their own context banner.
// Renamed to match the 6 consistently-confirmed detail screens over the single dropdown reading.
private let attestationNeedOptions = [
    "Educational Certificate", "Citizen Certificate", "Commercial Document", "Legal Document"
]

// Figma nodes 7844:9227/9273/9245/9259 — "SELECT DOCUMENT"'s own options depend on the chosen need.
// Each dropdown's own trigger value ("Degree Certificate", "Commercial Invoice") is the document
// that's actually selected on the landing screen / shown in the details screen's banner, but was
// missing from its own Educational/Commercial option list in Figma — almost certainly a mockup gap,
// since the Legal and Personal lists do each include their own trigger value — so both are added
// back as each list's first entry rather than left unreachable. "Birth Certificates" and "Marraige
// Certificate" are corrected to singular/standard spelling (Figma's own apparent typos). "Authorised
// Letter" (British spelling, from this dropdown's own Figma node) was later renamed to "Authorized
// Letter" (American) to match its own document-details screen, which spells it that way throughout —
// same reasoning as the Personal Certificate/Citizen Certificate rename above.
private let attestationDocumentOptionsByNeed: [String: [String]] = [
    "Educational Certificate": [
        "Degree Certificate", "Diploma Certificate", "10th Certificate", "12th Certificate",
        "Marksheet/Transcript", "Bonafide Certificate", "Migration Certificate"
    ],
    "Citizen Certificate": [
        "Birth Certificate", "Marriage Certificate", "Death Certificate", "Medical Certificate",
        "Police Clearance Certificate", "Migration Certificate"
    ],
    "Commercial Document": [
        "Commercial Invoice", "Certificate of Origin", "Company Document", "Power of Attorney",
        "Authorized Letter"
    ],
    "Legal Document": [
        "Affidavit", "Power of Attorney", "Agreement", "Court / Legal Document"
    ]
]

struct AttestationInitialView: View {
    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState

    @State private var selectedCountry: CountryInfo?
    @State private var selectedNeed: String = attestationNeedOptions[0]
    @State private var selectedDocument: String = attestationDocumentOptionsByNeed[attestationNeedOptions[0]]?.first ?? ""
    @State private var showCountryPicker = false
    @State private var showNeedPicker = false
    @State private var showDocumentPicker = false
    @State private var navigateToDetails = false

    private let brandRed = Color(red: 1, green: 0, blue: 0)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let heroDark = Color(red: 0.051, green: 0.051, blue: 0.051)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let fieldBorder = Color(red: 0.898, green: 0.906, blue: 0.922)
    private let mutedText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let labelText = Color(red: 0.384, green: 0.408, blue: 0.431)
    private let darkText = Color(red: 0.118, green: 0.125, blue: 0.149)
    private let chipFill = Color(red: 0.969, green: 0.973, blue: 0.980)
    private let trustText = Color(red: 0.612, green: 0.639, blue: 0.686)

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    header(safeAreaTop: proxy.safeAreaInsets.top)

                    ScrollView(showsIndicators: false) {
                        content
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                NavigationLink(
                    destination: detailsDestination,
                    isActive: $navigateToDetails
                ) {
                    EmptyView()
                }
                .hidden()
            }
            .background(backgroundLayer)
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .navigationBarHidden(true)
        .sheet(isPresented: $showCountryPicker) {
            CountrySearchSheet { selectedCountry = $0 }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showNeedPicker) {
            PickerSheetView(
                title: "What Do You Need?",
                items: attestationNeedOptions.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                onSelect: { newNeed in
                    selectedNeed = newNeed.value
                    // The document list is keyed by need, so switching needs resets the document
                    // to that need's own first option rather than leaving a stale, mismatched value
                    // selected (e.g. "Degree Certificate" staying picked after switching to Legal).
                    if let firstDocument = attestationDocumentOptionsByNeed[newNeed.value]?.first {
                        selectedDocument = firstDocument
                    }
                }
            )
        }
        .sheet(isPresented: $showDocumentPicker) {
            PickerSheetView(
                title: "Select Document",
                items: currentDocumentOptions.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                onSelect: { selectedDocument = $0.value }
            )
        }
    }

    private var currentDocumentOptions: [String] {
        attestationDocumentOptionsByNeed[selectedNeed] ?? []
    }

    private var selectedCountryLabel: String? {
        guard let selectedCountry else { return nil }
        return popularDestinations.first { $0.isoCode == selectedCountry.isoCode }?.label ?? selectedCountry.name
    }

    private func continueTapped() {
        guard selectedCountry != nil else { return }
        navigateToDetails = true
    }

    @ViewBuilder
    private var detailsDestination: some View {
        if let countryLabel = selectedCountryLabel {
            AttestationDocumentDetailsView(
                documentName: selectedDocument,
                needName: selectedNeed,
                countryLabel: countryLabel
            )
            .environmentObject(tabBarState)
        } else {
            EmptyView()
        }
    }

    // MARK: - Background

    private var backgroundLayer: some View {
        ZStack {
            heroDark

            Image("attestation_hero_bg")
                .resizable()
                .scaledToFill()

            LinearGradient(
                colors: [heroDark.opacity(0.25), heroDark],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipped()
        .ignoresSafeArea()
    }

    // MARK: - Header

    private func header(safeAreaTop: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(strokeColor)
                .frame(maxWidth: .infinity)
                .frame(height: safeAreaTop + 62)
                .clipShape(RoundedCorner(radius: 20, corners: [.bottomLeft, .bottomRight]))
                .padding(.horizontal, 1)

            Color(red: 0.10, green: 0.11, blue: 0.11)
                .frame(maxWidth: .infinity)
                .frame(height: safeAreaTop + 60)
                .clipShape(RoundedCorner(radius: 20, corners: [.bottomLeft, .bottomRight]))

            HStack(spacing: 12) {
                Button(action: { presentationMode.wrappedValue.dismiss() }) {
                    Image("back_arrow")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)
                }

                Text("Attestation")
                    .font(Font.custom("PlusJakartaSans-ExtraBold", size: 18))
                    .foregroundColor(.white)

                Spacer()

                Image(systemName: "bell")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 20)
            .frame(height: 60)
            .padding(.top, safeAreaTop)
        }
    }

    // MARK: - Content

    private var content: some View {
        VStack(spacing: 24) {
            heroTitle
            searchCard
            trustStrip
        }
        .padding(.horizontal, 16)
        .padding(.top, 24)
        .padding(.bottom, max(24, tabBarState.height + 16))
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
    }

    private var heroTitle: some View {
        Text("Get your documents attested with ease")
            .font(Font.custom("PlusJakartaSans-Bold", size: 28))
            .tracking(-0.5)
            .lineSpacing(8)
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    // MARK: - Search card

    private var searchCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("WHERE WILL YOU USE YOUR DOCUMENT?")
                    .font(Font.custom("PlusJakartaSans-Bold", size: 12))
                    .foregroundColor(mutedText)

                countrySearchField
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Popular destinations")
                    .font(Font.custom("PlusJakartaSans-SemiBold", size: 13))
                    .foregroundColor(mutedText)

                FlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(popularDestinations) { destination in
                        destinationChip(destination)
                    }
                }
            }

            HStack(alignment: .top, spacing: 24) {
                dropdownField(label: "WHAT DO YOU NEED?", value: selectedNeed) {
                    showNeedPicker = true
                }
                dropdownField(label: "SELECT DOCUMENT", value: selectedDocument) {
                    showDocumentPicker = true
                }
            }

            VStack(spacing: 10) {
                continueButton

                Text("Not sure what type of attestation you need? We'll help you figure it out.")
                    .font(Font.custom("PlusJakartaSans-Regular", size: 12))
                    .foregroundColor(mutedText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(20)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.1), radius: 12, x: 0, y: 8)
        )
    }

    private var countrySearchField: some View {
        Button(action: { showCountryPicker = true }) {
            HStack(spacing: 10) {
                Image("attestation_search_icon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 13, height: 13)
                    .foregroundColor(mutedText)

                Text(selectedCountry?.name ?? "Search and select country")
                    .font(Font.custom("PlusJakartaSans-Regular", size: 14))
                    .foregroundColor(selectedCountry == nil ? mutedText : darkText)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(strokeColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func destinationChip(_ destination: PopularDestination) -> some View {
        let isSelected = selectedCountry?.isoCode == destination.isoCode
        return Button(action: {
            selectedCountry = countries.first { $0.isoCode == destination.isoCode }
        }) {
            HStack(spacing: 4) {
                Text(CountryInfo.flagEmoji(forISOCode: destination.isoCode))
                    .font(Font.custom("Inter", size: 12))
                Text(destination.label)
                    .font(Font.custom("PlusJakartaSans-SemiBold", size: 12))
                    .foregroundColor(darkText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(isSelected ? Color.white : chipFill)
            .overlay(Capsule().stroke(isSelected ? brandRed : fieldBorder, lineWidth: 1))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func dropdownField(label: String, value: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(Font.custom("Inter-Bold", size: 11))
                .tracking(1)
                .foregroundColor(labelText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Button(action: action) {
                HStack(spacing: 8) {
                    Text(value)
                        .font(Font.custom("Inter", size: 14).weight(.medium))
                        .foregroundColor(mutedText)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image("attestation_chevron_up")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                        .foregroundColor(labelText)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(fieldBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }

    private var continueButton: some View {
        Button(action: continueTapped) {
            Text("Continue →")
                .font(Font.custom("PlusJakartaSans-Bold", size: 14))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(brandRed.opacity(selectedCountry == nil ? 0.45 : 1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Trust strip

    private var trustStrip: some View {
        HStack(alignment: .center, spacing: 16) {
            trustItem(icon: "attestation_users_icon", text: "Trusted by 1000+ customers")
            trustItem(icon: "attestation_shield_icon", text: "End-to-end processing")
            trustItem(icon: "attestation_clock_icon", text: "Track in real-time")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 16)
    }

    private func trustItem(icon: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(icon)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
                .foregroundColor(trustText)

            Text(text)
                .font(Font.custom("PlusJakartaSans-SemiBold", size: 13))
                .foregroundColor(trustText)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    NavigationView {
        AttestationInitialView()
            .environmentObject(TabBarState())
    }
}
