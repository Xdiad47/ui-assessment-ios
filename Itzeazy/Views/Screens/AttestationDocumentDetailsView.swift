import SwiftUI
import UIKit

// MARK: - AttestationDocumentDetailsView
// Figma: "document-details-mobile" — the screen Continue opens on the Attestation landing screen.
// The banner, hero subtitle, context icon and visible fields all come from the user's three
// selections there (document, need, country) plus a per-document field list, since every document
// type asks for a different set of details. The field list, icon and dropdown option lists are all
// looked up by document name via `attestationFieldsByDocument` / `attestationContextIconByDocument`
// below — add a new document there (with its own Figma node reference in a comment) rather than
// special-casing it in the view body.
//
// Educational Certificate documents (node prefix 7892:19xxx / 7892:17xxx / 7892:18893/18959):
//   - Degree Certificate (7892:19090): University/Institution, State, Year.
//   - 10th Certificate (7892:17944, board list 7940:13034): Board/Educational Authority,
//     School/Institution, State, Year.
//   - 12th Certificate (7892:18893): same 4 fields as 10th Certificate, reusing its board list.
//   - Marksheet/Transcript (7892:18959, document-type list 7940:13061): University/Institution,
//     Document Type, State, Year.
//
// Personal/Citizen Certificate documents (node prefix 7892:18xxx, "Citizen Certificate" banner):
//   - Birth Certificate (7892:18009, issuing-authority list 7940:13082): Issuing Authority,
//     Place/City of Birth, State, Year.
//   - Marriage Certificate (7892:18575): same Issuing Authority list as Birth Certificate,
//     Place of Marriage, State, Year.
//   - Death Certificate (7892:18638): same Issuing Authority list again, Place of Death, State, Year.
//   - Medical Certificate (7892:18702): Hospital/Medical Institution, Doctor/Issuing Authority
//     (both free text — no dropdown on this one), State, Year.
//   - Police Clearance Certificate (7892:18763, its own issuing-authority list 7940:13131, office
//     search list 7940:13108): Issuing Authority, Passport Office/Police Authority, State, Year.
//   - Migration Certificate (7892:18825): University/Educational Board, Institution/College,
//     State, Year.
//
// The "WHAT DO YOU NEED?" dropdown on the landing screen calls this category "Personal Certificate"
// (confirmed from Figma node 7844:9210), but all 6 Personal document screens above show "Citizen
// Certificate" in their own context banner. Since 6 independent screens agree against the single
// dropdown reading, AttestationInitialView's need option was renamed to "Citizen Certificate" to
// match what users actually see once they're in the flow — flagged here in case that call is wrong.
//
// Legal Document documents (node prefix 7892:18xxx):
//   - Affidavit (7892:18132, type list 7940:13737, notarising-authority list 7940:13758): Affidavit
//     Type, Affiant/Declarant Name, Issuing/Notarising Authority, State Document Was Executed In,
//     Date of Execution.
//   - Power of Attorney (7892:18198, type list 7940:13774, notarising-authority list 7940:13799):
//     Power of Attorney Type, Principal Name, Attorney/Authorised Person, Issuing/Notarising
//     Authority (same list as Affidavit's), Date of Execution.
//   - Agreement (7892:18264, type list 7940:13830, notarising-authority list 7940:13815 — the user
//     confirmed this is the same list as Affidavit/POA's): Agreement Type, Party/Company Name,
//     Second Party Name, Issuing/Notarising Authority, Date of Agreement.
//   - Court / Legal Document (7892:18328, type list 7940:13855): Document Type, Court/Issuing
//     Authority, Case/Document Number, State, Date of Issue.
// All 4 "Date of ..." fields render as a calendar date picker (matching the Date of Birth field
// already used elsewhere in the app), not a free-text field — Figma styles them like a dropdown box
// but with no chevron and a pre-formatted sample date ("28 Aug 2026").
// 3 of these 4 type dropdowns have the same gap seen earlier with Degree Certificate/Commercial
// Invoice: the value shown as selected on the main screen ("Employment Agreement", "Court Order")
// isn't in its own dropdown's option list — added back as each list's first entry for the same
// reason as before. Affidavit Type's own trigger ("General Affidavit") IS its first option, so no
// gap there.
//
// Commercial Document documents (node prefix 7892:18xxx):
//   - Certificate of Origin (7892:18071, issuing-authority/org list 7940:13193): Issuing Authority /
//     Organization (search-style dropdown), Exporter/Company Name, Country of Origin (dropdown, the
//     app's full `countries` list), Year of Issue.
//   - Company Document (7892:18392, document-type list 7940:13170, issuing-authority list 7940:13152):
//     Company Name, Document Type, Issuing Authority (search-style dropdown), Year of Issue.
//   - Power of Attorney (7892:18453, issuing/executing-authority list 7940:13506, date-of-execution
//     calendar 7940:13542): Principal/Company Name, Authorised Person/Attorney, Issuing/Executing
//     Authority (search-style dropdown), Date of Execution.
//     IMPORTANT: "Power of Attorney" is also a Legal Document (above), with a DIFFERENT field set
//     (that one has its own Type dropdown and no search-style authority field). Since the same
//     document name needs two different field lists depending on category, this one entry is keyed
//     by "Commercial Document|Power of Attorney" (need|document) instead of just the document name —
//     see `currentFields` below, which checks the need-qualified key before falling back to the
//     plain document name.
//   - Authorized Letter (7892:18516, purpose list 7940:13522, date-of-issue calendar 7940:13640):
//     Company/Organization Name, Authorised Person, Purpose of Authorisation, Date of Issue. Spelled
//     "Authorized" (American) on this screen's own banner/subtitle — AttestationInitialView's
//     document list originally had "Authorised Letter" (from the SELECT DOCUMENT dropdown's own
//     Figma node) and was renamed to match, same reasoning as the Personal Certificate/Citizen
//     Certificate rename above.
// 3 of these 4 "...Authority"/"...Organization" fields (Certificate of Origin, Company Document,
// Power of Attorney) render with a leading search icon on the trigger itself, not just text+chevron —
// a new `.searchDropdown` kind, visually matching the Figma layer that actually shows that icon
// (Certificate of Origin's own trigger capture is missing the icon, but its options panel is clearly
// the same search-to-filter pattern as the other two, so treated as the same kind for consistency).
//
// Diploma Certificate, Bonafide Certificate and Commercial Invoice have no Figma screen — the user
// asked for these 3 to be designed directly rather than wait for one. Each follows the same field
// shape and visual language as its closest sibling with a real screen, rather than inventing a new
// pattern:
//   - Diploma Certificate: modeled on Degree Certificate (the other "single-institution" Educational
//     document) — Institution / Polytechnic, State, Year. No board/school split since a diploma is
//     awarded by the institution itself, not a board, the way 10th/12th Certificate are.
//   - Bonafide Certificate: modeled on the 10th/12th Certificate shape (institution + one extra
//     identifying field + State + Year) since a bonafide certificate's defining extra fact is what
//     course/class the student is currently enrolled in — Institution / School Name, Course / Class,
//     State, Year.
//   - Commercial Invoice: modeled on Authorized Letter's shape (three identifying fields + a precise
//     date, not a year) since an invoice is a dated transactional document, not a diploma or
//     certificate — Invoice Number, Exporter / Company Name, Importer / Buyer Name, Invoice Date.
//     No "Country of Destination" field: the attestation's destination country is already the one
//     chosen on the landing screen (shown in this screen's own banner), so a second country field
//     would just duplicate it.
// These 3 have no Figma-derived context-banner icon either. Diploma and Bonafide use the shared
// graduation-cap default (already correct for an Educational document). Commercial Invoice gets a
// small hand-authored invoice glyph (plain rounded-rect document + 3 line-item strokes, same red and
// stroke weight as the other Commercial icons) rather than reusing a mismatched Educational icon.
//
// Free-text fields start empty. Dropdown and date fields start unselected — Figma's sample values
// are placeholders, not pre-filled defaults — so Continue stays disabled until every field visible
// for the current document is filled in.
//
// Figma's own card padding/corner-radius drift between mockups (16px/12-radius on some screens,
// 24px/16-radius centered on others). Treated as drift rather than an intentional per-document
// change, so every document uses this file's one card style.
//
// Continue has no next screen designed yet, so it shows the coming-soon toast used for every other
// unbuilt destination in this app. (A standalone AttestationMyOrdersView.swift briefly existed as
// that destination; removed in favor of a single unified My Orders screen, still being built.)

private let attestationIndianStatesAndUnionTerritories: [String] = [
    "Andaman and Nicobar Islands", "Andhra Pradesh", "Arunachal Pradesh", "Assam", "Bihar",
    "Chandigarh", "Chhattisgarh", "Dadra and Nagar Haveli and Daman and Diu", "Delhi", "Goa",
    "Gujarat", "Haryana", "Himachal Pradesh", "Jammu and Kashmir", "Jharkhand", "Karnataka",
    "Kerala", "Ladakh", "Lakshadweep", "Madhya Pradesh", "Maharashtra", "Manipur", "Meghalaya",
    "Mizoram", "Nagaland", "Odisha", "Puducherry", "Punjab", "Rajasthan", "Sikkim", "Tamil Nadu",
    "Telangana", "Tripura", "Uttar Pradesh", "Uttarakhand", "West Bengal"
]

private var attestationYearOptions: [String] {
    let currentYear = Calendar.current.component(.year, from: Date())
    return (1970...currentYear).reversed().map { String($0) }
}

// Figma node 7940:13034 — shared by the 10th and 12th Certificate screens.
private let attestationBoardsAndEducationalAuthorities: [String] = [
    "Central Board of Secondary Education (CBSE)", "CISCE / ICSE", "Maharashtra State Board",
    "Karnataka Board", "Gujarat Board", "Tamil Nadu Board", "Kerala Board", "Andhra Pradesh Board",
    "Telangana Board", "Uttar Pradesh Board", "Other / International Board"
]

// Figma node 7940:13061 — Marksheet/Transcript's "DOCUMENT TYPE" dropdown.
private let attestationMarksheetDocumentTypes: [String] = [
    "Transcript", "Consolidated Marksheet", "Statement of Marks", "Academic Transcript", "Other"
]

// Figma node 7940:13082 — shared "ISSUING AUTHORITY" dropdown for Birth, Marriage and Death
// certificates (all issued by the same kind of local civil-registration authority).
private let attestationCivilRegistrarAuthorities: [String] = [
    "Municipal Corporation", "Municipal Council / Municipality", "Gram Panchayat", "Nagar Panchayat",
    "Registrar of Births & Deaths", "Government Hospital", "Cantonment Board",
    "Sub-Divisional / Taluka Office", "District Registrar", "Other"
]

// Figma node 7940:13131 — Police Clearance Certificate's own "ISSUING AUTHORITY" dropdown (a
// different list from the civil-registrar one above, since this document comes from passport/police
// offices rather than a municipal body).
private let attestationPoliceIssuingAuthorities: [String] = [
    "Regional Passport Office (RPO)", "Passport Seva Kendra (PSK)", "District Police / SP Office",
    "Commissionerate of Police", "Other"
]

// Figma node 7940:13108 — Police Clearance Certificate's "PASSPORT OFFICE / POLICE AUTHORITY"
// search field. Figma's sample list names specific Pune/Mumbai offices; kept as-is since no live
// office directory exists yet.
private let attestationPassportOrPoliceOffices: [String] = [
    "Regional Passport Office, Pune", "Passport Seva Kendra, Pune", "Regional Passport Office, Mumbai",
    "Passport Seva Kendra, Mumbai", "Pune City Police Commissionerate", "Kolhapur District Police"
]

// Figma node 7940:13737 — Affidavit's own "AFFIDAVIT TYPE" dropdown.
private let attestationAffidavitTypes: [String] = [
    "General Affidavit", "Name Change Affidavit", "Address Proof Affidavit", "Date of Birth Affidavit",
    "Single Status Affidavit", "Educational Affidavit", "Declaration Affidavit", "Other"
]

// Figma node 7940:13774 — Power of Attorney's own "POWER OF ATTORNEY TYPE" dropdown.
private let attestationPowerOfAttorneyTypes: [String] = [
    "General Power of Attorney", "Special Power of Attorney", "Property Power of Attorney",
    "Financial Power of Attorney", "Business Power of Attorney", "Legal Power of Attorney", "Other"
]

// Figma node 7940:13830 — Agreement's own "AGREEMENT TYPE" dropdown. "Employment Agreement" (the
// value shown selected on the main screen) is missing from Figma's own list here — added as the
// first entry, same reasoning as Degree Certificate/Commercial Invoice earlier in this file.
private let attestationAgreementTypes: [String] = [
    "Employment Agreement", "Business Agreement", "Service Agreement", "Partnership Agreement",
    "Rental / Lease Agreement", "Sale Agreement", "Non-Disclosure Agreement (NDA)", "Other Agreement"
]

// Figma node 7940:13855 — Court/Legal Document's own "DOCUMENT TYPE" dropdown. "Court Order" (the
// value shown selected on the main screen) is missing from Figma's own list here — added as the
// first entry, same reasoning as above.
private let attestationCourtDocumentTypes: [String] = [
    "Court Order", "Court Judgment", "Affidavit", "Legal Notice", "Power of Attorney", "Decree",
    "Warrant", "Other Legal Document"
]

// Figma nodes 7940:13758 (Affidavit) / 7940:13799 (Power of Attorney) / 7940:13815 (Agreement) —
// confirmed identical across all three (the user confirmed Agreement reuses the same list).
private let attestationNotarisingAuthorities: [String] = [
    "Notary Public", "Executive Magistrate", "Judicial Magistrate", "Oath Commissioner", "Other"
]

private let attestationLegalDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "d MMM yyyy"
    return formatter
}()

// Figma node 7940:13193 — Certificate of Origin's "ISSUING AUTHORITY / ORGANIZATION" search dropdown.
private let attestationExportIssuingAuthorities: [String] = [
    "Federation of Indian Export Organisations (FIEO)", "Export Inspection Council of India",
    "Chamber of Commerce", "Directorate General of Foreign Trade (DGFT)", "Other"
]

// Figma node 7940:13170 — Company Document's own "DOCUMENT TYPE" dropdown.
private let attestationCompanyDocumentTypes: [String] = [
    "Certificate of Incorporation", "Memorandum of Association (MOA)", "Articles of Association (AOA)",
    "Board Resolution", "GST Certificate", "Partnership Deed", "Business Registration Certificate",
    "Trade License", "Other"
]

// Figma node 7940:13152 — Company Document's own "ISSUING AUTHORITY" search dropdown.
private let attestationCompanyIssuingAuthorities: [String] = [
    "Ministry of Corporate Affairs (MCA)", "Registrar of Companies (ROC)", "GST Department",
    "State Government Authority", "Local Municipal Authority", "Other"
]

// Figma node 7940:13506 — Commercial Power of Attorney's own "ISSUING / EXECUTING AUTHORITY" search
// dropdown (a different list from the Legal Power of Attorney's notarising-authority one).
private let attestationCommercialExecutingAuthorities: [String] = [
    "Notary Public", "Sub-Registrar Office", "Registrar / Government Authority",
    "Indian Embassy / Consulate", "Other"
]

// Figma node 7940:13522 — Authorized Letter's own "PURPOSE OF AUTHORISATION" dropdown.
private let attestationAuthorisationPurposes: [String] = [
    "Business / Visa Documentation", "Document Submission", "Document Collection",
    "Government / Embassy Representation", "Commercial / Trade Purpose",
    "Legal / Administrative Purpose", "Other"
]

private struct AttestationFieldSpec: Identifiable {
    enum Kind {
        case text
        case textWithSearchIcon
        case dropdown(options: [String], searchable: Bool)
        case searchDropdown(options: [String])
        case date
    }

    let id: String
    let label: String
    let placeholder: String
    let kind: Kind
}

private let attestationDefaultFields: [AttestationFieldSpec] = [
    AttestationFieldSpec(
        id: "university", label: "University / Institution",
        placeholder: "Enter university or institution", kind: .textWithSearchIcon
    ),
    AttestationFieldSpec(
        id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
        kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
    ),
    AttestationFieldSpec(
        id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
        kind: .dropdown(options: attestationYearOptions, searchable: false)
    )
]

private let attestationFieldsByDocument: [String: [AttestationFieldSpec]] = [
    "Degree Certificate": attestationDefaultFields,

    "10th Certificate": [
        AttestationFieldSpec(
            id: "boardAuthority", label: "Board / Educational Authority", placeholder: "Select board",
            kind: .dropdown(options: attestationBoardsAndEducationalAuthorities, searchable: true)
        ),
        AttestationFieldSpec(
            id: "schoolInstitution", label: "School / Institution",
            placeholder: "Enter school or institution", kind: .textWithSearchIcon
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "12th Certificate": [
        AttestationFieldSpec(
            id: "boardAuthority", label: "Board / Educational Authority", placeholder: "Select board",
            kind: .dropdown(options: attestationBoardsAndEducationalAuthorities, searchable: true)
        ),
        AttestationFieldSpec(
            id: "schoolInstitution", label: "School / Institution",
            placeholder: "Enter school or institution", kind: .textWithSearchIcon
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Marksheet/Transcript": [
        AttestationFieldSpec(
            id: "university", label: "University / Institution",
            placeholder: "Enter university or institution", kind: .textWithSearchIcon
        ),
        AttestationFieldSpec(
            id: "documentType", label: "Document Type", placeholder: "Select document type",
            kind: .dropdown(options: attestationMarksheetDocumentTypes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Birth Certificate": [
        AttestationFieldSpec(
            id: "issuingAuthority", label: "Issuing Authority", placeholder: "Select issuing authority",
            kind: .dropdown(options: attestationCivilRegistrarAuthorities, searchable: true)
        ),
        AttestationFieldSpec(
            id: "placeOfBirth", label: "Place / City of Birth",
            placeholder: "Enter place or city of birth", kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Marriage Certificate": [
        AttestationFieldSpec(
            id: "issuingAuthority", label: "Issuing Authority", placeholder: "Select issuing authority",
            kind: .dropdown(options: attestationCivilRegistrarAuthorities, searchable: true)
        ),
        AttestationFieldSpec(
            id: "placeOfMarriage", label: "Place of Marriage",
            placeholder: "Enter place of marriage", kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Death Certificate": [
        AttestationFieldSpec(
            id: "issuingAuthority", label: "Issuing Authority", placeholder: "Select issuing authority",
            kind: .dropdown(options: attestationCivilRegistrarAuthorities, searchable: true)
        ),
        AttestationFieldSpec(
            id: "placeOfDeath", label: "Place of Death",
            placeholder: "Enter place of death", kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Medical Certificate": [
        AttestationFieldSpec(
            id: "hospitalInstitution", label: "Hospital / Medical Institution",
            placeholder: "Enter hospital or medical institution", kind: .text
        ),
        AttestationFieldSpec(
            id: "doctorAuthority", label: "Doctor / Issuing Authority",
            placeholder: "Enter doctor's name or issuing authority", kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Police Clearance Certificate": [
        AttestationFieldSpec(
            id: "issuingAuthority", label: "Issuing Authority", placeholder: "Select issuing authority",
            kind: .dropdown(options: attestationPoliceIssuingAuthorities, searchable: true)
        ),
        AttestationFieldSpec(
            id: "passportOrPoliceOffice", label: "Passport Office / Police Authority",
            placeholder: "Search and select office",
            kind: .dropdown(options: attestationPassportOrPoliceOffices, searchable: true)
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Migration Certificate": [
        AttestationFieldSpec(
            id: "universityEducationalBoard", label: "University / Educational Board",
            placeholder: "Enter university or educational board", kind: .textWithSearchIcon
        ),
        AttestationFieldSpec(
            id: "institutionCollege", label: "Institution / College",
            placeholder: "Enter institution or college name", kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Affidavit": [
        AttestationFieldSpec(
            id: "affidavitType", label: "Affidavit Type", placeholder: "Select affidavit type",
            kind: .dropdown(options: attestationAffidavitTypes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "affiantName", label: "Affiant / Declarant Name",
            placeholder: "Enter affiant or declarant name", kind: .text
        ),
        AttestationFieldSpec(
            id: "notarisingAuthority", label: "Issuing / Notarising Authority",
            placeholder: "Select issuing or notarising authority",
            kind: .dropdown(options: attestationNotarisingAuthorities, searchable: false)
        ),
        AttestationFieldSpec(
            id: "stateExecuted", label: "State where document was executed",
            placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "dateOfExecution", label: "Date of Execution", placeholder: "Select date", kind: .date
        )
    ],

    "Legal Document|Power of Attorney": [
        AttestationFieldSpec(
            id: "powerOfAttorneyType", label: "Power of Attorney Type",
            placeholder: "Select power of attorney type",
            kind: .dropdown(options: attestationPowerOfAttorneyTypes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "principalName", label: "Principal Name", placeholder: "Enter principal name",
            kind: .text
        ),
        AttestationFieldSpec(
            id: "attorneyName", label: "Attorney / Authorised Person",
            placeholder: "Enter attorney or authorised person", kind: .text
        ),
        AttestationFieldSpec(
            id: "notarisingAuthority", label: "Issuing / Notarising Authority",
            placeholder: "Select issuing or notarising authority",
            kind: .dropdown(options: attestationNotarisingAuthorities, searchable: false)
        ),
        AttestationFieldSpec(
            id: "dateOfExecution", label: "Date of Execution", placeholder: "Select date", kind: .date
        )
    ],

    "Agreement": [
        AttestationFieldSpec(
            id: "agreementType", label: "Agreement Type", placeholder: "Select agreement type",
            kind: .dropdown(options: attestationAgreementTypes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "partyCompanyName", label: "Party / Company Name",
            placeholder: "Enter party or company name", kind: .text
        ),
        AttestationFieldSpec(
            id: "secondPartyName", label: "Second Party Name", placeholder: "Enter second party name",
            kind: .text
        ),
        AttestationFieldSpec(
            id: "notarisingAuthority", label: "Issuing / Notarising Authority",
            placeholder: "Select issuing or notarising authority",
            kind: .dropdown(options: attestationNotarisingAuthorities, searchable: false)
        ),
        AttestationFieldSpec(
            id: "dateOfAgreement", label: "Date of Agreement", placeholder: "Select date", kind: .date
        )
    ],

    "Court / Legal Document": [
        AttestationFieldSpec(
            id: "courtDocumentType", label: "Document Type", placeholder: "Select document type",
            kind: .dropdown(options: attestationCourtDocumentTypes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "courtAuthority", label: "Court / Issuing Authority",
            placeholder: "Enter court or issuing authority", kind: .text
        ),
        AttestationFieldSpec(
            id: "caseDocumentNumber", label: "Case / Document Number",
            placeholder: "Enter case or document number", kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where document was issued",
            placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "dateOfIssue", label: "Date of Issue", placeholder: "Select date", kind: .date
        )
    ],

    "Certificate of Origin": [
        AttestationFieldSpec(
            id: "exportIssuingAuthority", label: "Issuing Authority / Organization",
            placeholder: "Search and select issuing authority or organization",
            kind: .searchDropdown(options: attestationExportIssuingAuthorities)
        ),
        AttestationFieldSpec(
            id: "exporterCompanyName", label: "Exporter / Company Name",
            placeholder: "Enter exporter or company name", kind: .text
        ),
        AttestationFieldSpec(
            id: "countryOfOrigin", label: "Country of Origin", placeholder: "Select country",
            kind: .dropdown(options: countries.map { $0.name }, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Company Document": [
        AttestationFieldSpec(
            id: "companyName", label: "Company Name", placeholder: "Enter company name", kind: .text
        ),
        AttestationFieldSpec(
            id: "companyDocumentType", label: "Document Type", placeholder: "Select document type",
            kind: .dropdown(options: attestationCompanyDocumentTypes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "companyIssuingAuthority", label: "Issuing Authority",
            placeholder: "Search and select issuing authority",
            kind: .searchDropdown(options: attestationCompanyIssuingAuthorities)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Commercial Document|Power of Attorney": [
        AttestationFieldSpec(
            id: "principalCompanyName", label: "Principal / Company Name",
            placeholder: "Enter principal or company name", kind: .text
        ),
        AttestationFieldSpec(
            id: "authorisedPersonAttorney", label: "Authorised Person / Attorney",
            placeholder: "Enter authorised person or attorney", kind: .text
        ),
        AttestationFieldSpec(
            id: "executingAuthority", label: "Issuing / Executing Authority",
            placeholder: "Search and select issuing or executing authority",
            kind: .searchDropdown(options: attestationCommercialExecutingAuthorities)
        ),
        AttestationFieldSpec(
            id: "dateOfExecution", label: "Date of Execution", placeholder: "Select date", kind: .date
        )
    ],

    "Authorized Letter": [
        AttestationFieldSpec(
            id: "companyOrganizationName", label: "Company / Organization Name",
            placeholder: "Enter company or organization name", kind: .text
        ),
        AttestationFieldSpec(
            id: "authorisedPerson", label: "Authorised Person", placeholder: "Enter authorised person",
            kind: .text
        ),
        AttestationFieldSpec(
            id: "purposeOfAuthorisation", label: "Purpose of Authorisation",
            placeholder: "Select purpose of authorisation",
            kind: .dropdown(options: attestationAuthorisationPurposes, searchable: false)
        ),
        AttestationFieldSpec(
            id: "dateOfIssue", label: "Date of Issue", placeholder: "Select date", kind: .date
        )
    ],

    // Not from Figma — designed directly at the user's request. See the file-top comment for the
    // reasoning behind each one's field shape.
    "Diploma Certificate": [
        AttestationFieldSpec(
            id: "institutionPolytechnic", label: "Institution / Polytechnic",
            placeholder: "Enter institution or polytechnic", kind: .textWithSearchIcon
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Bonafide Certificate": [
        AttestationFieldSpec(
            id: "institutionSchoolName", label: "Institution / School Name",
            placeholder: "Enter institution or school name", kind: .textWithSearchIcon
        ),
        AttestationFieldSpec(
            id: "courseClass", label: "Course / Class", placeholder: "Enter course or class",
            kind: .text
        ),
        AttestationFieldSpec(
            id: "stateIssued", label: "State where certificate was issued", placeholder: "Select state",
            kind: .dropdown(options: attestationIndianStatesAndUnionTerritories, searchable: true)
        ),
        AttestationFieldSpec(
            id: "yearIssued", label: "Year of Issue", placeholder: "Select year",
            kind: .dropdown(options: attestationYearOptions, searchable: false)
        )
    ],

    "Commercial Invoice": [
        AttestationFieldSpec(
            id: "invoiceNumber", label: "Invoice Number", placeholder: "Enter invoice number",
            kind: .text
        ),
        AttestationFieldSpec(
            id: "exporterCompanyName", label: "Exporter / Company Name",
            placeholder: "Enter exporter or company name", kind: .text
        ),
        AttestationFieldSpec(
            id: "importerBuyerName", label: "Importer / Buyer Name",
            placeholder: "Enter importer or buyer name", kind: .text
        ),
        AttestationFieldSpec(
            id: "invoiceDate", label: "Invoice Date", placeholder: "Select date", kind: .date
        )
    ]
]

private let attestationContextIconByDocument: [String: String] = [
    "Birth Certificate": "attestation_birth_icon",
    "Marriage Certificate": "attestation_marriage_icon",
    "Death Certificate": "attestation_death_icon",
    "Medical Certificate": "attestation_medical_icon",
    "Police Clearance Certificate": "attestation_police_icon",
    "Migration Certificate": "attestation_migration_icon",
    "Affidavit": "attestation_affidavit_icon",
    "Legal Document|Power of Attorney": "attestation_poa_icon",
    "Agreement": "attestation_agreement_icon",
    "Court / Legal Document": "attestation_court_icon",
    "Certificate of Origin": "attestation_origin_icon",
    "Company Document": "attestation_company_icon",
    "Commercial Document|Power of Attorney": "attestation_poa_commercial_icon",
    "Authorized Letter": "attestation_authorized_letter_icon",
    "Commercial Invoice": "attestation_invoice_icon"
]
private let attestationDefaultContextIcon = "attestation_cap_icon"

struct AttestationDocumentDetailsView: View {
    let documentName: String
    let needName: String
    let countryLabel: String

    @Environment(\.presentationMode) private var presentationMode
    @EnvironmentObject private var tabBarState: TabBarState
    @FocusState private var focusedFieldID: String?

    @State private var textValues: [String: String] = [:]
    @State private var selectedValues: [String: String] = [:]
    @State private var selectedDates: [String: Date] = [:]
    @State private var activeDropdown: ActiveDropdown?
    @State private var activeDateField: ActiveDateField?
    @State private var showComingSoonToast = false

    private struct ActiveDropdown: Identifiable {
        let id: String
        let title: String
        let options: [String]
        let searchable: Bool
    }

    private struct ActiveDateField: Identifiable {
        let id: String
        let title: String
    }

    private let brandRed = Color(red: 1, green: 0, blue: 0)
    private let darkCard = Color(red: 0.10, green: 0.11, blue: 0.11)
    private let pageFill = Color(red: 0.969, green: 0.973, blue: 0.980)
    private let strokeColor = Color(red: 0.72, green: 0.72, blue: 0.72)
    private let fieldBorder = Color(red: 0.886, green: 0.910, blue: 0.941)
    private let bannerFill = Color(red: 0.973, green: 0.976, blue: 0.980)
    private let labelText = Color(red: 0.384, green: 0.408, blue: 0.431)
    private let darkText = Color(red: 0.102, green: 0.106, blue: 0.118)
    private let placeholderText = Color(red: 0.420, green: 0.447, blue: 0.502)
    private let searchIconTint = Color(red: 0.604, green: 0.631, blue: 0.663)

    private var contextBannerText: String {
        "\(documentName) · \(needName) · \(countryLabel)"
    }

    // Some document names (e.g. "Power of Attorney") appear under more than one need with a
    // different field set each time, so the need-qualified key is tried first before the plain
    // document name — see the file-top comment for why.
    private var needQualifiedKey: String {
        "\(needName)|\(documentName)"
    }

    private var contextIconName: String {
        attestationContextIconByDocument[needQualifiedKey]
            ?? attestationContextIconByDocument[documentName]
            ?? attestationDefaultContextIcon
    }

    private var currentFields: [AttestationFieldSpec] {
        attestationFieldsByDocument[needQualifiedKey]
            ?? attestationFieldsByDocument[documentName]
            ?? attestationDefaultFields
    }

    private var canContinue: Bool {
        for spec in currentFields {
            switch spec.kind {
            case .text, .textWithSearchIcon:
                if (textValues[spec.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return false }
            case .dropdown, .searchDropdown:
                if selectedValues[spec.id] == nil { return false }
            case .date:
                if selectedDates[spec.id] == nil { return false }
            }
        }
        return true
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                pageFill.ignoresSafeArea()

                heroBackground

                VStack(spacing: 0) {
                    header(safeAreaTop: proxy.safeAreaInsets.top)

                    ScrollView(showsIndicators: false) {
                        content
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if showComingSoonToast {
                    VStack {
                        Spacer()
                        ToastView(icon: "hourglass", message: "Coming soon! We're working hard to bring this to you.")
                            .padding(.bottom, 24)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .ignoresSafeArea(.container, edges: .vertical)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showComingSoonToast)
        }
        .navigationBarHidden(true)
        .sheet(item: $activeDropdown) { dropdown in
            PickerSheetView(
                title: dropdown.title,
                items: dropdown.options.map { IdentifiableString(value: $0) },
                displayText: { $0.value },
                isSearchable: dropdown.searchable,
                onSelect: { selectedValues[dropdown.id] = $0.value }
            )
        }
        .sheet(item: $activeDateField) { field in
            dateSheet(for: field)
        }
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

    private func showComingSoon() {
        showComingSoonToast = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { showComingSoonToast = false }
    }

    // MARK: - Hero background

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

    // MARK: - Header

    private func header(safeAreaTop: CGFloat) -> some View {
        VStack(spacing: 0) {
            darkCard.frame(height: safeAreaTop)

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
        .background(darkCard)
        .clipShape(RoundedCorner(radius: 20, corners: [.bottomLeft, .bottomRight]))
    }

    // MARK: - Content

    private var content: some View {
        VStack(spacing: 0) {
            heroText
                .padding(.top, 16)

            detailsCard
                .padding(.top, 32)
        }
        .padding(.bottom, max(24, tabBarState.height + 16))
        .frame(maxWidth: 500)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            focusedFieldID = nil
        }
    }

    private var heroText: some View {
        VStack(spacing: 8) {
            Text("Tell us about your certificate")
                .font(Font.custom("Inter-Bold", size: 20))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            Text("These details help us process your \(documentName) attestation for \(countryLabel).")
                .font(Font.custom("Inter", size: 12))
                .foregroundColor(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.horizontal, 16)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Details card

    private var detailsCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            contextBanner

            ForEach(currentFields) { spec in
                fieldView(for: spec)
            }

            actionButtons
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 8)
        )
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(strokeColor, lineWidth: 1))
        .padding(.horizontal, 16)
    }

    private var contextBanner: some View {
        HStack(spacing: 8) {
            Image(contextIconName)
                .resizable()
                .scaledToFit()
                .frame(width: 19, height: 14)

            Text(contextBannerText)
                .font(Font.custom("Inter", size: 11).weight(.semibold))
                .foregroundColor(labelText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bannerFill)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(Font.custom("Inter-Bold", size: 12))
            .tracking(0.5)
            .foregroundColor(labelText)
    }

    @ViewBuilder
    private func fieldView(for spec: AttestationFieldSpec) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            fieldLabel(spec.label)

            switch spec.kind {
            case .text:
                plainTextField(id: spec.id, placeholder: spec.placeholder)
            case .textWithSearchIcon:
                searchTextField(id: spec.id, placeholder: spec.placeholder)
            case .dropdown(let options, let searchable):
                dropdownField(value: selectedValues[spec.id], placeholder: spec.placeholder) {
                    activeDropdown = ActiveDropdown(id: spec.id, title: spec.label, options: options, searchable: searchable)
                }
            case .searchDropdown(let options):
                searchDropdownField(value: selectedValues[spec.id], placeholder: spec.placeholder) {
                    activeDropdown = ActiveDropdown(id: spec.id, title: spec.label, options: options, searchable: true)
                }
            case .date:
                dateField(id: spec.id, title: spec.label, placeholder: spec.placeholder)
            }
        }
    }

    private func textBinding(for id: String) -> Binding<String> {
        Binding(
            get: { textValues[id] ?? "" },
            set: { textValues[id] = $0 }
        )
    }

    private func plainTextField(id: String, placeholder: String) -> some View {
        TextField(placeholder, text: textBinding(for: id))
            .font(Font.custom("Inter", size: 14).weight(.medium))
            .foregroundColor(darkText)
            .focused($focusedFieldID, equals: id)
            .submitLabel(.done)
            .onSubmit { focusedFieldID = nil }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(fieldBorder, lineWidth: 1))
    }

    private func searchTextField(id: String, placeholder: String) -> some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: textBinding(for: id))
                .font(Font.custom("Inter", size: 14).weight(.medium))
                .foregroundColor(darkText)
                .focused($focusedFieldID, equals: id)
                .submitLabel(.done)
                .onSubmit { focusedFieldID = nil }

            Image("attestation_field_search_icon")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
                .foregroundColor(searchIconTint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(fieldBorder, lineWidth: 1))
    }

    private func dropdownField(value: String?, placeholder: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(value ?? placeholder)
                    .font(Font.custom("Inter", size: 14).weight(.medium))
                    .foregroundColor(value == nil ? placeholderText : darkText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image("attestation_dropdown_chevron")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 7)
                    .foregroundColor(labelText)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(fieldBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func searchDropdownField(value: String?, placeholder: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image("attestation_field_search_icon")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
                    .foregroundColor(searchIconTint)

                Text(value ?? placeholder)
                    .font(Font.custom("Inter", size: 14).weight(.medium))
                    .foregroundColor(value == nil ? placeholderText : darkText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image("attestation_dropdown_chevron")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 7)
                    .foregroundColor(labelText)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(fieldBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func dateField(id: String, title: String, placeholder: String) -> some View {
        Button(action: { activeDateField = ActiveDateField(id: id, title: title) }) {
            HStack(spacing: 8) {
                Text(selectedDates[id].map { attestationLegalDateFormatter.string(from: $0) } ?? placeholder)
                    .font(Font.custom("Inter", size: 14).weight(.medium))
                    .foregroundColor(selectedDates[id] == nil ? placeholderText : darkText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "calendar")
                    .font(.system(size: 13))
                    .foregroundColor(labelText)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.white)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(fieldBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Date picker sheet

    private func dateSheet(for field: ActiveDateField) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { activeDateField = nil }
                    .foregroundColor(.secondary)
                Spacer()
                Text(field.title)
                    .font(Font.custom("PlusJakartaSans-Bold", size: 16))
                Spacer()
                Button("Done") { activeDateField = nil }
                    .font(.body.bold())
                    .foregroundColor(brandRed)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)

            DatePicker(
                field.title,
                selection: Binding(
                    get: { selectedDates[field.id] ?? Date() },
                    set: { selectedDates[field.id] = $0 }
                ),
                in: ...Date(),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .tint(brandRed)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.bottom, 20)

            Spacer(minLength: 0)
        }
        .presentationDetents([.medium])
    }

    // MARK: - Back / Continue

    private var actionButtons: some View {
        HStack {
            Button(action: { presentationMode.wrappedValue.dismiss() }) {
                Text("← Back")
                    .font(Font.custom("Inter", size: 15).weight(.semibold))
                    .foregroundColor(darkText)
                    .padding(.leading, 8)
                    .padding(.trailing, 12)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Button(action: {
                guard canContinue else { return }
                showComingSoon()
            }) {
                HStack(spacing: 8) {
                    Text("Continue")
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
                .background(brandRed.opacity(canContinue ? 1 : 0.45))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
    }
}

#Preview("Degree Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Degree Certificate", needName: "Educational Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("10th Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "10th Certificate", needName: "Educational Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Marksheet/Transcript") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Marksheet/Transcript", needName: "Educational Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Birth Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Birth Certificate", needName: "Citizen Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Medical Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Medical Certificate", needName: "Citizen Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Police Clearance Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Police Clearance Certificate", needName: "Citizen Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Migration Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Migration Certificate", needName: "Citizen Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Affidavit") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Affidavit", needName: "Legal Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Power of Attorney") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Power of Attorney", needName: "Legal Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Agreement") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Agreement", needName: "Legal Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Court / Legal Document") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Court / Legal Document", needName: "Legal Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Certificate of Origin") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Certificate of Origin", needName: "Commercial Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Company Document") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Company Document", needName: "Commercial Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Power of Attorney (Commercial)") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Power of Attorney", needName: "Commercial Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Power of Attorney (Legal)") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Power of Attorney", needName: "Legal Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Authorized Letter") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Authorized Letter", needName: "Commercial Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Diploma Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Diploma Certificate", needName: "Educational Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Bonafide Certificate") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Bonafide Certificate", needName: "Educational Certificate", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}

#Preview("Commercial Invoice") {
    NavigationView {
        AttestationDocumentDetailsView(documentName: "Commercial Invoice", needName: "Commercial Document", countryLabel: "UAE")
            .environmentObject(TabBarState())
    }
}
