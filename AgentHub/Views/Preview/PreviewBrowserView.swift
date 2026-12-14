import SwiftUI
import WebKit

struct PreviewBrowserView: View {
    enum PreviewTab: String, Hashable {
        case webPreview
        case screenshot
    }

    let environment: AppEnvironment
    @State private var viewModel: PreviewBrowserViewModel
    @State private var selectedTab: PreviewTab = .webPreview
    @State private var reloadToken = UUID()
    @State private var showRevisionSheet = false
    @State private var feedbackText = ""

    init(environment: AppEnvironment, taskID: UUID) {
        self.environment = environment
        _viewModel = State(initialValue: PreviewBrowserViewModel(
            taskService: environment.taskService,
            previewService: environment.previewService,
            taskID: taskID
        ))
    }

    var body: some View {
        ZStack {
            AppTheme.canvasBackground.ignoresSafeArea()

            if let task = viewModel.task, let preview = viewModel.preview {
                VStack(spacing: 14) {
                    SegmentedPillControl(
                        options: [
                            (title: "Web Preview", value: PreviewTab.webPreview),
                            (title: "Screenshot", value: PreviewTab.screenshot)
                        ],
                        selection: $selectedTab
                    )
                    .padding(.horizontal, 18)

                    urlBar(preview)
                        .padding(.horizontal, 18)

                    ScrollView {
                        VStack(spacing: 14) {
                            if preview.status == .failed {
                                buildErrorCard(preview)
                            } else if selectedTab == .webPreview {
                                if let url = preview.url, viewModel.isValidCloudURL {
                                    WebPreviewContainer(url: url, reloadToken: reloadToken)
                                        .frame(height: 410)
                                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
                                        )
                                } else {
                                    SakuraEmptyStateView(
                                        title: preview.status == .notApplicable ? "Preview Not Applicable" : "No Live Preview URL Yet",
                                        message: preview.status == .notApplicable
                                            ? "This repository is not a web frontend project, so Vercel preview deployment was skipped."
                                            : "A cloud HTTPS preview URL will appear once Vercel completes building this task branch."
                                    )
                                }
                            } else {
                                screenshotCard(task: task, preview: preview)
                            }

                            previewMetadataCard(preview)

                            if task.status == .reviewRequired || preview.status == .failed {
                                reviewBar(task)
                            }
                        }
                        .padding(.horizontal, 18)
                    }

                    if let url = preview.url, viewModel.isValidCloudURL {
                        Link(destination: url) {
                            HStack(spacing: 6) {
                                Text("Open in Browser")
                                Image(systemName: "arrow.up.right")
                                    .font(.caption.weight(.bold))
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
                            )
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 12)
                    }
                }
                .padding(.top, 8)
            } else {
                ContentUnavailableView(
                    "Preview Not Built Yet",
                    systemImage: "safari",
                    description: Text("A secure HTTPS preview URL will appear once the cloud build finishes.")
                )
            }
        }
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle("Use Live WKWebView", isOn: $useLiveWKWebView)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundStyle(AppTheme.textPrimary)
                }
            }
        }
        .sheet(isPresented: $showRevisionSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Describe changes for the next preview revision")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                    TextEditor(text: $feedbackText)
                        .frame(minHeight: 150)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                        .background(AppTheme.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Spacer()
                }
                .padding(16)
                .navigationTitle("Request Changes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showRevisionSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Submit") {
                            let text = feedbackText
                            feedbackText = ""
                            showRevisionSheet = false
                            Task {
                                _ = try? await environment.taskService.requestChanges(taskID: viewModel.taskID, feedback: text)
                            }
                        }
                        .disabled(feedbackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func urlBar(_ preview: PreviewDeployment) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)
            Text(preview.url?.absoluteString ?? "Build failed — no preview URL")
                .font(.caption.monospaced())
                .foregroundStyle(preview.url != nil ? AppTheme.textPrimary : AppTheme.danger)
                .lineLimit(1)
            Spacer()
            Button {
                reloadToken = UUID()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(AppTheme.hairlineBorder, lineWidth: 1)
        )
    }

    private func buildErrorCard(_ preview: PreviewDeployment) -> some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Preview Deployment Failed", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.danger)

                if let error = preview.buildErrorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(AppTheme.textPrimary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if !preview.buildLogExcerpt.isEmpty {
                    ForEach(preview.buildLogExcerpt, id: \.self) { line in
                        Text("• \(line)")
                            .font(.caption2.monospaced())
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                }
            }
        }
    }

    private func previewMetadataCard(_ preview: PreviewDeployment) -> some View {
        SectionCard(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Framework: \(preview.framework.rawValue)")
                    Spacer()
                    Text("Expires \(preview.expiresAt.formatted(.relative(presentation: .named)))")
                }
                .font(.caption)
                .foregroundStyle(AppTheme.textSecondary)

                Text("Build: \(preview.buildCommand) · Start: \(preview.startCommand)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(AppTheme.textMuted)
            }
        }
    }

    private func screenshotCard(task: AgentTask, preview: PreviewDeployment) -> some View {
        SectionCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Preview Snapshot", systemImage: "iphone")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("Rev #\(preview.revisionNumber)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(AppTheme.textMuted)
                }
                SakuraEmptyStateView(
                    title: "Use Live Web Preview",
                    message: preview.url != nil && viewModel.isValidCloudURL
                        ? "Open the Web Preview tab or tap Open in Browser below to inspect the live deployed HTTPS build."
                        : "No cloud screenshot has been uploaded by the worker for this revision."
                )
            }
        }
    }

    private func reviewBar(_ task: AgentTask) -> some View {
        SectionCard(padding: 12) {
            HStack(spacing: 10) {
                Button {
                    showRevisionSheet = true
                } label: {
                    Text("Request Changes")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(AppTheme.sakuraBubble, in: Capsule())
                        .foregroundStyle(AppTheme.textPrimary)
                }

                Button {
                    Task {
                        _ = try? await environment.taskService.approveVersion(taskID: task.id)
                    }
                } label: {
                    Text("Approve Version")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(AppTheme.inkButton, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
    }
}

private struct WebPreviewContainer: UIViewRepresentable {
    let url: URL
    let reloadToken: UUID

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.url != url {
            uiView.load(URLRequest(url: url))
        }
    }
}
