import SwiftUI
import WidgetKit

// MARK: - Finance-PY Matte Dark Mode Fintech Palette

private enum WidgetTheme {
    static let obsidianBg = Color(red: 14 / 255, green: 17 / 255, blue: 22 / 255)      // #0E1116
    static let cardSurface = Color(red: 24 / 255, green: 29 / 255, blue: 38 / 255)     // #181D26
    static let elevatedSurface = Color(red: 31 / 255, green: 38 / 255, blue: 51 / 255) // #1F2633
    static let borderSubtle = Color(red: 38 / 255, green: 46 / 255, blue: 61 / 255)    // #262E3D
    static let emeraldPrimary = Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255)// #10B981
    static let coralDanger = Color(red: 239 / 255, green: 68 / 255, blue: 68 / 255)    // #EF4444
    static let amberWarning = Color(red: 245 / 255, green: 158 / 255, blue: 11 / 255)  // #F59E0B
    static let textPrimary = Color(red: 249 / 255, green: 250 / 255, blue: 251 / 255)  // #F9FAFB
    static let textMuted = Color(red: 156 / 255, green: 163 / 255, blue: 175 / 255)    // #9CA3AF
}

// MARK: - Shared Timeline Entry

struct FinanceWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct FinanceWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> FinanceWidgetEntry {
        FinanceWidgetEntry(date: Date(), snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (FinanceWidgetEntry) -> Void) {
        completion(FinanceWidgetEntry(date: Date(), snapshot: WidgetDataStore.shared.loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FinanceWidgetEntry>) -> Void) {
        let entry = FinanceWidgetEntry(date: Date(), snapshot: WidgetDataStore.shared.loadSnapshot())
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

private func formatWidgetAmount(_ cents: Int64, currency: String) -> String {
    let upper = currency.uppercased()
    let value = upper == "PYG" ? Double(cents) : Double(cents) / 100.0
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = "."
    formatter.decimalSeparator = ","
    formatter.maximumFractionDigits = upper == "PYG" ? 0 : 2
    formatter.minimumFractionDigits = upper == "PYG" ? 0 : 2
    let formatted = formatter.string(from: NSNumber(value: value)) ?? "\(Int(value))"
    return upper == "PYG" ? "Gs. \(formatted)" : "\(upper) \(formatted)"
}

// MARK: - Balance Widget (Disponible / Líquido)

struct BalanceWidgetView: View {
    let entry: FinanceWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                let total = max(Double(abs(snapshot.assetsCents) + abs(snapshot.liabilitiesCents)), 1.0)
                let liquidRatio = min(max(Double(max(snapshot.liquidAvailableCents, 0)) / total, 0.0), 1.0)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("DISPONIBLE")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.8)
                            .foregroundColor(WidgetTheme.textMuted)
                        Spacer()
                        Image(systemName: "arrow.up.right.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(WidgetTheme.emeraldPrimary)
                    }

                    Text(formatWidgetAmount(snapshot.liquidAvailableCents, currency: snapshot.currency))
                        .font(.system(size: family == .systemSmall ? 20 : 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WidgetTheme.textPrimary)
                        .minimumScaleFactor(0.72)
                        .lineLimit(1)

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(WidgetTheme.elevatedSurface)
                            Capsule()
                                .fill(WidgetTheme.emeraldPrimary)
                                .frame(width: geo.size.width * liquidRatio)
                        }
                    }
                    .frame(height: 6)

                    if family != .systemSmall {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Activos")
                                    .font(.caption2)
                                    .foregroundColor(WidgetTheme.textMuted)
                                Text(formatWidgetAmount(snapshot.assetsCents, currency: snapshot.currency))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundColor(WidgetTheme.emeraldPrimary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Pasivos")
                                    .font(.caption2)
                                    .foregroundColor(WidgetTheme.textMuted)
                                Text(formatWidgetAmount(snapshot.liabilitiesCents, currency: snapshot.currency))
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundColor(WidgetTheme.coralDanger)
                                    .lineLimit(1)
                            }
                        }
                    } else {
                        Text("\(Int(liquidRatio * 100))% liquidez s/ balance")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundColor(WidgetTheme.textMuted)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("DISPONIBLE")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.8)
                        .foregroundColor(WidgetTheme.textMuted)
                    Text("Abrí FinancePY para sincronizar")
                        .font(.caption)
                        .foregroundColor(WidgetTheme.textMuted)
                }
            }
        }
        .padding(14)
        .widgetURL(URL(string: "financespy://widgets/available"))
        .containerBackground(for: .widget) {
            WidgetTheme.obsidianBg
        }
    }
}

struct BalanceWidget: Widget {
    let kind: String = "FinancePYBalanceWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FinanceWidgetProvider()) { entry in
            BalanceWidgetView(entry: entry)
        }
        .configurationDisplayName("Líquido disponible")
        .description("Muestra tu saldo líquido real en cuentas de efectivo y banco.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Expenses & Budget 4x2 Split Widget (Presupuesto Total + Últimos Movimientos)

struct ExpensesWidgetView: View {
    let entry: FinanceWidgetEntry
    @Environment(\.widgetFamily) private var family

    private let ringGradient = LinearGradient(
        colors: [
            WidgetTheme.emeraldPrimary,
            Color(red: 6 / 255, green: 182 / 255, blue: 212 / 255),
            Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255)
        ],
        startPoint: .topTrailing,
        endPoint: .bottomLeading
    )

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                let spentCents = max(snapshot.monthlyExpensesCents, 0)
                let availCents = max(snapshot.liquidAvailableCents, 0)
                let totalBudgetCents = max(spentCents + availCents, 1)
                let ratio = min(max(Double(spentCents) / Double(totalBudgetCents), 0.0), 1.0)
                let pctUsed = Int((ratio * 100.0).rounded())

                if family == .systemMedium {
                    HStack(spacing: 10) {
                        // Left Column: Presupuesto Total + Circular Ring
                        VStack(spacing: 3) {
                            Text("Presupuesto Total")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(WidgetTheme.textPrimary)

                            ZStack {
                                Circle()
                                    .stroke(WidgetTheme.elevatedSurface, lineWidth: 8)
                                Circle()
                                    .trim(from: 0, to: ratio)
                                    .stroke(ringGradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                                    .rotationEffect(.degrees(-90))

                                VStack(spacing: 1) {
                                    Text("\(pctUsed)%")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(WidgetTheme.textPrimary)
                                    Text("de \(formatWidgetAmount(totalBudgetCents, currency: snapshot.currency))")
                                        .font(.system(size: 7.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundColor(WidgetTheme.textMuted)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 6)
                            }
                            .frame(width: 78, height: 78)
                            .padding(.vertical, 2)

                            Text(formatWidgetAmount(spentCents, currency: snapshot.currency))
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WidgetTheme.textPrimary)
                                .lineLimit(1)

                            Text("Gastados")
                                .font(.system(size: 9, weight: .regular))
                                .foregroundColor(WidgetTheme.textMuted)

                            Text("Meta Restante: \(formatWidgetAmount(availCents, currency: snapshot.currency))")
                                .font(.system(size: 8, weight: .medium))
                                .monospacedDigit()
                                .foregroundColor(WidgetTheme.textPrimary.opacity(0.85))
                                .lineLimit(1)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(WidgetTheme.elevatedSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .frame(maxWidth: .infinity)

                        Rectangle()
                            .fill(WidgetTheme.borderSubtle)
                            .frame(width: 1)

                        // Right Column: Últimos Movimientos
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Últimos Movimientos")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(WidgetTheme.textPrimary)

                            let items = Array(snapshot.recentExpenses.prefix(3))
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                let badge = badgeStyle(for: item, index: idx)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(idx + 1). \(item.categoryName ?? item.name)")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundColor(WidgetTheme.textPrimary)
                                        .lineLimit(1)

                                    HStack(spacing: 6) {
                                        ZStack {
                                            Circle()
                                                .fill(badge.color.opacity(0.18))
                                                .overlay(Circle().stroke(badge.color.opacity(0.45), lineWidth: 1))
                                            Image(systemName: badge.symbol)
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundColor(badge.color)
                                        }
                                        .frame(width: 20, height: 20)

                                        VStack(alignment: .leading, spacing: 0.5) {
                                            Text(item.name)
                                                .font(.system(size: 8.5, weight: .medium))
                                                .foregroundColor(WidgetTheme.textPrimary.opacity(0.85))
                                                .lineLimit(1)
                                            Text(item.date)
                                                .font(.system(size: 7.5))
                                                .monospacedDigit()
                                                .foregroundColor(WidgetTheme.textMuted)
                                                .lineLimit(1)
                                            Text(formatWidgetAmount(abs(item.amountCents), currency: item.currency))
                                                .font(.system(size: 9.5, weight: .bold))
                                                .monospacedDigit()
                                                .foregroundColor(WidgetTheme.textPrimary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                if idx < items.count - 1 {
                                    Rectangle()
                                        .fill(WidgetTheme.borderSubtle)
                                        .frame(height: 1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 4) {
                        Text("Presupuesto Total")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(WidgetTheme.textPrimary)

                        ZStack {
                            Circle()
                                .stroke(WidgetTheme.elevatedSurface, lineWidth: 7)
                            Circle()
                                .trim(from: 0, to: ratio)
                                .stroke(ringGradient, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(pctUsed)%")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WidgetTheme.textPrimary)
                        }
                        .frame(width: 68, height: 68)

                        Text(formatWidgetAmount(spentCents, currency: snapshot.currency))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WidgetTheme.textPrimary)
                            .lineLimit(1)

                        Text("Restante: \(formatWidgetAmount(availCents, currency: snapshot.currency))")
                            .font(.system(size: 8.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundColor(WidgetTheme.textMuted)
                            .lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Presupuesto Total")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(WidgetTheme.textPrimary)
                    Text("Abrí FinancePY para sincronizar")
                        .font(.caption)
                        .foregroundColor(WidgetTheme.textMuted)
                }
            }
        }
        .padding(12)
        .widgetURL(URL(string: "financespy://widgets/recent_expenses"))
        .containerBackground(for: .widget) {
            WidgetTheme.obsidianBg
        }
    }

    private func badgeStyle(for item: WidgetExpenseItem, index: Int) -> (symbol: String, color: Color) {
        let text = "\(item.categoryName ?? "") \(item.name)".lowercased()
        if text.contains("combustible") || text.contains("petro") || text.contains("nafta") || text.contains("transporte") {
            return ("fuelpump.fill", Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255))
        }
        if text.contains("cafe") || text.contains("café") || text.contains("restaur") || text.contains("comida") {
            return ("cup.and.saucer.fill", WidgetTheme.amberWarning)
        }
        switch index % 3 {
        case 1:
            return ("fuelpump.fill", Color(red: 249 / 255, green: 115 / 255, blue: 22 / 255))
        case 2:
            return ("cup.and.saucer.fill", WidgetTheme.amberWarning)
        default:
            return ("bag.fill", WidgetTheme.emeraldPrimary)
        }
    }
}

struct ExpensesWidget: Widget {
    let kind: String = "FinancePYExpensesWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: FinanceWidgetProvider()) { entry in
            ExpensesWidgetView(entry: entry)
        }
        .configurationDisplayName("Gastos recientes")
        .description("Muestra tus gastos del mes y los últimos movimientos.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Widget Bundle

@main
struct FinancePYWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BalanceWidget()
        ExpensesWidget()
    }
}
