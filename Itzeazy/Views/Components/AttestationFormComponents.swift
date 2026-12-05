import SwiftUI
import UIKit

// MARK: - Attestation form pieces
// The page and the field styles of Figma "document-details-mobile", shared by the document
// questions and the order summary. The questions themselves come from the server.

private let formBrandRed = Color(red: 1, green: 0, blue: 0)
private let formDarkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
private let formPageFill = Color(red: 0.969, green: 0.973, blue: 0.980)
private let formStroke = Color(red: 0.72, green: 0.72, blue: 0.72)
private let formFieldBorder = Color(red: 0.886, green: 0.910, blue: 0.941)
private let formBannerFill = Color(red: 0.973, green: 0.976, blue: 0.980)
private let formLabelText = Color(red: 0.384, green: 0.408, blue: 0.431)
private let formDarkText = Color(red: 0.102, green: 0.106, blue: 0.118)
private let formPlaceholderText = Color(red: 0.420, green: 0.447, blue: 0.502)
private let formSearchIconTint = Color(red: 0.604, green: 0.631, blue: 0.663)

/// The same icon each document's own Figma form used. "Power of Attorney" is listed under two
/// categories with a different icon for each.
func attestationIconName(_ ref: DocumentRef) -> String {
    switch ref.document {
    case "Birth Certificate": return "attestation_birth_icon"
    case "Marriage Certificate": return "attestation_marriage_icon"
    case "Death Certificate": return "attestation_death_icon"
    case "Medical Certificate": return "attestation_medical_icon"
    case "Police Clearance Certificate": return "attestation_police_icon"
    case "Migration Certificate": return "attestation_migration_icon"
    case "Affidavit": return "attestation_affidavit_icon"
    case "Agreement": return "attestation_agreement_icon"
    case "Court / Legal Document": return "attestation_court_icon"
    case "Certificate of Origin": return "attestation_origin_icon"
    case "Company Document": return "attestation_company_icon"
    case "Authorised Letter": return "attestation_authorized_letter_icon"
    case "Commercial Invoice": return "attestation_invoice_icon"
    case "Power of Attorney":
        return ref.category == "Commercial Document" ? "attestation_poa_commercial_icon" : "attestation_poa_icon"
    default: return "attestation_cap_icon"
    }
}

// MARK: - Page

struct AttestationFormPage<Content: View>: View {
    let heading: String
    let subtitle: String
    let iconName: String
    let bannerText: String
    var continueTitle: String = "Continue"
    /// Dims the button; tapping it still calls `onContinue`, which says what is missing.
    let canContinue: Bool
    let onContinue: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                formPageFill.ignoresSafeArea()

                heroBackground

                VStack(spacing: 0) {
                    header(safeAreaTop: proxy.safeAreaInsets.top)

                    ScrollView(showsIndicators: false) {
                        page
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .navigationBarHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            tabBarState.isHidden = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            tabBarState.isHidden = false
        }
        .onDisappear {
            tabBarState.isHidden = false
        }
    }

    private var heroBackground: some View {
        ZStack {
            Image("attestation_document_hero_bg")
                .resizable()
                .scaledToFill()

            Color.black.opacity(0.6)
        }
        .frame(height: 258)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(edges: .top)
        .allowsHitTesting(false)
    }

    private func header(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            formDarkCard.frame(height: safeAreaTop)

            HStack(spacing: 6) {
                Button(action: { presentationMode.wrappedValue.dismiss() }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                }

                Text("Back")
                    .font(Font.custom("PlusJakartaSans-ExtraBold", size: 18))
                    .tracking(-0.9)
                    .foregroundColor(.white)

                Spacer()

                Image(systemName: "bell")
                    .font(.system(size: 18))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 24)
            .frame(height: 50)
        }
        .background(formDarkCard)
        .clipShape(RoundedCorner(radius: 20, corners: [.bottomLeft, .bottomRight]))
    }

    private var page: some View {
        VStack(spacing: 0) {
            heroText
                .padding(.top, 16)

            card
                .padding(.top, 32)
        }
        .padding(.bottom, max(24, tabBarState.height + 16))
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
    }

    private var heroText: some View {
        VStack(spacing: 8) {
            Text(heading)
                .font(Font.custom("Inter-Bold", size: 20))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            Text(subtitle)
                .font(Font.custom("Inter", size: 12))
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 20) {
            banner

            content()

            actionButtons
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 8)
        )
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(formStroke, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private var banner: some View {
        HStack(spacing: 8) {
            Image(iconName)
                .resizable()
                .scaledToFit()
                .frame(width: 19, height: 14)

            Text(bannerText)
                .font(Font.custom("Inter", size: 11).weight(.semibold))
                .foregroundColor(formLabelText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(formBannerFill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var actionButtons: some View {
        HStack {
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                Text("← Back")
                    .font(Font.custom("Inter", size: 15).weight(.semibold))
                    .foregroundColor(formDarkText)
                    .padding(.leading, 8)
                    .padding(.trailing, 12)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Button(action: onContinue) {
                HStack(spacing: 8) {
                    Text(continueTitle)
                        .font(Font.custom("Inter", size: 14).weight(.semibold))
                        .foregroundColor(.white)

                    Image("attestation_continue_arrow")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 6, height: 8)
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(formBrandRed.opacity(canContinue ? 1 : 0.45))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Fields

/// One question from the server, drawn according to its type.
struct AttestationQuestionField: View {
    let field: AttestationField
    @Binding var value: String

    var body: some View {
        switch field.type {
        case .text:
            AttestationLabelled(label: field.label) {
                TextField(field.placeholder, text: $value)
                    .font(Font.custom("Inter", size: 14).weight(.medium))
                    .foregroundColor(formDarkText)
                    .submitLabel(.done)
                    .attestationFieldBox()
            }
        case .select:
            AttestationSelectField(
                label: field.label, value: $value,
                placeholder: field.placeholder.isEmpty ? "Select" : field.placeholder,
                options: field.options
            )
        case .search:
            AttestationSuggestField(
                label: field.label, text: $value,
                placeholder: field.placeholder.isEmpty ? "Search or type" : field.placeholder,
                suggestions: field.suggestions
            )
        case .date:
            AttestationDateField(
                label: field.label, value: $value,
                placeholder: field.placeholder.isEmpty ? "Select date" : field.placeholder
            )
        }
    }
}

private struct AttestationLabelled<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label.uppercased())
                .font(Font.custom("Inter-Bold", size: 12))
                .tracking(0.5)
                .foregroundColor(formLabelText)
            content()
        }
    }
}

private extension View {
    func attestationFieldBox() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(formFieldBorder, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

/// A choice from a fixed list.
struct AttestationSelectField: View {
    let label: String
    @Binding var value: String
    let placeholder: String
    let options: [String]

    @State private var showOptions = false

    var body: some View {
        AttestationLabelled(label: label) {
            Button(action: { showOptions = true }) {
                HStack(spacing: 8) {
                    Text(value.isEmpty ? placeholder : value)
                        .font(Font.custom("Inter", size: 14).weight(.medium))
                        .foregroundColor(value.isEmpty ? formPlaceholderText : formDarkText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image("attestation_dropdown_chevron")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 12, height: 7)
                        .foregroundColor(formLabelText)
                }
                .attestationFieldBox()
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showOptions) {
            PickerSheetView(
                title: label,
                items: options.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                isSearchable: options.count > 10,
                onSelect: { value = $0.value }
            )
        }
    }
}

/// A text field with suggestions under it while typing. Anything typed is accepted.
struct AttestationSuggestField: View {
    let label: String
    @Binding var text: String
    let placeholder: String
    let suggestions: [String]

    @FocusState private var isFocused: Bool

    private var matches: [String] {
        let words = text.trimmingCharacters(in: .whitespaces)
        if suggestions.contains(words) { return [] }
        let found = words.isEmpty ? suggestions : suggestions.filter { $0.localizedCaseInsensitiveContains(words) }
        return Array(found.prefix(6))
    }

    var body: some View {
        AttestationLabelled(label: label) {
            HStack(spacing: 8) {
                TextField(placeholder, text: $text)
                    .font(Font.custom("Inter", size: 14).weight(.medium))
                    .foregroundColor(formDarkText)
                    .focused($isFocused)
                    .submitLabel(.done)

                Image("attestation_field_search_icon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 16, height: 16)
                    .foregroundColor(formSearchIconTint)
            }
            .attestationFieldBox()

            if isFocused && !matches.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(matches, id: \.self) { suggestion in
                        Button(action: {
                            text = suggestion
                            isFocused = false
                        }) {
                            Text(suggestion)
                                .font(Font.custom("Inter", size: 13))
                                .foregroundColor(formDarkText)
                                .multilineTextAlignment(.leading)
                                .attestationFieldRow()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Color.white)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(formFieldBorder, lineWidth: 1))
            }
        }
    }
}

private extension View {
    func attestationFieldRow() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
    }
}

/// A past or present date, picked from a calendar. `value` holds it as the server wants it.
struct AttestationDateField: View {
    let label: String
    @Binding var value: String
    let placeholder: String

    @State private var showCalendar = false

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
    }

    private var date: Date? { Self.formatter("yyyy-MM-dd").date(from: value) }

    private var range: ClosedRange<Date> {
        let first = Self.formatter("yyyy-MM-dd").date(from: "1950-01-01") ?? .distantPast
        return first...Date()
    }

    var body: some View {
        AttestationLabelled(label: label) {
            Button(action: { showCalendar = true }) {
                HStack(spacing: 8) {
                    Text(date.map { Self.formatter("d MMM yyyy").string(from: $0) } ?? placeholder)
                        .font(Font.custom("Inter", size: 14).weight(.medium))
                        .foregroundColor(date == nil ? formPlaceholderText : formDarkText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: "calendar")
                        .font(.system(size: 13))
                        .foregroundColor(formLabelText)
                }
                .attestationFieldBox()
            }
            .buttonStyle(.plain)
        }
        .sheet(isPresented: $showCalendar) {
            DummyDateSheet(
                title: label,
                date: Binding(
                    get: { date },
                    set: { value = $0.map { Self.formatter("yyyy-MM-dd").string(from: $0) } ?? "" }
                ),
                range: range
            )
        }
    }
}
