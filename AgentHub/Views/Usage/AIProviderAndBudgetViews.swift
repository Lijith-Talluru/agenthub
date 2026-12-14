import SwiftUI

struct AIProviderManagementView: View {
    @Bindable var store: AIUsageStore
    @State private var fallbackTestMessage: String?

    var body: some View {
        Form {
            Section("Automatic Provider Fallback") {
                Toggle("Enable Automatic Provider Fallback", isOn: $store.budget.autoFallbackEnabled)
                Text("When disabled, AgentHub never silently switches providers. When enabled, quota exhaustion checks if an alternate configured provider is available, preserves task context, and notifies you.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Section("Provider Status") {
                ForEach(store.providerStatuses) { status in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(status.providerKind.displayName)
                                .font(.subheadline.weight(.semibold))
                            Text(status.statusMessage)
                                .font(.caption)
                                .foregroundStyle(status.isRateLimited ? AppTheme.mutedVermilion : AppTheme.textSecondary)
                        }
                        Spacer()
                        Text(status.isConfigured ? (status.isAvailable ? "Ready" : "Unavailable") : "Not Configured")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(status.isAvailable ? AppTheme.sakuraSuccess : AppTheme.textMuted)
                    }
                }
            }

            Section("Phase 1 Simulation Controls") {
                Button("Simulate Gemini Quota Exhaustion") {
                    store.simulateGeminiQuotaExhaustion()
                    let eval = store.evaluateFallback(from: .gemini)
                    fallbackTestMessage = eval.notice ?? "Resolved provider: \(eval.resolved.displayName)"
                }
                Button("Restore Healthy Quotas") {
                    store.restoreHealthyQuotas()
                    fallbackTestMessage = "Restored healthy Gemini quota state."
                }
                if let fallbackTestMessage {
                    Text(fallbackTestMessage)
                        .font(.caption)
                        .foregroundStyle(AppTheme.inkBlack)
                }
            }
        }
        .navigationTitle("Provider Management")
    }
}

struct BudgetSettingsView: View {
    @Bindable var store: AIUsageStore

    var body: some View {
        Form {
            Section("Monthly AI Spending Budget") {
                Stepper(
                    "Monthly Limit: $\(String(format: "%.0f", store.budget.monthlyLimitUSD))",
                    value: $store.budget.monthlyLimitUSD,
                    in: 5...500,
                    step: 5
                )

                Toggle("Stop new tasks when budget is reached", isOn: $store.budget.stopNewTasksWhenReached)
            }

            Section("Spend Breakdown") {
                LabeledContent("Estimated Spend", value: "$\(String(format: "%.2f", store.budget.estimatedSpendUSD))")
                LabeledContent("Actual Billed Spend", value: store.budget.actualBilledSpendUSD.map { "$\(String(format: "%.2f", $0))" } ?? "Unavailable")
                LabeledContent("Remaining Budget", value: "$\(String(format: "%.2f", store.budget.remainingBudgetUSD))")
            }

            Section("Warning Thresholds") {
                ForEach([50, 80, 90, 100], id: \.self) { threshold in
                    let isEnabled = store.budget.warningThresholds.contains(threshold)
                    Toggle("\(threshold)% of monthly budget", isOn: Binding(
                        get: { isEnabled },
                        set: { enabled in
                            if enabled {
                                if !store.budget.warningThresholds.contains(threshold) {
                                    store.budget.warningThresholds.append(threshold)
                                    store.budget.warningThresholds.sort()
                                }
                            } else {
                                store.budget.warningThresholds.removeAll { $0 == threshold }
                            }
                        }
                    ))
                }
            }
        }
        .navigationTitle("Budget Settings")
    }
}
