import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - OrderUploadDocumentsView
// "Upload Documents" of an order, opened from its Current Status. One card for each document the
// server asks for. Not drawn in Figma.

private let uploadableTypes: [UTType] = [.image, .pdf, .plainText]
    + ["doc", "docx"].compactMap { UTType(filenameExtension: $0) }

struct OrderUploadDocumentsView: View {
    /// Called with the server's message once the documents are handed in.
    let onHandedIn: (String) -> Void

    @StateObject private var model: OrderDocumentsViewModel
    @Environment(\.presentationMode) private var presentationMode

    private struct Target: Equatable {
        let code: String
        let side: DocumentSide
    }

    @State private var target: Target? = nil
    @State private var showSources = false
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photo: PhotosPickerItem? = nil

    private let darkText = Color(red: 0.098, green: 0.110, blue: 0.114)
    private let grayText = Color(red: 0.420, green: 0.447, blue: 0.502)

    init(orderId: String, onHandedIn: @escaping (String) -> Void) {
        self.onHandedIn = onHandedIn
        _model = StateObject(wrappedValue: OrderDocumentsViewModel(orderId: orderId))
    }

    var body: some View {
        OrderStepPage(
            title: "Upload Documents",
            isLoading: model.isLoading,
            loadError: model.loadError,
            onRetry: { model.load() },
            message: $model.message
        ) {
            documents
        }
        .onAppear {
            if model.slots.isEmpty { model.load() }
        }
        .onChange(of: model.handedInMessage) { _, text in
            guard let text else { return }
            onHandedIn(text)
            presentationMode.wrappedValue.dismiss()
        }
        .confirmationDialog("Choose File", isPresented: $showSources, titleVisibility: .visible) {
            Button("Photos") { showPhotos = true }
            Button("Files") { showFiles = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: uploadableTypes) { result in
            if case .success(let url) = result, let target {
                model.pickFile(at: url, code: target.code, side: target.side)
            }
        }
        .onChange(of: photo) { _, item in
            guard let item, let target else { return }
            photo = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                model.pickImage(data, code: target.code, side: target.side)
            }
        }
    }

    @ViewBuilder
    private var documents: some View {
        if model.slots.isEmpty {
            note("No documents are asked for on this order.", size: 14)
        } else {
            note(model.canUpload
                 ? "PDF, image, Word or text files, up to 10 MB each."
                 : "Documents cannot be uploaded at this stage of the order.")

            ForEach(Array(model.slots.enumerated()), id: \.offset) { _, slot in
                card(slot)
            }

            if model.canUpload {
                let handIn = model.allFrontsPresent
                if !handIn {
                    note("You can save files now. Submit is possible once every document has its front side.")
                }
                OrderStepButton(
                    title: model.isSubmitting ? "Uploading…" : (handIn ? "Submit Documents" : "Save Files"),
                    enabled: !model.isSubmitting && (handIn || !model.picked.isEmpty),
                    action: { model.upload() }
                )
            }
        }
    }

    private func note(_ text: String, size: CGFloat = 12) -> some View {
        Text(text)
            .font(Font.custom("Inter", size: size))
            .foregroundColor(grayText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ slot: DocumentSlot) -> some View {
        let code = slot.code ?? ""
        let sides: [DocumentSide] = slot.backSide == true ? [.front, .back] : [.front]
        return VStack(alignment: .leading, spacing: 10) {
            Text(slot.label ?? code)
                .font(Font.custom("Inter-Bold", size: 14))
                .foregroundColor(darkText)

            ForEach(sides, id: \.self) { side in
                sideRow(slot, code: code, side: side)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(red: 0.72, green: 0.72, blue: 0.72), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func sideRow(_ slot: DocumentSlot, code: String, side: DocumentSide) -> some View {
        let partName = DocumentRules.partName(code, side)
        let file = model.picked[partName]
        let uploaded = !((side == .front ? slot.frontURL : slot.backURL) ?? "").isEmpty
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(side == .front ? "Front" : "Back (optional)")
                    .font(Font.custom("Inter", size: 12).weight(.semibold))
                    .foregroundColor(Color(red: 0.373, green: 0.369, blue: 0.369))
                Text(file?.name ?? (uploaded ? "Uploaded ✓" : "Not uploaded"))
                    .font(Font.custom("Inter", size: 12))
                    .foregroundColor(file == nil && uploaded ? Color(red: 0.106, green: 0.541, blue: 0.227) : grayText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if model.canUpload && !model.isSubmitting {
                Button(file != nil ? "Remove" : (uploaded ? "Replace" : "Choose File")) {
                    if file != nil {
                        model.removeFile(partName)
                    } else {
                        target = Target(code: code, side: side)
                        showSources = true
                    }
                }
                .font(Font.custom("Inter-Bold", size: 13))
                .foregroundColor(.red)
                .padding(8)
                .buttonStyle(.plain)
            }
        }
    }
}
