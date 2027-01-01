import Foundation

/// A calendar day as "yyyy-MM-dd" in the device's own calendar, so a day never shifts with the time zone.
enum Day {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = .current
        return c
    }

    static func key(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    static var today: String { key(Date()) }

    /// Noon of that day, so adding days or months never crosses a daylight-saving edge.
    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func title(_ key: String) -> String {
        guard let d = date(key) else { return key }
        return d.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
    }

    static func short(_ key: String) -> String {
        guard let d = date(key) else { return key }
        return d.formatted(.dateTime.month(.abbreviated).day().year())
    }

    static func adding(_ days: Int, to key: String) -> String {
        guard let d = date(key), let moved = calendar.date(byAdding: .day, value: days, to: d) else { return key }
        return self.key(moved)
    }

    /// Whole days from one day to another (positive when `to` is later).
    static func days(from: String, to: String) -> Int? {
        guard let a = date(from), let b = date(to) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }
}

struct ProductCategory: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name = ""
    var createdAt = Date()

    init(name: String) { self.name = name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

struct Product: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name = ""
    var brand = ""
    var barcode = ""
    var categoryID: UUID?
    var ingredients = ""
    /// File name inside the store's photos folder.
    var photoFile: String?
    /// Day the product was opened ("yyyy-MM-dd"), if she logged one.
    var openedOn: String?
    /// How many months it keeps after opening, if she set it.
    var monthsAfterOpening: Int?
    /// True when name, brand or ingredients came from Open Beauty Facts (its licence asks for a credit).
    var fromOpenBeautyFacts = false
    var createdAt = Date()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        brand = try c.decodeIfPresent(String.self, forKey: .brand) ?? ""
        barcode = try c.decodeIfPresent(String.self, forKey: .barcode) ?? ""
        categoryID = try c.decodeIfPresent(UUID.self, forKey: .categoryID)
        ingredients = try c.decodeIfPresent(String.self, forKey: .ingredients) ?? ""
        photoFile = try c.decodeIfPresent(String.self, forKey: .photoFile)
        openedOn = try c.decodeIfPresent(String.self, forKey: .openedOn)
        monthsAfterOpening = try c.decodeIfPresent(Int.self, forKey: .monthsAfterOpening)
        fromOpenBeautyFacts = try c.decodeIfPresent(Bool.self, forKey: .fromOpenBeautyFacts) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    var title: String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? "Unnamed product" : n
    }
}

/// What was used on one day, and how her skin reacted.
struct DayLog: Codable, Hashable, Sendable {
    var day: String
    var productIDs: [UUID] = []
    var reaction = ""

    init(day: String) { self.day = day }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        productIDs = try c.decodeIfPresent([UUID].self, forKey: .productIDs) ?? []
        reaction = try c.decodeIfPresent(String.self, forKey: .reaction) ?? ""
    }

    var isEmpty: Bool {
        productIDs.isEmpty && reaction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct AppSettings: Codable, Hashable, Sendable {
    /// Flag a product this many days before it expires. Nil until she sets it: then only expired products are flagged.
    var warnDays: Int?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        warnDays = try c.decodeIfPresent(Int.self, forKey: .warnDays)
    }
}

enum ExpiryStatus: Equatable {
    /// Not opened, or no keeping time set.
    case untracked
    case good(daysLeft: Int)
    case turning(daysLeft: Int)
    case expired(daysAgo: Int)

    var isFlagged: Bool {
        switch self {
        case .turning, .expired: return true
        default: return false
        }
    }
}

extension Product {
    /// The day it expires: the opened day plus the months it keeps.
    var expiryDay: String? {
        guard let openedOn, let months = monthsAfterOpening, months > 0,
              let opened = Day.date(openedOn),
              let end = Day.calendar.date(byAdding: .month, value: months, to: opened) else { return nil }
        return Day.key(end)
    }

    func expiryStatus(today: String = Day.today, warnDays: Int?) -> ExpiryStatus {
        guard let expiryDay, let left = Day.days(from: today, to: expiryDay) else { return .untracked }
        if left < 0 { return .expired(daysAgo: -left) }
        if let warnDays, left <= warnDays { return .turning(daysLeft: left) }
        return .good(daysLeft: left)
    }
}
