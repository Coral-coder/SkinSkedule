import SwiftUI
import UniformTypeIdentifiers

/// A product being added or edited, with a picture that isn't saved yet.
struct ProductDraft {
    var product = Product()
    var newPhoto: Data?
    var removePhoto = false

    var hasPicture: Bool {
        newPhoto != nil || (product.photoFile != nil && !removePhoto)
    }

    /// Fills the draft from a barcode match. Only what the database has is used; the rest stays as it was.
    mutating func apply(_ result: LookupResult) {
        if !result.name.isEmpty { product.name = result.name }
        if !result.brand.isEmpty { product.brand = result.brand }
        if !result.ingredients.isEmpty { product.ingredients = result.ingredients }
        product.fromOpenBeautyFacts = true
    }
}

/// The form for a product: picture, name, brand, category, barcode, opened date, keeping time, ingredients.
struct ProductEditor: View {
    @EnvironmentObject private var store: Store
    @Binding var draft: ProductDraft
    let title: String
    let onSave: () -> Void

    @State private var newCategory = ""
    @State private var addingCategory = false
    @State private var lookingUp = false
    @State private var lookupNote: String?
    @State private var showCamera = false
    @State private var choosingFile = false

    private var barcodeDigits: String { draft.product.barcode.filter(\.isNumber) }

    private var opened: Binding<Bool> {
        Binding(get: { draft.product.openedOn != nil },
                set: { draft.product.openedOn = $0 ? Day.today : nil })
    }

    private var openedDate: Binding<Date> {
        Binding(get: { draft.product.openedOn.flatMap(Day.date) ?? Date() },
                set: { draft.product.openedOn = Day.key($0) })
    }

    var body: some View {
        Form {
            Section("Picture") {
                if let data = draft.newPhoto {
                    DataPhoto(data: data)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 260)
                } else if !draft.removePhoto, draft.product.photoFile != nil {
                    ProductPhoto(file: draft.product.photoFile, maxPixel: 1200)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 260)
                }
                #if os(iOS)
                if CameraAccess.hasCamera {
                    Button {
                        Task {
                            if await CameraAccess.request() { showCamera = true }
                        }
                    } label: {
                        Label(draft.hasPicture ? "Take a new picture" : "Take a picture", systemImage: "camera")
                    }
                }
                #else
                Button {
                    choosingFile = true
                } label: {
                    Label(draft.hasPicture ? "Choose another picture" : "Choose a picture", systemImage: "photo")
                }
                #endif
                if draft.hasPicture {
                    Button("Remove picture", role: .destructive) {
                        draft.newPhoto = nil
                        draft.removePhoto = true
                    }
                }
            }
            Section("Product") {
                TextField("Name", text: $draft.product.name)
                TextField("Brand", text: $draft.product.brand)
                Picker("Category", selection: $draft.product.categoryID) {
                    Text("None").tag(UUID?.none)
                    ForEach(store.sortedCategories) { category in
                        Text(category.name).tag(UUID?.some(category.id))
                    }
                }
                Button("New category") {
                    newCategory = ""
                    addingCategory = true
                }
            }
            Section("Barcode") {
                TextField("Barcode", text: $draft.product.barcode)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Button(lookingUp ? "Looking up" : "Look up this barcode") { lookUp() }
                    .disabled(lookingUp || barcodeDigits.count < 8)
                if let lookupNote {
                    Text(lookupNote).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Opened") {
                Toggle("Opened", isOn: opened)
                if draft.product.openedOn != nil {
                    DatePicker("Opened on", selection: openedDate, displayedComponents: .date)
                    HStack {
                        Text("Keeps for")
                        TextField("months", value: $draft.product.monthsAfterOpening, format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 80)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                        Text("months after opening")
                    }
                    if let expiry = draft.product.expiryDay {
                        LabeledContent("Expires", value: Day.short(expiry))
                    }
                }
            }
            Section("Ingredients") {
                TextEditor(text: $draft.product.ingredients)
                    .frame(minHeight: 120)
            }
            if draft.product.fromOpenBeautyFacts {
                Section { OpenBeautyFactsCredit() }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { onSave() }
                    .disabled(draft.product.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .alert("New category", isPresented: $addingCategory) {
            TextField("Name", text: $newCategory)
            Button("Add") {
                if let made = store.addCategory(named: newCategory) {
                    draft.product.categoryID = made.id
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showCamera) {
            PhotoCamera { data in
                showCamera = false
                if let data {
                    draft.newPhoto = data
                    draft.removePhoto = false
                }
            }
            .ignoresSafeArea()
        }
        #else
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                draft.newPhoto = data
                draft.removePhoto = false
            }
        }
        #endif
    }

    private func lookUp() {
        let code = barcodeDigits
        lookingUp = true
        lookupNote = nil
        Task {
            let outcome = await BarcodeLookup.find(code)
            switch outcome {
            case .found(let result):
                draft.apply(result)
                if !draft.hasPicture, let url = result.imageURL, let data = await BarcodeLookup.image(at: url) {
                    draft.newPhoto = data
                    draft.removePhoto = false
                }
                lookupNote = result.ingredients.isEmpty
                    ? "Found. The database has no ingredients for this one."
                    : "Found."
            case .notFound:
                lookupNote = "No match for this barcode."
            case .failed(let why):
                lookupNote = "The lookup didn't go through: \(why)"
            }
            lookingUp = false
        }
    }
}
