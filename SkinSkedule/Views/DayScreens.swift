import SwiftUI

/// One product in a list: its picture, name, brand, and an expiry flag when it's turning or expired.
struct ProductRow: View {
    @EnvironmentObject private var store: Store
    let product: Product

    var body: some View {
        HStack(spacing: 12) {
            ProductPhoto(file: product.photoFile, maxPixel: 160)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(product.title)
                if !product.brand.isEmpty {
                    Text(product.brand).font(.caption).foregroundStyle(.secondary)
                }
                let status = product.expiryStatus(warnDays: store.settings.warnDays)
                if status.isFlagged, let label = status.label {
                    Text(label).font(.caption).foregroundStyle(status.color)
                }
            }
        }
    }
}

extension ExpiryStatus {
    var label: String? {
        switch self {
        case .untracked: return nil
        case .good(let days), .turning(let days):
            if days == 0 { return "Expires today" }
            return days == 1 ? "Expires in 1 day" : "Expires in \(days) days"
        case .expired(let days):
            return days == 1 ? "Expired 1 day ago" : "Expired \(days) days ago"
        }
    }

    var color: Color {
        switch self {
        case .expired: return .red
        case .turning: return .orange
        default: return .secondary
        }
    }
}

/// Products grouped by category for a list: each category that has products, then the ones with no category.
struct ProductGroup: Identifiable {
    let id: String
    let title: String
    let products: [Product]
}

extension Store {
    func groups(matching search: String = "") -> [ProductGroup] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = sortedProducts.filter { p in
            needle.isEmpty
                || p.name.localizedCaseInsensitiveContains(needle)
                || p.brand.localizedCaseInsensitiveContains(needle)
        }
        var result: [ProductGroup] = []
        for category in sortedCategories {
            let inside = all.filter { $0.categoryID == category.id }
            if !inside.isEmpty {
                result.append(ProductGroup(id: category.id.uuidString, title: category.name, products: inside))
            }
        }
        let loose = all.filter { p in p.categoryID == nil || categories[p.categoryID!] == nil }
        if !loose.isEmpty {
            result.append(ProductGroup(id: "none", title: "No category", products: loose))
        }
        return result
    }
}

/// One day: what was used, and the reaction note.
struct DayScreen: View {
    @EnvironmentObject private var store: Store
    let day: String

    @State private var reaction = ""
    @State private var picking = false
    @FocusState private var typing: Bool

    var body: some View {
        List {
            Section("Used") {
                let used = store.used(on: day)
                if used.isEmpty {
                    Text("Nothing picked for this day.").foregroundStyle(.secondary)
                }
                ForEach(used) { product in
                    NavigationLink(value: Route.product(product.id)) {
                        ProductRow(product: product)
                    }
                    .swipeActions {
                        Button("Remove", role: .destructive) { store.toggle(product.id, on: day) }
                    }
                }
                Button {
                    picking = true
                } label: {
                    Label("Pick products", systemImage: "checklist")
                }
            }
            Section("Reaction note") {
                TextField("How your skin reacted", text: $reaction, axis: .vertical)
                    .lineLimit(2...8)
                    .focused($typing)
            }
        }
        .navigationTitle(Day.title(day))
        .onAppear { reaction = store.days[day]?.reaction ?? "" }
        .onChange(of: reaction) { _, now in store.setReaction(now, on: day) }
        .onChange(of: store.days[day]?.reaction) { _, now in
            // A note that arrived from the other device shows up here, unless she's typing in this one.
            if !typing { reaction = now ?? "" }
        }
        .sheet(isPresented: $picking) {
            ProductPicker(day: day)
        }
    }
}

/// Every product, by category, with a tick on the ones used that day. A tap ticks or unticks.
struct ProductPicker: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let day: String

    @State private var search = ""

    var body: some View {
        NavigationStack {
            List {
                if store.products.isEmpty {
                    Text("No products yet. Add them on the Products tab.").foregroundStyle(.secondary)
                }
                ForEach(store.groups(matching: search)) { group in
                    Section(group.title) {
                        ForEach(group.products) { product in
                            Button {
                                store.toggle(product.id, on: day)
                            } label: {
                                HStack {
                                    ProductRow(product: product)
                                    Spacer()
                                    Image(systemName: store.isUsed(product.id, on: day) ? "checkmark.circle.fill" : "circle")
                                        .imageScale(.large)
                                        .foregroundStyle(store.isUsed(product.id, on: day) ? Color.accentColor : Color.secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle(Day.short(day))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .macSheetSize()
    }
}
