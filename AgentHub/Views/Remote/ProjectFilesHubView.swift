import SwiftUI

struct ProjectFilesHubView: View {
    @Bindable var environment: AppEnvironment
    @State private var selectedWorkspaceID: UUID?
    @State private var diffTask: AgentTask?

    private var workspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var activeWorkspace: CloudWorkspaceRecord? {
        if let selectedWorkspaceID, let match = workspaces.first(where: { $0.id == selectedWorkspaceID }) {
            return match
        }
        if let envID = environment.selectedWorkspaceID, let match = workspaces.first(where: { $0.id == envID }) {
            return match
        }
        return workspaces.first(where: { $0.isFocusedWindow == true }) ?? workspaces.first(where: { $0.isEffectivelyLiveOpen }) ?? workspaces.first
    }

    private var workspaceTasksWithDiffs: [AgentTask] {
        guard let ws = activeWorkspace else { return environment.taskService.tasks.filter { !$0.changedFiles.isEmpty } }
        return environment.taskService.tasks.filter { task in
            !task.changedFiles.isEmpty && (
                task.localWorkspaceID == ws.id
                || task.windowID == ws.shortWindowID
                || task.localWorkspacePath?.caseInsensitiveCompare(ws.workspacePath) == .orderedSame
            )
        }
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 165, topOpacity: 0.42, bottomHeight: 130) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !workspaces.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(workspaces) { ws in
                                    let chosen = ws.id == activeWorkspace?.id
                                    Button(ws.displayName) {
                                        selectedWorkspaceID = ws.id
                                        environment.selectedWorkspaceID = ws.id
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(chosen ? AppTheme.softWhite : AppTheme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(chosen ? AppTheme.deepIndigo : AppTheme.cardBackground, in: Capsule())
                                    .overlay(Capsule().strokeBorder(chosen ? AppTheme.mutedGold : AppTheme.hairlineBorder, lineWidth: 1))
                                }
                            }
                        }
                    }

                    if let ws = activeWorkspace {
                        editorAndAgentSignalsCard(ws)
                        filesystemChangesCard(ws)
                    } else {
                        SectionCard(padding: 16) {
                            Text("No local workspaces discovered yet. Connect a GitHub repository or start your Windows host.")
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                    }

                    if !workspaceTasksWithDiffs.isEmpty {
                        diffReportsSection
                    }

                    if !environment.repositories.isEmpty {
                        githubExplorersSection
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .refreshable {
                await environment.reloadActiveWorkspaceData()
            }
        }
        .navigationTitle("Workspace Files")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $diffTask) { task in
            NavigationStack {
                CodeDiffView(task: task)
            }
        }
        .task {
            if selectedWorkspaceID == nil {
                selectedWorkspaceID = environment.selectedWorkspaceID
            }
            await environment.reloadActiveWorkspaceData()
        }
    }

    private func editorAndAgentSignalsCard(_ ws: CloudWorkspaceRecord) -> some View {
        SectionCard(padding: 14, goldBorder: ws.isEffectivelyLiveOpen) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(ws.displayName)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Text(ws.shortWindowID)
                        .font(AppTheme.monoFont(size: 11))
                        .foregroundStyle(AppTheme.mutedGold)
                }

                Text(ws.workspacePath)
                    .font(AppTheme.monoFont(size: 11))
                    .foregroundStyle(AppTheme.textSecondary)

                Divider()

                signalRow(
                    title: "IDE Active Editor Tab",
                    value: ws.activeEditorFile ?? "Unavailable (no verified focused IDE window tab reported)",
                    available: ws.activeEditorFile != nil
                )
                signalRow(
                    title: "Agent Tool File Access",
                    value: ws.lastAgentFile.map { "\($0) · \(ws.lastAgentAction ?? "accessed")" } ?? "No ACP file access recorded yet",
                    available: ws.lastAgentFile != nil
                )
                signalRow(
                    title: "Latest Filesystem Change",
                    value: ws.recentlyModifiedFile ?? "No recent filesystem modification detected",
                    available: ws.recentlyModifiedFile != nil
                )
            }
        }
    }

    private func filesystemChangesCard(_ ws: CloudWorkspaceRecord) -> some View {
        let changed = ws.changedFilesSummary ?? []
        let events = ws.recentFileEvents ?? []

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Working Tree & Live File Events")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)

                if changed.isEmpty && events.isEmpty {
                    Text("Working tree is clean and no recent filesystem events are queued.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                } else {
                    ForEach(changed.prefix(12)) { item in
                        HStack(spacing: 8) {
                            Text(item.status)
                                .font(AppTheme.monoFont(size: 11, weight: .bold))
                                .foregroundStyle(AppTheme.vermilionRed)
                                .frame(width: 24, alignment: .leading)
                            Text(item.path)
                                .font(AppTheme.monoFont(size: 12))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                    if !events.isEmpty {
                        Divider()
                        ForEach(events.prefix(10)) { evt in
                            HStack(spacing: 6) {
                                Text(evt.action.uppercased())
                                    .font(AppTheme.monoFont(size: 9.5, weight: .bold))
                                    .foregroundStyle(evt.source == "acp" ? AppTheme.vermilionRed : AppTheme.fujiBlue)
                                Text(evt.filePath)
                                    .font(AppTheme.monoFont(size: 11))
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(evt.source)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                        }
                    }
                }
            }
        }
    }

    private var diffReportsSection: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Task Diffs")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)

                ForEach(workspaceTasksWithDiffs.prefix(5)) { task in
                    Button {
                        diffTask = task
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("#\(task.displayNumber) · \(task.title)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                    .lineLimit(1)
                                Text("\(task.changedFiles.count) modified file(s)")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        .padding(9)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var githubExplorersSection: some View {
        SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Browse Connected GitHub Repositories")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.textPrimary)

                ForEach(environment.repositories) { repo in
                    NavigationLink {
                        ProjectFileExplorerView(environment: environment, repository: repo)
                    } label: {
                        HStack(spacing: 10) {
                            GitHubMarkBadge(size: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(repo.fullName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text(repo.defaultBranch)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textMuted)
                        }
                        .padding(9)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func signalRow(title: String, value: String, available: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(AppTheme.textMuted)
            Text(value)
                .font(available ? AppTheme.monoFont(size: 11.5) : .caption2)
                .foregroundStyle(available ? AppTheme.textPrimary : AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
