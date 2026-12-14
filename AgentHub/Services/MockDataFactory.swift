import Foundation

enum MockDataFactory {
    static let storefrontRepoID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    static let analyticsRepoID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    static let landingRepoID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    static let docsRepoID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!

    static func makeRepositories() -> [RepositoryProject] {
        let now = Date()
        return [
            RepositoryProject(
                id: storefrontRepoID,
                owner: "swaply-team",
                name: "SwaplyOne",
                defaultBranch: "main",
                framework: .nextjs,
                isPrivate: true,
                instructionsFile: "AGENTS.md",
                lastSyncedAt: now.addingTimeInterval(-120),
                openTaskCount: 2,
                latestPreviewURL: URL(string: "https://preview.swaplyone.dev")
            ),
            RepositoryProject(
                id: analyticsRepoID,
                owner: "acme-web",
                name: "analytics-vite",
                defaultBranch: "main",
                framework: .vite,
                isPrivate: true,
                instructionsFile: "CLAUDE.md",
                lastSyncedAt: now.addingTimeInterval(-1800),
                openTaskCount: 1,
                latestPreviewURL: URL(string: "https://rev1-analytics.agenthub-preview.example.com")
            ),
            RepositoryProject(
                id: landingRepoID,
                owner: "kairo-labs",
                name: "mobile-landing-react",
                defaultBranch: "main",
                framework: .react,
                isPrivate: false,
                instructionsFile: "README.md",
                lastSyncedAt: now.addingTimeInterval(-5400),
                openTaskCount: 1,
                latestPreviewURL: URL(string: "https://pr42-landing.agenthub-preview.example.com")
            ),
            RepositoryProject(
                id: docsRepoID,
                owner: "kairo-labs",
                name: "docs-astro",
                defaultBranch: "main",
                framework: .astro,
                isPrivate: false,
                instructionsFile: nil,
                lastSyncedAt: now.addingTimeInterval(-86400),
                openTaskCount: 0,
                latestPreviewURL: nil
            )
        ]
    }

    static func makeProviderProfiles() -> [CodingProviderProfile] {
        [
            CodingProviderProfile(
                kind: .antigravitySDK,
                subtitle: "Primary Coding Engine · Google Antigravity Python SDK",
                integrationBoundaryNote: "Primary engine executing via `google-antigravity` headless SDK in the isolated cloud worker. Distinct from any managed Google Remote Agents API.",
                isManagedRemoteAgentsAPI: false,
                isReadyInPhase1Mock: true,
                capabilities: [
                    "Autonomous codebase exploration & planning",
                    "Multi-file edits, dependency install & test repair",
                    "Project instruction file loading",
                    "Branch-persistent revision rounds"
                ],
                statusLabel: "Primary Engine (Default)"
            ),
            CodingProviderProfile(
                kind: .gemini,
                subtitle: "Secondary Coding Engine & Optional Fallback",
                integrationBoundaryNote: "Executes via Google Gemini / Vertex Express API when manually selected or when explicit fallback is enabled.",
                isManagedRemoteAgentsAPI: false,
                isReadyInPhase1Mock: true,
                capabilities: [
                    "Code analysis & error explanations",
                    "Manual secondary coding tasks",
                    "Opt-in fallback when Antigravity fails"
                ],
                statusLabel: "Secondary Engine"
            ),
            CodingProviderProfile(
                kind: .futureManagedAntigravity,
                subtitle: "Future managed remote agent adapter",
                integrationBoundaryNote: "Placeholder provider abstraction reserved for a future managed remote-agent service.",
                isManagedRemoteAgentsAPI: true,
                isReadyInPhase1Mock: false,
                capabilities: [
                    "Zero-container managed execution (Planned)",
                    "Native hosted session resume (Planned)"
                ],
                statusLabel: "Future Adapter"
            )
        ]
    }

    static func makeInitialTasks() -> [AgentTask] {
        let now = Date()

        let reviewTaskID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
        let codingTaskID = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
        let completedTaskID = UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!
        let failedTaskID = UUID(uuidString: "DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD")!

        let reviewChanges = makeStorefrontChanges()
        let reviewTests = TestRunSummary(
            totalCount: 12,
            passedCount: 12,
            failedCount: 0,
            lintPassed: true,
            buildPassed: true,
            command: "npm run lint && npm test -- --run && npm run build",
            durationSeconds: 11.4,
            executedAt: now.addingTimeInterval(-140),
            cases: [
                TestCaseResult(suiteName: "LoginView.test.tsx", testName: "renders Google Sign-In CTA", passed: true, durationMs: 36),
                TestCaseResult(suiteName: "LoginView.test.tsx", testName: "triggers OAuth PKCE redirect", passed: true, durationMs: 28),
                TestCaseResult(suiteName: "ResponsiveHero.spec.ts", testName: "fits mobile viewport cleanly", passed: true, durationMs: 84)
            ]
        )

        let reviewPreview = PreviewDeployment(
            url: URL(string: "https://preview.swaplyone.dev"),
            status: .ready,
            framework: .nextjs,
            buildCommand: "npm run build",
            startCommand: "npm run start",
            revisionNumber: 2,
            updatedAt: now.addingTimeInterval(-120),
            expiresAt: now.addingTimeInterval(6 * 24 * 3600),
            buildLogExcerpt: [
                "Detected Next.js App Router project",
                "Running `npm run build`...",
                "Published isolated preview to https://preview.swaplyone.dev"
            ],
            mockPageTitle: "Build. Share. Grow.",
            mockPageHighlights: [
                "Google Sign-In authentication card",
                "Warm Japanese minimalist hero layout",
                "Mobile responsive navigation"
            ]
        )

        let reviewTask = AgentTask(
            id: reviewTaskID,
            displayNumber: 1042,
            title: "Login page redesigned",
            repositoryID: storefrontRepoID,
            repositoryName: "swaply-team/SwaplyOne",
            baseBranch: "main",
            featureBranch: "agenthub/login-google-auth",
            providerKind: .antigravitySDK,
            selectedModel: "antigravity-agent-sdk-v1",
            status: .reviewRequired,
            progress: 0.78,
            revisionCount: 2,
            createdAt: now.addingTimeInterval(-900),
            updatedAt: now.addingTimeInterval(-120),
            messages: [
                ConversationMessage(
                    sender: .agent,
                    authorLabel: "GeminiProvider",
                    text: "Your login page is ready!\nWould you like me to:\n1. Make any changes?\n2. Add more features?\n3. Merge the changes?",
                    timestamp: now.addingTimeInterval(-420),
                    revisionTag: 1,
                    relatedPreviewURL: URL(string: "https://preview.swaplyone.dev")
                ),
                ConversationMessage(
                    sender: .user,
                    authorLabel: "You",
                    text: "Looks great! Please add dark mode support.",
                    timestamp: now.addingTimeInterval(-300),
                    revisionTag: 2
                ),
                ConversationMessage(
                    sender: .agent,
                    authorLabel: "GeminiProvider",
                    text: "On it! 🛠\nI'll update the styles and create a new commit.\n\n\(AgentTask.reviewPromptMessage)",
                    timestamp: now.addingTimeInterval(-120),
                    revisionTag: 2,
                    relatedPreviewURL: reviewPreview.url
                )
            ],
            logs: [
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-360), stage: .starting, severity: .step, message: "Setting up project..."),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-240), stage: .testing, severity: .step, message: "Running tests..."),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-160), stage: .testing, severity: .success, message: "All tests passed ✅"),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-120), stage: .reviewRequired, severity: .success, message: "Preview live at https://preview.swaplyone.dev")
            ],
            changedFiles: reviewChanges,
            testSummary: reviewTests,
            preview: reviewPreview
        )

        let codingTask = AgentTask(
            id: codingTaskID,
            displayNumber: 1041,
            title: "API integration in progress",
            repositoryID: analyticsRepoID,
            repositoryName: "acme-web/analytics-vite",
            baseBranch: "main",
            featureBranch: "agenthub/api-integration-c3d4",
            providerKind: .antigravitySDK,
            selectedModel: "antigravity-agent-sdk-v1",
            status: .coding,
            progress: 0.65,
            revisionCount: 1,
            createdAt: now.addingTimeInterval(-300),
            updatedAt: now.addingTimeInterval(-300),
            messages: [
                ConversationMessage(
                    sender: .user,
                    authorLabel: "You",
                    text: "Connect the revenue chart to the REST analytics endpoint and add retry handling.",
                    timestamp: now.addingTimeInterval(-300),
                    revisionTag: 1
                ),
                ConversationMessage(
                    sender: .agent,
                    authorLabel: "AntigravitySDKProvider",
                    text: "Working on API client hooks and unit tests on branch agenthub/api-integration-c3d4.",
                    timestamp: now.addingTimeInterval(-180)
                )
            ],
            logs: [
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-280), stage: .starting, severity: .step, message: "Setting up project..."),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-220), stage: .coding, severity: .step, message: "Running tests..."),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-160), stage: .testing, severity: .success, message: "All tests passed ✅")
            ],
            changedFiles: [],
            testSummary: nil,
            preview: nil
        )

        let completedTask = AgentTask(
            id: completedTaskID,
            displayNumber: 1040,
            title: "PR #42 created",
            repositoryID: landingRepoID,
            repositoryName: "kairo-labs/mobile-landing-react",
            baseBranch: "main",
            featureBranch: "agenthub/hero-waitlist-e5f6",
            providerKind: .gemini,
            selectedModel: "gemini-2.5-flash",
            status: .prCreated,
            progress: 1.0,
            revisionCount: 1,
            createdAt: now.addingTimeInterval(-1200),
            updatedAt: now.addingTimeInterval(-720),
            messages: [
                ConversationMessage(
                    sender: .user,
                    authorLabel: "You",
                    text: "Tighten hero spacing on mobile and add an accessible waitlist dialog.",
                    timestamp: now.addingTimeInterval(-1200),
                    revisionTag: 1
                ),
                ConversationMessage(
                    sender: .agent,
                    authorLabel: "GitHub",
                    text: "Approved and pushed commit 8f31c9a. Pull Request #42 opened against main.",
                    timestamp: now.addingTimeInterval(-720)
                )
            ],
            logs: [
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-800), stage: .buildingPreview, severity: .success, message: "Published preview https://pr42-landing.agenthub-preview.example.com"),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-720), stage: .prCreated, severity: .success, message: "Created GitHub PR #42 (main merge awaits explicit user approval)")
            ],
            changedFiles: [
                CodeChangeFile(
                    path: "src/components/HeroSection.tsx",
                    kind: .modified,
                    additions: 14,
                    deletions: 6,
                    summary: "Responsive mobile spacing and waitlist modal trigger",
                    diffLines: [
                        DiffLine(oldLineNumber: 14, newLineNumber: 14, kind: .context, content: "return ("),
                        DiffLine(oldLineNumber: 15, newLineNumber: nil, kind: .deletion, content: "- <section className=\"py-24 px-6\">"),
                        DiffLine(oldLineNumber: nil, newLineNumber: 15, kind: .addition, content: "+ <section className=\"py-14 md:py-24 px-4 sm:px-6\">")
                    ]
                )
            ],
            testSummary: TestRunSummary(
                totalCount: 9,
                passedCount: 9,
                failedCount: 0,
                lintPassed: true,
                buildPassed: true,
                command: "npm test",
                durationSeconds: 6.2,
                executedAt: now.addingTimeInterval(-900),
                cases: [
                    TestCaseResult(suiteName: "WaitlistModal.test.tsx", testName: "validates email format", passed: true, durationMs: 28)
                ]
            ),
            preview: PreviewDeployment(
                url: URL(string: "https://pr42-landing.agenthub-preview.example.com"),
                status: .ready,
                framework: .react,
                buildCommand: "npm run build",
                startCommand: "npx serve -s build",
                revisionNumber: 1,
                updatedAt: now.addingTimeInterval(-800),
                mockPageTitle: "Build. Share. Grow.",
                mockPageHighlights: ["Updated hero mobile spacing", "Accessible waitlist modal"]
            ),
            commitSHA: "8f31c9a",
            pullRequestNumber: 42,
            pullRequestURL: URL(string: "https://github.com/kairo-labs/mobile-landing-react/pull/42")
        )

        let failedTask = AgentTask(
            id: failedTaskID,
            displayNumber: 1039,
            title: "Checkout SDK strict type upgrade",
            repositoryID: storefrontRepoID,
            repositoryName: "swaply-team/SwaplyOne",
            baseBranch: "main",
            featureBranch: "agenthub/checkout-sdk-99ab",
            providerKind: .antigravitySDK,
            selectedModel: "antigravity-agent-sdk-v1",
            status: .failed,
            progress: 0.60,
            revisionCount: 1,
            createdAt: now.addingTimeInterval(-7200),
            updatedAt: now.addingTimeInterval(-6400),
            messages: [
                ConversationMessage(
                    sender: .user,
                    authorLabel: "You",
                    text: "Bump @acme/checkout-sdk to v4 and resolve strict TS errors.",
                    timestamp: now.addingTimeInterval(-7200),
                    revisionTag: 1
                ),
                ConversationMessage(
                    sender: .agent,
                    authorLabel: "Cloud Worker",
                    text: "Preview build failed during `npm run build`: Type error in src/lib/checkoutClient.ts:42.",
                    timestamp: now.addingTimeInterval(-6400)
                )
            ],
            logs: [
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-6500), stage: .testing, severity: .warning, message: "2 unit tests failed in CheckoutClient.test.ts"),
                ExecutionLogEntry(timestamp: now.addingTimeInterval(-6400), stage: .buildingPreview, severity: .error, message: "TS2345: CheckoutSessionV3 mismatch.")
            ],
            changedFiles: [],
            testSummary: TestRunSummary(
                totalCount: 12,
                passedCount: 10,
                failedCount: 2,
                lintPassed: true,
                buildPassed: false,
                command: "npm run typecheck && npm test",
                durationSeconds: 11.4,
                executedAt: now.addingTimeInterval(-6450),
                cases: [
                    TestCaseResult(suiteName: "CheckoutClient.test.ts", testName: "creates v4 session token", passed: false, durationMs: 65, failureMessage: "Expected currencyCode to be non-optional in v4 payload")
                ]
            ),
            preview: PreviewDeployment(
                url: nil,
                status: .failed,
                framework: .nextjs,
                buildCommand: "npm run build",
                startCommand: "npm run start",
                revisionNumber: 1,
                updatedAt: now.addingTimeInterval(-6400),
                buildLogExcerpt: ["TS2345 in src/lib/checkoutClient.ts:42"],
                buildErrorMessage: "TypeScript compilation failed: CheckoutSessionV3 mismatch."
            ),
            errorMessage: "Preview build failed due to TypeScript strict mode mismatch."
        )

        return [reviewTask, codingTask, completedTask, failedTask]
    }

    static func makeStorefrontChanges() -> [CodeChangeFile] {
        [
            CodeChangeFile(
                path: "src/components/LoginView.swift",
                kind: .modified,
                additions: 24,
                deletions: 7,
                summary: "Added Google Sign-In authentication flow and button styling",
                diffLines: [
                    DiffLine(oldLineNumber: 24, newLineNumber: 24, kind: .context, content: ""),
                    DiffLine(oldLineNumber: 25, newLineNumber: 25, kind: .context, content: ""),
                    DiffLine(oldLineNumber: nil, newLineNumber: 26, kind: .addition, content: "+ import GoogleSignIn"),
                    DiffLine(oldLineNumber: nil, newLineNumber: 27, kind: .addition, content: "+ "),
                    DiffLine(oldLineNumber: 28, newLineNumber: 28, kind: .context, content: ""),
                    DiffLine(oldLineNumber: 29, newLineNumber: nil, kind: .deletion, content: "- Button(\"Login\")"),
                    DiffLine(oldLineNumber: nil, newLineNumber: 30, kind: .addition, content: "+ Button(\"Sign in with Google\")")
                ]
            ),
            CodeChangeFile(
                path: "src/components/AuthCard.tsx",
                kind: .modified,
                additions: 16,
                deletions: 4,
                summary: "Added dark-mode surface tokens and accessible focus ring",
                diffLines: [
                    DiffLine(oldLineNumber: 12, newLineNumber: 12, kind: .context, content: "export function AuthCard() {"),
                    DiffLine(oldLineNumber: 13, newLineNumber: nil, kind: .deletion, content: "- <div className=\"bg-white rounded-xl\">"),
                    DiffLine(oldLineNumber: nil, newLineNumber: 13, kind: .addition, content: "+ <div className=\"bg-white dark:bg-zinc-900 rounded-2xl\">")
                ]
            ),
            CodeChangeFile(
                path: "src/components/__tests__/LoginView.test.tsx",
                kind: .added,
                additions: 32,
                deletions: 0,
                summary: "Added unit tests for Google Sign-In button and dark mode",
                diffLines: [
                    DiffLine(oldLineNumber: nil, newLineNumber: 1, kind: .addition, content: "+ import { render, screen } from '@testing-library/react';"),
                    DiffLine(oldLineNumber: nil, newLineNumber: 2, kind: .addition, content: "+ test('renders Google sign-in button', () => { /* ... */ });")
                ]
            )
        ]
    }
}
