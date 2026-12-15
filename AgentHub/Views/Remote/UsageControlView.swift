import SwiftUI

struct UsageControlView: View {
    @Bindable var environment: AppEnvironment

    @State private var isShowingConnections = false
    @State private var isShowingCompanion = false
    @State private var isShowingProfileManager = false
    @State private var isShowingSettings = false
    @State private var isValidatingAccount = false
    @State private var isRefreshingUsage = false
    @State private var actionFeedback: String?

    private var activeAntigravity: AntigravityAccount? {
        environment.workspaceStore.activeAntigravityAccount
    }

    private var primaryWorker: CloudWorkerRecord? {
        environment.workspaceStore.primaryWorker
    }

    private var latestTelemetryTask: AgentTask? {
        environment.taskService.tasks.first(where: { $0.lastUsageSnapshot != nil || $0.antigravityTier != nil })
            ?? environment.taskService.tasks.first
    }

    private var effectiveQuotaWindows: [AntigravityQuotaWindow] {
        if !environment.aiUsageStore.workerQuotaWindows.isEmpty {
            return environment.aiUsageStore.workerQuotaWindows
        }
        return latestTelemetryTask?.lastUsageSnapshot?.quotaSnapshots ?? []
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 170, topOpacity: 0.42, bottomHeight: 135) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    googleAccountCard
                    googleQuotaSection
                    sparkFlowTaskStatsSection
                    sessionManagementSection
                    connectionsAndSignOutSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .refreshable {
                await environment.reloadActiveWorkspaceData()
            }
        }
        .navigationTitle("Usage")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isShowingConnections) {
            NavigationStack {
                AccountConnectionsView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingCompanion) {
            NavigationStack {
                DesktopCompanionStatusView(environment: environment)
            }
        }
        .sheet(isPresented: $isShowingProfileManager) {
            ProfileSelectionView(environment: environment, allowDismiss: true)
        }
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                SettingsView(viewModel: SettingsViewModel(environment: environment))
            }
        }
        .task {
            await environment.reloadActiveWorkspaceData()
        }
    }

    private var googleAccountCard: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 38, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(AppTheme.softGold.opacity(0.65), lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(activeAntigravity?.label ?? "Google Antigravity")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(activeAntigravity?.accountIdentity ?? "Authenticate via `agy login --no-browser` on your Windows host")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                        if let cliVer = primaryWorker?.capabilities?.agyCliVersion {
                            Text("CLI agy \(cliVer) · Host \(primaryWorker?.name ?? "win-lichi")")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textMuted)
                        }
                    }

                    Spacer()

                    let connected = activeAntigravity?.authStatus == .connected
                    Text(connected ? "Connected" : (activeAntigravity?.authStatus.displayLabel ?? "Not Linked"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(connected ? AppTheme.sakuraSuccess : AppTheme.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((connected ? AppTheme.sakuraSuccess : AppTheme.warning).opacity(0.14), in: Capsule())
                }

                if let tier = latestTelemetryTask?.antigravityTier ?? latestTelemetryTask?.lastUsageSnapshot?.tier?.name {
                    HStack(spacing: 6) {
                        Text("Tier:")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(tier)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                        if let model = latestTelemetryTask?.lastUsageSnapshot?.model {
                            Text("· \(model)")
                                .font(.caption.monospaced())
                                .foregroundStyle(AppTheme.textSecondary)
                                .lineLimit(1)
                        }
                    }
                } else if let worker = primaryWorker {
                    Text("Host: \(worker.name) · Runner: \(worker.capabilities?.runner?.uppercased() ?? "ACP")")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                if let acct = activeAntigravity {
                    HStack {
                        Button(isValidatingAccount ? "Validating…" : "Validate Connection") {
                            Task {
                                isValidatingAccount = true
                                defer { isValidatingAccount = false }
                                let valid = (try? await environment.workspaceStore.validateAntigravity(accountID: acct.id)) ?? false
                                actionFeedback = valid ? "\(acct.accountIdentity) verified on \(primaryWorker?.name ?? "host")." : "Worker offline or session disconnected."
                                await environment.reloadActiveWorkspaceData()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .disabled(isValidatingAccount)

                        Spacer()

                        Button("Accounts") {
                            isShowingConnections = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.mutedVermilion)
                    }
                }
            }
        }
    }

    private var googleQuotaSection: some View {
        let lastSync = environment.aiUsageStore.workerUsageCapturedAt ?? latestTelemetryTask?.lastUsageSnapshot?.capturedAt
        let sourceLabel = primaryWorker?.capabilities?.agyUsage?.source ?? (effectiveQuotaWindows.isEmpty ? "Unavailable" : "agy usage")

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Gemini Models Quota")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Button(isRefreshingUsage ? "Syncing…" : "Refresh") {
                        Task {
                            isRefreshingUsage = true
                            defer { isRefreshingUsage = false }
                            await environment.reloadActiveWorkspaceData()
                        }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                    .disabled(isRefreshingUsage)
                }

                if !effectiveQuotaWindows.isEmpty {
                    ForEach(effectiveQuotaWindows) { window in
                        let pctRemaining = parsePercentageValue(window.remaining)
                        let pctUsed = pctRemaining.map { max(0, min(100, 100 - $0)) }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(window.window)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer()
                                Text(window.remaining)
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(AppTheme.textPrimary)
                                if let pctUsed {
                                    Text("(\(Int(pctUsed.rounded()))% used)")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                            }
                            if let pctRemaining {
                                ProgressView(value: pctRemaining / 100.0)
                                    .tint(pctRemaining > 20 ? AppTheme.sakuraSuccess : AppTheme.mutedVermilion)
                            }
                            if let reset = window.resetAt {
                                Text("Resets: \(reset)")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                        }
                        .padding(10)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                } else {
                    Text(environment.aiUsageStore.antigravityUsage.rateLimitStatus)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    Text("Five-hour and weekly quota figures appear strictly when returned by `agy usage` from your running Windows execution host.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("Other Providers (Claude / GPT)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Unavailable — Not exposed by the connected Antigravity CLI (`agy usage`) runtime.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textSecondary)
                }

                if let turn = latestTelemetryTask?.lastUsageSnapshot?.turnUsage, let total = turn.totalTokens {
                    HStack {
                        Text("Latest Turn Tokens")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Text("\(total) (in: \(turn.inputTokens ?? 0), out: \(turn.outputTokens ?? 0))")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                }

                HStack {
                    Text("Source: \(sourceLabel)")
                    Spacer()
                    if let lastSync {
                        Text("Last sync: \(lastSync)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.textMuted)
            }
        }
    }

    private func parsePercentageValue(_ raw: String) -> Double? {
        let cleaned = raw.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned), value >= 0, value <= 100 else { return nil }
        return value
    }

    private var sparkFlowTaskStatsSection: some View {
        let tasks = environment.taskService.tasks
        let activeCount = tasks.filter { $0.status.isActiveExecution }.count
        let completedCount = tasks.filter { $0.status == .completed || $0.status == .reviewRequired || $0.status == .prCreated }.count

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("SparkFlow Session Statistics")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)

                HStack(spacing: 10) {
                    statTile(title: "Total Tasks", value: "\(tasks.count)")
                    statTile(title: "Active", value: "\(activeCount)")
                    statTile(title: "Ready / Done", value: "\(completedCount)")
                }

                if let recordedTokens = environment.aiUsageStore.antigravityUsage.apiTokensUsed {
                    Text("Recorded runtime tokens: \(recordedTokens)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Text("Tracked separately from Google's official subscription quota.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textMuted)
            }
        }
    }

    private var sessionManagementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sessions & Controls")
                .font(.headline.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)

            if let actionFeedback {
                Text(actionFeedback)
                    .font(.caption)
                    .foregroundStyle(AppTheme.sakuraSuccess)
            }

            if environment.taskService.tasks.isEmpty {
                SectionCard(padding: 14) {
                    Text("No active or previous sessions recorded yet.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ForEach(environment.taskService.tasks.prefix(10)) { task in
                    SectionCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("#\(task.displayNumber) · \(task.title)")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Spacer()
                                StatusBadge(status: task.status, compact: true)
                            }
                            Text("\(task.repositoryName) · \(task.selectedModel)")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                            HStack(spacing: 8) {
                                if task.status.isActiveExecution {
                                    Button("Pause") {
                                        Task {
                                            try? await environment.remoteControlStore.pauseTask(taskID: task.id)
                                            actionFeedback = "Pause requested for #\(task.displayNumber)."
                                            await environment.reloadActiveWorkspaceData()
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                } else if task.status == .paused || task.isPaused {
                                    Button("Resume") {
                                        Task {
                                            try? await environment.remoteControlStore.resumeTask(taskID: task.id)
                                            actionFeedback = "Resuming session #\(task.displayNumber)."
                                            await environment.reloadActiveWorkspaceData()
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(AppTheme.inkButton)
                                }

                                if task.status.canCancel {
                                    Button("Cancel", role: .destructive) {
                                        Task {
                                            _ = try? await environment.taskService.cancelTask(taskID: task.id)
                                            actionFeedback = "Cancelled #\(task.displayNumber)."
                                            await environment.reloadActiveWorkspaceData()
                                        }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var connectionsAndSignOutSection: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    isShowingProfileManager = true
                } label: {
                    HStack {
                        Label("Workspaces & Profiles", systemImage: "person.2.crop.square.stack")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(environment.workspaceStore.activeProfile?.name ?? "")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.textPrimary)

                Divider()

                Button {
                    isShowingConnections = true
                } label: {
                    HStack {
                        Label("Antigravity & GitHub Connections", systemImage: "link")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.textPrimary)

                Divider()

                Button {
                    isShowingCompanion = true
                } label: {
                    HStack {
                        Label("Desktop Companion (Optional Sync)", systemImage: "laptopcomputer")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.textPrimary)

                Divider()

                Button {
                    isShowingSettings = true
                } label: {
                    HStack {
                        Label("App Settings", systemImage: "gearshape")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.textPrimary)

                Divider()

                Button("Sign Out", role: .destructive) {
                    Task { await environment.signOutAll() }
                }
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
            Text(title)
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
