import SwiftUI

// MARK: - AttestationInitialView
// Figma: "attestation-landing-iphone-16-mobile" (node 7844:9647) — the Attestation service's entry
// screen, reached from the home screen's Attestation tile. Hero heading over the Figma background
// photo, then a white search card (destination search, popular destination chips, the two document
// dropdowns, Continue), then a trust strip.
//
// The first section starts on Educational Certificate / Degree Certificate. No country is chosen by
// default. Each section is one "WHAT DO YOU NEED? / SELECT DOCUMENT" pair; SELECT DOCUMENT is
// multi-select (Figma 7844:9227) and "ADD" adds another section, up to four (Figma 8845:13465).
// Continue stays disabled until a country is chosen and every section has a document ticked, then
// opens AttestationDocumentDetailsView, one page for each ticked document. Countries and popular
// destinations come from the server; the built-in lists show until it answers.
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
// dropdowns regardless of which need is currently selected. The second option is "Personal
// Certificate" (it was briefly "Citizen Certificate" to match the details screens' banner; changed
// back to Figma's name on the product owner's instruction, so the banner now reads Personal too).
private let attestationNeedOptions = [
    "Educational Certificate", "Personal Certificate", "Commercial Document", "Legal Document"
]

/// At most this many sections on the landing screen (Figma 8845:13465).
private let attestationMaxSections = 4

/// One "WHAT DO YOU NEED? / SELECT DOCUMENT" pair: a need plus the documents ticked under it, kept in
/// that need's own list order.
private struct AttestationLandingSection: Identifiable {
    let id = UUID()
    var need: String
    var documents: [String]

    /// The SELECT DOCUMENT box text: placeholder, one name, or "first name +N".
    var documentsLabel: String {
        switch documents.count {
        case 0: return "Select document"
        case 1: return documents[0]
        default: return "\(documents[0]) +\(documents.count - 1)"
        }
    }
}

private enum AttestationActivePicker: Identifiable {
    case need(UUID)
    case documents(UUID)

    var id: String {
        switch self {
        case .need(let id): return "need-\(id.uuidString)"
        case .documents(let id): return "documents-\(id.uuidString)"
        }
    }
}

// Figma nodes 7844:9227/9273/9245/9259 — "SELECT DOCUMENT"'s own options depend on the chosen need.
// Each dropdown's own trigger value ("Degree Certificate", "Commercial Invoice") is the document
// that's actually selected on the landing screen / shown in the details screen's banner, but was
// missing from its own Educational/Commercial option list in Figma — almost certainly a mockup gap,
// since the Legal and Personal lists do each include their own trigger value — so both are added
// back as each list's first entry rather than left unreachable. "Birth Certificates" and "Marraige
// Certificate" are corrected to singular/standard spelling (Figma's own apparent typos). Category
// and document names must match the server's, which spells it "Authorised Letter".
private let attestationDocumentOptionsByNeed: [String: [String]] = [
    "Educational Certificate": [
        "Degree Certificate", "Diploma Certificate", "10th Certificate", "12th Certificate",
        "Marksheet/Transcript", "Bonafide Certificate", "Migration Certificate"
    ],
    "Personal Certificate": [
        "Birth Certificate", "Marriage Certificate", "Death Certificate", "Medical Certificate",
        "Police Clearance Certificate", "Migration Certificate"
    ],
    "Commercial Document": [
        "Commercial Invoice", "Certificate of Origin", "Company Document", "Power of Attorney",
        "Authorised Letter"
    ],
    "Legal Document": [
        "Affidavit", "Power of Attorney", "Agreement", "Court / Legal Document"
    ]
]

struct AttestationInitialView: View {
    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState

    @StateObject private var order = AttestationViewModel()
    @State private var selectedCountry: CountryInfo?
    @State private var sections: [AttestationLandingSection] = [
        AttestationLandingSection(
            need: attestationNeedOptions[0],
            documents: [attestationDocumentOptionsByNeed[attestationNeedOptions[0]]?.first].compactMap { $0 }
        )
    ]
    @State private var activePicker: AttestationActivePicker?
    @State private var showCountryPicker = false
    @State private var navigateToDetails = false
    @State private var message: String? = nil

    private let brandRed = Color(red: 1, green: 0, blue: 0)
    private let addRed = Color(red: 0.902, green: 0.102, blue: 0.125)             // #E61A20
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
                    destination: AttestationDocumentDetailsView(order: order, step: 0),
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
        .dummyToast($message)
        .onAppear { order.load() }
        .sheet(isPresented: $showCountryPicker) {
            CountrySearchSheet(options: countryOptions) { selectedCountry = $0 }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $activePicker) { picker in
            switch picker {
            case .need(let sectionID):
                PickerSheetView(
                    title: "What Do You Need?",
                    items: attestationNeedOptions.map { IdentifiableString(value: $0) },
                    displayText: { $0.value },
                    onSelect: { newNeed in
                        // The document list is keyed by need, so switching needs resets the documents
                        // to that need's own first option rather than leaving stale, mismatched ones
                        // ticked (e.g. "Degree Certificate" staying ticked after switching to Legal).
                        guard let index = sections.firstIndex(where: { $0.id == sectionID }),
                              sections[index].need != newNeed.value else { return }
                        sections[index].need = newNeed.value
                        sections[index].documents = [attestationDocumentOptionsByNeed[newNeed.value]?.first].compactMap { $0 }
                    }
                )
            case .documents(let sectionID):
                if let section = sections.first(where: { $0.id == sectionID }) {
                    AttestationDocumentMultiSelectSheet(
                        title: "Select Document",
                        options: attestationDocumentOptionsByNeed[section.need] ?? [],
                        selected: Binding(
                            get: { sections.first(where: { $0.id == sectionID })?.documents ?? [] },
                            set: { newValue in
                                if let index = sections.firstIndex(where: { $0.id == sectionID }) {
                                    sections[index].documents = newValue
                                }
                            }
                        )
                    )
                }
            }
        }
    }

    /// Adds a section on the first need no section uses yet, starting on that need's first document.
    private func addSection() {
        guard sections.count < attestationMaxSections else { return }
        let used = Set(sections.map(\.need))
        let need = attestationNeedOptions.first { !used.contains($0) } ?? attestationNeedOptions[0]
        let first = attestationDocumentOptionsByNeed[need]?.first
        sections.append(AttestationLandingSection(need: need, documents: [first].compactMap { $0 }))
    }

    private var canContinue: Bool {
        selectedCountry != nil && !sections.isEmpty && sections.allSatisfy { !$0.documents.isEmpty }
    }

    private var countryOptions: [CountryInfo] {
        order.countryOptions.isEmpty ? countries : order.countryOptions
    }

    private var destinations: [PopularDestination] {
        let server = order.catalogue?.popularCountries ?? []
        return server.isEmpty ? popularDestinations : server.map { PopularDestination(label: $0.name, isoCode: $0.code) }
    }

    private var selectedCountryLabel: String? {
        guard let selectedCountry else { return nil }
        return destinations.first { $0.isoCode == selectedCountry.isoCode }?.label ?? selectedCountry.name
    }

    private func continueTapped() {
        guard canContinue, let selectedCountry, let label = selectedCountryLabel else { return }
        let ticked = sections.flatMap { section in
            section.documents.map { DocumentRef(category: section.need, document: $0) }
        }
        if let problem = order.startDetails(
            country: AttestationCountry(name: label, code: selectedCountry.isoCode), documents: ticked
        ) {
            message = problem
        } else {
            navigateToDetails = true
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
                    ForEach(destinations) { destination in
                        destinationChip(destination)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 20) {
                ForEach(sections) { section in
                    HStack(alignment: .top, spacing: 24) {
                        dropdownField(label: "WHAT DO YOU NEED?", value: section.need) {
                            activePicker = .need(section.id)
                        }
                        dropdownField(
                            label: "SELECT DOCUMENT",
                            value: section.documentsLabel,
                            isPlaceholder: section.documents.isEmpty
                        ) {
                            activePicker = .documents(section.id)
                        }
                    }
                }

                if sections.count < attestationMaxSections {
                    Button(action: addSection) {
                        HStack(spacing: 4) {
                            Text("ADD")
                                .font(Font.custom("Inter-Bold", size: 13))
                                .tracking(1)
                            Image(systemName: "plus.circle")
                                .font(.system(size: 14))
                        }
                        .foregroundColor(addRed)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityLabel("Add another document")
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
            selectedCountry = countryOptions.first { $0.isoCode == destination.isoCode }
                ?? CountryInfo(name: destination.label, isoCode: destination.isoCode, phoneCode: "")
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

    private func dropdownField(label: String, value: String, isPlaceholder: Bool = false, action: @escaping () -> Void) -> some View {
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
                        .foregroundColor(isPlaceholder ? trustText : mutedText)
                        .lineLimit(2)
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
                .background(brandRed.opacity(canContinue ? 1 : 0.45))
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

// MARK: - Multi-select document sheet
// The "SELECT DOCUMENT" list with a checkbox on each row (Figma 7844:9227 and its Personal / Commercial /
// Legal siblings). Figma draws only the empty box (#B7B7B7 border); the ticked look — red fill, white
// tick — is this app's own. Ticking applies at once, "Done" closes the sheet.
private struct AttestationDocumentMultiSelectSheet: View {
    let title: String
    let options: [String]
    @Binding var selected: [String]

    @Environment(\.presentationMode) private var presentationMode

    private let boxBorder = Color(red: 0.718, green: 0.718, blue: 0.718)          // #B7B7B7
    private let tickRed = Color(red: 0.902, green: 0.102, blue: 0.125)            // #E61A20
    private let rowText = Color(red: 0.129, green: 0.129, blue: 0.129)            // #212121

    var body: some View {
        NavigationView {
            List(options, id: \.self) { option in
                Button(action: { toggle(option) }) {
                    HStack(spacing: 12) {
                        Text(option)
                            .font(Font.custom("Inter", size: 14))
                            .foregroundColor(rowText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        checkbox(isOn: selected.contains(option))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected.contains(option) ? .isSelected : [])
            }
            .listStyle(InsetGroupedListStyle())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .colorScheme(.light)
    }

    private func checkbox(isOn: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(isOn ? tickRed : Color.white)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(isOn ? tickRed : boxBorder, lineWidth: 1))
            .overlay(
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .opacity(isOn ? 1 : 0)
            )
            .frame(width: 17, height: 17)
    }

    /// Keeps the ticked documents in the list's own order, whichever was ticked first.
    private func toggle(_ option: String) {
        var ticked = Set(selected)
        if ticked.contains(option) { ticked.remove(option) } else { ticked.insert(option) }
        selected = options.filter { ticked.contains($0) }
    }
}

#Preview {
    NavigationView {
        AttestationInitialView()
            .environmentObject(TabBarState())
            .environmentObject(AuthGateController())
    }
}
