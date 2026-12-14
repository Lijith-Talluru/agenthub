import SwiftUI

struct AgentsView: View {
    @State var viewModel: AgentsViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SakuraTopWatermark(subtitle: "Cloud AI Providers")

                PhaseBannerView(
                    title: "Provider Abstraction Boundary",
                    message: "AntigravitySDKProvider is the primary coding engine and GeminiProvider is secondary, with optional user-enabled fallback. Each provider executes remotely inside isolated cloud workers using per-profile credentials."
                )

                ForEach(viewModel.providers) { provider in
                    SectionCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    ProviderBadge(provider: provider.kind)
                                    Text(provider.kind.providerClassName)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                                Spacer()
                                Text(provider.statusLabel)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .foregroundStyle(provider.isReadyInPhase1Mock ? AppTheme.success : AppTheme.textSecondary)
                                    .background(
                                        provider.isReadyInPhase1Mock ? AppTheme.successSoft : AppTheme.subtleSurface,
                                        in: Capsule()
                                    )
                            }

                            Text(provider.subtitle)
                                .font(.headline)
                                .foregroundStyle(AppTheme.textPrimary)

                            Text(provider.integrationBoundaryNote)
                                .font(.subheadline)
                                .foregroundStyle(AppTheme.textSecondary)

                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(provider.capabilities, id: \.self) { cap in
                                    Label(cap, systemImage: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                            }

                            Divider()

                            HStack {
                                Label(
                                    provider.isManagedRemoteAgentsAPI ? "Managed Remote API (Reserved)" : "Cloud Worker Container Adapter",
                                    systemImage: provider.isManagedRemoteAgentsAPI ? "cloud" : "shippingbox"
                                )
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(AppTheme.textMuted)

                                Spacer()

                                Text("\(viewModel.taskCount(for: provider.kind)) tasks")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(AppTheme.canvasBackground)
        .navigationTitle("Coding Agents")
    }
}
