import SwiftUI

struct CodeDiffView: View {
    enum DiffMode: String, Hashable {
        case diff
        case files
    }

    let task: AgentTask
    @State private var selectedFileID: UUID?
    @State private var mode: DiffMode = .diff
    @State private var copiedPath = false

    init(task: AgentTask, initialFileID: UUID? = nil) {
        self.task = task
        _selectedFileID = State(initialValue: initialFileID ?? task.changedFiles.first?.id)
    }

    private var selectedFile: CodeChangeFile? {
        task.changedFiles.first(where: { $0.id == selectedFileID }) ?? task.changedFiles.first
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            VStack(spacing: 14) {
                SegmentedPillControl(
                    options: [
                        (title: "Diff", value: DiffMode.diff),
                        (title: "Files (\(task.changedFiles.count))", value: DiffMode.files)
                    ],
                    selection: $mode
                )
                .padding(.horizontal, 18)

                if task.changedFiles.isEmpty {
                    ContentUnavailableView(
                        "No Diffs Available",
                        systemImage: "doc.plaintext",
                        description: Text("Modified files will appear here once the coding agent generates changes.")
                    )
                } else if mode == .diff, let file = selectedFile {
                    ScrollView {
                        VStack(spacing: 14) {
                            filePathCard(file)
                            diffCard(file)
                            if let summary = task.testSummary {
                                testsSummaryCard(summary)
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 12)
                    }

                    InkPillButton(title: "View Full Changes", trailingSymbol: "arrow.right") {
                        withAnimation { mode = .files }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                } else {
                    filesListView
                }
            }
            .padding(.top, 8)
        }
        .navigationTitle("Code Changes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ForEach(task.changedFiles) { file in
                        Button(file.path) {
                            selectedFileID = file.id
                            mode = .diff
                        }
                    }
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(AppTheme.textPrimary)
                }
            }
        }
    }

    private func filePathCard(_ file: CodeChangeFile) -> some View {
        SectionCard(padding: 13) {
            HStack {
                Text(file.path)
                    .font(.subheadline.weight(.medium).monospaced())
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                Button {
                    #if os(iOS)
                    UIPasteboard.general.string = file.path
                    #endif
                    copiedPath = true
                } label: {
                    Image(systemName: copiedPath ? "checkmark" : "doc.on.doc")
                        .font(.subheadline)
                        .foregroundStyle(copiedPath ? AppTheme.success : AppTheme.textSecondary)
                }
            }
        }
    }

    private func diffCard(_ file: CodeChangeFile) -> some View {
        SectionCard(padding: 0) {
            VStack(spacing: 0) {
                ForEach(file.diffLines) { line in
                    HStack(spacing: 8) {
                        Text(line.oldLineNumber.map(String.init) ?? "")
                            .frame(width: 24, alignment: .trailing)
                            .foregroundStyle(AppTheme.textMuted)
                        Text(line.newLineNumber.map(String.init) ?? "")
                            .frame(width: 24, alignment: .trailing)
                            .foregroundStyle(AppTheme.textMuted)

                        Text(prefixSymbol(line.kind))
                            .fontWeight(.bold)
                            .foregroundStyle(lineTextColor(line.kind))
                            .frame(width: 12, alignment: .center)

                        Text(cleanedDiffContent(line.content))
                            .foregroundStyle(lineTextColor(line.kind))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(size: 12, design: .monospaced))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(lineBackground(line.kind))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
        }
    }

    private func testsSummaryCard(_ summary: TestRunSummary) -> some View {
        SectionCard(padding: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(summary.allChecksPassed ? AppTheme.success : AppTheme.danger)
                        .frame(width: 32, height: 32)
                    Image(systemName: summary.allChecksPassed ? "checkmark" : "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.allChecksPassed ? "Tests Passed" : "Tests Need Attention")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("All \(summary.totalCount) tests completed successfully.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var filesListView: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(task.changedFiles) { file in
                    Button {
                        selectedFileID = file.id
                        withAnimation { mode = .diff }
                    } label: {
                        SectionCard(padding: 14) {
                            HStack(spacing: 12) {
                                Text(file.kind.badgeText)
                                    .font(.caption.bold().monospaced())
                                    .frame(width: 26, height: 26)
                                    .foregroundStyle(file.kind == .added ? AppTheme.success : AppTheme.accent)
                                    .background(file.kind == .added ? AppTheme.successSoft : AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.path)
                                        .font(.subheadline.weight(.semibold).monospaced())
                                        .foregroundStyle(AppTheme.textPrimary)
                                    Text(file.summary)
                                        .font(.caption)
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                Spacer()
                                Text("+\(file.additions) -\(file.deletions)")
                                    .font(.caption.weight(.semibold).monospaced())
                                    .foregroundStyle(AppTheme.textSecondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 20)
        }
    }

    private func prefixSymbol(_ kind: DiffLineKind) -> String {
        switch kind {
        case .addition: return "+"
        case .deletion: return "-"
        case .context, .hunkHeader: return ""
        }
    }

    private func cleanedDiffContent(_ raw: String) -> String {
        if raw.hasPrefix("+ ") || raw.hasPrefix("- ") {
            return String(raw.dropFirst(2))
        }
        if raw.hasPrefix("+") || raw.hasPrefix("-") {
            return String(raw.dropFirst())
        }
        return raw
    }

    private func lineBackground(_ kind: DiffLineKind) -> Color {
        switch kind {
        case .context: return AppTheme.cardBackground
        case .addition: return AppTheme.diffAdditionBg
        case .deletion: return AppTheme.diffDeletionBg
        case .hunkHeader: return AppTheme.diffHunkBg
        }
    }

    private func lineTextColor(_ kind: DiffLineKind) -> Color {
        switch kind {
        case .context: return AppTheme.textPrimary
        case .addition: return AppTheme.diffAdditionText
        case .deletion: return AppTheme.diffDeletionText
        case .hunkHeader: return AppTheme.textSecondary
        }
    }
}
