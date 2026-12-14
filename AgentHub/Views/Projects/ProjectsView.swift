import SwiftUI

struct ProjectsView: View {
    let environment: AppEnvironment
    @State private var viewModel: ProjectsViewModel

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
        .searchable(text: $viewModel.searchText, prompt: "Search repositories or frameworks")
        .refreshable {
            await viewModel.refresh()
        }
        .task {
            await viewModel.load()
        }
    }
}

struct ProjectDetailView: View {
    let environment: AppEnvironment
    @State var repository: RepositoryProject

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
    }
}
