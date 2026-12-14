import SwiftUI

struct TaskHistoryView: View {
    let environment: AppEnvironment
    @State private var viewModel: TaskHistoryViewModel

    init(environment: AppEnvironment) {
        self.environment = environment
        _viewModel = State(initialValue: TaskHistoryViewModel(taskService: environment.taskService))
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()
            SakuraTopWatermark(height: 145, opacity: 0.35)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    filterBar

                    if viewModel.filteredTasks.isEmpty {
                        SakuraEmptyStateView(
                            title: "No tasks yet. Your next development task starts here.",
                            message: viewModel.allTasks.isEmpty
                                ? "Submit a prompt from Home to run an isolated cloud coding agent."
                                : "Adjust your search or status filter to view matching tasks.",
                            actionTitle: viewModel.allTasks.isEmpty ? "New Coding Task" : nil
                        ) {
                            environment.startNewTask()
                        }
                        .padding(.top, 16)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(viewModel.filteredTasks) { task in
                                NavigationLink {
                                    TaskDetailView(environment: environment, taskID: task.id)
                                } label: {
                                    TaskSummaryRowView(task: task)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .navigationTitle("Task History")
        .searchable(text: $viewModel.searchQuery, prompt: "Search tasks, repos, branches")
        .navigationDestination(item: Binding(
            get: { environment.selectedTaskIDForNavigation },
            set: { environment.selectedTaskIDForNavigation = $0 }
        )) { taskID in
            TaskDetailView(environment: environment, taskID: taskID)
        }
    }

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "All (\(viewModel.allTasks.count))", isSelected: viewModel.selectedStatusFilter == nil) {
                        viewModel.selectedStatusFilter = nil
                    }

                    ForEach(TaskStatus.allCases) { status in
                        filterChip(
                            title: status.displayTitle,
                            isSelected: viewModel.selectedStatusFilter == status
                        ) {
                            viewModel.selectedStatusFilter = (viewModel.selectedStatusFilter == status) ? nil : status
                        }
                    }
                }
            }

            if viewModel.repositoryNames.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        filterChip(title: "All Repos", isSelected: viewModel.selectedRepositoryName == nil) {
                            viewModel.selectedRepositoryName = nil
                        }
                        ForEach(viewModel.repositoryNames, id: \.self) { repoName in
                            filterChip(title: repoName, isSelected: viewModel.selectedRepositoryName == repoName) {
                                viewModel.selectedRepositoryName = (viewModel.selectedRepositoryName == repoName) ? nil : repoName
                            }
                        }
                    }
                }
            }
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .foregroundStyle(isSelected ? Color.white : AppTheme.textSecondary)
                .background(isSelected ? AppTheme.accent : AppTheme.cardBackground, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(isSelected ? AppTheme.accent : AppTheme.hairlineBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}
