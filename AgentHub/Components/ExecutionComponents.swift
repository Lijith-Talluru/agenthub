import SwiftUI

struct LifecycleStepperView: View {
    let status: TaskStatus

    private let stages = TaskStatus.primaryStepperStages

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                    let isReached = index <= status.stepperIndex && status != .failed && status != .cancelled
                    let isCurrent = stage == status || (status == .revisionRequested && stage == .coding)

                    HStack(spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: isReached ? "checkmark.circle.fill" : stage.systemImage)
                                .font(.system(size: 11, weight: .semibold))
                            Text(stage.displayTitle)
                                .font(.caption2.weight(isCurrent ? .bold : .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .foregroundStyle(isCurrent ? Color.white : (isReached ? AppTheme.success : AppTheme.textMuted))
                        .background(
                            Capsule()
                                .fill(isCurrent ? AppTheme.accent : (isReached ? AppTheme.successSoft : AppTheme.subtleSurface))
                        )

                        if index < stages.count - 1 {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(AppTheme.textMuted.opacity(0.6))
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

struct ExecutionLogConsoleView: View {
    enum ConsoleFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case terminal = "Terminal"
        case planAndTools = "Plan & Tools"

        var id: String { rawValue }
    }

    let logs: [ExecutionLogEntry]
    @State private var selectedSeverity: LogSeverity? = nil
    @State private var consoleFilter: ConsoleFilter = .all

    private var filteredLogs: [ExecutionLogEntry] {
        logs.filter { entry in
            let severityOk = selectedSeverity == nil || entry.severity == selectedSeverity
            let kindOk: Bool
            switch consoleFilter {
            case .all:
                kindOk = true
            case .terminal:
                kindOk = entry.entryKind == .terminal
            case .planAndTools:
                kindOk = entry.entryKind == .plan || entry.entryKind == .tool || entry.entryKind == .thought
            }
            return severityOk && kindOk
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Cloud Terminal & Execution Logs", systemImage: "terminal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Menu {
                    Button("All (\(logs.count))") { selectedSeverity = nil }
                    Divider()
                    ForEach([LogSeverity.step, .info, .success, .warning, .error], id: \.rawValue) { sev in
                        Button(sev.rawValue) { selectedSeverity = sev }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(selectedSeverity?.rawValue ?? "All")
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppTheme.accent)
                }
            }

            Picker("Console Stream", selection: $consoleFilter) {
                ForEach(ConsoleFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if filteredLogs.isEmpty {
                        Text("Waiting for worker output...")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(AppTheme.consoleText.opacity(0.6))
                    } else {
                        ForEach(filteredLogs) { entry in
                            HStack(alignment: .top, spacing: 8) {
                                Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color.gray)
                                Text(entry.severity.rawValue)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(color(for: entry.severity))
                                    .frame(width: 34, alignment: .leading)
                                Text(entry.message)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(AppTheme.consoleText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 160, maxHeight: 240)
            .background(AppTheme.consoleBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func color(for severity: LogSeverity) -> Color {
        switch severity {
        case .info: return Color(red: 0.576, green: 0.773, blue: 0.992)
        case .step: return Color(red: 0.647, green: 0.706, blue: 0.988)
        case .success: return Color(red: 0.204, green: 0.827, blue: 0.600)
        case .warning: return Color(red: 0.984, green: 0.749, blue: 0.141)
        case .error: return Color(red: 0.973, green: 0.443, blue: 0.443)
        }
    }
}
