import SwiftUI

struct DesktopCompanionStatusView: View {
    let environment: AppEnvironment
    @State private var isRefreshing = false

    private var store: WorkspaceStore {
        environment.workspaceStore
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SakuraTopWatermark(subtitle: "Desktop Companion & Workspaces")

                if isRefreshing {
                    PawLoadingView(size: 52, label: "Checking laptop sync state...")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Pending Laptop Clones (\(store.localCloneRequests.count))", systemImage: "laptopcomputer.and.arrow.down")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)

                        if store.localCloneRequests.isEmpty {
                            Text("No pending clone requests. Creating a project from iPhone queues one automatically for confirmation on your Windows or Mac laptop.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        } else {
                            ForEach(store.localCloneRequests) { req in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(req.repoFullName)
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text(req.status.displayLabel)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(AppTheme.softBlush, in: Capsule())
                                    }
                                    if let path = req.localPath {
                                        Text("Local: \(path)")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(AppTheme.textSecondary)
                                    } else {
                                        Text("Suggested folder: \(req.targetFolderSuggestion) · Waiting for companion confirmation")
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.textMuted)
                                    }
                                    if let err = req.errorMessage {
                                        Text(err)
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.danger)
                                    }
                                    if req.status == .pending {
                                        Button("Dismiss Request") {
                                            Task { await store.dismissCloneRequest(req.id) }
                                        }
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.mutedVermilion)
                                    }
                                }
                                .padding(10)
                                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Companion Bidirectional Sync (\(store.companionSyncEvents.count))", systemImage: "arrow.triangle.2.circlepath.circle")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)

                        if store.companionSyncEvents.isEmpty {
                            Text("No Desktop Companion heartbeats recorded for this profile yet.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                            Text("Run `node desktop-companion/src/cli.mjs login && node desktop-companion/src/cli.mjs daemon` on Windows or macOS.")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.warmBrown)
                        } else {
                            ForEach(store.companionSyncEvents) { ev in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(ev.deviceName)
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        Text(ev.syncStatus.displayLabel)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(ev.syncStatus == .conflict || ev.syncStatus == .dirtyUncommitted ? AppTheme.mutedVermilion : AppTheme.sakuraSuccess)
                                    }
                                    Text("\(ev.branch) · \(ev.localPath)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AppTheme.textSecondary)
                                    if !ev.conflictFiles.isEmpty {
                                        Text("Conflicts: \(ev.conflictFiles.joined(separator: ", "))")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(AppTheme.danger)
                                    }
                                    Text("Seen \(ev.lastSeenAt.formatted(.relative(presentation: .named)))")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                                .padding(10)
                                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Cloud Workspaces (\(store.cloudWorkspaces.count))", systemImage: "cloud.fill")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(AppTheme.inkBlack)

                        if store.cloudWorkspaces.isEmpty {
                            Text("No persistent cloud workspaces registered yet.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        } else {
                            ForEach(store.cloudWorkspaces) { cw in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cw.workspacePath)
                                            .font(.caption.monospaced().weight(.semibold))
                                        Text("Branch: \(cw.currentBranch) · Active \(cw.lastActiveAt.formatted(.relative(presentation: .named)))")
                                            .font(.caption2)
                                            .foregroundStyle(AppTheme.textMuted)
                                    }
                                    Spacer()
                                    Text(cw.status)
                                        .font(.caption2.weight(.bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(AppTheme.softBlush, in: Capsule())
                                }
                                .padding(10)
                                .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(AppTheme.canvasBackground)
        .navigationTitle("Workspaces & Laptop Sync")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            isRefreshing = true
            await store.loadCompanionStateForActiveProfile()
            isRefreshing = false
        }
        .task {
            await store.loadCompanionStateForActiveProfile()
        }
    }
}
