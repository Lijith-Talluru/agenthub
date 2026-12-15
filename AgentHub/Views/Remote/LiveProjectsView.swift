import SwiftUI

enum ProjectsSegment: String, CaseIterable, Identifiable {
    case live = "Live Projects"
    case saved = "Saved Projects"

    var id: String { rawValue }
}

struct LiveProjectsView: View {
    @Bindable var environment: AppEnvironment

    @State private var segment: ProjectsSegment = .live
    @State private var searchText: String = ""
    @State private var promptTargetWorkspace: CloudWorkspaceRecord?
    @State private var promptText: String = ""
    @State private var isSubmittingPrompt = false
    @State private var feedbackMessage: String?
    @State private var errorMessage: String?
    @State private var isShowingCreateProject = false
    @State private var isShowingConnections = false
    @State private var detailTaskID: UUID?
    @State private var pushedWorkspaceID: UUID?

    private var allWorkspaces: [CloudWorkspaceRecord] {
        environment.workspaceStore.cloudWorkspaces
    }

    private var liveWorkspaces: [CloudWorkspaceRecord] {
        allWorkspaces
            .filter { $0.isEffectivelyLiveOpen }
            .sorted { lhs, rhs in
                if (lhs.isFocusedWindow == true) != (rhs.isFocusedWindow == true) {
                    return lhs.isFocusedWindow == true
                }
                return lhs.lastActiveAt > rhs.lastActiveAt
            }
    }

    private var savedWorkspaces: [CloudWorkspaceRecord] {
        allWorkspaces.sorted { $0.lastActiveAt > $1.lastActiveAt }
    }

    private var displayedWorkspaces: [CloudWorkspaceRecord] {
        let base = segment == .live ? liveWorkspaces : savedWorkspaces
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.displayName.lowercased().contains(q)
            || $0.workspacePath.lowercased().contains(q)
            || $0.currentBranch.lowercased().contains(q)
            || ($0.framework?.lowercased().contains(q) ?? false)
        }
    }

    private var filteredRepos: [RepositoryProject] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return environment.repositories }
        return environment.repositories.filter {
            $0.fullName.lowercased().contains(q) || $0.framework.rawValue.lowercased().contains(q)
        }
    }

    var body: some View {
        SakuraScreenScaffold(topHeight: 170, topOpacity: 0.42, bottomHeight: 135) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerSummaryCard

                    Picker("Projects View", selection: $segment) {
                        ForEach(ProjectsSegment.allCases) { tab in
                            let count = tab == .live ? liveWorkspaces.count : savedWorkspaces.count
                            Text("\(tab.rawValue) (\(count))").tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let feedbackMessage {
                        banner(feedbackMessage, isError: false)
                    }
                    if let errorMessage {
                        banner(errorMessage, isError: true)
                    }

                    searchField

                    if displayedWorkspaces.isEmpty {
                        emptyWorkspacesCard
                    } else {
                        ForEach(displayedWorkspaces) { ws in
                            workspaceCard(ws)
                        }
                    }

                    if segment == .saved && !filteredRepos.isEmpty {
                        githubRepositoriesSection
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
        .navigationTitle("Projects")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingCreateProject = true
                } label: {
                    Image(systemName: "folder.badge.plus")
                        .foregroundStyle(AppTheme.champagneGold)
                }
                .accessibilityLabel("Create new project")
            }
        }
        .sheet(isPresented: $isShowingCreateProject) {
            NavigationStack {
                CreateNewProjectView(environment: environment) { created in
                    Task {
                        await environment.reloadActiveWorkspaceData()
                        detailTaskID = created.task.id
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingConnections) {
            NavigationStack {
                AccountConnectionsView(environment: environment)
            }
        }
        .sheet(item: $promptTargetWorkspace) { ws in
            workspacePromptSheet(for: ws)
        }
        .sheet(item: Binding(
            get: { detailTaskID.map { ProjectIdentifiableUUID(id: $0) } },
            set: { detailTaskID = $0?.id }
        )) { wrapped in
            NavigationStack {
                TaskDetailView(environment: environment, taskID: wrapped.id)
            }
        }
        .navigationDestination(item: $pushedWorkspaceID) { wsID in
            WorkspaceWindowControlView(environment: environment, workspaceID: wsID)
        }
        .task {
            if let routeWsID = environment.workspaceControlDestinationID {
                pushedWorkspaceID = routeWsID
                environment.workspaceControlDestinationID = nil
            }
            await environment.reloadActiveWorkspaceData()
        }
        .onChange(of: environment.workspaceControlDestinationID) { _, newID in
            if let newID {
                pushedWorkspaceID = newID
                environment.workspaceControlDestinationID = nil
            }
        }
    }

    private var headerSummaryCard: some View {
        let worker = environment.workspaceStore.primaryWorker
        let ideRunning = worker?.capabilities?.ideRunning ?? false

        return SectionCard(padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Antigravity Workspaces", systemImage: "macwindow.on.rectangle")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Spacer()
                    Text(ideRunning ? "IDE Running" : (worker?.isRecentlyReachable == true ? "Host Standby" : "Host Offline"))
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ideRunning ? AppTheme.sakuraSuccess : AppTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((ideRunning ? AppTheme.successSoft : AppTheme.subtleSurface), in: Capsule())
                }

                HStack(spacing: 10) {
                    projectStatPill(label: "Live Open", value: "\(liveWorkspaces.count)", highlight: !liveWorkspaces.isEmpty)
                    projectStatPill(label: "Saved", value: "\(savedWorkspaces.count)", highlight: false)
                    projectStatPill(label: "GitHub Repos", value: "\(environment.repositories.count)", highlight: false)
                }

                Text("Opening a folder in Antigravity IDE on Windows automatically adds it to Live Projects. Closing that window moves it cleanly to Saved Projects without deleting files or history.")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(AppTheme.textMuted)
            TextField("Filter by project, Windows path, or branch…", text: $searchText)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(AppTheme.cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private var emptyWorkspacesCard: some View {
        SectionCard(padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image("AppMascotLogo")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(segment == .live ? "No Open Antigravity Windows" : "No Saved Projects Yet")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text(segment == .live
                             ? "Open a project folder in Antigravity IDE on Windows (or start a cloud task) and it will appear here automatically."
                             : "Start your Windows host worker (`windows-host.mjs`) or create a new project from SparkFlow.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }

                if segment == .live && !savedWorkspaces.isEmpty {
                    Button("View \(savedWorkspaces.count) Saved Project(s)") {
                        segment = .saved
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                } else {
                    Button("Create New Project") {
                        isShowingCreateProject = true
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.mutedVermilion)
                }
            }
        }
    }

    private func workspaceCard(_ ws: CloudWorkspaceRecord) -> some View {
        let linkedTask = environment.taskService.tasks.first {
            $0.localWorkspaceID == ws.id
            || ($0.localWorkspacePath?.caseInsensitiveCompare(ws.workspacePath) == .orderedSame)
        }
        let shortID = String(ws.id.uuidString.prefix(8))

        return SectionCard(padding: 14, goldBorder: ws.isFocusedWindow == true || ws.isEffectivelyLiveOpen) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(ws.displayName)
                                .font(.headline.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                                .lineLimit(1)
                            if ws.isFocusedWindow == true {
                                Text("FOCUSED")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(AppTheme.deepIndigo)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(AppTheme.champagneGold, in: Capsule())
                            }
                        }
                        Text("\(ws.shortWindowID) · \(ws.workerName ?? "Windows Host")\(ws.sessionIdentifiers.isEmpty ? "" : " · \(ws.sessionIdentifiers.count) Tab(s)")")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textMuted)
                    }

                    Spacer()

                    Text(ws.isEffectivelyLiveOpen ? "Running" : "Disconnected")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ws.isEffectivelyLiveOpen ? AppTheme.success : AppTheme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background((ws.isEffectivelyLiveOpen ? AppTheme.successSoft : AppTheme.subtleSurface), in: Capsule())
                }

                Text(ws.workspacePath)
                    .font(.caption2.monospaced())
                    .foregroundStyle(AppTheme.textSecondary)
                    .textSelection(.enabled)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    Label(ws.currentBranch, systemImage: "arrow.triangle.branch")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.textPrimary)

                    if let fw = ws.framework, !fw.isEmpty {
                        Text(fw)
                            .font(.caption2)
                            .foregroundStyle(AppTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(AppTheme.subtleSurface, in: Capsule())
                    }

                    if let dirty = ws.isDirty {
                        Text(dirty ? "Modified" : "Clean")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(dirty ? AppTheme.warning : AppTheme.sakuraSuccess)
                    }

                    Spacer()

                    Text(ws.lastActiveAt.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(AppTheme.textMuted)
                }

                if let activeEditor = ws.activeEditorFile, !activeEditor.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.plaintext")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.fujiBlue)
                        Text("Active Editor Tab: \(activeEditor)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if let agentFile = ws.lastAgentFile ?? ws.recentlyModifiedFile {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.mutedVermilion)
                        Text(ws.lastAgentFile != nil ? "Agent File: \(agentFile)" : "Modified: \(agentFile)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if !ws.sessionIdentifiers.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Open Antigravity Tabs (\(ws.sessionIdentifiers.count))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        ForEach(ws.sessionIdentifiers.prefix(3), id: \.self) { tabLabel in
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10))
                                    .foregroundStyle(AppTheme.sakuraPink)
                                Text(tabLabel)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppTheme.fujiBlue)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if let recent = ws.recentFileEvents, !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(recent.prefix(3)) { evt in
                            HStack(spacing: 6) {
                                Text(evt.action.uppercased())
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(AppTheme.mutedVermilion)
                                Text(evt.filePath)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(AppTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                if let linkedTask {
                    HStack {
                        Text("Latest Session #\(linkedTask.displayNumber)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                        StatusBadge(status: linkedTask.status, compact: true)
                    }
                }

                HStack(spacing: 10) {
                    NavigationLink {
                        WorkspaceWindowControlView(environment: environment, workspaceID: ws.id)
                    } label: {
                        HStack(spacing: 5) {
                            Text("Control Room")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ws.isEffectivelyLiveOpen ? AppTheme.deepIndigo : AppTheme.softWhite)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 7)
                        .background(
                            ws.isEffectivelyLiveOpen ? AppTheme.champagneGold : AppTheme.inkButton,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)

                    Button("Send Prompt") {
                        promptTargetWorkspace = ws
                        promptText = ""
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)

                    if let linkedTask {
                        Button("Session") {
                            detailTaskID = linkedTask.id
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }

                    Spacer()
                }
            }
        }
    }

    private var githubRepositoriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Connected GitHub Repositories (\(filteredRepos.count))")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Button("Accounts") {
                    isShowingConnections = true
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.mutedVermilion)
            }

            ForEach(filteredRepos) { repo in
                SectionCard(padding: 13) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(repo.fullName)
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("\(repo.framework.rawValue) · \(repo.defaultBranch)")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        Spacer()
                        Button("New Task") {
                            environment.startNewTask(for: repo)
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func workspacePromptSheet(for ws: CloudWorkspaceRecord) -> some View {
        NavigationStack {
            Form {
                Section("Target Workspace") {
                    Text(ws.displayName)
                        .font(.subheadline.weight(.bold))
                    Text(ws.workspacePath)
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppTheme.textSecondary)
                    Label(ws.currentBranch, systemImage: "arrow.triangle.branch")
                        .font(.caption)
                }

                Section("Antigravity Instruction") {
                    TextField("Describe what Antigravity should inspect, fix, or build…", text: $promptText, axis: .vertical)
                        .lineLimit(3...8)
                }
            }
            .navigationTitle("Run in \(ws.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { promptTargetWorkspace = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSubmittingPrompt ? "Sending…" : "Dispatch") {
                        Task { await dispatchPrompt(for: ws) }
                    }
                    .disabled(promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSubmittingPrompt)
                }
            }
        }
    }

    private func dispatchPrompt(for ws: CloudWorkspaceRecord) async {
        let trimmed = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSubmittingPrompt = true
        errorMessage = nil
        feedbackMessage = nil
        defer { isSubmittingPrompt = false }

        let linkedRepo = ws.repositoryID.flatMap { rid in
            environment.repositories.first(where: { $0.id == rid })
        }

        do {
            let created = try await environment.taskService.submitNewTask(
                NewTaskSubmission(
                    repository: linkedRepo,
                    localWorkspace: ws,
                    providerKind: .antigravitySDK,
                    selectedModel: "agy-pro-default",
                    prompt: trimmed,
                    baseBranch: ws.currentBranch,
                    autoFallbackEnabled: false,
                    workspaceProfileID: environment.workspaceStore.activeProfile?.id,
                    antigravityAccountID: environment.workspaceStore.activeAntigravityAccount?.id,
                    githubConnectionID: linkedRepo?.githubConnectionID ?? environment.workspaceStore.activeGitHubConnection?.id,
                    executionTarget: .containerWorker
                )
            )
            promptTargetWorkspace = nil
            promptText = ""
            feedbackMessage = "Dispatched Task #\(created.displayNumber) on \(ws.displayName)."
            await environment.reloadActiveWorkspaceData()
        } catch {
            errorMessage = error.localizedDescription
            promptTargetWorkspace = nil
        }
    }

    private func projectStatPill(label: String, value: String, highlight: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(highlight ? AppTheme.mutedVermilion : AppTheme.inkBlack)
            Text(label)
                .font(.caption2)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func banner(_ text: String, isError: Bool) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(isError ? AppTheme.mutedVermilion : AppTheme.sakuraSuccess)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isError ? AppTheme.dangerSoft : AppTheme.successSoft), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ProjectIdentifiableUUID: Identifiable {
    let id: UUID
}
