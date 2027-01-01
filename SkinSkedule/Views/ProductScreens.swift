import SwiftUI

/// The product list, by category, with anything turning or expired on top.
struct ProductsScreen: View {
    @EnvironmentObject private var store: Store
    @State private var search = ""
    @State private var adding = false

    private var flagged: [Product] {
        store.sortedProducts.filter { $0.expiryStatus(warnDays: store.settings.warnDays).isFlagged }
    }

    var body: some View {
        List {
            if search.isEmpty, !flagged.isEmpty {
                Section("Expiring") {
                    ForEach(flagged) { product in
                        NavigationLink(value: Route.product(product.id)) { ProductRow(product: product) }
                    }
                }
            }
            ForEach(store.groups(matching: search)) { group in
                Section(group.title) {
                    ForEach(group.products) { product in
                        NavigationLink(value: Route.product(product.id)) { ProductRow(product: product) }
                    }
                }
            }
        }
        .overlay {
            if store.products.isEmpty {
                ContentUnavailableView("No products yet", systemImage: "plus.circle",
                                       description: Text("Add your first product with the + button."))
            }
        }
        .searchable(text: $search)
        .navigationTitle("Products")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label("Add product", systemImage: "plus") }
            }
            ToolbarItem(placement: .automatic) {
                NavigationLink(value: Route.categories) { Label("Categories", systemImage: "folder") }
            }
            ToolbarItem(placement: .automatic) {
                NavigationLink(value: Route.settings) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .cover(isPresented: $adding) {
            AddProductFlow()
        }
    }
}

/// One product: its details, its expiry, and when and how often it was used.
struct ProductDetailScreen: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID

    @State private var month = Months.start(of: Date())
    @State private var editing = false
    @State private var draft = ProductDraft()
    @State private var confirmingDelete = false

    var body: some View {
        if let product = store.products[id] {
            content(product)
        } else {
            Text("This product was deleted.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func content(_ product: Product) -> some View {
        let usedDays = store.usageDays(of: id)
        let usedSet = Set(usedDays)
        List {
            if product.photoFile != nil {
                Section {
                    ProductPhoto(file: product.photoFile, maxPixel: 1400)
                        .frame(maxWidth: .infinity)
                        .frame(maxHeight: 320)
                }
            }
            Section("Product") {
                LabeledContent("Name", value: product.title)
                if !product.brand.isEmpty { LabeledContent("Brand", value: product.brand) }
                LabeledContent("Category", value: store.categoryName(product.categoryID) ?? "None")
                if !product.barcode.isEmpty { LabeledContent("Barcode", value: product.barcode) }
            }
            Section("Opened") {
                if let opened = product.openedOn {
                    LabeledContent("Opened on", value: Day.short(opened))
                    if let months = product.monthsAfterOpening, months > 0 {
                        LabeledContent("Keeps for", value: months == 1 ? "1 month" : "\(months) months")
                    }
                    if let expiry = product.expiryDay {
                        LabeledContent("Expires", value: Day.short(expiry))
                        let status = product.expiryStatus(warnDays: store.settings.warnDays)
                        if let label = status.label {
                            Text(label).foregroundStyle(status.color)
                        }
                    }
                } else {
                    Text("Not opened yet.").foregroundStyle(.secondary)
                }
            }
            Section("Use") {
                LabeledContent("Times used", value: "\(usedDays.count)")
                LabeledContent("In the last 30 days", value: "\(usesInLast30(usedDays))")
                if let first = usedDays.first { LabeledContent("First used", value: Day.short(first)) }
                if let last = usedDays.last { LabeledContent("Last used", value: Day.short(last)) }
                MonthGrid(month: $month) { day, number in
                    NavigationLink(value: Route.day(day)) {
                        Text("\(number)")
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Circle().fill(usedSet.contains(day) ? Color.accentColor.opacity(0.35) : Color.clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
            }
            if !usedDays.isEmpty {
                Section("Days used") {
                    ForEach(usedDays.reversed(), id: \.self) { day in
                        NavigationLink(value: Route.day(day)) { Text(Day.title(day)) }
                    }
                }
            }
            if !product.ingredients.isEmpty {
                Section("Ingredients") {
                    Text(product.ingredients).textSelection(.enabled)
                }
            }
            if product.fromOpenBeautyFacts {
                Section { OpenBeautyFactsCredit() }
            }
            Section {
                Button("Delete product", role: .destructive) { confirmingDelete = true }
            }
        }
        .navigationTitle(product.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") {
                    draft = ProductDraft(product: product)
                    editing = true
                }
            }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                ProductEditor(draft: $draft, title: "Edit product") {
                    store.save(draft.product, newPhoto: draft.newPhoto, removePhoto: draft.removePhoto)
                    editing = false
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { editing = false }
                    }
                }
            }
            .macSheetSize()
        }
        .confirmationDialog("Delete \(product.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                store.delete(product)
                dismiss()
            }
        } message: {
            Text("Its picture and its marks on the calendar go too.")
        }
    }

    private func usesInLast30(_ days: [String]) -> Int {
        let today = Day.today
        let start = Day.adding(-29, to: today)
        return days.filter { $0 >= start && $0 <= today }.count
    }
}

/// The credit Open Beauty Facts asks for wherever its data is shown.
struct OpenBeautyFactsCredit: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Contains data from Open Beauty Facts, available under the Open Database License.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 16) {
                if let site = URL(string: "https://world.openbeautyfacts.org") {
                    Link("Open Beauty Facts", destination: site)
                }
                if let license = URL(string: "https://opendatacommons.org/licenses/odbl/1-0/") {
                    Link("License", destination: license)
                }
            }
            .font(.caption)
        }
    }
}

/// Add, rename and delete categories.
struct CategoriesScreen: View {
    @EnvironmentObject private var store: Store
    @State private var newName = ""
    @State private var addingNew = false
    @State private var renaming: ProductCategory?
    @State private var renameText = ""
    @State private var deleting: ProductCategory?

    var body: some View {
        List {
            if store.categories.isEmpty {
                Text("No categories yet.").foregroundStyle(.secondary)
            }
            ForEach(store.sortedCategories) { category in
                HStack {
                    Text(category.name)
                    Spacer()
                    Text("\(store.products.values.filter { $0.categoryID == category.id }.count)")
                        .foregroundStyle(.secondary)
                    Menu {
                        Button("Rename") {
                            renameText = category.name
                            renaming = category
                        }
                        Button("Delete", role: .destructive) { deleting = category }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .fixedSize()
                }
            }
        }
        .navigationTitle("Categories")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    newName = ""
                    addingNew = true
                } label: {
                    Label("Add category", systemImage: "plus")
                }
            }
        }
        .alert("New category", isPresented: $addingNew) {
            TextField("Name", text: $newName)
            Button("Add") { store.addCategory(named: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename category", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                if let renaming { store.rename(renaming, to: renameText) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete this category?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting { store.delete(deleting) }
                deleting = nil
            }
        } message: {
            Text("Its products stay, with no category.")
        }
    }
}

struct SettingsScreen: View {
    @EnvironmentObject private var store: Store
    @State private var warnDays: Int?

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("Flag products")
                    TextField("days", value: $warnDays, format: .number)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 80)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    Text("days before they expire")
                }
            } header: {
                Text("Expiry")
            } footer: {
                Text("Leave it empty to flag a product only once it has expired.")
            }
            Section("Sync") {
                if store.usingICloud {
                    Label("Syncing with iCloud", systemImage: "icloud")
                } else {
                    Label("iCloud is off on this device, so your products stay on this device.", systemImage: "icloud.slash")
                }
            }
            Section("About") {
                LabeledContent("Version", value: version)
                OpenBeautyFactsCredit()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        .onAppear { warnDays = store.settings.warnDays }
        .onChange(of: warnDays) { _, now in
            if let now, now < 0 { warnDays = 0; return }
            store.setWarnDays(now)
        }
        .onChange(of: store.settings.warnDays) { _, now in
            if warnDays != now { warnDays = now }
        }
    }
}
