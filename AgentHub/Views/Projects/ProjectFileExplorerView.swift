import SwiftUI

struct ProjectFileExplorerView: View {
    let environment: AppEnvironment
    let repository: RepositoryProject

    @State private var branches: [RepoBranchInfo] = []
    @State private var selectedBranch: String
    @State private var entries: [RepoTreeEntry] = []
    @State private var currentFolderPrefix: String = ""
    @State private var selectedFilePath: String?
    @State private var selectedFileContent: String?
    @State private var isLoadingTree = false
    @State private var isLoadingFile = false
    @State private var errorMessage: String?

    init(environment: AppEnvironment, repository: RepositoryProject) {
        self.environment = environment
        self.repository = repository
        _selectedBranch = State(initialValue: repository.defaultBranch)
    }

    private var visibleEntries: [RepoTreeEntry] {
        entries.filter { entry in
            if currentFolderPrefix.isEmpty {
                return !entry.path.contains("/")
            }
            guard entry.path.hasPrefix(currentFolderPrefix + "/") else { return false }
            let remainder = String(entry.path.dropFirst(currentFolderPrefix.count + 1))
            return !remainder.contains("/")
        }
        .sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                headerStrip

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(AppTheme.danger)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                }

                if let selectedFilePath {
                    fileContentView(path: selectedFilePath)
                } else {
                    directoryListView
                }
            }
        }
        .navigationTitle("Repository Files")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await loadBranchesAndTree()
        }
    }

    private var headerStrip: some View {
        HStack(spacing: 10) {
            if !branches.isEmpty {
                Menu {
                    ForEach(branches) { branch in
                        Button {
                            selectedBranch = branch.name
                            currentFolderPrefix = ""
                            selectedFilePath = nil
                            selectedFileContent = nil
                            Task { await loadTree() }
                        } label: {
                            HStack {
                                Text(branch.name)
                                if branch.isProtected {
                                    Text("(Protected)")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.branch")
                        Text(selectedBranch)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.cardBackground, in: Capsule())
                    .overlay(Capsule().strokeBorder(AppTheme.hairlineBorder, lineWidth: 1))
                }
            } else {
                Text(selectedBranch)
                    .font(.caption.monospaced())
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Spacer()

            if selectedFilePath != nil {
                Button("Back to Tree") {
                    selectedFilePath = nil
                    selectedFileContent = nil
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
            } else if !currentFolderPrefix.isEmpty {
                Button("Up One Level") {
                    let parts = currentFolderPrefix.split(separator: "/").dropLast()
                    currentFolderPrefix = parts.joined(separator: "/")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.accent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(AppTheme.subtleSurface)
    }

    private var directoryListView: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if !currentFolderPrefix.isEmpty {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(AppTheme.sakuraPink)
                        Text("/\(currentFolderPrefix)")
                            .font(.caption.monospaced())
                            .foregroundStyle(AppTheme.textSecondary)
                        Spacer()
                    }
                    .padding(.horizontal, 6)
                }

                if isLoadingTree {
                    ProgressView("Loading repository tree...")
                        .padding(.top, 36)
                } else if visibleEntries.isEmpty {
                    ContentUnavailableView(
                        "Empty Folder",
                        systemImage: "folder",
                        description: Text("No files found in this path on branch \(selectedBranch).")
                    )
                    .padding(.top, 24)
                } else {
                    ForEach(visibleEntries) { entry in
                        Button {
                            if entry.isDirectory {
                                currentFolderPrefix = entry.path
                            } else {
                                Task { await openFile(entry.path) }
                            }
                        } label: {
                            SectionCard(padding: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: entry.isDirectory ? "folder.fill" : "doc.text")
                                        .foregroundStyle(entry.isDirectory ? AppTheme.sakuraPink : AppTheme.fujiBlue)
                                        .frame(width: 22)
                                    Text(entry.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Spacer()
                                    if let size = entry.size, !entry.isDirectory {
                                        Text("\(max(1, size / 1024)) KB")
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(AppTheme.textMuted)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption2)
                                        .foregroundStyle(AppTheme.textMuted)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
    }

    private func fileContentView(path: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(path)
                        .font(.caption.monospaced())
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        environment.startNewTask(for: repository)
                    } label: {
                        Label("Reference in Task", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.inkButton, in: Capsule())
                    }
                }

                if isLoadingFile {
                    ProgressView("Loading file...")
                        .padding(.top, 24)
                } else {
                    Text(selectedFileContent ?? "")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(AppTheme.consoleText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(AppTheme.deepIndigo, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AppTheme.mutedGold.opacity(0.35), lineWidth: 1))
                }
            }
            .padding(16)
        }
    }

    private func loadBranchesAndTree() async {
        errorMessage = nil
        do {
            branches = try await environment.explorerService.fetchBranches(repositoryID: repository.id)
        } catch {
            // Fall back to default branch tree if branch list fails
        }
        await loadTree()
    }

    private func loadTree() async {
        isLoadingTree = true
        defer { isLoadingTree = false }
        errorMessage = nil
        do {
            let result = try await environment.explorerService.fetchTree(repositoryID: repository.id, branch: selectedBranch)
            selectedBranch = result.branch
            entries = result.entries
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func openFile(_ path: String) async {
        selectedFilePath = path
        isLoadingFile = true
        defer { isLoadingFile = false }
        errorMessage = nil
        do {
            selectedFileContent = try await environment.explorerService.fetchFileContent(
                repositoryID: repository.id,
                branch: selectedBranch,
                path: path
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
