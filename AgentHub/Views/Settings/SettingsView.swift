import SwiftUI

struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel
    @AppStorage("sparkflow.appearance.mode.v2") private var appearanceModeRaw: String = SparkAppearanceMode.indigoDark.rawValue
    @State private var showResetConfirmation = false

    private var environment: AppEnvironment {
        viewModel.environmentRef
    }

    private var appearanceMode: SparkAppearanceMode {
        SparkAppearanceMode(rawValue: appearanceModeRaw) ?? .indigoDark
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 165, topOpacity: 0.42, bottomHeight: 135, showPetals: false) {
            ScrollView {
                VStack(spacing: 16) {
                    profileCard
                    settingsMenuCard

                    Spacer(minLength: 16)

                    Button {
                        showResetConfirmation = true
                    } label: {
                        Text("Sign Out")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.vermilionRed)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.vermilionRed.opacity(0.32), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
                        environment.isPresentingProfileSwitcher = true
                    } label: {
                        Text("Switch Workspace Profile")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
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
                .padding(.bottom, 28)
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
        .confirmationDialog("Sign Out of SparkFlow?", isPresented: $showResetConfirmation) {
            Button("Sign Out", role: .destructive) {
                Task { await environment.signOutAll() }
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
                        Text(environment.workspaceStore.activeProfile?.name ?? "Workspace")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(viewModel.signedInEmail ?? "Supabase authentication required")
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
                    AccountConnectionsView(environment: environment)
                } label: {
                    settingsRow(title: "Workspace Accounts", trailing: environment.workspaceStore.activeAntigravityAccount != nil ? "Connected" : "Setup") {
                        GitHubMarkBadge(size: 24)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    BackendReadinessDetailView(viewModel: viewModel)
                } label: {
                    settingsRow(title: "Cloud & Backend Config", trailing: viewModel.isLiveSupabaseActive ? "Live" : "Offline") {
                        Image(systemName: "server.rack")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.fujiBlue)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    DesktopCompanionStatusView(environment: environment)
                } label: {
                    settingsRow(
                        title: "Desktop Companion & Sync",
                        trailing: environment.workspaceStore.localCloneRequests.filter { $0.status == .pending }.isEmpty
                            ? nil
                            : "\(environment.workspaceStore.localCloneRequests.filter { $0.status == .pending }.count)"
                    ) {
                        Image(systemName: "laptopcomputer.and.arrow.down")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.warmBrown)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    NotificationPreferencesView(store: environment.notificationStore)
                } label: {
                    settingsRow(title: "Notifications", trailing: environment.notificationStore.unreadCount > 0 ? "\(environment.notificationStore.unreadCount)" : nil) {
                        Image(systemName: "bell")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    AIUsageDashboardView(environment: environment)
                } label: {
                    settingsRow(title: "AI Usage & Budget", trailing: "$\(String(format: "%.0f", environment.aiUsageStore.budget.monthlyLimitUSD))") {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.mutedVermilion)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    WidgetSetupGuideView(environment: environment)
                } label: {
                    settingsRow(title: "Widgets & Live Activities", trailing: "9") {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.sakuraPink)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                Menu {
                    ForEach(SparkAppearanceMode.allCases) { option in
                        Button {
                            appearanceModeRaw = option.rawValue
                        } label: {
                            HStack {
                                Text(option.displayLabel)
                                if option == appearanceMode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    settingsRow(title: "Appearance", trailing: appearanceMode.displayLabel) {
                        Image(systemName: appearanceMode == .indigoDark ? "moon.stars.fill" : "sun.max.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.mutedGold)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    PermissionsQueueView(environment: environment)
                } label: {
                    settingsRow(
                        title: "Approvals Gate",
                        trailing: environment.remoteControlStore.pendingPermissionsCount > 0 ? "\(environment.remoteControlStore.pendingPermissionsCount)" : nil
                    ) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.mutedGold)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    UsageControlView(environment: environment)
                } label: {
                    settingsRow(title: "Antigravity Quota & Usage", trailing: nil) {
                        Image(systemName: "gauge.with.dots.needle.33percent")
                            .font(.system(size: 18))
                            .foregroundStyle(AppTheme.sakuraPink)
                    }
                }
                .buttonStyle(.plain)

                Divider().padding(.leading, 54)

                NavigationLink {
                    AboutAgentHubView(viewModel: viewModel)
                } label: {
                    settingsRow(title: "About SparkFlow", trailing: nil) {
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
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section("GitHub Synchronization") {
                LabeledContent("Mode", value: viewModel.isLiveSupabaseActive ? "Live GitHub Sync" : "Sign In Required")
                LabeledContent("Branch Policy", value: "Feature branches only")
                LabeledContent("Main Auto-Merge", value: "Disabled")

                Button {
                    Task { await viewModel.syncGitHubRepositories() }
                } label: {
                    Label("Sync GitHub Repositories", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(viewModel.isBusy)
            }
            Section("Security Policy") {
                Text("GitHub App installation tokens and OAuth secrets remain strictly server-side in Supabase Edge Functions and the cloud worker.")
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
            Section("Supabase Connection") {
                TextField("https://your-project.supabase.co", text: $viewModel.settings.supabaseProjectURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("Supabase Publishable / Anon Key", text: $viewModel.settings.supabaseAnonKeyPlaceholder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                LabeledContent("Mode", value: viewModel.isLiveSupabaseActive ? "Live Supabase Active" : (viewModel.settings.isSupabaseConfigured ? "Configured (Sign In Required)" : "Not Configured"))
            }

            Section("Supabase Auth") {
                if let email = viewModel.signedInEmail {
                    LabeledContent("Signed In As", value: email)
                    Button("Sign Out", role: .destructive) {
                        Task { await viewModel.signOutAndReset() }
                    }
                } else {
                    TextField("Email", text: $viewModel.authEmail)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                    SecureField("Password", text: $viewModel.authPassword)

                    HStack {
                        Button("Sign In") {
                            Task { await viewModel.signIn() }
                        }
                        .disabled(!viewModel.settings.isSupabaseConfigured || viewModel.authEmail.isEmpty || viewModel.authPassword.isEmpty || viewModel.isBusy)

                        Spacer()

                        Button("Sign Up") {
                            Task { await viewModel.signUp() }
                        }
                        .disabled(!viewModel.settings.isSupabaseConfigured || viewModel.authEmail.isEmpty || viewModel.authPassword.isEmpty || viewModel.isBusy)
                    }
                }

                if let err = viewModel.authErrorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(AppTheme.danger)
                }
                if let msg = viewModel.statusBannerMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(AppTheme.success)
                }
            }

            Section("Worker Defaults") {
                Picker("Default Provider", selection: $viewModel.settings.defaultProvider) {
                    Text("AntigravitySDKProvider (Primary)").tag(CodingProviderKind.antigravitySDK)
                    Text("GeminiProvider (Secondary)").tag(CodingProviderKind.gemini)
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
            Section {
                HStack(spacing: 14) {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("SparkFlow")
                            .font(.headline)
                        Text("Your AI Coding Agent in Your Pocket")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("SparkFlow iOS") {
                LabeledContent("Edition", value: "Sakura Edition · Multi-Profile Cloud")
                LabeledContent("Architecture", value: "SwiftUI + MVVM")
                LabeledContent("Primary Engine", value: "Google Antigravity SDK")
                LabeledContent("Cloud Runners", value: "GitHub Actions + Docker Worker")
            }
        }
        .navigationTitle("About SparkFlow")
    }
}
