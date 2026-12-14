import SwiftUI

struct ProjectsView: View {
    let environment: AppEnvironment
    @State private var viewModel: ProjectsViewModel
    @State private var showAccountConnections = false
    @State private var showCreateProject = false

    init(environment: AppEnvironment) {
        self.environment = environment
        _viewModel = State(initialValue: ProjectsViewModel(
            repositoryService: environment.repositoryService,
            taskService: environment.taskService
        ))
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                SakuraTopWatermark(subtitle: environment.workspaceStore.activeProfile?.name ?? "Repositories")

                if viewModel.isRefreshing && viewModel.filteredRepositories.isEmpty {
                    PawLoadingView(size: 56, label: "Syncing repositories...")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                } else if viewModel.filteredRepositories.isEmpty {
                    SakuraEmptyStateView(
                        title: "No repositories connected",
                        message: "Create a new GitHub repository with Antigravity or connect an existing GitHub account.",
                        actionTitle: "Create New Project"
                    ) {
                        showCreateProject = true
                    }
                    .padding(.top, 12)
                }

                NavigationLink {
                    DesktopCompanionStatusView(environment: environment)
                } label: {
                    SectionCard(padding: 12) {
                        HStack(spacing: 10) {
                            Image(systemName: "laptopcomputer.and.arrow.down")
                                .foregroundStyle(AppTheme.sakuraPink)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Desktop Companion & Cloud Workspaces")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.textPrimary)
                                Text("\(environment.workspaceStore.localCloneRequests.filter { $0.status == .pending }.count) pending laptop clone · \(environment.workspaceStore.companionSyncEvents.count) synced folders")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.textMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppTheme.textMuted)
                        }
                    }
                }
                .buttonStyle(.plain)

                ForEach(viewModel.filteredRepositories) { repo in
                    NavigationLink {
                        ProjectDetailView(
                            environment: environment,
                            repository: repo
                        )
                    } label: {
                        SectionCard(padding: 14) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(repo.owner)
                                            .font(.caption)
                                            .foregroundStyle(AppTheme.textMuted)
                                        Text(repo.name)
                                            .font(.headline)
                                            .foregroundStyle(AppTheme.textPrimary)
                                    }
                                    Spacer()
                                    Text(repo.framework.rawValue)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(AppTheme.indigo)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(AppTheme.accentSoft, in: Capsule())
                                }

                                HStack(spacing: 14) {
                                    Label(repo.defaultBranch, systemImage: "arrow.branch")
                                    Label(repo.isPrivate ? "Private" : "Public", systemImage: repo.isPrivate ? "lock.fill" : "globe")
                                    if let instr = repo.instructionsFile {
                                        Label(instr, systemImage: "doc.text")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(AppTheme.textSecondary)

                                HStack {
                                    let repoTasks = viewModel.tasks(for: repo)
                                    Text("\(repoTasks.count) tasks")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(AppTheme.textSecondary)
                                    Spacer()
                                    Text("Synced \(repo.lastSyncedAt.formatted(.relative(presentation: .named)))")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(AppTheme.canvasBackground)
        .navigationTitle("Projects")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showCreateProject = true
                } label: {
                    Label("Create New Project", systemImage: "plus")
                }
            }
        }
        .searchable(text: $viewModel.searchText, prompt: "Search repositories or frameworks")
        .refreshable {
            await viewModel.refresh()
        }
        .task {
            await viewModel.load()
        }
        .sheet(isPresented: $showAccountConnections) {
            NavigationStack {
                AccountConnectionsView(environment: environment)
            }
        }
        .sheet(isPresented: $showCreateProject) {
            NavigationStack {
                CreateNewProjectView(environment: environment) { _ in
                    Task { await viewModel.load() }
                }
            }
        }
    }
}

struct ProjectDetailView: View {
    let environment: AppEnvironment
    @State var repository: RepositoryProject
    @State private var memorySummaryDraft: String = ""
    @State private var memoryNotesDraft: String = ""
    @State private var isSavingMemory = false
    @State private var memoryStatusMessage: String?

    private var tasks: [AgentTask] {
        environment.taskService.tasks
            .filter { $0.repositoryID == repository.id }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(repository.fullName)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Text(repository.framework.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(AppTheme.accentSoft, in: Capsule())
                                .foregroundStyle(AppTheme.accent)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Label("Default branch: \(repository.defaultBranch)", systemImage: "arrow.branch")
                            Label("Build command: \(repository.framework.defaultBuildCommand)", systemImage: "hammer")
                            Label("Start command: \(repository.framework.defaultStartCommand)", systemImage: "play.circle")
                            Label("Instructions file: \(repository.instructionsFile ?? "None detected")", systemImage: "doc.text")
                        }
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)

                        HStack {
                            Text("Default Engine")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            Picker("Default Engine", selection: Binding(
                                get: { repository.defaultProvider },
                                set: { newProvider in
                                    repository.defaultProvider = newProvider
                                    Task {
                                        if let updated = try? await environment.repositoryService.updateDefaultProvider(
                                            repositoryID: repository.id,
                                            provider: newProvider
                                        ) {
                                            repository = updated
                                        }
                                    }
                                }
                            )) {
                                Text("Antigravity (Primary)").tag(CodingProviderKind.antigravitySDK)
                                Text("Gemini (Secondary)").tag(CodingProviderKind.gemini)
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(.top, 2)

                        Button {
                            environment.startNewTask(for: repository)
                        } label: {
                            Label("Start New Task on \(repository.name)", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppTheme.accent)

                        NavigationLink {
                            ProjectFileExplorerView(environment: environment, repository: repository)
                        } label: {
                            HStack {
                                Label("Browse Repository Files & Branches", systemImage: "folder.badge.gearshape")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                SectionCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label("Persistent Project Memory", systemImage: "brain.head.profile")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(AppTheme.textPrimary)
                            Spacer()
                            if isSavingMemory {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }

                        Text("Shared across coding tasks on \(repository.name) so Antigravity & Gemini preserve project conventions.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.textSecondary)

                        TextField("Project architecture & conventions summary...", text: $memorySummaryDraft, axis: .vertical)
                            .lineLimit(2...5)
                            .font(.subheadline)
                            .padding(10)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        TextField("Important conventions or test commands...", text: $memoryNotesDraft, axis: .vertical)
                            .lineLimit(2...4)
                            .font(.caption)
                            .padding(10)
                            .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack {
                            if let memoryStatusMessage {
                                Text(memoryStatusMessage)
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.success)
                            }
                            Spacer()
                            Button("Save Memory") {
                                Task {
                                    isSavingMemory = true
                                    defer { isSavingMemory = false }
                                    do {
                                        let saved = try await environment.explorerService.saveProjectMemory(
                                            repositoryID: repository.id,
                                            summary: memorySummaryDraft,
                                            architectureNotes: memoryNotesDraft.isEmpty ? nil : memoryNotesDraft
                                        )
                                        memorySummaryDraft = saved.summary
                                        memoryNotesDraft = saved.architectureNotes ?? ""
                                        memoryStatusMessage = "Saved to project memory"
                                    } catch {
                                        memoryStatusMessage = error.localizedDescription
                                    }
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(AppTheme.inkButton, in: Capsule())
                            .foregroundStyle(.white)
                            .disabled(isSavingMemory)
                        }
                    }
                }

                Text("Repository Tasks")
                    .font(.headline)
                    .foregroundStyle(AppTheme.textPrimary)

                if tasks.isEmpty {
                    ContentUnavailableView(
                        "No Tasks Yet",
                        systemImage: "tray",
                        description: Text("Submit a coding prompt for \(repository.name) to see progress and previews here.")
                    )
                } else {
                    ForEach(tasks) { task in
                        NavigationLink {
                            TaskDetailView(environment: environment, taskID: task.id)
                        } label: {
                            TaskSummaryRowView(task: task)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .background(AppTheme.canvasBackground)
        .navigationTitle(repository.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let memory = try? await environment.explorerService.fetchProjectMemory(repositoryID: repository.id) {
                memorySummaryDraft = memory.summary
                memoryNotesDraft = memory.architectureNotes ?? ""
            }
        }
    }
}
