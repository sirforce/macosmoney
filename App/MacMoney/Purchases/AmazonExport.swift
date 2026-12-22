import Foundation

/// Reads Amazon order exports from either:
/// - Amazon's "Request Your Data" export (the "Your Orders" folder: physical orders, digital
///   orders and refunds). Addresses, gift messages and tracking numbers are never read.
/// - The Amazon Order Extractor output (`orders.json`, or `orders.csv` / `items.csv` fallback,
///   with optional local PDF/HTML invoices in `invoices/`).
struct AmazonExport {
    struct Item: Equatable {
        var name: String
        var asin: String
        var department: String
        var quantity: Int
        var amountCents: Int
    }

    /// One shipment (Amazon charges the card per shipment), one digital order, or one
    /// order-level entry from the alternative extractor.
    struct Order: Equatable {
        var orderID: String
        var date: Date
        var shipDate: Date?
        var digital: Bool
        var cardLast4: String
        var usedGiftCard: Bool
        var items: [Item]
        /// True when read from the alternative Amazon Order Extractor (order-level, not split by shipment).
        var fromExtractor: Bool = false
        /// Local invoice file(s) found on disk (PDF preferred, HTML fallback) to attach as receipts.
        var invoiceURLs: [URL] = []

        var totalCents: Int { items.reduce(0) { $0 + $1.amountCents } }

        /// Stable identity across exports.
        var importKey: String {
            fromExtractor
                ? "amazon-extractor:\(orderID)"
                : "amazon:\(orderID)|\(shipDate.map(BankRow.iso.string(from:)) ?? "")"
        }
    }

    struct Refund: Equatable {
        var orderID: String
        var date: Date
        var cents: Int
        /// True when read from the alternative Amazon Order Extractor.
        var fromExtractor: Bool = false
    }

    var orders: [Order] = []
    var refunds: [Refund] = []

    static let orderFile = "Order History.csv"
    static let digitalFile = "Digital Content Orders.csv"
    static let refundFile = "Refund Details.csv"

    static let extractorJSONFile = "orders.json"
    static let extractorOrdersCSVFile = "orders.csv"
    static let extractorItemsCSVFile = "items.csv"

    /// Whether a dropped file or folder is (or is inside) an Amazon export (official or extractor).
    static func isExport(_ url: URL) -> Bool {
        if url.pathComponents.contains("Your Orders") || [orderFile, digitalFile, refundFile].contains(url.lastPathComponent) {
            return true
        }
        if extractorRoot(for: url) != nil {
            return true
        }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Your Orders").path) { return true }
            if [orderFile, digitalFile, refundFile].contains(where: { FileManager.default.fileExists(atPath: url.appendingPathComponent($0).path) }) { return true }
        }
        return false
    }

    /// The folder to import for a file inside an export: the extractor folder or "Your Orders".
    static func exportRoot(_ url: URL) -> URL {
        if let root = extractorRoot(for: url) { return root }
        var u = url
        while u.pathComponents.count > 1 {
            if u.lastPathComponent == "Your Orders" { return u }
            u.deleteLastPathComponent()
        }
        return url.deletingLastPathComponent()
    }

    /// Detects the format and reads Amazon orders from either an official export or an extractor export.
    static func read(_ url: URL) throws -> AmazonExport {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            let jsonURL = url.appendingPathComponent(extractorJSONFile)
            if isExtractorJSON(jsonURL) {
                return try parseExtractorJSON(Data(contentsOf: jsonURL), baseDirectory: url)
            }
            if isExtractorCSV(url.appendingPathComponent(extractorOrdersCSVFile))
                || isExtractorCSV(url.appendingPathComponent(extractorItemsCSVFile)) {
                return try readExtractorCSV(in: url)
            }
            var files: [URL] = []
            let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)
            while let f = e?.nextObject() as? URL { files.append(f) }
            return try readOfficialFiles(files)
        }
        if isExtractorJSON(url) {
            return try parseExtractorJSON(Data(contentsOf: url), baseDirectory: url.deletingLastPathComponent())
        }
        if isExtractorCSV(url) {
            return try readExtractorCSV(file: url)
        }
        return try readOfficialFiles([url])
    }

    private static func readOfficialFiles(_ files: [URL]) throws -> AmazonExport {
        var export = AmazonExport()
        for f in files {
            switch f.lastPathComponent {
            case orderFile: export.orders += parseOrders(try String(contentsOf: f, encoding: .utf8))
            case digitalFile: export.orders += parseDigital(try String(contentsOf: f, encoding: .utf8))
            case refundFile: export.refunds += parseRefunds(try String(contentsOf: f, encoding: .utf8))
            default: continue
            }
        }
        return export
    }

    // MARK: Format Detection

    private static func readPrefix(_ url: URL, limit: Int) -> String? {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }
        guard let data = try? fh.read(upToCount: limit), !data.isEmpty else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func isExtractorJSON(_ url: URL) -> Bool {
        guard url.lastPathComponent == extractorJSONFile else { return false }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return false }
        guard let prefix = readPrefix(url, limit: 8192) else { return false }
        return prefix.contains("\"orders\"") && (prefix.contains("\"orderId\"") || prefix.contains("\"extractedAt\"") || prefix.contains("\"metadata\""))
    }

    static func isExtractorCSV(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        guard name == extractorOrdersCSVFile || name == extractorItemsCSVFile else { return false }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return false }
        guard let prefix = readPrefix(url, limit: 1024) else { return false }
        let firstLine = prefix.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let header = firstLine.replacingOccurrences(of: "\u{FEFF}", with: "")
        guard header.contains("order_id") else { return false }
        if name == extractorOrdersCSVFile {
            return header.contains("items_summary") || header.contains("local_invoice_file") || header.contains("order_url")
        }
        return header.contains("asin") && (header.contains("order_date") || header.contains("local_invoice_file") || header.contains("order_url"))
    }

    private static func isExtractorDirectory(_ dir: URL) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return false }
        return isExtractorJSON(dir.appendingPathComponent(extractorJSONFile))
            || isExtractorCSV(dir.appendingPathComponent(extractorOrdersCSVFile))
            || isExtractorCSV(dir.appendingPathComponent(extractorItemsCSVFile))
    }

    /// Returns the extractor output directory if `url` is an extractor folder, one of its data
    /// files, or a companion file inside it (such as `report.html` or `invoices/*.pdf`).
    static func extractorRoot(for url: URL) -> URL? {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return isExtractorDirectory(url) ? url : nil
        }
        if isExtractorJSON(url) || isExtractorCSV(url) {
            return url.deletingLastPathComponent()
        }
        let parent = url.deletingLastPathComponent()
        if isExtractorDirectory(parent) { return parent }
        if parent.lastPathComponent == "invoices" {
            let grand = parent.deletingLastPathComponent()
            if isExtractorDirectory(grand) { return grand }
        }
        return nil
    }

    // MARK: Parsing

    private static func table(_ text: String) -> [[String: String]] {
        let rows = CSV.parse(text)
        guard let header = rows.first else { return [] }
        return rows.dropFirst().map { row in
            var d: [String: String] = [:]
            for (i, h) in header.enumerated() where i < row.count { d[h] = row[i] }
            return d
        }
    }

    /// "2024-08-06T11:44:22Z" or "2026-12-15" → that day. "Not Available" → nil.
    static func day(_ s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        let parts = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Day.date(year: parts[0], month: parts[1], day: parts[2])
    }

    /// "23.31", "'-3'", "1,299.00", "$20.65" → cents.
    static func cents(_ s: String?) -> Int {
        let t = (s ?? "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let d = Decimal(string: t) else { return 0 }
        return NSDecimalNumber(decimal: d * 100).rounding(accordingToBehavior: nil).intValue
    }

    private static func cents(_ value: Double?) -> Int {
        guard let value, value.isFinite else { return 0 }
        return Int((value * 100).rounded())
    }

    /// "Gift Certificate/Card and MasterCard - 1234" → ("1234", true).
    static func payment(_ s: String?) -> (last4: String, giftCard: Bool) {
        let s = s ?? ""
        let gift = s.contains("Gift Certificate")
        guard let dash = s.range(of: " - ", options: .backwards) else { return ("", gift) }
        let tail = s[dash.upperBound...].trimmingCharacters(in: .whitespaces)
        return (tail.count == 4 && tail.allSatisfy(\.isNumber) ? tail : "", gift)
    }

    static func parseOrders(_ text: String) -> [Order] {
        var byKey: [String: Order] = [:]
        var order: [String] = []
        for r in table(text) {
            guard let id = r["Order ID"], !id.isEmpty, r["Order Status"] != "Cancelled",
                  let date = day(r["Order Date"]) else { continue }
            let ship = day(r["Ship Date"])
            let key = "\(id)|\(ship.map(BankRow.iso.string(from:)) ?? "")"
            let item = Item(name: (r["Product Name"] ?? "").trimmingCharacters(in: .whitespaces),
                            asin: r["ASIN"] ?? "",
                            department: r["Department"] == "Not Available" ? "" : (r["Department"] ?? ""),
                            quantity: max(1, Int(r["Original Quantity"] ?? "") ?? 1),
                            amountCents: cents(r["Total Amount"]))
            if byKey[key] == nil {
                let pay = payment(r["Payment Method Type"])
                byKey[key] = Order(orderID: id, date: date, shipDate: ship, digital: false,
                                   cardLast4: pay.last4, usedGiftCard: pay.giftCard, items: [])
                order.append(key)
            }
            byKey[key]!.items.append(item)
        }
        return order.compactMap { byKey[$0] }
    }

    /// Digital orders have a row per price component (price, tax). Free ones are skipped.
    static func parseDigital(_ text: String) -> [Order] {
        var byID: [String: Order] = [:]
        var ids: [String] = []
        for r in table(text) {
            guard let id = r["Order ID"], !id.isEmpty, let date = day(r["Order Date"]) else { continue }
            let amount = cents(r["Transaction Amount"])
            let name = (r["Product Name"] ?? "").trimmingCharacters(in: .whitespaces)
            let asin = r["ASIN"] ?? ""
            if byID[id] == nil {
                let pay = payment(r["Payment Information"])
                byID[id] = Order(orderID: id, date: date, shipDate: nil, digital: true,
                                 cardLast4: pay.last4, usedGiftCard: pay.giftCard, items: [])
                ids.append(id)
            }
            if let i = byID[id]!.items.firstIndex(where: { $0.asin == asin && $0.name == name }) {
                byID[id]!.items[i].amountCents += amount
            } else {
                byID[id]!.items.append(Item(name: name, asin: asin, department: "Digital", quantity: 1, amountCents: amount))
            }
        }
        return ids.compactMap { byID[$0] }.filter { $0.totalCents != 0 }
    }

    /// Refund Details repeats rows; identical ones are counted once.
    static func parseRefunds(_ text: String) -> [Refund] {
        var seen = Set<String>()
        var out: [Refund] = []
        for r in table(text) {
            guard let id = r["Order ID"], !id.isEmpty, let date = day(r["Refund Date"] ?? r["Creation Date"]) else { continue }
            let c = cents(r["Refund Amount"])
            guard c != 0, seen.insert("\(id)|\(r["Refund Date"] ?? "")|\(c)").inserted else { continue }
            out.append(Refund(orderID: id, date: date, cents: c))
        }
        return out
    }

    // MARK: Amazon Order Extractor Parsing

    private struct ExtractorFile: Decodable {
        var orders: [ExtractorOrder]
    }

    private struct ExtractorOrder: Decodable {
        var orderId: String?
        var date: String?
        var total: String?
        var totalNumeric: Double?
        var gift: String?
        var giftNumeric: Double?
        var refund: String?
        var refundNumeric: Double?
        var payments: [String]?
        var shipments: [ExtractorShipment]?
        var items: [ExtractorItem]?
        var localInvoiceFile: String?
        var localInvoiceHtmlFile: String?
    }

    private struct ExtractorShipment: Decodable {
        var status: String?
    }

    private struct ExtractorItem: Decodable {
        var description: String?
        var quantity: Int?
        var unitPrice: String?
        var unitPriceNumeric: Double?
        var totalPrice: String?
        var totalPriceNumeric: Double?
        var asin: String?
        var shipmentStatus: String?
    }

    private static let last4Regex = try! NSRegularExpression(
        pattern: #"(?:••••|\*{4}|ending in| - )\s*(\d{4})(?!\d)"#,
        options: [.caseInsensitive]
    )
    private static let isoDateRegex = try! NSRegularExpression(pattern: #"\b(\d{4}-\d{2}-\d{2})\b"#)

    /// Parses payment strings from the extractor, e.g.
    /// `"BofA Mastercard Credit •••• 1234: 2026-11-03: $217.68"` or `"Amazon gift card balance: 2026-10-19: $18.01"`.
    static func extractorPayment(_ payments: [String], giftCents: Int = 0) -> (last4: String, giftCard: Bool, chargeDate: Date?) {
        var gift = giftCents > 0
        var last4 = ""
        var chargeDates: [Date] = []
        for raw in payments {
            let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { continue }
            let lower = s.lowercased()
            if lower.contains("gift card") || lower.contains("gift certificate") {
                gift = true
                continue
            }
            let range = NSRange(s.startIndex..., in: s)
            if last4.isEmpty,
               let m = last4Regex.firstMatch(in: s, range: range),
               let r = Range(m.range(at: 1), in: s) {
                last4 = String(s[r])
            }
            if let m = isoDateRegex.firstMatch(in: s, range: range),
               let r = Range(m.range(at: 1), in: s),
               let d = day(String(s[r])) {
                chargeDates.append(d)
            }
        }
        return (last4, gift, chargeDates.max())
    }

    /// Proportionally allocates `totalCents` across items so `sum(allocated) == totalCents`
    /// using the exact integer largest-remainder (Hamilton) method.
    static func allocateAmounts(rawCents: [Int], totalCents: Int) -> [Int] {
        guard !rawCents.isEmpty else { return [] }
        if rawCents.count == 1 { return [totalCents] }
        let weights = rawCents.map { max(0, $0) }
        let rawSum = weights.reduce(0, +)
        if rawSum == totalCents { return weights }
        if rawSum == 0 {
            let base = totalCents / weights.count
            let rem = totalCents % weights.count
            return (0..<weights.count).map { base + ($0 < rem ? 1 : 0) }
        }
        let total = Int64(totalCents)
        let sum = Int64(rawSum)
        var allocated = weights.map { Int((total * Int64($0)) / sum) }
        let shortfall = totalCents - allocated.reduce(0, +)
        if shortfall > 0 {
            let ranked = weights.enumerated()
                .map { (idx: $0.offset, rem: (total * Int64($0.element)) % sum, weight: $0.element) }
                .sorted { a, b in
                    if a.rem != b.rem { return a.rem > b.rem }
                    if a.weight != b.weight { return a.weight > b.weight }
                    return a.idx < b.idx
                }
            for entry in ranked.prefix(shortfall) {
                allocated[entry.idx] += 1
            }
        }
        return allocated
    }

    private static func isCancelledStatus(_ status: String?) -> Bool {
        let s = (status ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return s.hasPrefix("cancelled") || s.hasPrefix("canceled")
    }

    private static func isValidExtractorOrderID(_ id: String?) -> String? {
        guard let id = id?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty,
              !id.uppercased().hasPrefix("TOTAL") else { return nil }
        return id
    }

    private static func resolveInvoiceURLs(pdfPath: String?, htmlPath: String?, orderID: String, baseDirectory: URL?) -> [URL] {
        func existing(_ raw: String?) -> URL? {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
            let url: URL
            if raw.hasPrefix("/") {
                url = URL(fileURLWithPath: raw).standardizedFileURL
            } else if let baseDirectory {
                url = baseDirectory.appendingPathComponent(raw).standardizedFileURL
            } else {
                return nil
            }
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue ? url : nil
        }
        if let pdf = existing(pdfPath) { return [pdf] }
        if let html = existing(htmlPath) { return [html] }
        if let baseDirectory {
            if let pdf = existing("invoices/\(orderID).pdf") { return [pdf] }
            if let html = existing("invoices/\(orderID).html") { return [html] }
        }
        return []
    }

    /// Parses an Amazon Order Extractor `orders.json` file.
    static func parseExtractorJSON(_ data: Data, baseDirectory: URL? = nil) throws -> AmazonExport {
        let decoder = JSONDecoder()
        let rawOrders: [ExtractorOrder]
        if let file = try? decoder.decode(ExtractorFile.self, from: data) {
            rawOrders = file.orders
        } else {
            rawOrders = try decoder.decode([ExtractorOrder].self, from: data)
        }

        var export = AmazonExport()
        for o in rawOrders {
            guard let id = isValidExtractorOrderID(o.orderId),
                  let date = day(o.date) else { continue }
            let shipments = o.shipments ?? []
            if !shipments.isEmpty && shipments.allSatisfy({ isCancelledStatus($0.status) }) { continue }
            let totalCents = o.totalNumeric.map(cents) ?? cents(o.total)
            guard totalCents > 0 else { continue }

            let digital = id.hasPrefix("D")
            let giftCents = o.giftNumeric.map(cents) ?? cents(o.gift)
            let pay = extractorPayment(o.payments ?? [], giftCents: giftCents)

            let rawItems = o.items ?? []
            let items: [Item]
            if rawItems.isEmpty {
                items = [Item(name: "Amazon Order \(id)", asin: "", department: digital ? "Digital" : "", quantity: 1, amountCents: totalCents)]
            } else {
                let rawPrices = rawItems.map { item -> Int in
                    let qty = max(1, item.quantity ?? 1)
                    let line = item.totalPriceNumeric.map(cents) ?? cents(item.totalPrice)
                    if line > 0 { return line }
                    let unit = item.unitPriceNumeric.map(cents) ?? cents(item.unitPrice)
                    return unit * qty
                }
                let allocated = allocateAmounts(rawCents: rawPrices, totalCents: totalCents)
                items = zip(rawItems, allocated).map { item, amount in
                    Item(
                        name: (item.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        asin: (item.asin ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        department: digital ? "Digital" : "",
                        quantity: max(1, item.quantity ?? 1),
                        amountCents: amount
                    )
                }
            }

            let invoices = resolveInvoiceURLs(
                pdfPath: o.localInvoiceFile,
                htmlPath: o.localInvoiceHtmlFile,
                orderID: id,
                baseDirectory: baseDirectory
            )
            export.orders.append(Order(
                orderID: id,
                date: date,
                shipDate: pay.chargeDate,
                digital: digital,
                cardLast4: pay.last4,
                usedGiftCard: pay.giftCard,
                items: items,
                fromExtractor: true,
                invoiceURLs: invoices
            ))

            let refundCents = o.refundNumeric.map(cents) ?? cents(o.refund)
            if refundCents > 0 {
                export.refunds.append(Refund(orderID: id, date: date, cents: refundCents, fromExtractor: true))
            }
        }
        return export
    }

    private static func readExtractorCSV(in dir: URL) throws -> AmazonExport {
        let ordersURL = dir.appendingPathComponent(extractorOrdersCSVFile)
        let itemsURL = dir.appendingPathComponent(extractorItemsCSVFile)
        let ordersText = isExtractorCSV(ordersURL) ? try String(contentsOf: ordersURL, encoding: .utf8) : nil
        let itemsText = isExtractorCSV(itemsURL) ? try String(contentsOf: itemsURL, encoding: .utf8) : nil
        return parseExtractorCSV(ordersText: ordersText, itemsText: itemsText, baseDirectory: dir)
    }

    private static func readExtractorCSV(file url: URL) throws -> AmazonExport {
        let dir = url.deletingLastPathComponent()
        if url.lastPathComponent == extractorOrdersCSVFile {
            let ordersText = try String(contentsOf: url, encoding: .utf8)
            let siblingItems = dir.appendingPathComponent(extractorItemsCSVFile)
            let itemsText = isExtractorCSV(siblingItems) ? try? String(contentsOf: siblingItems, encoding: .utf8) : nil
            return parseExtractorCSV(ordersText: ordersText, itemsText: itemsText, baseDirectory: dir)
        } else {
            let itemsText = try String(contentsOf: url, encoding: .utf8)
            let siblingOrders = dir.appendingPathComponent(extractorOrdersCSVFile)
            let ordersText = isExtractorCSV(siblingOrders) ? try? String(contentsOf: siblingOrders, encoding: .utf8) : nil
            return parseExtractorCSV(ordersText: ordersText, itemsText: itemsText, baseDirectory: dir)
        }
    }

    /// Parses Amazon Order Extractor `orders.csv` and/or `items.csv` as a fallback when `orders.json` isn't present.
    static func parseExtractorCSV(ordersText: String?, itemsText: String?, baseDirectory: URL? = nil) -> AmazonExport {
        var itemsByOrder: [String: [[String: String]]] = [:]
        var itemOrderSequence: [String] = []
        if let itemsText {
            for r in table(itemsText) {
                guard let id = isValidExtractorOrderID(r["order_id"]) else { continue }
                if itemsByOrder[id] == nil { itemOrderSequence.append(id) }
                itemsByOrder[id, default: []].append(r)
            }
        }

        var export = AmazonExport()
        if let ordersText {
            for r in table(ordersText) {
                guard let id = isValidExtractorOrderID(r["order_id"]),
                      let date = day(r["date"]) else { continue }
                let totalCents = cents(r["total"])
                guard totalCents > 0 else { continue }
                let itemRows = itemsByOrder[id] ?? []
                if !itemRows.isEmpty && itemRows.allSatisfy({ isCancelledStatus($0["shipment_status"]) }) { continue }

                let digital = id.hasPrefix("D")
                let giftCents = cents(r["gift_card"])
                let paymentParts = (r["payments"] ?? "").components(separatedBy: " ; ")
                let pay = extractorPayment(paymentParts, giftCents: giftCents)

                let items: [Item]
                if itemRows.isEmpty {
                    let summary = (r["items_summary"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let count = max(1, Int(r["item_count"] ?? "") ?? 1)
                    items = [Item(name: summary.isEmpty ? "Amazon Order \(id)" : summary,
                                  asin: "", department: digital ? "Digital" : "", quantity: count, amountCents: totalCents)]
                } else {
                    items = buildExtractorCSVItems(from: itemRows, totalCents: totalCents, digital: digital)
                }

                let invoices = resolveInvoiceURLs(
                    pdfPath: r["local_invoice_file"],
                    htmlPath: nil,
                    orderID: id,
                    baseDirectory: baseDirectory
                )
                export.orders.append(Order(
                    orderID: id,
                    date: date,
                    shipDate: pay.chargeDate,
                    digital: digital,
                    cardLast4: pay.last4,
                    usedGiftCard: pay.giftCard,
                    items: items,
                    fromExtractor: true,
                    invoiceURLs: invoices
                ))

                let refundCents = cents(r["refund"])
                if refundCents > 0 {
                    export.refunds.append(Refund(orderID: id, date: date, cents: refundCents, fromExtractor: true))
                }
            }
        } else {
            for id in itemOrderSequence {
                let itemRows = itemsByOrder[id] ?? []
                guard let first = itemRows.first, let date = day(first["order_date"]) else { continue }
                if itemRows.allSatisfy({ isCancelledStatus($0["shipment_status"]) }) { continue }
                let orderTotal = itemRows.lazy.map { cents($0["order_total"]) }.first(where: { $0 > 0 })
                    ?? itemRows.reduce(0) { $0 + cents($1["total_price"]) }
                guard orderTotal > 0 else { continue }
                let digital = id.hasPrefix("D")
                let items = buildExtractorCSVItems(from: itemRows, totalCents: orderTotal, digital: digital)
                let invoices = resolveInvoiceURLs(
                    pdfPath: first["local_invoice_file"],
                    htmlPath: nil,
                    orderID: id,
                    baseDirectory: baseDirectory
                )
                export.orders.append(Order(
                    orderID: id,
                    date: date,
                    shipDate: nil,
                    digital: digital,
                    cardLast4: "",
                    usedGiftCard: false,
                    items: items,
                    fromExtractor: true,
                    invoiceURLs: invoices
                ))
            }
        }
        return export
    }

    private static func buildExtractorCSVItems(from rows: [[String: String]], totalCents: Int, digital: Bool) -> [Item] {
        let rawPrices = rows.map { row -> Int in
            let qty = max(1, Int(row["quantity"] ?? "") ?? 1)
            let line = cents(row["total_price"])
            return line > 0 ? line : cents(row["unit_price"]) * qty
        }
        let allocated = allocateAmounts(rawCents: rawPrices, totalCents: totalCents)
        return zip(rows, allocated).map { row, amount in
            Item(
                name: (row["description"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                asin: (row["asin"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                department: digital ? "Digital" : "",
                quantity: max(1, Int(row["quantity"] ?? "") ?? 1),
                amountCents: amount
            )
        }
    }
}
