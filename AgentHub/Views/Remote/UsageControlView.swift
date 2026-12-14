import SwiftUI

struct UsageControlView: View {
    @Bindable var environment: AppEnvironment

    @State private var isShowingConnections = false
    @State private var isShowingCompanion = false
    @State private var actionFeedback: String?

    private var activeAntigravity: AntigravityAccount? {
        environment.workspaceStore.activeAntigravityAccount
    }

    private var latestTelemetryTask: AgentTask? {
        environment.taskService.tasks.first(where: { $0.lastUsageSnapshot != nil || $0.antigravityTier != nil })
            ?? environment.taskService.tasks.first
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 170, opacity: 0.4)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    googleAccountCard
                    googleQuotaSection
                    sparkFlowTaskStatsSection
                    sessionManagementSection
                    connectionsAndSignOutSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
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
        .task {
            await environment.reloadActiveWorkspaceData()
        }
    }

    private var googleAccountCard: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activeAntigravity?.label ?? "Google Antigravity Account")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(activeAntigravity?.accountIdentity ?? "Sign in via `agy login --no-browser` on your cloud VM")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    let connected = activeAntigravity?.authStatus == .connected
                    Text(connected ? "Connected" : (activeAntigravity?.authStatus.displayLabel ?? "Not Linked"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(connected ? AppTheme.success : AppTheme.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((connected ? AppTheme.success : AppTheme.warning).opacity(0.14), in: Capsule())
                }

                if let tier = latestTelemetryTask?.antigravityTier ?? latestTelemetryTask?.lastUsageSnapshot?.tier?.name {
                    HStack {
                        Text("Subscription Tier:")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(tier)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                        if let model = latestTelemetryTask?.lastUsageSnapshot?.model {
                            Text("· \(model)")
                                .font(.caption.monospaced())
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            }
        }
    }

    private var googleQuotaSection: some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Official Google Quota & Rate Limits")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)

                if let windows = latestTelemetryTask?.lastUsageSnapshot?.quotaSnapshots, !windows.isEmpty {
                    ForEach(windows) { window in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(window.window)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                if let reset = window.resetAt {
                                    Text("Resets: \(reset)")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                            }
                            Spacer()
                            Text(window.remaining)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(AppTheme.inkBlack)
                        }
                        .padding(10)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                } else {
                    Text(environment.aiUsageStore.antigravityUsage.rateLimitStatus)
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    Text("Quota percentages are shown strictly when reported by the official Antigravity runtime (`agy usage`). SparkFlow never invents quota figures.")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }

                if let turn = latestTelemetryTask?.lastUsageSnapshot?.turnUsage, let total = turn.totalTokens {
                    HStack {
                        Text("Latest ACP Turn Telemetry")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        Text("\(total) tokens (in: \(turn.inputTokens ?? 0), out: \(turn.outputTokens ?? 0))")
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.textPrimary)
                    }
                }
            }
        }
    }

    private var sparkFlowTaskStatsSection: some View {
        let tasks = environment.taskService.tasks
        let activeCount = tasks.filter { $0.status.isActiveExecution }.count
        let completedCount = tasks.filter { $0.status == .completed || $0.status == .reviewRequired || $0.status == .prCreated }.count

        return SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("SparkFlow Session Statistics")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)

                HStack(spacing: 12) {
                    statTile(title: "Total Tasks", value: "\(tasks.count)")
                    statTile(title: "Active", value: "\(activeCount)")
                    statTile(title: "Ready / Done", value: "\(completedCount)")
                }

                if let recordedTokens = environment.aiUsageStore.antigravityUsage.apiTokensUsed {
                    Text("Recorded runtime tokens across sessions: \(recordedTokens)")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Text("SparkFlow task statistics are tracked separately from Google's official subscription quota.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textMuted)
            }
        }
    }

    private var sessionManagementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sessions & Controls")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if let actionFeedback {
                Text(actionFeedback)
                    .font(.caption)
                    .foregroundStyle(AppTheme.success)
            }

            if environment.taskService.tasks.isEmpty {
                SectionCard {
                    Text("No sessions recorded yet.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
            } else {
                ForEach(environment.taskService.tasks.prefix(10)) { task in
                    SectionCard {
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
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    isShowingConnections = true
                } label: {
                    HStack {
                        Label("Manage Antigravity & GitHub Connections", systemImage: "link")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(AppTheme.textPrimary)

                Divider()

                Button {
                    isShowingCompanion = true
                } label: {
                    HStack {
                        Label("Desktop Companion (Optional Local Sync)", systemImage: "laptopcomputer")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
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
                .foregroundStyle(AppTheme.inkBlack)
            Text(title)
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
