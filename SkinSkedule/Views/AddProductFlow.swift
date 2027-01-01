import SwiftUI

/// Adding a product. On the iPhone: scan the barcode first; if the database has it, its name, brand,
/// ingredients and picture are filled in. If it doesn't, scan the label and the name is read off it.
/// Either way she lands on the form to pick the category and save. On the Mac it opens on the form.
struct AddProductFlow: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    enum Step: Equatable {
        case starting
        case barcode
        case looking(String)
        case noMatch(String)
        case failed(code: String, why: String)
        case label
        case reading
        case form
    }

    @State private var step = Step.starting
    @State private var draft = ProductDraft()
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
        .macSheetSize()
        .task { await begin() }
        #if os(iOS)
        .fullScreenCover(isPresented: $showCamera) {
            PhotoCamera { data in
                showCamera = false
                if let data { readLabel(data) }
            }
            .ignoresSafeArea()
        }
        #endif
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .starting:
            ProgressView()
        case .barcode:
            barcodeStep
        case .looking(let code):
            ProgressView("Looking up \(code)")
        case .noMatch(let code):
            choices(message: "No match for barcode \(code).", retry: nil)
        case .failed(let code, let why):
            choices(message: "The lookup didn't go through: \(why)", retry: code)
        case .label:
            choices(message: "Take a picture of the label.", retry: nil)
        case .reading:
            ProgressView("Reading the label")
        case .form:
            ProductEditor(draft: $draft, title: "New product") {
                store.save(draft.product, newPhoto: draft.newPhoto, removePhoto: false)
                dismiss()
            }
        }
    }

    @ViewBuilder
    private var barcodeStep: some View {
        #if os(iOS)
        ZStack(alignment: .bottom) {
            BarcodeScanner { code in lookUp(code) }
                .ignoresSafeArea(edges: .bottom)
            VStack(spacing: 12) {
                Text("Point the camera at the barcode")
                    .font(.headline)
                Button("No barcode: scan the label") { startLabel() }
                    .buttonStyle(.borderedProminent)
                Button("Enter it by hand") { step = .form }
                    .buttonStyle(.bordered)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
        .navigationTitle("Scan barcode")
        .navigationBarTitleDisplayMode(.inline)
        #else
        EmptyView()
        #endif
    }

    /// The screen after a barcode miss, a failed lookup, or before the label picture.
    private func choices(message: String, retry code: String?) -> some View {
        VStack(spacing: 16) {
            Text(message)
                .multilineTextAlignment(.center)
            if let code {
                Button("Try the lookup again") { lookUp(code) }
                    .buttonStyle(.bordered)
            }
            #if os(iOS)
            if CameraAccess.hasCamera {
                Button("Scan the label") { startLabel() }
                    .buttonStyle(.borderedProminent)
            }
            #endif
            Button("Enter it by hand") { step = .form }
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @MainActor private func begin() async {
        guard step == .starting else { return }
        #if os(iOS)
        if await CameraAccess.request(), CameraAccess.canScanBarcodes {
            step = .barcode
        } else {
            step = .form
        }
        #else
        step = .form
        #endif
    }

    private func lookUp(_ code: String) {
        draft.product.barcode = code
        step = .looking(code)
        Task {
            switch await BarcodeLookup.find(code) {
            case .found(let result):
                draft.apply(result)
                if let url = result.imageURL, let data = await BarcodeLookup.image(at: url) {
                    draft.newPhoto = data
                }
                step = .form
            case .notFound:
                step = .noMatch(code)
            case .failed(let why):
                step = .failed(code: code, why: why)
            }
        }
    }

    /// Leaves the barcode camera first, then opens the photo camera (two cameras can't run at once).
    private func startLabel() {
        step = .label
        Task {
            try? await Task.sleep(nanoseconds: 500_000_000)
            showCamera = true
        }
    }

    private func readLabel(_ data: Data) {
        draft.newPhoto = data
        step = .reading
        Task {
            let lines = await LabelReader.lines(in: data)
            let name = LabelReader.suggestedName(from: lines)
            if draft.product.name.isEmpty { draft.product.name = name }
            step = .form
        }
    }
}
