import Foundation

/// What a barcode lookup found. Fields the database doesn't have stay empty; nothing is made up.
struct LookupResult {
    var name = ""
    var brand = ""
    var ingredients = ""
    var imageURL: URL?
}

enum LookupOutcome {
    case found(LookupResult)
    case notFound
    /// The lookup couldn't be done (no connection, or the database didn't answer).
    case failed(String)
}

/// Looks a barcode up in Open Beauty Facts, the open database of cosmetics (one call per scan, as it asks).
/// If it has no such product, the same barcode is tried across the sister Open Facts databases.
enum BarcodeLookup {
    private static let fields = "code,product_name,product_name_en,generic_name,brands,ingredients_text,ingredients_text_en,image_front_url,image_url"

    static func find(_ rawCode: String) async -> LookupOutcome {
        let code = rawCode.filter(\.isNumber)
        guard code.count >= 8 else { return .notFound }
        var lastFailure: String?
        for candidate in candidates(for: code) {
            for url in urls(for: candidate) {
                switch await fetch(url) {
                case .found(let r): return .found(r)
                case .notFound: continue
                case .failed(let why): lastFailure = why
                }
            }
        }
        if let lastFailure { return .failed(lastFailure) }
        return .notFound
    }

    /// A 12-digit UPC is also tried as the 13-digit form with a leading zero, and the other way round.
    static func candidates(for code: String) -> [String] {
        var list = [code]
        if code.count == 13, code.hasPrefix("0") { list.append(String(code.dropFirst())) }
        if code.count == 12 { list.append("0" + code) }
        return list
    }

    private static func urls(for code: String) -> [URL] {
        [
            "https://world.openbeautyfacts.org/api/v2/product/\(code).json?fields=\(fields)",
            "https://world.openfoodfacts.org/api/v2/product/\(code).json?product_type=all&fields=\(fields)"
        ].compactMap { URL(string: $0) }
    }

    private static func fetch(_ url: URL) async -> LookupOutcome {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("SkinSkedule/1.0 (iOS and macOS app)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 404 { return .notFound }
            if let result = parse(data) { return .found(result) }
            if status >= 200, status < 300 { return .notFound }
            return .failed("The product database answered with an error (\(status)).")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Reads the database's answer. Returns nil when it holds no product or nothing usable about it.
    static func parse(_ data: Data) -> LookupResult? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let product = json["product"] as? [String: Any] else { return nil }
        func text(_ keys: String...) -> String {
            for key in keys {
                if let value = product[key] as? String {
                    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            return ""
        }
        var result = LookupResult()
        result.name = text("product_name_en", "product_name", "generic_name")
        result.brand = text("brands")
        result.ingredients = text("ingredients_text_en", "ingredients_text")
        let image = text("image_front_url", "image_url")
        if !image.isEmpty { result.imageURL = URL(string: image) }
        if result.name.isEmpty && result.brand.isEmpty { return nil }
        return result
    }

    /// Downloads the database's picture of the product, if it has one.
    static func image(at url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("SkinSkedule/1.0 (iOS and macOS app)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200, !data.isEmpty else { return nil }
        return data
    }
}
