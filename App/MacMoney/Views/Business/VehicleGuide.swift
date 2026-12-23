import SwiftUI

/// The guides on GitHub, opened from the Help menu.
enum HelpGuide: String, CaseIterable, Identifiable {
    case userGuide = "user-guide", scheduleC = "schedule-c", vehicles = "vehicle-costs"
    case homeOffice = "home-office", mileage = "importing-mileage", assets = "importing-assets", backups = "backup-and-restore"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .userGuide: "MacMoney User Guide"
        case .scheduleC: "Businesses and Schedule C"
        case .vehicles: "Vehicle Costs and Mileage"
        case .homeOffice: "Home Office"
        case .mileage: "Importing Mileage from MileIQ"
        case .assets: "Importing Assets and Depreciation"
        case .backups: "Backup and Restore"
        }
    }

    var url: URL { URL(string: "https://github.com/sirforce/macosmoney/blob/main/docs/\(rawValue).md")! }
}

/// The short version of docs/vehicle-costs.md, for when you're entering costs.
struct VehicleGuide: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Vehicle Costs and Mileage").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    GuideSection("Choose one method", [
                        "**Standard mileage rate:** business miles × the IRS rate, plus business parking and tolls. Fuel, insurance and repairs aren't added.",
                        "**Actual expenses:** the vehicle's costs × the business share of its miles. Miles alone give no deduction.",
                        "A vehicle that has had Section 179, bonus or MACRS depreciation generally has to stay on actual expenses.",
                    ])
                    GuideSection("Assign the costs", [
                        "In **Tag Transactions**, select the charges and choose **Vehicle**, the vehicle, then the type.",
                        "For a payee that's always for one vehicle, such as its insurance company, make a **payee rule** in Tax Prep.",
                        "Leave **Business %** at 100%. The business share comes from the miles.",
                    ])
                    VStack(alignment: .leading, spacing: 6) {
                        Text("What goes where").font(.headline)
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 6) {
                            ForEach(VehicleExpense.allCases) { k in
                                GridRow {
                                    Text(k.title).fontWeight(.medium).gridColumnAlignment(.leading)
                                    Text(k.hint).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    GuideSection("Leave out", [
                        "**The price or loan principal.** Depreciation covers the vehicle's cost; list it in **Assets**.",
                        "**Other vehicles' costs.** Split a bill that covers more than one.",
                        "**Fines and tickets.** They aren't deductible.",
                    ])
                    GuideSection("Log the miles", [
                        "Log every trip, or import from MileIQ. Give each business drive a purpose.",
                        "With actual expenses, include personal and commuting miles, or the year's odometer total, so the business share is right.",
                        "Home to your regular workplace is commuting, which is never deductible.",
                    ])
                    GuideSection("Check it", [
                        "**Everything** lists the vehicle's transactions and trips together. Right-click a cost to change its type or remove it.",
                        "**No Vehicle** lists car and truck expenses that still need one.",
                    ])
                    Text("This is general help, not tax advice. Your accountant has the final say.").font(.callout).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 12)
            }
            HStack {
                Link("Full guide", destination: HelpGuide.vehicles.url)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620, height: 600)
    }
}

/// A heading and its points, for the in-app guides.
struct GuideSection: View {
    let title: String
    let points: [LocalizedStringKey]

    init(_ title: String, _ points: [LocalizedStringKey]) { (self.title, self.points) = (title, points) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            ForEach(points.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(.secondary)
                    Text(points[i]).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
