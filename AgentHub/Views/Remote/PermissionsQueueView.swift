import SwiftUI

struct PermissionsQueueView: View {
    @Bindable var environment: AppEnvironment

    private var store: RemoteControlStore {
        environment.remoteControlStore
    }

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 170, opacity: 0.4)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerCard

                    if let msg = store.statusMessage {
                        banner(msg, isError: false)
                    }
                    if let err = store.errorMessage {
                        banner(err, isError: true)
                    }

                    pendingSection
                    historySection
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .refreshable {
                await store.refresh(profileID: environment.workspaceStore.activeProfile?.id)
            }
        }
        .navigationTitle("Permissions")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.refresh(profileID: environment.workspaceStore.activeProfile?.id)
        }
    }

    private var headerCard: some View {
        SectionCard {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title2)
                    .foregroundStyle(AppTheme.mutedVermilion)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Live Antigravity Permissions")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Actions requiring confirmation remain paused until you tap ACCEPT or REJECT.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var pendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pending Requests (\(store.pendingPermissionsCount))")
                .font(.headline)
                .foregroundStyle(AppTheme.textPrimary)

            if store.pendingPermissions.isEmpty {
                SectionCard {
                    HStack(spacing: 12) {
                        Image("AppMascotLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("No pending permission requests")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("When Antigravity needs permission to run commands or modify sensitive files, the exact command and affected files will appear here.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            } else {
                ForEach(store.pendingPermissions) { req in
                    pendingPermissionCard(req)
                }
            }
        }
    }

    private func pendingPermissionCard(_ req: PermissionRequestItem) -> some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(req.toolName, systemImage: "terminal.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    riskBadge(req.riskLevel)
                }

                Text(req.actionTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(AppTheme.textPrimary)

                if let cmd = req.commandLine, !cmd.isEmpty {
                    Text(cmd)
                        .font(.caption.monospaced())
                        .foregroundStyle(AppTheme.consoleText)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if let argsSummary = req.argumentsSummary, !argsSummary.isEmpty {
                    Text(argsSummary)
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppTheme.textSecondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if !req.affectedFiles.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Affected Files")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.textMuted)
                        ForEach(req.affectedFiles, id: \.self) { filePath in
                            Text(filePath)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Button {
                        Task {
                            await store.decidePermission(id: req.id, decision: .rejected)
                        }
                    } label: {
                        Text("REJECT")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.danger)
                    .disabled(store.isMutating)

                    Button {
                        Task {
                            await store.decidePermission(id: req.id, decision: .accepted)
                        }
                    } label: {
                        Text("ACCEPT")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.success)
                    .disabled(store.isMutating)
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.decidedPermissions.isEmpty {
                Text("Decision Audit History")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)

                ForEach(store.decidedPermissions.prefix(20)) { req in
                    SectionCard {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: req.status == .accepted ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(req.status == .accepted ? AppTheme.success : AppTheme.danger)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("\(req.toolName) · \(req.actionTitle)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Spacer()
                                    Text(req.status.displayLabel)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(req.status == .accepted ? AppTheme.success : AppTheme.danger)
                                }
                                if let cmd = req.commandLine {
                                    Text(cmd)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AppTheme.textSecondary)
                                        .lineLimit(2)
                                }
                                if let decidedAt = req.decidedAt {
                                    Text("Decided: \(decidedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func riskBadge(_ risk: PermissionRiskLevel) -> some View {
        let fg: Color = switch risk {
        case .low: AppTheme.success
        case .medium: AppTheme.warning
        case .high, .critical: AppTheme.danger
        }
        let bg: Color = switch risk {
        case .low: AppTheme.successSoft
        case .medium: AppTheme.warningSoft
        case .high, .critical: AppTheme.dangerSoft
        }
        return Text("\(risk.displayLabel) RISK")
            .font(.caption2.weight(.bold))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(bg, in: Capsule())
    }

    private func banner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(isError ? AppTheme.danger : AppTheme.success)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? AppTheme.dangerSoft : AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
