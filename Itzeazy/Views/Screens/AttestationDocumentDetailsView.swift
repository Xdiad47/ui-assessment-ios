import SwiftUI

// MARK: - AttestationDocumentDetailsView
// Figma: "document-details-mobile" — the details step of an attestation order: one page per ticked
// document, showing the questions the server asks for that document. Answers are kept in the view
// model, so going back and forward does not lose them. The last page opens the order summary.

struct AttestationDocumentDetailsView: View {
    @ObservedObject var order: AttestationViewModel
    /// Which of the ticked documents this page is for.
    let step: Int

    @State private var goNext = false
    @State private var message: String? = nil

    private var ref: DocumentRef? {
        order.documents.indices.contains(step) ? order.documents[step] : nil
    }

    var body: some View {
        if let ref {
            AttestationFormPage(
                heading: "Tell us about your certificate",
                subtitle: subtitle(ref),
                iconName: attestationIconName(ref),
                bannerText: "\(ref.document) · \(ref.category) · \(order.country?.name ?? "")",
                canContinue: order.documentProblem(ref) == nil,
                onContinue: {
                    if let problem = order.documentProblem(ref) {
                        message = problem
                    } else {
                        goNext = true
                    }
                }
            ) {
                ForEach(order.fields(for: ref)) { field in
                    AttestationQuestionField(
                        field: field,
                        value: Binding(
                            get: { order.answer(ref, field.id) },
                            set: { order.setAnswer($0, ref, field.id) }
                        )
                    )
                }
            }
            .dummyToast($message)
            .background(
                NavigationLink(destination: nextPage, isActive: $goNext) { EmptyView() }
                    .hidden()
            )
        }
    }

    private func subtitle(_ ref: DocumentRef) -> String {
        if order.documents.count > 1 {
            return "Document \(step + 1) of \(order.documents.count): details for your \(ref.document) attestation."
        }
        return "These details help us process your \(ref.document) attestation for \(order.country?.name ?? "")."
    }

    // Type-erased because a page can lead to another page of its own type.
    private var nextPage: AnyView {
        if step + 1 < order.documents.count {
            return AnyView(AttestationDocumentDetailsView(order: order, step: step + 1))
        }
        return AnyView(AttestationSummaryView(order: order))
    }
}
