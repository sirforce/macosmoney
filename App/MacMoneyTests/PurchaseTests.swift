import XCTest
import SwiftData
@testable import MacMoney

@MainActor
final class PurchaseTests: XCTestCase {
    private var ctx: ModelContext!

    override func setUpWithError() throws {
        let container = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        ctx = ModelContext(container)
    }

    // Fake orders: one with two items in one shipment, one split into two shipments, a gift-card
    // order and a cancelled one.
    private let orders = """
    ASIN,"Billing Address","Carrier Name & Tracking Number",Currency,Department,"Gift Message","Gift Recipient Contact","Gift Sender Name","Item Serial Number","Order Date","Order ID","Order Status","Original Quantity","Payment Method Type","Product Condition","Product Name","Purchase Order Number","Ship Date","Shipment Item Subtotal","Shipment Item Subtotal Tax","Shipment Status","Shipping Address","Shipping Charge","Shipping Option","Total Amount","Total Discounts","Unit Price","Unit Price Tax",Website
    B000000001,"x","x",USD,"Musical Instruments","","","","","2026-10-01T10:00:00Z","111-0000001-0000001","Closed","1","MasterCard - 1234","New","Guitar Strings, Light Gauge, 3 Pack","Not Available","2026-10-02T08:00:00Z","20","1.2","Shipped","x","0","std","21.20","0","20","1.2",Amazon.com
    B000000002,"x","x",USD,"Office Products","","","","","2026-10-01T10:00:00Z","111-0000001-0000001","Closed","2","MasterCard - 1234","New","Printer Paper (Pack of 2)","Not Available","2026-10-02T08:00:00Z","10","0.6","Shipped","x","0","std","10.60","0","5","0.3",Amazon.com
    B000000003,"x","x",USD,"Kitchen","","","","","2026-10-05T10:00:00Z","111-0000002-0000002","Closed","1","Visa - 9876","New","Coffee Mug","Not Available","2026-10-06T08:00:00Z","8","0.48","Shipped","x","0","std","8.48","0","8","0.48",Amazon.com
    B000000004,"x","x",USD,"Electronics","","","","","2026-10-05T10:00:00Z","111-0000002-0000002","Closed","1","Visa - 9876","New","USB-C Cable","Not Available","2026-10-09T08:00:00Z","12","0.72","Shipped","x","0","std","'12.72'","'-0'","12","0.72",Amazon.com
    B000000005,"x","x",USD,"Books","","","","","2026-10-07T10:00:00Z","111-0000003-0000003","Closed","1","Gift Certificate/Card and Visa - 9876","New","A Book","Not Available","2026-10-08T08:00:00Z","15","0","Shipped","x","0","std","15","0","15","0",Amazon.com
    B000000006,"x","x",USD,"Toys","","","","","2026-10-07T10:00:00Z","111-0000004-0000004","Cancelled","1","Visa - 9876","New","Cancelled Thing","Not Available","Not Available","15","0","Not Available","x","0","std","15","0","15","0",Amazon.com
    """

    private let digital = """
    ASIN,"Component Type","Order Date","Order ID","Product Name","Transaction Amount",Marketplace,"Payment Information"
    D1,"Price Amount","2026-10-03T12:00:00Z","D01-0000001-0000001","Sample App","1.99",www.amazon.com,""
    D1,"Tax","2026-10-03T12:00:00Z","D01-0000001-0000001","Sample App","0.12",www.amazon.com,""
    D2,"Price Amount","2026-10-04T12:00:00Z","D01-0000002-0000002","Free Thing","0.0",www.amazon.com,""
    """

    private let refunds = """
    "Creation Date",Currency,"Direct Debit Refund Amount","Disbursement Type","Order ID","Payment Status",Quantity,"Refund Amount","Refund Date","Reversal Amount State","Reversal Reason","Reversal Status",Website
    "2026-10-20T00:00:00Z",USD,"","Refund","111-0000002-0000002","","1","8.48","2026-10-20T01:00:00.000Z","","","",Amazon.com
    "2026-10-20T00:00:00Z",USD,"","Refund","111-0000002-0000002","","1","8.48","2026-10-20T01:00:00.000Z","","","",Amazon.com
    """

    private func export() -> AmazonExport {
        var e = AmazonExport()
        e.orders = AmazonExport.parseOrders(orders) + AmazonExport.parseDigital(digital)
        e.refunds = AmazonExport.parseRefunds(refunds)
        return e
    }

    private func purchases() throws -> [Purchase] {
        try ctx.fetch(FetchDescriptor<Purchase>()).sorted { ($0.chargeDate, $0.orderNumber) < ($1.chargeDate, $1.orderNumber) }
    }

    private func charge(_ account: Account, _ day: Int, _ cents: Int, payee: String = "Amazon") -> Entry {
        let e = Entry(account: account, date: Day.date(year: 2026, month: 10, day: day), amountCents: -cents)
        ctx.insert(e)
        let p = Payee(name: payee)
        ctx.insert(p)
        e.payee = p
        return e
    }

    func testParsesShipmentsDigitalAndRefunds() {
        let e = export()
        XCTAssertEqual(e.orders.count, 5, "4 shipments (cancelled skipped) + 1 paid digital order")
        let first = e.orders[0]
        XCTAssertEqual(first.items.count, 2)
        XCTAssertEqual(first.totalCents, 3180)
        XCTAssertEqual(first.cardLast4, "1234")
        XCTAssertEqual(first.shipDate, Day.date(year: 2026, month: 10, day: 2))
        XCTAssertEqual(first.items[1].quantity, 2)
        XCTAssertEqual(e.orders[2].totalCents, 1272, "quoted amounts are read")
        XCTAssertTrue(e.orders[3].usedGiftCard)
        XCTAssertEqual(e.orders[4].totalCents, 211, "price + tax")
        XCTAssertTrue(e.orders[4].digital)
        XCTAssertEqual(e.refunds.count, 1, "repeated refund rows count once")
    }

    func testImportLinksChargesAndReimportKeepsTags() throws {
        let card = Account(name: "Card A", kind: .creditCard)
        card.importHints = "last4:1234"
        let other = Account(name: "Card B", kind: .creditCard)
        ctx.insert(card); ctx.insert(other)
        let decoy = charge(other, 3, 3180)                 // same amount, wrong card
        let right = charge(card, 4, 3180)                  // the card Amazon names, 2 days after shipping
        _ = charge(card, 7, 848)                           // mug shipment
        _ = charge(card, 30, 1272)                         // too late for the cable shipment
        _ = charge(card, 3, 1500, payee: "Hardware Store") // not Amazon

        let r = try PurchaseImporter(context: ctx).importAmazon(export())
        XCTAssertEqual(r.added, 5)
        XCTAssertEqual(r.itemsAdded, 6)
        XCTAssertEqual(r.refunds, 1)
        XCTAssertEqual(r.linked, 2)

        let ps = try purchases()
        let strings = ps.first { $0.orderNumber == "111-0000001-0000001" }!
        XCTAssertEqual(strings.entryUUID, right.uuid, "prefers the card Amazon says was used")
        XCTAssertNotEqual(strings.entryUUID, decoy.uuid)
        XCTAssertNil(ps.first { $0.usedGiftCard }!.entryUUID, "gift-card orders aren't auto-linked")
        let mug = ps.first { $0.orderNumber == "111-0000002-0000002" && $0.shipDate == Day.date(year: 2026, month: 10, day: 6) }!
        XCTAssertEqual(mug.refundCents, 848)

        // Tag, then import the same export again.
        let item = strings.sortedItems[0]
        let b = Business(name: "Studio")
        ctx.insert(b)
        item.businessUUID = b.uuid
        item.purpose = "Client sessions"
        strings.notes = "kept"
        let again = try PurchaseImporter(context: ctx).importAmazon(export())
        XCTAssertEqual(again.added, 0)
        XCTAssertEqual(again.itemsAdded, 0)
        XCTAssertEqual(again.refunds, 0)
        XCTAssertEqual(again.unchanged, 5)
        XCTAssertEqual(try purchases().count, 5)
        XCTAssertEqual(item.businessUUID, b.uuid)
        XCTAssertEqual(item.purpose, "Client sessions")
        XCTAssertEqual(strings.notes, "kept")
        XCTAssertEqual(strings.entryUUID, right.uuid)
        XCTAssertEqual(strings.businessCents, 2120)
        XCTAssertEqual(strings.review, .needsReview, "one item still untagged")
    }

    func testReviewStatusAndSuggestedLines() {
        let p = Purchase(vendor: "Amazon", date: Day.date(year: 2026, month: 3, day: 1))
        ctx.insert(p)
        let a = PurchaseItem(name: "Camera Body", amountCents: 300_000)
        let b = PurchaseItem(name: "Notebook", amountCents: 500)
        b.department = "Office Products"
        for i in [a, b] { ctx.insert(i); i.purchase = p }
        let from = AppSettings.defaultReviewFrom
        XCTAssertTrue(PurchaseSettings.needsReview(p, from: from))
        XCTAssertEqual(PurchaseRules.suggestedLine(for: a), .capitalPurchase)
        XCTAssertEqual(PurchaseRules.suggestedLine(for: b), .office)
        a.businessUUID = UUID(); b.isPersonal = true
        XCTAssertEqual(p.review, .mixed)
        XCTAssertFalse(PurchaseSettings.needsReview(p, from: from))
        XCTAssertFalse(PurchaseSettings.itemNeedsReview(a, in: p, from: from))
        XCTAssertFalse(PurchaseSettings.itemNeedsReview(b, in: p, from: from))
        // When only one item in a multi-item order is marked personal, only the remaining untagged item needs review.
        a.assignment = .untagged
        XCTAssertTrue(PurchaseSettings.needsReview(p, from: from))
        XCTAssertTrue(PurchaseSettings.itemNeedsReview(a, in: p, from: from))
        XCTAssertFalse(PurchaseSettings.itemNeedsReview(b, in: p, from: from), "personal item must leave Needs review even if sibling is still unreviewed")
        a.businessUUID = UUID()
        a.businessPercent = 50
        XCTAssertEqual(p.businessCents, 150_000)

        let old = Purchase(vendor: "Amazon", date: Day.date(year: 2020, month: 1, day: 1))
        ctx.insert(old)
        let i = PurchaseItem(name: "Old Thing", amountCents: 100)
        ctx.insert(i); i.purchase = old
        XCTAssertFalse(PurchaseSettings.needsReview(old, from: from), "history before the review date isn't queued")
    }

    func testHiddenItemsDontNeedReview() {
        let p = Purchase(vendor: "Amazon", date: Day.date(year: 2026, month: 5, day: 1))
        let a = PurchaseItem(name: "Gift for a friend", amountCents: 2000)
        let b = PurchaseItem(name: "Batteries", amountCents: 900)
        ctx.insert(p)
        for i in [a, b] { ctx.insert(i); i.purchase = p }
        let from = AppSettings.defaultReviewFrom
        XCTAssertTrue(PurchaseSettings.needsReview(p, from: from))
        a.isHidden = true
        XCTAssertTrue(PurchaseSettings.needsReview(p, from: from), "the other item still needs a decision")
        b.isPersonal = true
        XCTAssertEqual(p.review, .personal, "hidden items are left out")
        XCTAssertFalse(PurchaseSettings.needsReview(p, from: from))
        b.isPersonal = false
        b.isHidden = true
        XCTAssertEqual(p.review, .hidden)
        XCTAssertFalse(PurchaseSettings.needsReview(p, from: from), "all hidden: nothing to review")
    }

    func testWebLinks() {
        let amazon = Purchase(vendor: "Amazon", date: Day.today)
        amazon.source = "amazon"
        amazon.orderNumber = "111-0000001-0000001"
        ctx.insert(amazon)
        XCTAssertEqual(amazon.webURL?.absoluteString, "https://www.amazon.com/gp/your-account/order-details?orderID=111-0000001-0000001")
        XCTAssertEqual(amazon.webLabel, "View Order on Amazon")
        let item = PurchaseItem(name: "Strings", amountCents: 100)
        item.asin = "B000000001"
        ctx.insert(item); item.purchase = amazon
        XCTAssertEqual(item.productURL?.absoluteString, "https://www.amazon.com/dp/B000000001")

        let digital = Purchase(vendor: "Amazon", date: Day.today)
        digital.source = "amazonDigital"
        digital.orderNumber = "D01-0000001-0000001"
        XCTAssertTrue(digital.webURL!.absoluteString.contains("digital/your-account/order-summary.html?orderID=D01-0000001-0000001"))

        let store = Purchase(vendor: "Music Store", date: Day.today)
        XCTAssertNil(store.webURL, "no link, no page")
        store.link = "example.com/orders/42"
        XCTAssertEqual(store.webURL?.absoluteString, "https://example.com/orders/42", "https:// added when missing")
        XCTAssertEqual(store.webLabel, "Open Order Page")
    }

    func testReceiptFilesFollowRenamesAndAreRemovedWithTheItem() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Receipts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let receipt = dir.appendingPathComponent("receipt.pdf")
        try Data("receipt".utf8).write(to: receipt)

        let p = Purchase(vendor: "Music Store", date: Day.today)
        let item = PurchaseItem(name: "Cable", amountCents: 1999)
        ctx.insert(p); ctx.insert(item); item.purchase = p
        ReceiptFiles.attach([receipt, receipt], to: [item], context: ctx)
        ReceiptFiles.attach([receipt], to: [item], context: ctx)
        XCTAssertEqual(item.files?.count, 1, "the same file is attached once")
        let file = try XCTUnwrap(item.files?.first)
        XCTAssertEqual(file.name, "receipt.pdf")
        XCTAssertNotNil(file.bookmark)

        let renamed = dir.appendingPathComponent("2026 cable receipt.pdf")
        try FileManager.default.moveItem(at: receipt, to: renamed)
        XCTAssertEqual(file.locate()?.lastPathComponent, renamed.lastPathComponent, "found after a rename")
        XCTAssertEqual(file.name, renamed.lastPathComponent, "saved path updated")

        try FileManager.default.removeItem(at: renamed)
        XCTAssertNil(file.locate(), "deleted files are reported missing")

        ctx.delete(item)
        try ctx.save()
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<PurchaseFile>()), 0)
    }

    func testParsesExtractorJSONProportionalAllocationAndPayments() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ExtractorJSON-\(UUID().uuidString)")
        let invDir = dir.appendingPathComponent("invoices")
        try FileManager.default.createDirectory(at: invDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let pdf1 = invDir.appendingPathComponent("111-0000010-0000010.pdf")
        let html1 = invDir.appendingPathComponent("111-0000010-0000010.html")
        let html2 = invDir.appendingPathComponent("111-0000011-0000011.html")
        try Data("pdf".utf8).write(to: pdf1)
        try Data("html".utf8).write(to: html1)
        try Data("html".utf8).write(to: html2)

        let json = """
        {
          "metadata": { "extractedAt": "2026-12-22T17:00:00Z", "totalOrders": 6 },
          "orders": [
            {
              "orderId": "111-0000010-0000010",
              "date": "2026-12-10",
              "totalNumeric": 31.80,
              "taxNumeric": 1.80,
              "giftNumeric": 0,
              "refundNumeric": 0,
              "payments": ["BofA Mastercard Credit •••• 1234: 2026-12-11: $31.80"],
              "shipments": [{ "status": "Delivered December 12" }],
              "items": [
                { "description": "Guitar Strings", "quantity": 1, "unitPriceNumeric": 20.00, "totalPriceNumeric": 20.00, "asin": "B000000010" },
                { "description": "Printer Paper", "quantity": 2, "unitPriceNumeric": 5.00, "totalPriceNumeric": 10.00, "asin": "B000000011" }
              ],
              "localInvoiceFile": "invoices/111-0000010-0000010.pdf",
              "localInvoiceHtmlFile": "invoices/111-0000010-0000010.html"
            },
            {
              "orderId": "111-0000011-0000011",
              "date": "2026-12-12",
              "totalNumeric": 25.00,
              "giftNumeric": 10.00,
              "refundNumeric": 12.50,
              "payments": ["Amazon Gift Card", "Mastercardending in 9876: 2026-12-13: $15.00"],
              "shipments": [{ "status": "Delivered December 14" }],
              "items": [
                { "description": "Cable", "quantity": 1, "unitPriceNumeric": 20.00, "totalPriceNumeric": 20.00, "asin": "B000000012" },
                { "description": "Adapter", "quantity": 1, "unitPriceNumeric": 10.00, "totalPriceNumeric": 10.00, "asin": "B000000013" }
              ],
              "localInvoiceFile": "invoices/missing.pdf",
              "localInvoiceHtmlFile": "invoices/111-0000011-0000011.html"
            },
            {
              "orderId": "D01-0000012-0000012",
              "date": "2026-12-13",
              "totalNumeric": 4.99,
              "payments": ["Prime Visa •••• 4321: 2026-12-13: $4.99"],
              "shipments": [{ "status": "" }],
              "items": [
                { "description": "Digital Album", "quantity": 1, "unitPriceNumeric": 4.99, "totalPriceNumeric": 4.99, "asin": "D000000012" }
              ]
            },
            {
              "orderId": "D01-0000013-0000013",
              "date": "2026-12-14",
              "totalNumeric": 0,
              "payments": [],
              "shipments": [{ "status": "" }],
              "items": [
                { "description": "Free Ebook", "quantity": 1, "unitPriceNumeric": 0, "totalPriceNumeric": 0, "asin": "D000000013" }
              ]
            },
            {
              "orderId": "111-0000014-0000014",
              "date": "2026-12-14",
              "totalNumeric": 19.99,
              "payments": [],
              "shipments": [{ "status": "Cancelled Your order was cancelled." }],
              "items": [
                { "description": "Cancelled Item", "quantity": 1, "unitPriceNumeric": 19.99, "totalPriceNumeric": 19.99, "asin": "B000000014" }
              ]
            },
            {
              "orderId": "111-0000015-0000015",
              "date": "2026-12-15",
              "totalNumeric": 0,
              "payments": [],
              "shipments": [{ "status": "Delivered December 16" }],
              "items": [
                { "description": "Zero Replacement", "quantity": 1, "unitPriceNumeric": 0, "totalPriceNumeric": 0, "asin": "B000000015" }
              ]
            }
          ]
        }
        """
        let jsonURL = dir.appendingPathComponent("orders.json")
        try Data(json.utf8).write(to: jsonURL)

        let e = try AmazonExport.read(dir)
        XCTAssertEqual(e.orders.count, 3, "skips $0 digital, cancelled, and $0 replacement orders")

        let o1 = e.orders[0]
        XCTAssertTrue(o1.fromExtractor)
        XCTAssertEqual(o1.importKey, "amazon-extractor:111-0000010-0000010")
        XCTAssertEqual(o1.cardLast4, "1234")
        XCTAssertFalse(o1.usedGiftCard)
        XCTAssertEqual(o1.shipDate, Day.date(year: 2026, month: 12, day: 11))
        XCTAssertEqual(o1.items.map(\.amountCents), [2120, 1060], "tax allocated proportionally")
        XCTAssertEqual(o1.totalCents, 3180)
        XCTAssertEqual(o1.invoiceURLs, [pdf1.standardizedFileURL], "prefers PDF when both PDF and HTML exist")

        let o2 = e.orders[1]
        XCTAssertTrue(o2.usedGiftCard)
        XCTAssertEqual(o2.cardLast4, "9876")
        XCTAssertEqual(o2.items.map(\.amountCents), [1667, 833], "discount allocated proportionally with largest-remainder rounding")
        XCTAssertEqual(o2.totalCents, 2500)
        XCTAssertEqual(o2.invoiceURLs, [html2.standardizedFileURL], "falls back to HTML when PDF is missing")

        let o3 = e.orders[2]
        XCTAssertTrue(o3.digital)
        XCTAssertEqual(o3.cardLast4, "4321")
        XCTAssertEqual(o3.items[0].department, "Digital")
        XCTAssertEqual(o3.totalCents, 499)

        XCTAssertEqual(e.refunds.count, 1)
        XCTAssertEqual(e.refunds[0].orderID, "111-0000011-0000011")
        XCTAssertEqual(e.refunds[0].cents, 1250)
        XCTAssertTrue(e.refunds[0].fromExtractor)
    }

    func testParsesExtractorCSVFallbackAndAutoDetection() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ExtractorCSV-\(UUID().uuidString)")
        let invDir = dir.appendingPathComponent("invoices")
        let nestedDir = dir.appendingPathComponent("verify-60d")
        try FileManager.default.createDirectory(at: invDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let pdf = invDir.appendingPathComponent("111-0000020-0000020.pdf")
        try Data("pdf".utf8).write(to: pdf)

        let ordersCSV = "\u{FEFF}" + """
        order_id,date,recipient,item_count,items_summary,total,shipping,shipping_refund,tax,gift_card,subscribe_and_save,refund,payments,order_url,invoice_url,printable_invoice_url,local_invoice_file
        111-0000020-0000020,2026-12-15,User,2,"Item A ; Item B",31.80,0,0,1.80,0,0,0,"Prime Visa •••• 5555: 2026-12-16: $31.80",https://amazon.com/o,https://amazon.com/i,https://amazon.com/p,invoices/111-0000020-0000020.pdf
        TOTAL (1 orders),, ,2,,31.80,0,0,1.80,0,0,0,,,,,
        """
        let itemsCSV = "\u{FEFF}" + """
        order_id,order_date,recipient,quantity,description,asin,unit_price,total_price,order_total,delivered,shipment_status,item_url,order_url,invoice_url,local_invoice_file
        111-0000020-0000020,2026-12-15,User,1,Item A,B000000020,20.00,20.00,31.80,true,Delivered,https://amazon.com/dp/B000000020,https://amazon.com/o,https://amazon.com/i,invoices/111-0000020-0000020.pdf
        111-0000020-0000020,2026-12-15,User,1,Item B,B000000021,10.00,10.00,31.80,true,Delivered,https://amazon.com/dp/B000000021,https://amazon.com/o,https://amazon.com/i,invoices/111-0000020-0000020.pdf
        TOTAL (2 items),,,2,,,30.00,30.00,,,,,,,
        """
        let ordersURL = dir.appendingPathComponent("orders.csv")
        let itemsURL = dir.appendingPathComponent("items.csv")
        let reportURL = dir.appendingPathComponent("report.html")
        try Data(ordersCSV.utf8).write(to: ordersURL)
        try Data(itemsCSV.utf8).write(to: itemsURL)
        try Data("<html></html>".utf8).write(to: reportURL)

        // Put a nested orders.json inside verify-60d to ensure reading `dir` does not duplicate or recurse into it.
        try Data("{\"orders\":[{\"orderId\":\"111-9999999-9999999\",\"date\":\"2026-12-01\",\"totalNumeric\":99.00}]}".utf8)
            .write(to: nestedDir.appendingPathComponent("orders.json"))

        XCTAssertTrue(AmazonExport.isExport(dir))
        XCTAssertTrue(AmazonExport.isExport(ordersURL))
        XCTAssertTrue(AmazonExport.isExport(itemsURL))
        XCTAssertTrue(AmazonExport.isExport(reportURL))
        XCTAssertTrue(AmazonExport.isExport(pdf))
        XCTAssertEqual(AmazonExport.exportRoot(pdf).path, dir.path)
        XCTAssertEqual(AmazonExport.exportRoot(reportURL).path, dir.path)

        // An unrelated CSV named orders.csv must not be misidentified as an Amazon export.
        let fakeDir = FileManager.default.temporaryDirectory.appendingPathComponent("NotAmazon-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: fakeDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fakeDir) }
        let fakeCSV = fakeDir.appendingPathComponent("orders.csv")
        try Data("Date,Description,Amount\n2026-12-01,Coffee,-4.50\n".utf8).write(to: fakeCSV)
        XCTAssertFalse(AmazonExport.isExport(fakeCSV))
        XCTAssertFalse(AmazonExport.isExport(fakeDir))

        let e = try AmazonExport.read(dir)
        XCTAssertEqual(e.orders.count, 1, "skips TOTAL row and ignores nested verify-60d/orders.json")
        XCTAssertEqual(e.orders[0].orderID, "111-0000020-0000020")
        XCTAssertEqual(e.orders[0].cardLast4, "5555")
        XCTAssertEqual(e.orders[0].items.map(\.amountCents), [2120, 1060])
        XCTAssertEqual(e.orders[0].invoiceURLs, [pdf.standardizedFileURL])

        // Single-file CSV fallback (orders.csv reads sibling items.csv too).
        let singleFile = try AmazonExport.read(ordersURL)
        XCTAssertEqual(singleFile.orders, e.orders)
    }

    func testCrossFormatOfficialThenExtractorAvoidsDuplicatesAndAttachesInvoices() throws {
        let card = Account(name: "Card A", kind: .creditCard)
        card.importHints = "last4:1234"
        ctx.insert(card)
        let existingCharge = charge(card, 4, 3180)
        let newerCharge = Entry(account: card, date: Day.date(year: 2026, month: 12, day: 11), amountCents: -4240)
        ctx.insert(newerCharge)
        let amzPayee = Payee(name: "Amazon")
        ctx.insert(amzPayee)
        newerCharge.payee = amzPayee

        // 1. Import official Amazon export first (5 purchases: 4 physical shipments including 2-shipment order 111-0000002-0000002, + 1 paid digital).
        let first = try PurchaseImporter(context: ctx).importAmazon(export())
        XCTAssertEqual(first.added, 5)
        XCTAssertEqual(first.itemsAdded, 6)

        // Tag an existing item and add notes to ensure extractor import leaves them untouched.
        let b = Business(name: "Studio")
        ctx.insert(b)
        let psBefore = try purchases()
        let order1 = psBefore.first { $0.orderNumber == "111-0000001-0000001" }!
        let taggedItem = order1.sortedItems[0]
        taggedItem.businessUUID = b.uuid
        taggedItem.purpose = "Session gear"
        order1.notes = "Keep me"
        XCTAssertEqual(order1.entryUUID, existingCharge.uuid)

        // 2. Build extractor export with overlapping orders (including the 2-shipment order with a 1-day date shift) + 1 brand-new order + 1 cancelled order.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CrossImport-\(UUID().uuidString)")
        let invDir = dir.appendingPathComponent("invoices")
        try FileManager.default.createDirectory(at: invDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let overlapPDF1 = invDir.appendingPathComponent("111-0000001-0000001.pdf")
        let overlapPDF2 = invDir.appendingPathComponent("111-0000002-0000002.pdf")
        let newPDF = invDir.appendingPathComponent("111-0000099-0000099.pdf")
        for f in [overlapPDF1, overlapPDF2, newPDF] { try Data("pdf".utf8).write(to: f) }

        let extractorJSON = """
        {
          "metadata": { "extractedAt": "2026-12-22T17:00:00Z" },
          "orders": [
            {
              "orderId": "111-0000001-0000001",
              "date": "2026-09-30",
              "totalNumeric": 31.80,
              "payments": ["MasterCard •••• 1234: 2026-10-02: $31.80"],
              "items": [
                { "description": "Guitar Strings", "quantity": 1, "totalPriceNumeric": 20.00, "asin": "B000000001" },
                { "description": "Printer Paper", "quantity": 2, "totalPriceNumeric": 10.00, "asin": "B000000002" }
              ],
              "localInvoiceFile": "invoices/111-0000001-0000001.pdf"
            },
            {
              "orderId": "111-0000002-0000002",
              "date": "2026-10-05",
              "totalNumeric": 21.20,
              "refundNumeric": 9.99,
              "payments": ["Visa •••• 9876"],
              "items": [
                { "description": "Coffee Mug", "quantity": 1, "totalPriceNumeric": 8.00, "asin": "B000000003" },
                { "description": "USB-C Cable", "quantity": 1, "totalPriceNumeric": 12.00, "asin": "B000000004" }
              ],
              "localInvoiceFile": "invoices/111-0000002-0000002.pdf"
            },
            {
              "orderId": "D01-0000001-0000001",
              "date": "2026-10-03",
              "totalNumeric": 2.11,
              "items": [
                { "description": "Sample App", "quantity": 1, "totalPriceNumeric": 1.99, "asin": "D1" }
              ]
            },
            {
              "orderId": "111-0000099-0000099",
              "date": "2026-12-10",
              "totalNumeric": 42.40,
              "refundNumeric": 5.00,
              "payments": ["MasterCard •••• 1234: 2026-12-11: $42.40"],
              "shipments": [{ "status": "Delivered December 12" }],
              "items": [
                { "description": "New Microphone Stand", "quantity": 1, "totalPriceNumeric": 40.00, "asin": "B000000099" }
              ],
              "localInvoiceFile": "invoices/111-0000099-0000099.pdf"
            },
            {
              "orderId": "111-0000004-0000004",
              "date": "2026-10-07",
              "totalNumeric": 0,
              "shipments": [{ "status": "Cancelled Your order was cancelled." }],
              "items": [{ "description": "Cancelled Thing", "quantity": 1, "totalPriceNumeric": 15.00, "asin": "B000000006" }]
            }
          ]
        }
        """
        try Data(extractorJSON.utf8).write(to: dir.appendingPathComponent("orders.json"))
        let extExport = try AmazonExport.read(dir)
        let second = try PurchaseImporter(context: ctx).importAmazon(extExport)

        XCTAssertEqual(second.added, 1, "only the 1 brand-new order should be imported")
        XCTAssertEqual(second.itemsAdded, 1)
        XCTAssertEqual(second.unchanged, 3, "the 3 overlapping orders are skipped")
        XCTAssertEqual(second.refunds, 1, "only the new extractor order gets its refund set; existing official refund untouched")
        XCTAssertEqual(second.linked, 1, "new order auto-links to matching card charge")
        XCTAssertEqual(second.invoicesAttached, 4, "attaches PDF to order1, both shipments of order2, and the new order")

        let psAfter = try purchases()
        XCTAssertEqual(psAfter.count, 6, "5 original purchases + 1 new purchase = 6 total")

        // Existing order 1 kept tags/notes/link and gained its PDF receipt on both items.
        XCTAssertEqual(taggedItem.businessUUID, b.uuid)
        XCTAssertEqual(taggedItem.purpose, "Session gear")
        XCTAssertEqual(order1.notes, "Keep me")
        XCTAssertEqual(order1.entryUUID, existingCharge.uuid)
        for item in order1.sortedItems {
            XCTAssertEqual(item.files?.map(\.name), ["111-0000001-0000001.pdf"])
        }

        // Existing 2-shipment order 2 kept its 2 shipments and official refund ($8.48, not overwritten by $9.99) and gained PDF on both shipments.
        let order2Shipments = psAfter.filter { $0.orderNumber == "111-0000002-0000002" }
        XCTAssertEqual(order2Shipments.count, 2)
        XCTAssertEqual(order2Shipments.map(\.refundCents).reduce(0, +), 848)
        for p in order2Shipments {
            for item in p.sortedItems {
                XCTAssertEqual(item.files?.map(\.name), ["111-0000002-0000002.pdf"])
            }
        }

        // New extractor order was imported, auto-linked, refunded, and attached its PDF.
        let newer = try XCTUnwrap(psAfter.first { $0.orderNumber == "111-0000099-0000099" })
        XCTAssertEqual(newer.totalCents, 4240)
        XCTAssertEqual(newer.refundCents, 500)
        XCTAssertEqual(newer.entryUUID, newerCharge.uuid)
        XCTAssertEqual(newer.sortedItems.first?.files?.map(\.name), ["111-0000099-0000099.pdf"])

        // 3. Re-importing the exact same extractor export is completely idempotent.
        let third = try PurchaseImporter(context: ctx).importAmazon(extExport)
        XCTAssertEqual(third.added, 0)
        XCTAssertEqual(third.itemsAdded, 0)
        XCTAssertEqual(third.unchanged, 4)
        XCTAssertEqual(third.invoicesAttached, 0)
        XCTAssertEqual(third.refunds, 0)
        XCTAssertEqual(try purchases().count, 6)
    }

    func testCrossFormatExtractorThenOfficialAvoidsDuplicates() throws {
        // 1. Import an order from the extractor FIRST (e.g., before Amazon's official export includes it).
        let extractorJSON = """
        {
          "orders": [
            {
              "orderId": "111-0000002-0000002",
              "date": "2026-10-05",
              "totalNumeric": 21.20,
              "payments": ["Visa •••• 9876: 2026-10-06: $21.20"],
              "items": [
                { "description": "Coffee Mug", "quantity": 1, "totalPriceNumeric": 8.00, "asin": "B000000003" },
                { "description": "USB-C Cable", "quantity": 1, "totalPriceNumeric": 12.00, "asin": "B000000004" }
              ]
            }
          ]
        }
        """
        let extExport = try AmazonExport.parseExtractorJSON(Data(extractorJSON.utf8))
        let first = try PurchaseImporter(context: ctx).importAmazon(extExport)
        XCTAssertEqual(first.added, 1)
        XCTAssertEqual(first.itemsAdded, 2)

        let b = Business(name: "Studio")
        ctx.insert(b)
        let extOrder = try XCTUnwrap(purchases().first)
        extOrder.sortedItems[0].businessUUID = b.uuid
        extOrder.notes = "Tagged from extractor"

        // 2. Months later, import the official Amazon export containing BOTH other orders AND 111-0000002-0000002 (as 2 shipments + refund).
        let second = try PurchaseImporter(context: ctx).importAmazon(export())
        // Official export has 5 purchases: 2 of them are shipments of 111-0000002-0000002 (skipped), 3 are new.
        XCTAssertEqual(second.added, 3)
        XCTAssertEqual(second.unchanged, 2)
        XCTAssertEqual(second.refunds, 0, "does not modify the extractor-imported order")

        let all = try purchases()
        XCTAssertEqual(all.count, 4, "1 extractor purchase + 3 non-overlapping official purchases")
        let overlapping = all.filter { $0.orderNumber == "111-0000002-0000002" }
        XCTAssertEqual(overlapping.count, 1, "no duplicate shipments added for already-imported extractor order")
        XCTAssertEqual(overlapping[0].sortedItems[0].businessUUID, b.uuid)
        XCTAssertEqual(overlapping[0].notes, "Tagged from extractor")
        XCTAssertEqual(overlapping[0].refundCents, 0)
    }

    /// Optional: dry-run a real Amazon export (set TEST_RUNNER_MACMONEY_AMAZON_FOLDER).
    func testRealAmazonExport() throws {
        guard let path = ProcessInfo.processInfo.environment["MACMONEY_AMAZON_FOLDER"] else { throw XCTSkip("No Amazon folder set") }
        let e = try AmazonExport.read(URL(fileURLWithPath: path))
        let r = try PurchaseImporter(context: ctx).importAmazon(e)
        print("Amazon export: \(e.orders.count) orders, \(e.refunds.count) refunds → \(r)")
        XCTAssertGreaterThan(e.orders.count, 0)
        XCTAssertEqual(try PurchaseImporter(context: ctx).importAmazon(e).added, 0)
    }

    /// Optional: cross-validate real Amazon export + real extractor output (set TEST_RUNNER_MACMONEY_AMAZON_FOLDER and TEST_RUNNER_MACMONEY_AMAZON_EXTRACTOR_FOLDER).
    func testRealAmazonCrossFormatImport() throws {
        guard let officialPath = ProcessInfo.processInfo.environment["MACMONEY_AMAZON_FOLDER"],
              let extractorPath = ProcessInfo.processInfo.environment["MACMONEY_AMAZON_EXTRACTOR_FOLDER"] else {
            throw XCTSkip("Set MACMONEY_AMAZON_FOLDER and MACMONEY_AMAZON_EXTRACTOR_FOLDER to run")
        }

        let official = try AmazonExport.read(URL(fileURLWithPath: officialPath))
        let extractor = try AmazonExport.read(URL(fileURLWithPath: extractorPath))
        XCTAssertGreaterThan(official.orders.count, 0)
        XCTAssertGreaterThan(extractor.orders.count, 0)

        let officialOrderIDs = Set(official.orders.map(\.orderID))
        let extractorOrderIDs = Set(extractor.orders.map(\.orderID))
        let overlappingIDs = officialOrderIDs.intersection(extractorOrderIDs)
        let newExtractorIDs = extractorOrderIDs.subtracting(officialOrderIDs)
        XCTAssertGreaterThan(overlappingIDs.count, 0, "expected overlap between the two real exports")

        // Direction 1: Official first, then Extractor second.
        let r1 = try PurchaseImporter(context: ctx).importAmazon(official)
        let countAfterOfficial = try purchases().count
        let itemsAfterOfficial = try ctx.fetchCount(FetchDescriptor<PurchaseItem>())

        let r2 = try PurchaseImporter(context: ctx).importAmazon(extractor)
        let psAfterBoth = try purchases()
        let itemsAfterBoth = try ctx.fetchCount(FetchDescriptor<PurchaseItem>())

        print("Official→Extractor: official=\(r1) | extractor=\(r2) | overlap=\(overlappingIDs.count) newOnly=\(newExtractorIDs.count)")
        XCTAssertEqual(r2.added, newExtractorIDs.count, "only non-overlapping paid orders should be added")
        XCTAssertEqual(r2.unchanged, overlappingIDs.count, "every overlapping order should be skipped")
        XCTAssertEqual(psAfterBoth.count, countAfterOfficial + newExtractorIDs.count)
        let expectedNewItems = extractor.orders.filter { newExtractorIDs.contains($0.orderID) }.reduce(0) { $0 + $1.items.count }
        XCTAssertEqual(itemsAfterBoth, itemsAfterOfficial + expectedNewItems)

        // Ensure no duplicate import keys and no duplicate PurchaseFile paths on any item.
        let keys = psAfterBoth.compactMap(\.importKey)
        XCTAssertEqual(keys.count, Set(keys).count, "every purchase importKey must be unique")
        for p in psAfterBoth {
            for item in p.items ?? [] {
                let paths = (item.files ?? []).map(\.path)
                XCTAssertEqual(paths.count, Set(paths).count, "no duplicate receipt attachments on any item")
            }
        }

        // Re-importing extractor again must be a strict no-op.
        let r3 = try PurchaseImporter(context: ctx).importAmazon(extractor)
        XCTAssertEqual(r3.added, 0)
        XCTAssertEqual(r3.itemsAdded, 0)
        XCTAssertEqual(r3.invoicesAttached, 0)
        XCTAssertEqual(r3.unchanged, extractor.orders.count)

        // Direction 2: Extractor first, then Official second (fresh in-memory store).
        let container2 = try ModelContainer(for: Schema(Schema1.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx2 = ModelContext(container2)
        let rev1 = try PurchaseImporter(context: ctx2).importAmazon(extractor)
        let rev2 = try PurchaseImporter(context: ctx2).importAmazon(official)
        let revPurchases = try ctx2.fetch(FetchDescriptor<Purchase>())
        print("Extractor→Official: extractor=\(rev1) | official=\(rev2) | totalPurchases=\(revPurchases.count)")
        XCTAssertEqual(rev1.added, extractor.orders.count)
        for id in overlappingIDs {
            let matching = revPurchases.filter { $0.orderNumber == id }
            XCTAssertEqual(matching.count, 1, "overlapping order \(id) must not be duplicated when official export is imported second")
        }
    }
}
