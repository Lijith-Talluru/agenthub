import SwiftUI

struct AccountConnectionsView: View {
    @Bindable var environment: AppEnvironment

    @State private var agLabel: String = ""
    @State private var agAuthMode: AntigravityAuthMode = .agyCliSession
    @State private var agIdentityEmail: String = ""
    @State private var agSecret: String = ""
    @State private var showConnectAgSheet = false

    @State private var ghMode: GitHubConnectionMode = .fineGrainedPat
    @State private var ghToken: String = ""
    @State private var showConnectGhSheet = false

    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 150, opacity: 0.35)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let profile = environment.workspaceStore.activeProfile {
                        SectionCard {
                            HStack(spacing: 12) {
                                Image("AppMascotLogo")
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Active Workspace: \(profile.name)")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text("Accounts below are isolated strictly to this workspace profile.")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                Spacer()
                            }
                        }
                    }

                    if let statusMessage {
                        Text(statusMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.success)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.danger)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    antigravitySection
                    githubSection
                }
                .padding(18)
            }
        }
        .navigationTitle("Workspace Accounts")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showConnectAgSheet) {
            connectAntigravitySheet
        }
        .sheet(isPresented: $showConnectGhSheet) {
            connectGitHubSheet
        }
        .task {
            await environment.workspaceStore.loadAccountsForActiveProfile()
        }
    }

    private var antigravitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Google Antigravity Accounts")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button {
                    agLabel = ""
                    agIdentityEmail = ""
                    agSecret = ""
                    errorMessage = nil
                    showConnectAgSheet = true
                } label: {
                    Label("Connect", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                }
                .tint(AppTheme.mutedVermilion)
            }

            if environment.workspaceStore.antigravityAccounts.isEmpty {
                SakuraEmptyStateView(
                    title: "Connect your Antigravity account to begin.",
                    message: "Each workspace profile encrypts and isolates its own Antigravity credentials on the server.",
                    actionTitle: "Connect Antigravity Account"
                ) {
                    showConnectAgSheet = true
                }
            } else {
                ForEach(environment.workspaceStore.antigravityAccounts) { acct in
                    SectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                AntigravityBrandMark(size: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(acct.label)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text("\(acct.authMode.displayName) · \(acct.accountIdentity)")
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                Spacer()
                                Text(acct.authStatus.displayLabel)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        acct.authStatus == .connected ? AppTheme.successSoft : AppTheme.dangerSoft,
                                        in: Capsule()
                                    )
                                    .foregroundStyle(
                                        acct.authStatus == .connected ? AppTheme.success : AppTheme.danger
                                    )
                            }

                            if let lastErr = acct.lastError, !lastErr.isEmpty {
                                Text(lastErr)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.danger)
                            }

                            HStack(spacing: 10) {
                                Button("Check Status") {
                                    Task {
                                        isBusy = true
                                        defer { isBusy = false }
                                        do {
                                            let valid = try await environment.workspaceStore.validateAntigravity(accountID: acct.id)
                                            statusMessage = valid ? "\(acct.label) session verified." : "\(acct.label) needs reconnection."
                                        } catch {
                                            errorMessage = error.localizedDescription
                                        }
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)

                                Button("Set Default") {
                                    Task {
                                        try? await environment.workspaceStore.setDefaultAntigravity(accountID: acct.id)
                                        statusMessage = "Default Antigravity account updated."
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.bordered)

                                Spacer()

                                Button("Disconnect", role: .destructive) {
                                    Task {
                                        try? await environment.workspaceStore.disconnectAntigravity(accountID: acct.id)
                                        statusMessage = "\(acct.label) disconnected and secret purged."
                                    }
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }
            }
        }
    }

    private var githubSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("GitHub Connections")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button {
                    ghToken = ""
                    errorMessage = nil
                    showConnectGhSheet = true
                } label: {
                    Label("Connect", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.semibold))
                }
                .tint(AppTheme.mutedVermilion)
            }

            if environment.workspaceStore.githubConnections.isEmpty {
                SakuraEmptyStateView(
                    title: "Connect a GitHub account to get started.",
                    message: "Only repositories accessible to this profile's GitHub connection are synced and shown.",
                    actionTitle: "Connect GitHub Account"
                ) {
                    showConnectGhSheet = true
                }
            } else {
                ForEach(environment.workspaceStore.githubConnections) { conn in
                    SectionCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                GitHubMarkBadge(size: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("@\(conn.githubAccountLogin)")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text(conn.connectionMode.displayName)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                Spacer()
                                Text(conn.authStatus.displayLabel)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(conn.authStatus == .connected ? AppTheme.successSoft : AppTheme.dangerSoft, in: Capsule())
                                    .foregroundStyle(conn.authStatus == .connected ? AppTheme.success : AppTheme.danger)
                            }

                            HStack(spacing: 10) {
                                Button("Sync Repos") {
                                    Task {
                                        isBusy = true
                                        defer { isBusy = false }
                                        do {
                                            let repos = try await environment.repositoryService.refreshRepositories()
                                            statusMessage = "Synced \(repos.count) repositories for @\(conn.githubAccountLogin)."
                                        } catch {
                                            errorMessage = error.localizedDescription
                                        }
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .buttonStyle(.borderedProminent)
                                .tint(AppTheme.inkButton)

                                Spacer()

                                Button("Disconnect", role: .destructive) {
                                    Task {
                                        try? await environment.workspaceStore.disconnectGitHub(connectionID: conn.id)
                                        statusMessage = "Disconnected @\(conn.githubAccountLogin)."
                                    }
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }
                    }
                }
            }
        }
    }

    private var connectAntigravitySheet: some View {
        NavigationStack {
            Form {
                Section("Account Label") {
                    TextField("e.g. Personal AI Studio or Work Vertex", text: $agLabel)
                }
                Section("Authentication Mode") {
                    Picker("Mode", selection: $agAuthMode) {
                        ForEach(AntigravityAuthMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    Text(agAuthMode.helperNote)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                if agAuthMode.requiresSecretInput {
                    Section("Server-Encrypted Credential") {
                        SecureField(agAuthMode == .geminiApiKey ? "Paste AIza... key from AI Studio" : "Paste API key or ADC JSON", text: $agSecret)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("Encrypted server-side with AES-256-GCM before storage. Never cached in iOS or logs.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                } else {
                    Section("Persistent Worker Host (`agy login`)") {
                        TextField("Google Account email (optional, e.g. you@gmail.com)", text: $agIdentityEmail)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.emailAddress)
                        Text("Sign in natively on your persistent cloud VM or always-on host via `agy login --no-browser`. SparkFlow never extracts or uploads OAuth tokens from your OS keyring.")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
            }
            .navigationTitle("Connect Antigravity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showConnectAgSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isBusy ? "Verifying..." : "Verify & Connect") {
                        Task {
                            isBusy = true
                            errorMessage = nil
                            defer { isBusy = false }
                            do {
                                try await environment.workspaceStore.connectAntigravity(
                                    label: agLabel,
                                    authMode: agAuthMode,
                                    secret: agAuthMode.requiresSecretInput ? agSecret : "",
                                    accountIdentity: agAuthMode.requiresSecretInput ? nil : (agIdentityEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : agIdentityEmail.trimmingCharacters(in: .whitespacesAndNewlines))
                                )
                                agSecret = ""
                                agIdentityEmail = ""
                                showConnectAgSheet = false
                                statusMessage = agAuthMode.requiresSecretInput
                                    ? "Antigravity account verified & encrypted."
                                    : "Antigravity CLI host profile saved. Run `agy login --no-browser` on your persistent worker if not yet online."
                            } catch {
                                errorMessage = error.localizedDescription
                                showConnectAgSheet = false
                            }
                        }
                    }
                    .disabled(
                        agLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        (agAuthMode.requiresSecretInput && agSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ||
                        isBusy
                    )
                }
            }
        }
    }

    private var connectGitHubSheet: some View {
        NavigationStack {
            Form {
                Section("GitHub Connection Method") {
                    Picker("Method", selection: $ghMode) {
                        ForEach(GitHubConnectionMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }
                Section("GitHub Token") {
                    SecureField("github_pat_... or gho_...", text: $ghToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Verified live against GitHub API and encrypted per workspace profile.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }
            }
            .navigationTitle("Connect GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showConnectGhSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isBusy ? "Verifying..." : "Verify & Connect") {
                        Task {
                            isBusy = true
                            errorMessage = nil
                            defer { isBusy = false }
                            do {
                                try await environment.workspaceStore.connectGitHub(mode: ghMode, token: ghToken)
                                ghToken = ""
                                _ = try? await environment.repositoryService.refreshRepositories()
                                showConnectGhSheet = false
                                statusMessage = "GitHub account verified & repositories synced."
                            } catch {
                                errorMessage = error.localizedDescription
                                showConnectGhSheet = false
                            }
                        }
                    }
                    .disabled(ghToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
                }
            }
        }
    }
}
