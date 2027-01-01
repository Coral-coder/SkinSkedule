// Checks of the app's own day, expiry and barcode code, compiled together with
// SkinSkedule/Model/Models.swift and SkinSkedule/Lookup/BarcodeLookup.swift by the build check.
// The last part looks a few real barcodes up in the live database, to show what it covers.
import Foundation

var failures = 0
@MainActor func check(_ name: String, _ ok: Bool) {
    if ok { print("LOGIC ok: \(name)") } else { failures += 1; print("LOGIC FAILED: \(name)") }
}

// Days
check("day key round trip", Day.date("2027-01-01").map(Day.key) == "2027-01-01")
check("add days across a month", Day.adding(1, to: "2027-01-31") == "2027-02-01")
check("add days back across a year", Day.adding(-1, to: "2027-01-01") == "2026-12-31")
check("days between", Day.days(from: "2027-01-01", to: "2027-03-01") == 59)
check("days between, backwards", Day.days(from: "2027-03-01", to: "2027-01-01") == -59)
check("bad key", Day.date("nope") == nil)

// Expiry
var p = Product()
check("unopened is untracked", p.expiryStatus(today: "2027-01-01", warnDays: 30) == .untracked)
p.openedOn = "2026-07-15"
check("opened without a keeping time is untracked", p.expiryStatus(today: "2027-01-01", warnDays: 30) == .untracked)
p.monthsAfterOpening = 6
check("expiry day is opened + months", p.expiryDay == "2027-01-15")
check("good without a warning time", p.expiryStatus(today: "2027-01-01", warnDays: nil) == .good(daysLeft: 14))
check("turning inside the warning time", p.expiryStatus(today: "2027-01-01", warnDays: 30) == .turning(daysLeft: 14))
check("good outside the warning time", p.expiryStatus(today: "2027-01-01", warnDays: 7) == .good(daysLeft: 14))
check("expires today is not expired", p.expiryStatus(today: "2027-01-15", warnDays: nil) == .good(daysLeft: 0))
check("expired the day after", p.expiryStatus(today: "2027-01-16", warnDays: nil) == .expired(daysAgo: 1))
p.openedOn = "2027-01-31"; p.monthsAfterOpening = 1
check("month end clamps", p.expiryDay == "2027-02-28")

// Saved files
let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
var saved = Product(); saved.createdAt = Date(timeIntervalSince1970: 1_800_000_000); saved.name = "Cream"; saved.ingredients = "Aqua, Glycerin"; saved.openedOn = "2027-01-01"; saved.monthsAfterOpening = 12
if let data = try? encoder.encode(saved), let back = try? decoder.decode(Product.self, from: data) {
    check("product survives saving", back == saved)
} else {
    check("product survives saving", false)
}
let sparse = "{\"id\":\"\(UUID().uuidString)\"}".data(using: .utf8)!
check("a product file with only an id still opens", (try? decoder.decode(Product.self, from: sparse)) != nil)
var log = DayLog(day: "2027-01-01")
check("empty day is empty", log.isEmpty)
log.reaction = "  "
check("blank reaction is empty", log.isEmpty)
log.reaction = "red cheeks"
check("reaction makes a day", !log.isEmpty)

// Barcodes
check("12 digits also tried as 13", BarcodeLookup.candidates(for: "301871373164") == ["301871373164", "0301871373164"])
check("13 with a leading zero also tried as 12", BarcodeLookup.candidates(for: "0301871373164") == ["0301871373164", "301871373164"])
let hit = "{\"status\":1,\"product\":{\"product_name\":\"Cream\",\"brands\":\"Brand\",\"ingredients_text\":\"Aqua\",\"image_front_url\":\"https://example.com/a.jpg\"}}".data(using: .utf8)!
let parsed = BarcodeLookup.parse(hit)
check("a match is read", parsed?.name == "Cream" && parsed?.brand == "Brand" && parsed?.ingredients == "Aqua" && parsed?.imageURL != nil)
let miss = "{\"status\":0,\"status_verbose\":\"product not found\"}".data(using: .utf8)!
check("a miss is a miss", BarcodeLookup.parse(miss) == nil)
let hollow = "{\"status\":1,\"product\":{\"code\":\"123\"}}".data(using: .utf8)!
check("a match with no name and no brand is a miss", BarcodeLookup.parse(hollow) == nil)

print("LOGIC RESULT: \(failures == 0 ? "all passed" : "\(failures) failed")")

// Live lookups. Codes without their last digit get it worked out here (UPC check digit).
func withCheckDigit(_ eleven: String) -> String {
    let digits = eleven.compactMap { $0.wholeNumberValue }
    var sum = 0
    for (i, d) in digits.enumerated() { sum += (i % 2 == 0) ? d * 3 : d }
    return eleven + String((10 - sum % 10) % 10)
}
let probes: [(String, String)] = [
    ("database's own example", "3560070791460"),
    ("CeraVe Moisturizing Cream 16 oz (EAN)", "3606000537439"),
    ("CeraVe Moisturizing Cream jar (EAN)", "3606000537668"),
    ("CeraVe Moisturizing Cream (US UPC)", withCheckDigit("30187137316")),
    ("Maybelline Sky High waterproof mascara (US UPC)", withCheckDigit("04155459091")),
    ("Neutrogena Hydro Boost mascara (US UPC)", withCheckDigit("08680043865")),
    ("Neutrogena product (US UPC)", "070501064221")
]
var found = 0, withIngredients = 0, withPicture = 0
for (label, code) in probes {
    switch await BarcodeLookup.find(code) {
    case .found(let r):
        found += 1
        if !r.ingredients.isEmpty { withIngredients += 1 }
        if r.imageURL != nil { withPicture += 1 }
        print("PROBE found: \(label) [\(code)] -> name \"\(r.name)\", brand \"\(r.brand)\", ingredients \(r.ingredients.count) characters, picture \(r.imageURL != nil)")
    case .notFound:
        print("PROBE not found: \(label) [\(code)]")
    case .failed(let why):
        print("PROBE lookup failed: \(label) [\(code)]: \(why)")
    }
}
print("PROBE RESULT: \(found) of \(probes.count) found, \(withIngredients) with ingredients, \(withPicture) with a picture")

// On the build machine, also start the iPhone app in a simulator (Tests/smoke.sh).
if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" {
    let smoke = Process()
    smoke.executableURL = URL(fileURLWithPath: "/bin/bash")
    smoke.arguments = ["Tests/smoke.sh"]
    do {
        try smoke.run()
        smoke.waitUntilExit()
    } catch {
        print("SMOKE: could not start the launch check: \(error.localizedDescription)")
    }
}
