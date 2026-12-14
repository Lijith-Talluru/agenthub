import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel
    @State private var showResetConfirmation = false

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.canvasBackground.ignoresSafeArea()

            FujiAtmosphereView(placement: .bottomFooter, height: 185, opacity: 0.65)
                .ignoresSafeArea(edges: .bottom)

            ScrollView {
                VStack(spacing: 16) {
                    profileCard
                    settingsMenuCard

                    Spacer(minLength: 36)

                    Button {
                        showResetConfirmation = true
                    } label: {
                        Text("Sign Out")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.danger)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.danger.opacity(0.25), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    if let banner = viewModel.statusBannerMessage {
                        Text(banner)
                            .font(.caption)
                            .foregroundStyle(AppTheme.success)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Image(systemName: "gearshape")
                    .foregroundStyle(AppTheme.textPrimary)
            }
        }
        .confirmationDialog("Reset Phase 1 Mock Data?", isPresented: $showResetConfirmation) {
            Button("Reset Mock Tasks & Sign Out Simulation", role: .destructive) {
                Task { await viewModel.resetMockData() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var profileCard: some View {
        NavigationLink {
            BackendReadinessDetailView(viewModel: viewModel)
        } label: {
            SectionCard(padding: 14) {
                HStack(spacing: 14) {
                    Image("DeveloperAvatar")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 54, height: 54)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Developer")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("pro.dev@swaplyone.dev")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.textSecondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppTheme.textMuted)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var settingsMenuCard: some View {
        SectionCard(padding: 0) {
            VStack(spacing: 0) {
                NavigationLink {
                    ConnectedAccountsDetailView()
                } label: {
                    settingsRow(title: "Connected Accounts", trailing: nil) {
                        GitHubMarkBadge(size: 24)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    BackendReadinessDetailView(viewModel: viewModel)
                } label: {
                    settingsRow(title: "Notifications", trailing: nil) {
                        Image(systemName: "bell")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    BackendReadinessDetailView(viewModel: viewModel)
                } label: {
                    settingsRow(title: "Appearance", trailing: "Light") {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.warning)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    AboutAgentHubView(viewModel: viewModel)
                } label: {
                    settingsRow(title: "About AgentHub", trailing: nil) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    AboutAgentHubView(viewModel: viewModel)
                } label: {
                    settingsRow(title: "Help & Support", trailing: nil) {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func settingsRow<Icon: View>(title: String, trailing: String?, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 14) {
            icon()
                .frame(width: 26, height: 26)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.textSecondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.textMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
    }
}

private struct ConnectedAccountsDetailView: View {
    var body: some View {
        Form {
            Section("GitHub App (Phase 2+)") {
                LabeledContent("Status", value: "Mocked (4 Repositories)")
                LabeledContent("Branch Policy", value: "Feature branches only")
                LabeledContent("Main Auto-Merge", value: "Disabled")
            }
            Section("Security Policy") {
                Text("GitHub App installation tokens and OAuth secrets remain strictly server-side in the cloud worker.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .navigationTitle("Connected Accounts")
    }
}

private struct BackendReadinessDetailView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section("Supabase Readiness (Phase 2+)") {
                TextField("https://your-project.supabase.co", text: $viewModel.settings.supabaseProjectURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("Supabase Publishable / Anon Key", text: $viewModel.settings.supabaseAnonKeyPlaceholder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                LabeledContent("Status", value: viewModel.settings.isSupabaseConfigured ? "Ready for Phase 2" : "Mock Mode")
            }

            Section("Worker Defaults") {
                Picker("Default Provider", selection: $viewModel.settings.defaultProvider) {
                    Text("GeminiProvider").tag(CodingProviderKind.gemini)
                    Text("AntigravitySDKProvider").tag(CodingProviderKind.antigravitySDK)
                }
                Stepper("Timeout: \(viewModel.settings.defaultTimeoutMinutes) min", value: $viewModel.settings.defaultTimeoutMinutes, in: 5...60, step: 5)
                Stepper("Preview Retention: \(viewModel.settings.previewRetentionDays) days", value: $viewModel.settings.previewRetentionDays, in: 1...30)
            }
        }
        .navigationTitle("Configuration")
    }
}

private struct AboutAgentHubView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section("AgentHub iOS · Phase 1") {
                LabeledContent("Version", value: "1.0 (Phase 1 Foundation)")
                LabeledContent("Architecture", value: "SwiftUI + MVVM")
                LabeledContent("Cloud Worker", value: "Planned (Phase 2–3)")
            }
            Section("Mock Data") {
                Button("Reset Mock Tasks & Conversations", role: .destructive) {
                    Task { await viewModel.resetMockData() }
                }
            }
        }
        .navigationTitle("About AgentHub")
    }
}
