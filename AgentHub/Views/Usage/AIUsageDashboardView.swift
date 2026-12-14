import SwiftUI

struct AIUsageDashboardView: View {
    let environment: AppEnvironment

    private var store: AIUsageStore {
        environment.aiUsageStore
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PhaseBannerView(
                        title: "Verified Quota Transparency",
                        message: "Gemini API metrics and Antigravity telemetry are tracked separately. When provider quota cannot be retrieved, SparkFlow displays \"Usage unavailable\" instead of guessing."
                    )

                    budgetOverviewCard
                    providerCard(store.geminiUsage, isGemini: true)
                    providerCard(store.antigravityUsage, isGemini: false)
                    managementLinksCard
                }
                .padding(18)
            }
        }
        .navigationTitle("AI Usage")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var budgetOverviewCard: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Monthly Spending & Budget")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.inkBlack)
                    Spacer()
                    Text("\(store.budget.utilizationPercent)%")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(store.budget.isBudgetReached ? AppTheme.mutedVermilion : AppTheme.inkBlack)
                }

                ProgressView(value: min(1.0, Double(store.budget.utilizationPercent) / 100.0))
                    .tint(store.budget.isBudgetReached ? AppTheme.mutedVermilion : AppTheme.sakuraPink)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Estimated Spend")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                        Text("$\(String(format: "%.2f", store.budget.estimatedSpendUSD))")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Actual Billed")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                        Text(store.budget.actualBilledSpendUSD.map { "$\(String(format: "%.2f", $0))" } ?? "Pending invoice")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Remaining")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                        Text("$\(String(format: "%.2f", store.budget.remainingBudgetUSD))")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.sakuraSuccess)
                    }
                }

                Text("Estimated expenditure is calculated locally from token rates; actual billed amounts come from provider invoices.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textMuted)
            }
        }
    }

    private func providerCard(_ usage: AIProviderUsage, isGemini: Bool) -> some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    if isGemini {
                        GeminiBrandMark(size: 26)
                    } else {
                        AntigravityBrandMark(size: 26)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(usage.providerDisplayName)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)
                        Text(usage.rateLimitStatus)
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    Text(usage.healthState.rawValue)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            usage.healthState == .healthy ? AppTheme.successSoft : (usage.healthState == .unavailable ? AppTheme.subtleSurface : AppTheme.softBlush),
                            in: Capsule()
                        )
                        .foregroundStyle(usage.healthState == .healthy ? AppTheme.success : AppTheme.inkBlack)
                }

                if let pct = usage.verifiedPercentage, usage.healthState != .unavailable {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Verified Quota Used: \(pct)%")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(usage.remainingQuotaDescription)
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        ProgressView(value: Double(pct) / 100.0)
                            .tint(pct >= 90 ? AppTheme.mutedVermilion : AppTheme.fujiBlue)
                    }
                } else {
                    HStack {
                        Image(systemName: "info.circle")
                            .foregroundStyle(AppTheme.textMuted)
                        Text("Usage unavailable — provider does not expose a verified private account quota endpoint.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.warmIvory, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                HStack(spacing: 16) {
                    if let req = usage.apiRequestsUsed {
                        metricItem("API Requests", value: "\(req)" + (usage.apiRequestsLimit.map { " / \($0)" } ?? ""))
                    }
                    if let est = usage.estimatedCostUSD {
                        metricItem("Est. API Cost", value: "$\(String(format: "%.2f", est))")
                    }
                    if let reset = usage.resetTime {
                        metricItem("Resets", value: reset.formatted(date: .omitted, time: .shortened))
                    }
                }
            }
        }
    }

    private func metricItem(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.textMuted)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.inkBlack)
        }
    }

    private var managementLinksCard: some View {
        SectionCard(padding: 0) {
            VStack(spacing: 0) {
                NavigationLink {
                    AIProviderManagementView(store: store)
                } label: {
                    HStack {
                        Label("AI Provider Management & Fallback", systemImage: "cpu")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.inkBlack)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textMuted)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 16)

                NavigationLink {
                    BudgetSettingsView(store: store)
                } label: {
                    HStack {
                        Label("Budget & Spending Controls", systemImage: "creditcard")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.inkBlack)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textMuted)
                    }
                    .padding(16)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
