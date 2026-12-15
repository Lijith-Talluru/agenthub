import SwiftUI

struct PermissionsQueueView: View {
    @Bindable var environment: AppEnvironment
    @State private var selectedWindowFilterID: UUID?

    private var store: RemoteControlStore {
        environment.remoteControlStore
    }

    private var workspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var selectedWorkspace: CloudWorkspaceRecord? {
        guard let selectedWindowFilterID else { return nil }
        return workspaces.first(where: { $0.id == selectedWindowFilterID })
    }

    private var filteredPending: [PermissionRequestItem] {
        guard let ws = selectedWorkspace else { return store.pendingPermissions }
        return store.pendingPermissions(for: ws, tasks: environment.taskService.tasks)
    }

    private var filteredDecided: [PermissionRequestItem] {
        guard let ws = selectedWorkspace else { return store.decidedPermissions }
        return store.decidedPermissions.filter { store.belongs($0, to: ws, tasks: environment.taskService.tasks) }
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 170, topOpacity: 0.42, bottomHeight: 135) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerCard
                    windowFilterBar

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
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .refreshable {
                await store.refresh(profileID: environment.workspaceStore.activeProfile?.id)
            }
        }
        .navigationTitle("Approvals")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if selectedWindowFilterID == nil {
                selectedWindowFilterID = environment.selectedWorkspaceID
            }
            await store.refresh(profileID: environment.workspaceStore.activeProfile?.id)
        }
        .onChange(of: environment.highlightedPermissionID) { _, permID in
            if let permID,
               let req = store.permissionRequests.first(where: { $0.id == permID }),
               let wsID = req.localWorkspaceID {
                selectedWindowFilterID = wsID
            }
        }
    }

    private var windowFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                windowFilterChip(title: "All Windows (\(store.pendingPermissionsCount))", selected: selectedWindowFilterID == nil) {
                    selectedWindowFilterID = nil
                }
                ForEach(workspaces) { ws in
                    let count = store.pendingPermissions(for: ws, tasks: environment.taskService.tasks).count
                    if ws.isEffectivelyLiveOpen || count > 0 || ws.id == selectedWindowFilterID {
                        windowFilterChip(
                            title: count > 0 ? "\(ws.displayName) (\(count))" : ws.displayName,
                            selected: selectedWindowFilterID == ws.id
                        ) {
                            selectedWindowFilterID = ws.id
                            environment.selectedWorkspaceID = ws.id
                        }
                    }
                }
            }
        }
    }

    private func windowFilterChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? .white : AppTheme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? AppTheme.inkButton : Color.white.opacity(0.92), in: Capsule())
                .overlay(Capsule().strokeBorder(selected ? AppTheme.inkButton : AppTheme.hairlineBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var headerCard: some View {
        SectionCard(padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.mutedVermilion)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Antigravity Permission Gate")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Commands and sensitive edits wait here until you tap ACCEPT or REJECT.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var pendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pending (\(filteredPending.count))")
                .font(.headline.weight(.semibold))
                .foregroundStyle(AppTheme.textPrimary)

            if filteredPending.isEmpty {
                SectionCard(padding: 14) {
                    HStack(spacing: 12) {
                        Image("AppMascotLogo")
                            .resizable()
                            .scaledToFill()
                            .frame(width: 38, height: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(AppTheme.softGold.opacity(0.6), lineWidth: 1)
                            )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("All clear")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("When Antigravity asks to run a shell command or edit protected files, the exact action and risk level appear here.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }
                }
            } else {
                ForEach(filteredPending) { req in
                    pendingPermissionCard(req)
                }
            }
        }
    }

    private func pendingPermissionCard(_ req: PermissionRequestItem) -> some View {
        let matchedTask = environment.taskService.tasks.first(where: { $0.id == req.taskID })
        let matchedWorkspace = req.localWorkspaceID.flatMap { id in workspaces.first(where: { $0.id == id }) }
            ?? workspaces.first(where: { store.belongs(req, to: $0, tasks: environment.taskService.tasks) })
        let projectDisplay = req.projectName ?? matchedWorkspace?.displayName ?? matchedTask?.repositoryName ?? "Workspace"
        let windowDisplay = req.windowID ?? matchedWorkspace?.shortWindowID ?? matchedTask?.windowID
        let pathDisplay = req.workspacePath ?? matchedWorkspace?.workspacePath ?? matchedTask?.localWorkspacePath
        let sessionDisplay = req.acpSessionID ?? matchedTask?.antigravitySessionID
        let isHighlighted = environment.highlightedPermissionID == req.id

        return SectionCard(padding: 15, goldBorder: true) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(req.toolName, systemImage: "terminal.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Text("PENDING")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(AppTheme.deepIndigo)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(AppTheme.champagneGold, in: Capsule())
                    riskBadge(req.riskLevel)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(projectDisplay)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                        if let windowDisplay {
                            Text("· \(windowDisplay)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        if let sessionDisplay {
                            Text("· ACP \(String(sessionDisplay.prefix(8)))")
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.fujiBlue)
                        }
                        Spacer()
                        Text(req.createdAt.formatted(date: .omitted, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textMuted)
                    }
                    if let pathDisplay, !pathDisplay.isEmpty {
                        Text(pathDisplay)
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                    if let matchedTask {
                        Text("Session #\(matchedTask.displayNumber) · \(matchedTask.title)")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isHighlighted ? AppTheme.softBlush : AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))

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
                        Text("Affected Files & Directories")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(AppTheme.textMuted)
                        ForEach(req.affectedFiles, id: \.self) { filePath in
                            Text(filePath)
                                .font(.caption2.monospaced())
                                .foregroundStyle(AppTheme.textPrimary)
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task {
                            await store.decidePermission(
                                id: req.id,
                                decision: .rejected,
                                taskID: req.taskID,
                                windowID: req.windowID ?? matchedWorkspace?.shortWindowID,
                                acpSessionID: req.acpSessionID ?? matchedTask?.antigravitySessionID
                            )
                        }
                    } label: {
                        Text(store.isMutating ? "Sending…" : "Reject")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.mutedVermilion)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(AppTheme.softBlush, in: Capsule())
                            .overlay(Capsule().strokeBorder(AppTheme.mutedVermilion.opacity(0.45), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isMutating)
                    .accessibilityLabel("Reject permission \(req.actionTitle)")

                    Button {
                        Task {
                            await store.decidePermission(
                                id: req.id,
                                decision: .accepted,
                                taskID: req.taskID,
                                windowID: req.windowID ?? matchedWorkspace?.shortWindowID,
                                acpSessionID: req.acpSessionID ?? matchedTask?.antigravitySessionID
                            )
                        }
                    } label: {
                        Text(store.isMutating ? "Sending…" : "Approve")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(AppTheme.inkButton, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isMutating)
                    .accessibilityLabel("Approve permission \(req.actionTitle)")
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !filteredDecided.isEmpty {
                Text("Decision History")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)

                ForEach(filteredDecided.prefix(20)) { req in
                    SectionCard(padding: 13) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: req.status == .accepted ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(req.status == .accepted ? AppTheme.success : AppTheme.vermilionRed)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("\(req.toolName) · \(req.actionTitle)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Spacer()
                                    Text(req.status.displayLabel)
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(req.status == .accepted ? AppTheme.success : AppTheme.vermilionRed)
                                }
                                if let cmd = req.commandLine {
                                    Text(cmd)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(AppTheme.textSecondary)
                                        .lineLimit(2)
                                }
                                if let decidedAt = req.decidedAt {
                                    Text("Decided \(decidedAt.formatted(date: .abbreviated, time: .shortened))")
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
        case .low: AppTheme.sakuraSuccess
        case .medium: AppTheme.warning
        case .high, .critical: AppTheme.mutedVermilion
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
            .foregroundStyle(isError ? AppTheme.mutedVermilion : AppTheme.success)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isError ? AppTheme.dangerSoft : AppTheme.successSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
