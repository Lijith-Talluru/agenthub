import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import {
  isValidCloudPreviewUrl,
  redactSecrets,
  resolveInsideWorkspace,
  signCallbackPayload,
} from "../src/security.mjs";
import { createCodingProvider } from "../src/providers/index.mjs";
import { GeminiProvider } from "../src/providers/gemini-provider.mjs";
import { AntigravitySDKProvider } from "../src/providers/antigravity-sdk-provider.mjs";
import { AntigravityACPProvider, extractAcpFileActivity } from "../src/providers/antigravity-acp-provider.mjs";
import {
  computeStableWindowId,
  discoverLiveAntigravitySessions,
  discoverLocalWorkspaces,
  inspectAntigravityIdeState,
  parseIdeWindowTitle,
  readVerifiedActiveEditorFile,
} from "../src/local-workspace-monitor.mjs";
import { DatabaseSync } from "node:sqlite";
import {
  AntigravityCLIProvider,
  buildSanitizedAgyEnv,
  parseAgyUsageLines,
  resolveAgyModelFlag,
} from "../src/providers/antigravity-cli-provider.mjs";
import { FutureManagedAntigravityProvider } from "../src/providers/future-managed-provider.mjs";
import { detectFrameworkAndCommands, loadProjectInstructions } from "../src/project-inspector.mjs";
import { parseUnifiedDiff, pushFeatureBranch, rollbackFeatureBranch } from "../src/git-workspace.mjs";
import { executeWorkerTask } from "../src/run-worker.mjs";
import { createWorkerServer } from "../src/worker-server.mjs";
import { SupabaseWorkerClient } from "../src/supabase-client.mjs";
import {
  applyWindowsHostDefaults,
  buildCloudflaredArgs,
  extractTryCloudflareUrl,
  loadEnvFile,
  parseEnvContent,
  validateWindowsHostConfig,
} from "../src/windows-host.mjs";
import {
  collectPreviewSourceFiles,
  deployVercelPreview,
  shouldExcludeFromPreviewUpload,
} from "../src/vercel-preview.mjs";
import { publishPreviewBuild } from "../src/preview-publisher.mjs";
import { cleanupExpiredPreviews } from "../src/preview-cleanup.mjs";

test("security helpers redact secrets, sign HMAC, validate preview URLs, and block path traversal", () => {
  const redacted = redactSecrets(
    "Token ghp_secret1234567890, key AIzaSyAbCdEfGhIjKlMnOpQrStUvWx, vercel vcp_exampleToken1234567890, vertex AQ.TestSecretExample1234567890",
    ["my-secret-value"],
  );
  assert.equal(redacted.includes("ghp_secret1234567890"), false);
  assert.equal(redacted.includes("AIzaSyAbCdEfGhIjKlMnOpQrStUvWx"), false);
  assert.equal(redacted.includes("vcp_exampleToken1234567890"), false);
  assert.equal(redacted.includes("AQ.TestSecretExample1234567890"), false);

  const sig = signCallbackPayload("supersecret", '{"ok":true}');
  assert.match(sig, /^sha256=[0-9a-f]{64}$/);

  assert.equal(isValidCloudPreviewUrl("https://preview.swaplyone.dev"), true);
  assert.equal(isValidCloudPreviewUrl("http://localhost:3000"), false);
  assert.equal(isValidCloudPreviewUrl("https://localhost:3000"), false);
  assert.equal(isValidCloudPreviewUrl("https://127.0.0.1:5173"), false);
  assert.equal(isValidCloudPreviewUrl("https://devbox.local"), false);

  const root = path.join(os.tmpdir(), "ws-root");
  assert.equal(
    resolveInsideWorkspace(root, "src/App.tsx"),
    path.resolve(root, "src/App.tsx"),
  );
  assert.throws(() => resolveInsideWorkspace(root, "../outside.txt"), /Path traversal/);
  assert.throws(() => resolveInsideWorkspace(root, ".git/config"), /\.git internals/);
});

test("provider abstraction separates GeminiProvider, AntigravitySDKProvider, and FutureManagedAntigravityProvider", async () => {
  const gemini = new GeminiProvider({
    apiKey: "fake-gemini-key",
    fetchImpl: async () =>
      new Response(
        JSON.stringify({
          candidates: [
            {
              content: {
                parts: [
                  {
                    text: JSON.stringify({
                      summary: "Updated LoginView",
                      edits: [{ path: "src/Login.tsx", action: "write", content: "export const x = 1;", summary: "Added x" }],
                    }),
                  },
                ],
              },
            },
          ],
        }),
        { status: 200 },
      ),
  });
  assert.equal(gemini.kind, "GeminiProvider");
  assert.equal(gemini.isManagedRemoteAgentsAPI, false);

  const geminiResult = await gemini.execute({
    workspaceDir: "/tmp/ws",
    model: "gemini-2.5-pro",
    instructionsText: "Follow strict TS",
    messages: [{ sender: "user", author_label: "You", body: "Add login" }],
    repoFiles: ["package.json"],
    frameworkInfo: { framework: "Next.js" },
  });
  assert.equal(geminiResult.edits.length, 1);

  const vertexExpressGemini = new GeminiProvider({
    apiKey: "AQ.TestExpressKeyExample",
    fetchImpl: async (url) => {
      assert.match(String(url), /^https:\/\/aiplatform\.googleapis\.com\/v1\/publishers\/google\/models\//);
      return new Response(
        JSON.stringify({ candidates: [{ content: { parts: [{ text: JSON.stringify({ summary: "ok", edits: [] }) }] } }] }),
        { status: 200 },
      );
    },
  });
  const expressRes = await vertexExpressGemini.execute({
    workspaceDir: "/tmp/ws",
    model: "gemini-2.5-flash",
    instructionsText: "",
    messages: [],
    repoFiles: [],
    frameworkInfo: { framework: "Next.js" },
  });
  assert.equal(expressRes.summary, "ok");

  const agSdk = new AntigravitySDKProvider({
    sdkEndpoint: "https://sdk-runtime.internal/run",
    fetchImpl: async () =>
      new Response(JSON.stringify({ summary: "SDK edit", edits: [] }), { status: 200 }),
  });
  assert.equal(agSdk.kind, "AntigravitySDKProvider");
  assert.equal(agSdk.isManagedRemoteAgentsAPI, false);
  const sdkRes = await agSdk.execute({
    workspaceDir: "/tmp/ws",
    model: "antigravity-agent-sdk-v1",
    instructionsText: "",
    messages: [],
    repoFiles: [],
  });
  assert.equal(sdkRes.summary, "SDK edit");

  const futureManaged = createCodingProvider("FutureManagedAntigravityProvider");
  assert.ok(futureManaged instanceof FutureManagedAntigravityProvider);
  assert.equal(futureManaged.isManagedRemoteAgentsAPI, true);
  await assert.rejects(() => futureManaged.execute({}), /separate from AntigravitySDKProvider/);
});

test("framework detection and instruction loading inspect Next.js and Vite projects", async () => {
  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-inspect-"));
  try {
    await fs.writeFile(path.join(tmpDir, "AGENTS.md"), "Always run tests.", "utf8");
    await fs.writeFile(path.join(tmpDir, "pnpm-lock.yaml"), "lockfileVersion: '9.0'", "utf8");
    await fs.writeFile(
      path.join(tmpDir, "package.json"),
      JSON.stringify({
        dependencies: { next: "15.0.0", react: "19.0.0" },
        scripts: { lint: "eslint .", test: "vitest", build: "next build" },
      }),
      "utf8",
    );

    const instructions = await loadProjectInstructions(tmpDir);
    assert.match(instructions, /Always run tests/);

    const fw = await detectFrameworkAndCommands(tmpDir);
    assert.equal(fw.framework, "Next.js");
    assert.equal(fw.packageManager, "pnpm");
    assert.equal(fw.installCommand, "pnpm install --frozen-lockfile");
    assert.equal(fw.buildCommand, "pnpm build");
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }
});

test("pushFeatureBranch blocks pushing protected branches", async () => {
  await assert.rejects(
    () => pushFeatureBranch({ workspaceDir: ".", cloneUrl: "https://example.com/a/b.git", featureBranch: "main", baseBranch: "main" }),
    /Safety guard/,
  );
  await assert.rejects(
    () => pushFeatureBranch({ workspaceDir: ".", cloneUrl: "https://example.com/a/b.git", featureBranch: "master", baseBranch: "main" }),
    /Safety guard/,
  );
});

test("parseUnifiedDiff extracts Added, Modified, Deleted files and line numbers", () => {
  const sampleDiff = [
    "diff --git a/src/LoginView.tsx b/src/LoginView.tsx",
    "index 1111111..2222222 100644",
    "--- a/src/LoginView.tsx",
    "+++ b/src/LoginView.tsx",
    "@@ -24,2 +24,3 @@",
    " const x = 1;",
    "-const btn = 'Login';",
    "+const btn = 'Sign in with Google';",
    "diff --git a/src/auth.ts b/src/auth.ts",
    "new file mode 100644",
    "index 0000000..3333333",
    "--- /dev/null",
    "+++ b/src/auth.ts",
    "@@ -0,0 +1,1 @@",
    "+export const auth = true;",
  ].join("\n");

  const parsed = parseUnifiedDiff(sampleDiff, { "src/LoginView.tsx": "Updated LoginView button" });
  assert.equal(parsed.length, 2);
  assert.equal(parsed[0].kind, "Modified");
  assert.equal(parsed[0].additions, 1);
  assert.equal(parsed[0].deletions, 1);
  assert.equal(parsed[0].summary, "Updated LoginView button");
  assert.equal(parsed[1].kind, "Added");
  assert.equal(parsed[1].additions, 1);
});

test("executeWorkerTask runs isolated start, revise, push, create_pr, and cancellation end-to-end", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-e2e-"));
  const workspaceRoot = path.join(sandbox, "workspaces");

  try {
    const callbacks = [];
    let cancelledFlag = false;
    let pushedBranches = [];

    const fakeSupabase = {
      async fetchTaskBundle(taskId) {
        return {
          task: {
            id: taskId,
            title: "Redesign login",
            repository_name: "swaply-team/SwaplyOne",
            base_branch: "main",
            feature_branch: "agenthub/login-google",
            provider_kind: "GeminiProvider",
            selected_model: "gemini-2.5-pro",
            revision_count: 1,
          },
          repository: {
            owner: "swaply-team",
            name: "SwaplyOne",
            clone_url: "https://github.com/swaply-team/SwaplyOne.git",
          },
          installation: null,
          messages: [{ sender: "user", author_label: "You", body: "Add Google Sign-In button" }],
        };
      },
      async isCancellationRequested() {
        return cancelledFlag;
      },
      async emitCallback(payload) {
        callbacks.push(payload);
        return { ok: true };
      },
    };

    const fakeWorkspaceOps = {
      async prepareIsolatedWorkspace({ workspaceRoot: root, taskId }) {
        const dir = path.join(root, taskId);
        await fs.mkdir(path.join(dir, "src"), { recursive: true });
        await fs.writeFile(path.join(dir, "AGENTS.md"), "Use clean components.", "utf8");
        await fs.writeFile(
          path.join(dir, "package.json"),
          JSON.stringify({
            name: "swaply-one",
            dependencies: { next: "15.0.0" },
            scripts: { build: "next build", test: "vitest" },
          }),
          "utf8",
        );
        await fs.writeFile(path.join(dir, "src", "LoginView.tsx"), "export const label = 'Login';\n", "utf8");
        return { workspaceDir: dir, baseSha: "abc1234", checkedOutExisting: false };
      },
      async collectWorkingTreeChanges(dir, _baseSha, summariesByPath) {
        const updated = await fs.readFile(path.join(dir, "src", "LoginView.tsx"), "utf8");
        assert.match(updated, /Sign in with Google/);
        return [
          {
            path: "src/LoginView.tsx",
            kind: "Modified",
            additions: 2,
            deletions: 1,
            summary: summariesByPath["src/LoginView.tsx"],
            diff_lines: [],
          },
          {
            path: "src/auth.ts",
            kind: "Added",
            additions: 1,
            deletions: 0,
            summary: summariesByPath["src/auth.ts"],
            diff_lines: [],
          },
        ];
      },
      async commitWorkingTree() {
        return { committed: true, commitSha: "9f8e7d6" };
      },
      async pushFeatureBranch({ featureBranch, baseBranch }) {
        if (featureBranch === baseBranch || featureBranch === "main") {
          throw new Error("Safety guard triggered");
        }
        pushedBranches.push(featureBranch);
        return { pushed: true, commitSha: "9f8e7d6" };
      },
    };

    const fakeProviderFactory = () => ({
      async execute() {
        return {
          summary: "Added Google button",
          edits: [
            {
              path: "src/LoginView.tsx",
              action: "write",
              content: "import { GoogleSignIn } from './auth';\nexport const label = 'Sign in with Google';\n",
              summary: "Updated LoginView button",
            },
            {
              path: "src/auth.ts",
              action: "write",
              content: "export const GoogleSignIn = () => true;\n",
              summary: "Added GoogleSignIn helper",
            },
          ],
        };
      },
    });

    const result = await executeWorkerTask({
      taskId: "task-1042",
      action: "start",
      workspaceRoot,
      supabaseClient: fakeSupabase,
      providerFactory: fakeProviderFactory,
      workspaceOps: fakeWorkspaceOps,
      verifyFn: async () => ({
        total_count: 2,
        passed_count: 2,
        failed_count: 0,
        lint_passed: true,
        build_passed: true,
        command: "npm test && npm run build",
        duration_seconds: 0.4,
        cases: [],
      }),
      previewFn: async ({ frameworkInfo }) => ({
        status: "READY",
        url: "https://preview.swaplyone.dev",
        framework: frameworkInfo.framework,
        build_command: frameworkInfo.buildCommand,
        start_command: frameworkInfo.startCommand,
        build_log_excerpt: ["Published preview"],
        build_error_message: null,
      }),
    });

    assert.equal(result.status, "REVIEW_REQUIRED");
    assert.equal(result.changedFiles.length, 2);
    assert.equal(result.preview.url, "https://preview.swaplyone.dev");

    const statuses = callbacks.map((c) => c.status).filter(Boolean);
    assert.deepEqual(statuses, [
      "STARTING",
      "CLONING",
      "CODING",
      "TESTING",
      "BUILDING_PREVIEW",
      "REVIEW_REQUIRED",
    ]);

    // Isolated workspace must be cleaned up automatically after exit
    await assert.rejects(() => fs.access(path.join(workspaceRoot, "task-1042")));

    // Test push + PR creation without merging main
    const pushRes = await executeWorkerTask({
      taskId: "task-1042",
      action: "push",
      workspaceRoot,
      supabaseClient: fakeSupabase,
      workspaceOps: fakeWorkspaceOps,
    });
    assert.equal(pushRes.status, "PUSHING");
    assert.deepEqual(pushedBranches, ["agenthub/login-google"]);

    const prRes = await executeWorkerTask({
      taskId: "task-1042",
      action: "create_pr",
      prTitle: "Add Google Sign-In",
      workspaceRoot,
      workspaceOps: fakeWorkspaceOps,
      supabaseClient: {
        ...fakeSupabase,
        async fetchTaskBundle(id) {
          const b = await fakeSupabase.fetchTaskBundle(id);
          b.installation = { github_installation_id: 999 };
          return b;
        },
      },
      mintTokenFn: async () => "ghs_test_installation_token",
      createPrFn: async ({ head, base }) => {
        assert.equal(head, "agenthub/login-google");
        assert.equal(base, "main");
        return { number: 42, html_url: "https://github.com/swaply-team/SwaplyOne/pull/42" };
      },
    });
    assert.equal(prRes.status, "COMPLETED");
    assert.equal(prRes.pr.number, 42);

    // Test cancellation stops before cloning
    callbacks.length = 0;
    cancelledFlag = true;
    const cancelRes = await executeWorkerTask({
      taskId: "task-1042",
      action: "start",
      workspaceRoot,
      supabaseClient: fakeSupabase,
      workspaceOps: fakeWorkspaceOps,
    });
    assert.equal(cancelRes.status, "CANCELLED");
    assert.equal(callbacks.at(-1).status, "CANCELLED");
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("Vercel preview deployer excludes secrets, deploys preview-only, and enforces HTTPS", async () => {
  assert.equal(shouldExcludeFromPreviewUpload(".env"), true);
  assert.equal(shouldExcludeFromPreviewUpload(".env.local"), true);
  assert.equal(shouldExcludeFromPreviewUpload(".git/config"), true);
  assert.equal(shouldExcludeFromPreviewUpload("node_modules/react/index.js"), true);
  assert.equal(shouldExcludeFromPreviewUpload("certs/app.pem"), true);
  assert.equal(shouldExcludeFromPreviewUpload("src/App.tsx"), false);

  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-vercel-"));
  try {
    await fs.mkdir(path.join(tmpDir, "src"), { recursive: true });
    await fs.writeFile(path.join(tmpDir, ".env.local"), "SECRET_KEY=topsecret", "utf8");
    await fs.writeFile(path.join(tmpDir, "src", "index.tsx"), "export const ok = true;", "utf8");

    const files = await collectPreviewSourceFiles(tmpDir);
    assert.equal(files.length, 1);
    assert.equal(files[0].file, "src/index.tsx");

    let pollCount = 0;
    const preview = await deployVercelPreview({
      workspaceDir: tmpDir,
      task: { id: "t-1", repository_name: "swaply-team/SwaplyOne", feature_branch: "agenthub/ui", revision_count: 2 },
      frameworkInfo: { framework: "Next.js", buildCommand: "npm run build", startCommand: "npm run start" },
      vercelToken: "vercel_test_token",
      pollIntervalMs: 5,
      fetchImpl: async (url, init) => {
        if (init?.method === "POST") {
          const body = JSON.parse(init.body);
          assert.equal(body.target, undefined); // Never production
          assert.equal(body.files.some((f) => f.file.includes(".env")), false);
          return new Response(JSON.stringify({ id: "dpl_123" }), { status: 200 });
        }
        pollCount += 1;
        if (pollCount === 1) {
          return new Response(JSON.stringify({ id: "dpl_123", readyState: "BUILDING" }), { status: 200 });
        }
        return new Response(JSON.stringify({ id: "dpl_123", readyState: "READY", url: "swaplyone-prev-abc.vercel.app" }), { status: 200 });
      },
    });

    assert.equal(preview.status, "READY");
    assert.equal(preview.deployment_id, "dpl_123");
    assert.equal(preview.url, "https://swaplyone-prev-abc.vercel.app");

    // Native Swift / iOS repo must NEVER be deployed to Vercel as a website
    const swiftPreview = await publishPreviewBuild({
      workspaceDir: tmpDir,
      task: { id: "t-ios", repository_name: "Lijith-Talluru/agenthub", feature_branch: "agenthub/ios", revision_count: 1 },
      frameworkInfo: { framework: "Swift / iOS", buildCommand: "swift build", startCommand: "swift test" },
      buildPassed: true,
      vercelToken: "vercel_test_token",
      fetchImpl: async () => {
        throw new Error("Should not call Vercel API for native Swift / iOS projects");
      },
    });
    assert.equal(swiftPreview.status, "PENDING");
    assert.equal(swiftPreview.url, null);

    // Reject localhost returned by faulty webhook
    await assert.rejects(
      () =>
        publishPreviewBuild({
          task: { id: "t-1", repository_name: "r", feature_branch: "b", revision_count: 1 },
          frameworkInfo: { framework: "Vite", buildCommand: "npm run build", startCommand: "npm run preview" },
          buildPassed: true,
          vercelToken: "",
          deployWebhookUrl: "https://preview-hook.example.com/deploy",
          fetchImpl: async () => new Response(JSON.stringify({ url: "http://localhost:3000" }), { status: 200 }),
        }),
      /disallowed URL/,
    );
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }
});

test("cleanupExpiredPreviews deletes expired Vercel deployments and marks cleaned_up_at", async () => {
  const deletedIds = [];
  const patchedIds = [];

  const result = await cleanupExpiredPreviews({
    supabaseUrl: "https://proj.supabase.co",
    serviceRoleKey: "srv_key",
    vercelToken: "v_tok",
    deleteDeploymentFn: async ({ deploymentId }) => {
      deletedIds.push(deploymentId);
      return true;
    },
    fetchImpl: async (url, init) => {
      if (init?.method === "PATCH") {
        patchedIds.push(url);
        return new Response("{}", { status: 200 });
      }
      return new Response(
        JSON.stringify([{ id: "prev-1", deployment_id: "dpl_old_1", provider: "vercel" }]),
        { status: 200 },
      );
    },
  });

  assert.equal(result.inspected, 1);
  assert.equal(result.cleaned, 1);
  assert.deepEqual(deletedIds, ["dpl_old_1"]);
  assert.equal(patchedIds.length, 1);
});

test("executeWorkerTask revision round uses mergeBaseSha for cumulative diff against base branch", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-rev-"));
  const workspaceRoot = path.join(sandbox, "workspaces");
  let diffBaseUsed = null;

  try {
    const result = await executeWorkerTask({
      taskId: "task-rev-2",
      action: "revise",
      workspaceRoot,
      supabaseClient: {
        async fetchTaskBundle(id) {
          return {
            task: {
              id,
              title: "Login page redesigned",
              repository_name: "swaply-team/SwaplyOne",
              base_branch: "main",
              feature_branch: "agenthub/login-google",
              provider_kind: "GeminiProvider",
              selected_model: "gemini-2.5-pro",
              revision_count: 2,
            },
            repository: { owner: "swaply-team", name: "SwaplyOne", clone_url: "https://github.com/swaply-team/SwaplyOne.git" },
            installation: null,
            messages: [
              { sender: "user", author_label: "You", body: "Add Google Sign-In" },
              { sender: "user", author_label: "You", body: "Add dark mode" },
            ],
          };
        },
        async isCancellationRequested() { return false; },
        async emitCallback() { return { ok: true }; },
      },
      providerFactory: () => ({
        async execute() {
          return {
            summary: "Added dark mode",
            edits: [{ path: "src/AuthCard.tsx", action: "write", content: "export const dark = true;", summary: "Dark mode" }],
          };
        },
      }),
      workspaceOps: {
        async prepareIsolatedWorkspace({ workspaceRoot: root, taskId, isRevision }) {
          assert.equal(isRevision, true);
          const dir = path.join(root, taskId);
          await fs.mkdir(path.join(dir, "src"), { recursive: true });
          await fs.writeFile(path.join(dir, "package.json"), JSON.stringify({ dependencies: { next: "15.0.0" } }), "utf8");
          return { workspaceDir: dir, baseSha: "rev1sha", mergeBaseSha: "mainsha", checkedOutExisting: true };
        },
        async collectWorkingTreeChanges(_dir, baseRef) {
          diffBaseUsed = baseRef;
          return [
            { path: "src/LoginView.tsx", kind: "Modified", additions: 5, deletions: 1, summary: "Rev 1", diff_lines: [] },
            { path: "src/AuthCard.tsx", kind: "Modified", additions: 3, deletions: 0, summary: "Rev 2", diff_lines: [] },
          ];
        },
        async commitWorkingTree() { return { committed: true, commitSha: "rev2sha" }; },
        async pushFeatureBranch() { return { pushed: true, commitSha: "rev2sha" }; },
      },
      verifyFn: async () => ({
        total_count: 1, passed_count: 1, failed_count: 0, lint_passed: true, build_passed: true,
        command: "npm test", duration_seconds: 0.2, cases: [],
      }),
      previewFn: async ({ frameworkInfo }) => ({
        status: "READY",
        url: "https://rev2-preview.swaplyone.dev",
        framework: frameworkInfo.framework,
        build_command: "npm run build",
        start_command: "npm run start",
        build_log_excerpt: ["Rev 2 ready"],
        build_error_message: null,
      }),
    });

    assert.equal(diffBaseUsed, "mainsha");
    assert.equal(result.status, "REVIEW_REQUIRED");
    assert.equal(result.changedFiles.length, 2);
    assert.equal(result.preview.url, "https://rev2-preview.swaplyone.dev");
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("AntigravitySDKProvider invokes official python SDK runner and never silently falls back unless opted in", async () => {
  let capturedCommand = null;
  let capturedArgs = null;

  const sdkProvider = new AntigravitySDKProvider({
    pythonExecutable: "python3",
    pythonRunnerPath: "/app/antigravity_sdk_runner.py",
    execImpl: async (cmd, args) => {
      capturedCommand = cmd;
      capturedArgs = args;
      return {
        stdout: JSON.stringify({
          summary: "Edited workspace directly via Antigravity SDK",
          edits: [],
          execution_mode: "antigravity-python-sdk",
        }),
        stderr: "[Antigravity Tool] edit_file",
      };
    },
  });

  const logs = [];
  const res = await sdkProvider.execute({
    workspaceDir: os.tmpdir(),
    model: "antigravity-agent-sdk-v1",
    instructionsText: "Keep it clean",
    messages: [{ sender: "user", author_label: "You", body: "Fix button" }],
    repoFiles: ["package.json"],
    frameworkInfo: { framework: "Next.js" },
    onLog: async (sev, msg) => logs.push({ sev, msg }),
  });

  assert.equal(capturedCommand, "python3");
  assert.equal(capturedArgs[0], "/app/antigravity_sdk_runner.py");
  assert.equal(res.usageRecord.provider_kind, "AntigravitySDKProvider");
  assert.equal(res.usageRecord.telemetry_available, false);
  assert.equal(logs.some((l) => l.msg.includes("[Antigravity Tool] edit_file")), true);
});

test("executeWorkerTask enforces explicit-only fallback and retries verification failures once", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-fb-"));
  const workspaceRoot = path.join(sandbox, "workspaces");

  try {
    const callbacks = [];
    let autoFallback = false;
    let verifyAttempt = 0;

    const makeSupabase = () => ({
      async fetchTaskBundle(id) {
        return {
          task: {
            id,
            title: "Antigravity Primary Task",
            repository_name: "swaply-team/SwaplyOne",
            base_branch: "main",
            feature_branch: "agenthub/primary-ag",
            provider_kind: "AntigravitySDKProvider",
            selected_model: "antigravity-agent-sdk-v1",
            revision_count: 1,
            auto_fallback_enabled: autoFallback,
          },
          repository: { owner: "swaply-team", name: "SwaplyOne", clone_url: "https://github.com/swaply-team/SwaplyOne.git" },
          installation: null,
          messages: [{ sender: "user", author_label: "You", body: "Add footer" }],
        };
      },
      async isCancellationRequested() { return false; },
      async emitCallback(payload) { callbacks.push(payload); return { ok: true }; },
    });

    const workspaceOps = {
      async prepareIsolatedWorkspace({ workspaceRoot: root, taskId }) {
        const dir = path.join(root, taskId);
        await fs.mkdir(dir, { recursive: true });
        await fs.writeFile(path.join(dir, "package.json"), JSON.stringify({ dependencies: { vite: "5.0.0" } }), "utf8");
        return { workspaceDir: dir, baseSha: "b1", mergeBaseSha: "b1", checkedOutExisting: false };
      },
      async collectWorkingTreeChanges() {
        return [{ path: "src/Footer.tsx", kind: "Added", additions: 10, deletions: 0, summary: "Added footer", diff_lines: [] }];
      },
      async commitWorkingTree() { return { committed: true, commitSha: "c123456" }; },
      async pushFeatureBranch() { return { pushed: true, commitSha: "c123456" }; },
    };

    // 1. With auto_fallback_enabled = false, failure in Antigravity MUST NOT switch to Gemini
    await assert.rejects(
      () => executeWorkerTask({
        taskId: "t-no-fb",
        workspaceRoot,
        supabaseClient: makeSupabase(),
        workspaceOps,
        providerFactory: (kind) => ({
          async execute() {
            assert.equal(kind, "AntigravitySDKProvider");
            throw new Error("Antigravity quota exhausted");
          },
        }),
      }),
      /Antigravity quota exhausted/,
    );

    // 2. With auto_fallback_enabled = true, explicitly falls back to Gemini and repairs failing test
    autoFallback = true;
    callbacks.length = 0;
    const res = await executeWorkerTask({
      taskId: "t-with-fb",
      workspaceRoot,
      supabaseClient: makeSupabase(),
      workspaceOps,
      providerFactory: (kind) => ({
        async execute() {
          if (kind === "AntigravitySDKProvider") {
            throw new Error("Antigravity quota exhausted");
          }
          return {
            summary: "Fallback Gemini executed",
            edits: [],
            usageRecord: { provider_kind: "GeminiProvider", model: "gemini-2.5-pro", tokens_used: 500, requests_count: 1, telemetry_available: true },
          };
        },
      }),
      verifyFn: async () => {
        verifyAttempt += 1;
        if (verifyAttempt === 1) {
          return { total_count: 1, passed_count: 0, failed_count: 1, lint_passed: true, build_passed: false, command: "npm test", duration_seconds: 0.2, cases: [], failureOutput: "Missing export" };
        }
        return { total_count: 1, passed_count: 1, failed_count: 0, lint_passed: true, build_passed: true, command: "npm test", duration_seconds: 0.2, cases: [] };
      },
      previewFn: async ({ frameworkInfo }) => ({
        status: "READY",
        url: "https://preview.swaplyone.dev",
        framework: frameworkInfo.framework,
        build_command: "npm run build",
        start_command: "npm run preview",
        build_log_excerpt: ["OK"],
        build_error_message: null,
      }),
    });

    assert.equal(res.status, "REVIEW_REQUIRED");
    assert.equal(res.providerKind, "GeminiProvider");
    assert.equal(res.fallbackFromProvider, "AntigravitySDKProvider");
    assert.equal(verifyAttempt, 2);
    assert.equal(callbacks.some((c) => Boolean(c.fallback_notice)), true);
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("executeWorkerTask handles rollback action and guards protected main branch", async () => {
  await assert.rejects(
    () => rollbackFeatureBranch({ workspaceDir: os.tmpdir(), cloneUrl: "https://github.com/o/r.git", featureBranch: "main", baseBranch: "main" }),
    /Safety guard/,
  );

  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-rollback-"));
  const callbacks = [];
  try {
    const fakeSupabase = {
      async fetchTaskBundle(taskId) {
        return {
          task: {
            id: taskId,
            title: "Rollback check",
            repository_name: "swaply-team/SwaplyOne",
            base_branch: "main",
            feature_branch: "agenthub/feat-rb",
            provider_kind: "AntigravitySDKProvider",
            selected_model: "antigravity-agent-sdk-v1",
            revision_count: 1,
          },
          repository: { owner: "swaply-team", name: "SwaplyOne", clone_url: "https://github.com/swaply-team/SwaplyOne.git" },
          installation: null,
          messages: [{ sender: "user", author_label: "You", body: "Revert" }],
          projectMemory: { summary: "Use Next.js App Router", conventions: "Strict TypeScript" },
        };
      },
      async isCancellationRequested() { return false; },
      async emitCallback(payload) { callbacks.push(payload); return { ok: true }; },
    };

    const res = await executeWorkerTask({
      taskId: "t-rb",
      action: "rollback",
      workspaceRoot: sandbox,
      supabaseClient: fakeSupabase,
      workspaceOps: {
        async prepareIsolatedWorkspace({ workspaceRoot: root, taskId }) {
          const dir = path.join(root, taskId);
          await fs.mkdir(dir, { recursive: true });
          return { workspaceDir: dir, baseSha: "abc", mergeBaseSha: "abc", checkedOutExisting: true };
        },
        async rollbackFeatureBranch() {
          return { rolledBack: true, rollbackCommitSha: "rev9999" };
        },
      },
    });

    assert.equal(res.status, "REVIEW_REQUIRED");
    assert.equal(res.rollbackCommitSha, "rev9999");
    assert.equal(callbacks.some((c) => c.rollback_commit_sha === "rev9999"), true);
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("executeWorkerTask injects projectMemory and handles agentQuestion pause", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-mem-q-"));
  const callbacks = [];
  let seenInstructions = "";
  try {
    const fakeSupabase = {
      async fetchTaskBundle(taskId) {
        return {
          task: {
            id: taskId,
            display_number: 1099,
            title: "Clarify pricing tier",
            repository_name: "swaply-team/SwaplyOne",
            base_branch: "main",
            feature_branch: "agenthub/pricing",
            provider_kind: "AntigravitySDKProvider",
            selected_model: "antigravity-agent-sdk-v1",
            revision_count: 1,
          },
          repository: { owner: "swaply-team", name: "SwaplyOne", clone_url: "https://github.com/swaply-team/SwaplyOne.git" },
          installation: null,
          messages: [{ sender: "user", author_label: "You", body: "Add pricing page" }],
          projectMemory: { summary: "Sakura palette only", conventions: "Always test billing forms" },
        };
      },
      async isCancellationRequested() { return false; },
      async emitCallback(payload) { callbacks.push(payload); return { ok: true }; },
    };

    const res = await executeWorkerTask({
      taskId: "t-q",
      action: "start",
      workspaceRoot: sandbox,
      supabaseClient: fakeSupabase,
      workspaceOps: {
        async prepareIsolatedWorkspace({ workspaceRoot: root, taskId }) {
          const dir = path.join(root, taskId);
          await fs.mkdir(dir, { recursive: true });
          await fs.writeFile(path.join(dir, "package.json"), JSON.stringify({ dependencies: { next: "15.0.0" } }), "utf8");
          return { workspaceDir: dir, baseSha: "abc", mergeBaseSha: "abc", checkedOutExisting: false };
        },
      },
      providerFactory: () => ({
        async execute({ instructionsText }) {
          seenInstructions = instructionsText;
          return {
            summary: "Need user confirmation",
            edits: [],
            agentQuestion: "Should the Pro tier bill monthly or yearly by default?",
          };
        },
      }),
    });

    assert.match(seenInstructions, /Sakura palette only/);
    assert.match(seenInstructions, /Always test billing forms/);
    assert.equal(res.status, "WAITING_FOR_INPUT");
    assert.equal(callbacks.some((c) => Boolean(c.agent_question?.question)), true);
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("multi-account isolation routes Profile A vs Profile B credentials cleanly and never switches engine on auth failure", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-multi-acct-"));
  const seenAccounts = [];
  const callbacks = [];

  try {
    const runWithAccount = async (accountId, secret, shouldFailAuth = false, autoFallback = true) => {
      const fakeSupabase = {
        async fetchTaskBundle(taskId) {
          return {
            task: {
              id: taskId,
              title: "Multi-account check",
              repository_name: "org/repo",
              base_branch: "main",
              feature_branch: `agenthub/${taskId}`,
              provider_kind: "AntigravitySDKProvider",
              selected_model: "antigravity-agent-sdk-v1",
              revision_count: 1,
              auto_fallback_enabled: autoFallback,
              workspace_profile_id: `profile-${accountId}`,
              antigravity_account_id: accountId,
            },
            repository: { owner: "org", name: "repo", clone_url: "https://github.com/org/repo.git" },
            installation: null,
            messages: [{ sender: "user", author_label: "You", body: "Check account isolation" }],
            antigravityCredentials: { account_id: accountId, auth_mode: "gemini_api_key", secret },
            githubToken: `gh_tok_${accountId}`,
          };
        },
        async isCancellationRequested() { return false; },
        async emitCallback(payload) { callbacks.push(payload); return { ok: true }; },
      };

      const workspaceOps = {
        async prepareIsolatedWorkspace({ workspaceRoot: root, taskId, accessToken }) {
          assert.equal(accessToken, `gh_tok_${accountId}`);
          const dir = path.join(root, taskId);
          await fs.mkdir(dir, { recursive: true });
          await fs.writeFile(path.join(dir, "package.json"), JSON.stringify({ dependencies: { vite: "5.0.0" } }), "utf8");
          return { workspaceDir: dir, baseSha: "abc", mergeBaseSha: "abc", checkedOutExisting: false };
        },
        async collectWorkingTreeChanges() { return []; },
        async commitWorkingTree() { return { committed: false, commitSha: "abc" }; },
      };

      return await executeWorkerTask({
        taskId: `task-${accountId}`,
        workspaceRoot: sandbox,
        supabaseClient: fakeSupabase,
        workspaceOps,
        providerFactory: (kind) => ({
          async execute({ antigravityAuth, isolatedHome }) {
            seenAccounts.push({ kind, accountId: antigravityAuth.account_id, secret: antigravityAuth.secret, isolatedHome });
            if (shouldFailAuth) {
              throw new Error("401 unauthorized: API key expired");
            }
            return { summary: `Done by ${accountId}`, edits: [] };
          },
        }),
        verifyFn: async () => ({ total_count: 1, passed_count: 1, failed_count: 0, lint_passed: true, build_passed: true, command: "npm test", duration_seconds: 0.1, cases: [] }),
        previewFn: async ({ frameworkInfo }) => ({ status: "READY", url: "https://preview.swaplyone.dev", framework: frameworkInfo.framework, build_command: "npm run build", start_command: "npm run preview", build_log_excerpt: ["OK"], build_error_message: null }),
      });
    };

    const resA = await runWithAccount("acct-A", "secret-key-A");
    const resB = await runWithAccount("acct-B", "secret-key-B");
    assert.equal(resA.status, "REVIEW_REQUIRED");
    assert.equal(resB.status, "REVIEW_REQUIRED");
    assert.equal(seenAccounts[0].secret, "secret-key-A");
    assert.equal(seenAccounts[1].secret, "secret-key-B");
    assert.notEqual(seenAccounts[0].isolatedHome, seenAccounts[1].isolatedHome);

    // Expired/invalid Antigravity auth MUST emit auth_expired=true and NEVER fall back to Gemini
    await assert.rejects(() => runWithAccount("acct-expired", "bad-secret", true, true), /401 unauthorized/);
    assert.equal(callbacks.some((c) => c.auth_expired === true && c.status === "FAILED"), true);
    assert.equal(seenAccounts.filter((s) => s.accountId === "acct-expired").every((s) => s.kind === "AntigravitySDKProvider"), true);
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("createWorkerServer enforces HMAC dispatch signatures, health endpoint, and duplicate task locks", async () => {
  const secret = "test-worker-secret-123456";
  let releaseTask;
  const blocker = new Promise((resolve) => { releaseTask = resolve; });
  const { server, gracefulShutdown } = createWorkerServer({
    workerName: "test-docker-worker",
    callbackSecret: secret,
    executeFn: async () => blocker,
    supabaseClient: { supabaseUrl: "" },
  });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address();
  const base = `http://127.0.0.1:${port}`;

  try {
    const health = await fetch(`${base}/health`);
    assert.equal(health.status, 200);
    const healthJson = await health.json();
    assert.equal(healthJson.ok, true);

    const badSig = await fetch(`${base}/dispatch`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-AgentHub-Signature": "sha256=deadbeef" },
      body: JSON.stringify({ task_id: "t-1", action: "start" }),
    });
    assert.equal(badSig.status, 401);

    const payload = JSON.stringify({ task_id: "t-1", action: "start" });
    const sig = signCallbackPayload(secret, payload);
    const okResp = await fetch(`${base}/dispatch`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-AgentHub-Signature": sig },
      body: payload,
    });
    assert.equal(okResp.status, 202);

    const dupResp = await fetch(`${base}/dispatch`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-AgentHub-Signature": sig },
      body: payload,
    });
    assert.equal(dupResp.status, 409);
  } finally {
    releaseTask();
    await gracefulShutdown();
  }
});

test("AntigravitySDKProvider streams live [AGY_EVENT] terminal, plan, and usage telemetry", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-agy-stream-"));
  const receivedLogs = [];
  try {
    const provider = new AntigravitySDKProvider({
      execImpl: async () => ({
        stdout: JSON.stringify({
          summary: "Implemented auth service cleanly.",
          plan_summary: "1. Inspect repo\n2. Create service\n3. Run tests",
          agent_explanation: "Added session helper and unit coverage.",
          antigravity_session_id: "task-stream-1",
          usage_telemetry: { tokens_used: 1420, telemetry_available: true },
          edits: [],
        }),
        stderr: [
          `[AGY_EVENT] ${JSON.stringify({ kind: "plan", severity: "STEP", message: "1. Inspect repo" })}`,
          `[AGY_EVENT] ${JSON.stringify({ kind: "terminal", severity: "PASS", message: "$ npm test\\n2 passed", metadata: { tool: "run_command" } })}`,
          `[AGY_EVENT] ${JSON.stringify({ kind: "tool", severity: "INFO", message: "edit_file(src/app.ts)" })}`,
        ].join("\n"),
      }),
    });

    const res = await provider.execute({
      taskId: "task-stream-1",
      sessionDir: path.join(sandbox, "sessions"),
      workspaceDir: sandbox,
      model: "antigravity-agent-sdk-v1",
      instructionsText: "Follow strict typing.",
      messages: [{ sender: "user", body: "Add auth helper" }],
      repoFiles: ["src/app.ts"],
      frameworkInfo: { framework: "Next.js", buildCommand: "npm run build", testCommand: "npm test" },
      antigravityAuth: { auth_mode: "gemini_api_key", secret: "fake-key-for-test" },
      onLog: async (severity, message, entryKind, metadata) => {
        receivedLogs.push({ severity, message, entryKind, metadata });
      },
    });

    assert.equal(res.planSummary, "1. Inspect repo\n2. Create service\n3. Run tests");
    assert.equal(res.antigravitySessionId, "task-stream-1");
    assert.equal(res.usageRecord.tokens_used, 1420);
    assert.equal(res.usageRecord.telemetry_available, true);
    assert.equal(receivedLogs.some((l) => l.entryKind === "plan"), true);
    assert.equal(receivedLogs.some((l) => l.entryKind === "terminal"), true);
    assert.equal(receivedLogs.some((l) => l.entryKind === "tool"), true);
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("executeWorkerTask persistent container workspace withholds auto-push until authorize_push is true", async () => {
  const sandbox = await fs.mkdtemp(path.join(os.tmpdir(), "agenthub-auth-push-"));
  const workspaceRoot = path.join(sandbox, "root");
  const pushedBranches = [];
  const callbacks = [];

  try {
    const result = await executeWorkerTask({
      taskId: "task-persist-push",
      workspaceRoot,
      supabaseClient: {
        async fetchTaskBundle(id) {
          return {
            task: {
              id,
              repository_name: "org/app",
              title: "Build dashboard",
              base_branch: "main",
              feature_branch: "agenthub/dashboard",
              provider_kind: "AntigravitySDKProvider",
              execution_target: "container_worker",
              authorize_push: false,
            },
            repository: { owner: "org", name: "app", clone_url: "https://github.com/org/app.git" },
            installation: null,
            githubToken: "ghp_test1234567890",
            messages: [{ sender: "user", body: "Create page" }],
            projectMemory: null,
          };
        },
        async isCancellationRequested() { return false; },
        async emitCallback(payload) { callbacks.push(payload); return { ok: true }; },
      },
      workspaceOps: {
        async prepareIsolatedWorkspace({ workspaceRoot: root, taskId }) {
          const dir = path.join(root, taskId);
          await fs.mkdir(dir, { recursive: true });
          await fs.writeFile(path.join(dir, "package.json"), JSON.stringify({ dependencies: { vite: "5.0.0" } }), "utf8");
          return { workspaceDir: dir, baseSha: "abc", mergeBaseSha: "abc", checkedOutExisting: false };
        },
        async collectWorkingTreeChanges() { return []; },
        async commitWorkingTree() { return { committed: true, commitSha: "deadbeef" }; },
        async pushFeatureBranch({ featureBranch }) {
          pushedBranches.push(featureBranch);
          return { pushed: true, commitSha: "deadbeef" };
        },
      },
      providerFactory: () => ({
        async execute() {
          return {
            summary: "Done",
            planSummary: "1. Build dashboard",
            agentExplanation: "Built responsive layout.",
            antigravitySessionId: "task-persist-push",
            edits: [],
          };
        },
      }),
      verifyFn: async () => ({ total_count: 1, passed_count: 1, failed_count: 0, lint_passed: true, build_passed: true, command: "npm test", duration_seconds: 0.1, cases: [] }),
      previewFn: async ({ frameworkInfo }) => ({ status: "READY", url: "https://preview.swaplyone.dev", framework: frameworkInfo.framework, build_command: "npm run build", start_command: "npm run preview", build_log_excerpt: ["OK"], build_error_message: null }),
    });

    assert.equal(result.status, "REVIEW_REQUIRED");
    assert.equal(pushedBranches.length, 0);
    const reviewCb = callbacks.find((c) => c.status === "REVIEW_REQUIRED");
    assert.equal(reviewCb.plan_summary, "1. Build dashboard");
    assert.equal(reviewCb.cloud_workspace_update?.status, "READY");
  } finally {
    await fs.rm(sandbox, { recursive: true, force: true });
  }
});

test("AntigravitySDKProvider extracts structured runner error without [AGY_EVENT] noise and createWorkerServer shuts down when idle", async () => {
  const provider = new AntigravitySDKProvider({
    execImpl: async () => {
      const err = new Error("exit 1");
      err.stderr = [
        `[AGY_EVENT] ${JSON.stringify({ kind: "log", severity: "STEP", message: "Spawning session" })}`,
        JSON.stringify({ error: "Error 403, Message: Agent Platform API has not been used in project 414812689386" }),
      ].join("\n");
      throw err;
    },
  });

  await assert.rejects(
    () =>
      provider.execute({
        workspaceDir: process.cwd(),
        messages: [{ sender: "user", body: "hello" }],
        repoFiles: [],
        frameworkInfo: { framework: "Node API" },
      }),
    (err) => {
      assert.match(err.message, /Error 403/);
      assert.doesNotMatch(err.message, /\[AGY_EVENT\]/);
      return true;
    },
  );

  // Test idle shutdown emits offline heartbeat and closes server
  const heartbeats = [];
  const { server } = createWorkerServer({
    workerName: "idle-cost-guard-worker",
    callbackSecret: "secret-1234567890123456",
    idleShutdownMinutes: 0.002,
    supabaseClient: {
      supabaseUrl: "https://example.supabase.co",
      async emitCallback(payload) {
        heartbeats.push(payload.worker_heartbeat?.status);
        return { ok: true };
      },
    },
  });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  await new Promise((resolve) => {
    const deadline = setTimeout(resolve, 2500);
    server.on("close", () => {
      clearTimeout(deadline);
      resolve();
    });
  });
  assert.equal(server.listening, false);
  assert.equal(heartbeats.includes("offline"), true);
});

test("AntigravityCLIProvider routes agy_cli_session, strips API billing env keys, continues conversations, and never falls back on auth errors", async () => {
  const { EventEmitter } = await import("node:events");
  const { PassThrough } = await import("node:stream");

  // 1. Factory routing
  const routed = createCodingProvider("AntigravitySDKProvider", { authMode: "agy_cli_session", runner: "agy_cli" });
  assert.equal(routed instanceof AntigravityCLIProvider, true);
  assert.equal(routed.kind, "AntigravitySDKProvider");
  assert.equal(routed.isManagedRemoteAgentsAPI, false);

  const routedAcp = createCodingProvider("AntigravitySDKProvider", { authMode: "agy_cli_session" });
  assert.equal(routedAcp instanceof AntigravityACPProvider, true);

  // 2. Strict environment sanitization (zero Vertex/Gemini billing keys leaked)
  const sanitized = buildSanitizedAgyEnv({
    PATH: "/usr/bin",
    GEMINI_API_KEY: "AIzaShouldStrip",
    ANTIGRAVITY_API_KEY: "AQ.ShouldStrip",
    GOOGLE_APPLICATION_CREDENTIALS: "/tmp/sa.json",
    GOOGLE_GENAI_USE_VERTEXAI: "true",
    GITHUB_TOKEN: "ghp_strip",
    VERCEL_TOKEN: "vcp_strip",
    SUPABASE_SERVICE_ROLE_KEY: "sb_strip",
  });
  assert.equal(sanitized.GEMINI_API_KEY, undefined);
  assert.equal(sanitized.ANTIGRAVITY_API_KEY, undefined);
  assert.equal(sanitized.GOOGLE_APPLICATION_CREDENTIALS, undefined);
  assert.equal(sanitized.GOOGLE_GENAI_USE_VERTEXAI, undefined);
  assert.equal(sanitized.GITHUB_TOKEN, undefined);
  assert.equal(sanitized.VERCEL_TOKEN, undefined);
  assert.equal(sanitized.SUPABASE_SERVICE_ROLE_KEY, undefined);
  assert.equal(sanitized.AGY_CLI_DISABLE_AUTO_UPDATE, "true");

  // 3. Model slug normalization avoids non-CLI legacy aliases
  assert.equal(resolveAgyModelFlag("antigravity-agent-sdk-v1"), null);
  assert.equal(resolveAgyModelFlag("gemini-4-hydrogen-medium"), "gemini-4-hydrogen-medium");

  // 4. Genuine `agy usage` TSV parsing
  const parsedQuota = parseAgyUsageLines(
    "Gemini Models\tWeekly Limit Remaining\t58%\t2026-12-21T04:34:31Z\nGemini Models\tFive Hour Limit Remaining\t27%\t2026-12-14T15:27:11Z\n",
  );
  assert.equal(parsedQuota.length, 2);
  assert.equal(parsedQuota[0].remaining, "58%");

  // 5. Stream-JSON execution + --conversation continuation + zero billing telemetry
  const spawnedCalls = [];
  const fakeSpawn = (bin, args, opts) => {
    spawnedCalls.push({ bin, args, opts });
    const child = new EventEmitter();
    child.stdout = new PassThrough();
    child.stderr = new PassThrough();
    child.kill = () => {};
    process.nextTick(() => {
      const convId = "conv-uuid-1234";
      child.stdout.write(
        JSON.stringify({ event: "init", conversation_id: convId, init: { cwd: opts.cwd, permission_mode: "always-proceed" } }) + "\n",
      );
      child.stdout.write(
        JSON.stringify({
          event: "step_update",
          step_update: {
            conversation_id: convId,
            step_index: 1,
            state: "DONE",
            step_type: "tool",
            tool_name: "write_to_file",
            duration_seconds: 0.12,
            tool_info: { name: "write_to_file", parameters: { TargetFile: "counter.js" }, output: "ok" },
          },
        }) + "\n",
      );
      child.stdout.write(
        JSON.stringify({
          event: "result",
          result: {
            conversation_id: convId,
            status: "SUCCESS",
            response: "Created counter app and verified tests.",
            duration_seconds: 2.1,
            num_turns: 1,
            usage: { input_tokens: 120, output_tokens: 45, thinking_tokens: 10, cache_read_tokens: 50, total_tokens: 165 },
          },
        }) + "\n",
      );
      child.stdout.end();
      child.stderr.end();
      child.emit("close", 0);
    });
    return child;
  };

  const cliProvider = new AntigravityCLIProvider({
    binaryPath: "agy",
    checkStatusBeforeRun: false,
    queryUsageAfterRun: false,
    spawnImpl: fakeSpawn,
  });

  const logs = [];
  const res = await cliProvider.execute({
    workspaceDir: os.tmpdir(),
    model: "antigravity-agent-sdk-v1",
    existingSessionId: "prev-conv-999",
    messages: [
      { sender: "user", author_label: "You", body: "Build counter" },
      { sender: "agent", author_label: "Antigravity", body: "Built counter" },
      { sender: "user", author_label: "You", body: "Add reset button" },
    ],
    repoFiles: ["package.json"],
    frameworkInfo: { framework: "Node API" },
    antigravityAuth: { auth_mode: "agy_cli_session", account_identity: "user@example.com" },
    onLog: async (sev, msg, kind) => logs.push({ sev, msg, kind }),
  });

  assert.equal(spawnedCalls.length, 1);
  assert.equal(spawnedCalls[0].args.includes("--output-format"), true);
  assert.equal(spawnedCalls[0].args.includes("stream-json"), true);
  assert.equal(spawnedCalls[0].args.includes("--dangerously-skip-permissions"), true);
  assert.equal(spawnedCalls[0].args.includes("--conversation"), true);
  assert.equal(spawnedCalls[0].args.includes("prev-conv-999"), true);
  assert.equal(spawnedCalls[0].args.includes("--model"), false);
  assert.equal(res.antigravitySessionId, "conv-uuid-1234");
  assert.equal(res.usageRecord.tokens_used, 165);
  assert.equal(res.usageRecord.estimated_cost_usd, 0);
  assert.equal(logs.some((l) => l.kind === "tool" && l.msg.includes("write_to_file")), true);

  // 6. Auth failure inside agy CLI sets isAuthError=true and blocks Gemini fallback in run-worker
  const authFailSpawn = () => {
    const child = new EventEmitter();
    child.stdout = new PassThrough();
    child.stderr = new PassThrough();
    child.kill = () => {};
    process.nextTick(() => {
      child.stdout.write(
        JSON.stringify({ event: "result", result: { conversation_id: "", status: "ERROR", error: "authentication required" } }) + "\n",
      );
      child.stdout.end();
      child.stderr.write("authentication required\n");
      child.stderr.end();
      child.emit("close", 1);
    });
    return child;
  };

  const failingCli = new AntigravityCLIProvider({
    binaryPath: "agy",
    checkStatusBeforeRun: false,
    queryUsageAfterRun: false,
    spawnImpl: authFailSpawn,
  });

  await assert.rejects(
    () => failingCli.execute({ workspaceDir: os.tmpdir(), messages: [{ sender: "user", body: "hi" }] }),
    (err) => err.isAuthError === true && /authentication required/i.test(err.message),
  );
});

test("AntigravityACPProvider blocks on session/request_permission for ACCEPT/REJECT, drains prompt_queue, and worker-server recovers tasks", async () => {
  const { EventEmitter } = await import("node:events");
  const { PassThrough } = await import("node:stream");

  const rpcResponsesSent = [];
  const methodsSeen = [];
  const fakeAcpSpawn = (bin, args, opts) => {
    assert.deepEqual(args, ["acp"]);
    assert.equal(opts.env.GEMINI_API_KEY, undefined);
    const child = new EventEmitter();
    child.stdout = new PassThrough();
    child.stderr = new PassThrough();
    child.stdin = new PassThrough();
    child.kill = () => {
      child.stdout.end();
      child.stderr.end();
      child.emit("close", 0);
    };

    let inBuf = "";
    let turnIndex = 0;
    child.stdin.setEncoding("utf8");
    child.stdin.on("data", (chunk) => {
      inBuf += chunk;
      const lines = inBuf.split(/\r?\n/);
      inBuf = lines.pop() ?? "";
      for (const line of lines) {
        if (!line.trim()) continue;
        const msg = JSON.parse(line);
        if (msg.method) methodsSeen.push(msg.method);
        if (msg.method === "initialize") {
          child.stdout.write(JSON.stringify({ jsonrpc: "2.0", id: msg.id, result: { protocolVersion: 1 } }) + "\n");
        } else if (msg.method === "session/load") {
          child.stdout.write(
            JSON.stringify({
              jsonrpc: "2.0",
              id: msg.id,
              result: {
                sessionId: msg.params.sessionId,
                models: { currentModelId: "gemini-4-hydrogen-high", availableModels: [{ modelId: "gemini-4-hydrogen-high", name: "Gemini 4 Hydrogen (High)" }] },
                _meta: { antigravity: { tier: { name: "Google AI Pro · Trial", id: "g1-pro-tier" } } },
              },
            }) + "\n",
          );
        } else if (msg.method === "session/set_mode") {
          child.stdout.write(JSON.stringify({ jsonrpc: "2.0", id: msg.id, result: {} }) + "\n");
        } else if (msg.method === "session/prompt") {
          turnIndex += 1;
          const promptId = msg.id;
          // Emit permission request on Turn 1 (command) and wait for client response before completing Turn 1
          const permRpcId = `perm-${turnIndex}`;
          child._pendingPromptId = promptId;
          child.stdout.write(
            JSON.stringify({
              jsonrpc: "2.0",
              id: permRpcId,
              method: "session/request_permission",
              params: {
                sessionId: msg.params.sessionId,
                toolCall: {
                  toolCallId: `call-${turnIndex}`,
                  name: "run_command",
                  title: turnIndex === 1 ? "npm test" : "rm -rf dist",
                  rawInput: { CommandLine: turnIndex === 1 ? "npm test" : "rm -rf dist", TargetFile: "package.json" },
                },
                options: [
                  { optionId: "allow", name: "Allow", kind: "allow_once" },
                  { optionId: "deny", name: "Deny", kind: "reject_once" },
                ],
              },
            }) + "\n",
          );
        } else if (msg.id && String(msg.id).startsWith("perm-")) {
          rpcResponsesSent.push(msg);
          child.stdout.write(
            JSON.stringify({
              jsonrpc: "2.0",
              method: "session/update",
              params: { sessionId: "acp-sess-1", update: { sessionUpdate: "agent_message_chunk", content: { type: "text", text: `Turn ${turnIndex} done. ` } } },
            }) + "\n",
          );
          child.stdout.write(
            JSON.stringify({
              jsonrpc: "2.0",
              id: child._pendingPromptId,
              result: { stopReason: "end_turn", usage: { inputTokens: 100, outputTokens: 25, totalTokens: 125 * turnIndex } },
            }) + "\n",
          );
        }
      }
    });
    return child;
  };

  const acp = new AntigravityACPProvider({
    binaryPath: "agy",
    checkStatusBeforeRun: false,
    queryUsageAfterRun: false,
    spawnImpl: fakeAcpSpawn,
  });

  const permissionsSeen = [];
  let queueCount = 0;
  let queuedMarkedComplete = false;
  const acpRes = await acp.execute({
    workspaceDir: os.tmpdir(),
    existingSessionId: "acp-sess-1",
    messages: [{ sender: "user", body: "Run tests" }],
    onPermissionRequest: async (details) => {
      permissionsSeen.push(details);
      return permissionsSeen.length === 1
        ? { decision: "ACCEPTED", decision_option_id: "allow" }
        : { decision: "REJECTED", decision_option_id: "deny" };
    },
    onNextQueuedPrompt: async () => {
      queueCount += 1;
      if (queueCount === 1) {
        return {
          id: "pq-1",
          position: 1,
          prompt_text: "Try destructive command",
          onCompleted: async () => {
            queuedMarkedComplete = true;
          },
        };
      }
      return null;
    },
  });

  assert.equal(methodsSeen.includes("session/load"), true);
  assert.equal(permissionsSeen.length, 2);
  assert.equal(permissionsSeen[0].risk_level, "medium");
  assert.equal(permissionsSeen[1].risk_level, "high");
  assert.equal(rpcResponsesSent[0].result.outcome.optionId, "allow");
  assert.equal(rpcResponsesSent[1].result.outcome.optionId, "deny");
  assert.equal(queuedMarkedComplete, true);
  assert.equal(acpRes.antigravityTier, "Google AI Pro · Trial");
  assert.equal(acpRes.usageRecord.requests_count, 2);
  assert.equal(acpRes.usageRecord.estimated_cost_usd, 0);

  // Verify worker-server /permission-decision and recoverInterruptedTasks
  const recoveredCalls = [];
  const { server, permissionBroker, recoverInterruptedTasks } = createWorkerServer({
    workerName: "acp-recovery-worker",
    callbackSecret: "secret-1234567890123456",
    executeFn: async ({ taskId, action }) => {
      recoveredCalls.push({ taskId, action });
    },
    supabaseClient: {
      supabaseUrl: "https://example.supabase.co",
      async emitCallback() { return { ok: true }; },
      async fetchInterruptedTasks() { return [{ id: "task-recover-1", status: "WAITING_PERMISSION" }]; },
    },
  });

  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  try {
    const addr = server.address();
    const decisionBody = JSON.stringify({
      permission_request_id: "perm-uuid-99",
      decision: "ACCEPTED",
      decision_option_id: "allow",
    });
    const waitPromise = permissionBroker.waitNext("perm-uuid-99", 2000);
    const resp = await fetch(`http://127.0.0.1:${addr.port}/permission-decision`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-AgentHub-Signature": signCallbackPayload("secret-1234567890123456", decisionBody),
      },
      body: decisionBody,
    });
    assert.equal(resp.status, 200);
    const delivered = await waitPromise;
    assert.equal(delivered?.decision, "ACCEPTED");

    const recovered = await recoverInterruptedTasks();
    assert.deepEqual(recovered, ["task-recover-1"]);
    await new Promise((r) => setTimeout(r, 20));
    assert.equal(recoveredCalls[0]?.action, "recover");
  } finally {
    server.close();
  }
});

test("windows-host parses env files, extracts free trycloudflare URL, enforces loopback & secret fail-closed, and updates worker endpoint dynamically", async () => {
  const parsed = parseEnvContent(`
# comment
SUPABASE_URL="https://example.supabase.co"
AGENTHUB_WORKER_CALLBACK_SECRET='super-secret-callback-value'
PORT=8080
  `);
  assert.equal(parsed.SUPABASE_URL, "https://example.supabase.co");
  assert.equal(parsed.AGENTHUB_WORKER_CALLBACK_SECRET, "super-secret-callback-value");
  assert.equal(parsed.PORT, "8080");

  const tmpDir = await fs.mkdtemp(path.join(os.tmpdir(), "sf-win-env-"));
  try {
    const envPath = path.join(tmpDir, "worker.env");
    await fs.writeFile(envPath, "SUPABASE_URL=https://x.supabase.co\nAGENTHUB_WORKER_CALLBACK_SECRET=0123456789abcdef\n", "utf8");
    const targetEnv = { SUPABASE_SERVICE_ROLE_KEY: "srv-key", LOCALAPPDATA: tmpDir };
    const loaded = loadEnvFile(envPath, targetEnv);
    assert.equal(loaded.loaded, true);
    assert.equal(targetEnv.SUPABASE_URL, "https://x.supabase.co");

    applyWindowsHostDefaults(targetEnv);
    assert.equal(targetEnv.AGENTHUB_WORKER_KIND, "persistent_vm");
    assert.equal(targetEnv.ANTIGRAVITY_RUNNER, "acp");
    assert.equal(targetEnv.HOST, "127.0.0.1");
    assert.equal(targetEnv.AGENTHUB_PERSIST_WORKSPACES, "true");
    assert.equal(validateWindowsHostConfig(targetEnv).length, 0);

    // Fail-closed on public HOST or missing callback secret
    const badEnv = { ...targetEnv, HOST: "0.0.0.0", AGENTHUB_WORKER_CALLBACK_SECRET: "short" };
    const badErrors = validateWindowsHostConfig(badEnv);
    assert.equal(badErrors.length, 2);
  } finally {
    await fs.rm(tmpDir, { recursive: true, force: true });
  }

  assert.equal(
    extractTryCloudflareUrl("2026-12-14T17:10:00Z INF |  https://spark-fern-dawn.trycloudflare.com  |"),
    "https://spark-fern-dawn.trycloudflare.com",
  );
  assert.equal(extractTryCloudflareUrl("no tunnel url here"), null);
  assert.deepEqual(buildCloudflaredArgs({ port: 8080, host: "127.0.0.1" }), [
    "tunnel",
    "--no-autoupdate",
    "--url",
    "http://127.0.0.1:8080",
  ]);
  assert.deepEqual(buildCloudflaredArgs({ tunnelToken: "tok" }), [
    "tunnel",
    "--no-autoupdate",
    "run",
  ]);

  // Verify dynamic endpoint_url updates & default persistent_vm kind on worker-server
  const heartbeats = [];
  const w = createWorkerServer({
    workerName: "win-test-laptop",
    callbackSecret: "secret-1234567890123456",
    supabaseClient: {
      supabaseUrl: "https://example.supabase.co",
      async emitCallback(payload) {
        heartbeats.push(payload?.worker_heartbeat);
        return { ok: true };
      },
      async fetchInterruptedTasks() { return []; },
    },
  });
  w.setEndpointUrl("https://spark-fern-dawn.trycloudflare.com");
  await w.sendHeartbeat("online");
  assert.equal(heartbeats[0]?.name, "win-test-laptop");
  assert.equal(heartbeats[0]?.worker_kind, "persistent_vm");
  assert.equal(heartbeats[0]?.endpoint_url, "https://spark-fern-dawn.trycloudflare.com");
});

test("ACP file activity extraction, non-fake active editor detection, local workspace discovery, and GitHub-optional execution work end-to-end", async () => {
  const actMod = extractAcpFileActivity({ name: "replace_file_content", rawInput: { TargetFile: "src/App.swift" } });
  assert.equal(actMod?.action, "modified");
  assert.equal(actMod?.file_path, "src/App.swift");

  const actRead = extractAcpFileActivity({ name: "view_file", rawInput: { AbsolutePath: "/repo/Package.swift" } });
  assert.equal(actRead?.action, "read");

  const tmpRoot = await fs.mkdtemp(path.join(os.tmpdir(), "sf-local-ws-"));
  try {
    const projectDir = path.join(tmpRoot, "sample-project");
    await fs.mkdir(projectDir, { recursive: true });
    await fs.writeFile(path.join(projectDir, "package.json"), JSON.stringify({ name: "sample-project" }), "utf8");
    await fs.writeFile(path.join(projectDir, "index.js"), "console.log('ok');\n", "utf8");

    // Never fabricates active_editor_file when companion signal is absent
    assert.equal(readVerifiedActiveEditorFile(tmpRoot), null);

    const discovered = await discoverLocalWorkspaces([tmpRoot], { dataDir: tmpRoot });
    assert.equal(discovered.length, 1);
    assert.equal(discovered[0].name, "sample-project");
    assert.equal(discovered[0].active_editor_file, null);
    assert.ok(discovered[0].recently_modified_file);

    // Execute worker task directly against local workspace without GitHub repository
    const callbacks = [];
    const res = await executeWorkerTask({
      taskId: "task-local-1",
      action: "start",
      workspaceRoot: tmpRoot,
      supabaseClient: {
        async isCancellationRequested() { return false; },
        async fetchTaskBundle() {
          return {
            task: {
              id: "task-local-1",
              title: "Edit local index.js",
              repository_id: null,
              repository_name: "sample-project",
              local_workspace_id: "ws-local-1",
              local_workspace_path: projectDir,
              base_branch: "main",
              feature_branch: "local",
              provider_kind: "AntigravitySDKProvider",
              selected_model: "agy-pro-default",
              execution_target: "container_worker",
              authorize_push: false,
            },
            repository: null,
            localWorkspace: { id: "ws-local-1", workspace_path: projectDir, name: "sample-project" },
            installation: null,
            messages: [{ sender: "user", author_label: "You", body: "Add helper" }],
            queuedPrompts: [],
            pendingPermissions: [],
            projectMemory: null,
            antigravityCredentials: { auth_mode: "agy_cli_session", account_identity: "user@example.com" },
            githubToken: null,
          };
        },
        async emitCallback(payload) {
          callbacks.push(payload);
          return { ok: true };
        },
      },
      providerFactory: () => ({
        async execute(ctx) {
          await ctx.onFileActivity?.({ file_path: "index.js", action: "modified", source: "acp", at: new Date().toISOString() });
          return {
            summary: "Updated local workspace",
            agentExplanation: "Modified index.js directly in local workspace.",
            edits: [],
            usageRecord: { provider_kind: "AntigravitySDKProvider", model: "agy-pro-default", tokens_used: 120, requests_count: 1, estimated_cost_usd: 0, telemetry_available: true },
          };
        },
      }),
      verifyFn: async () => ({
        total_count: 1,
        passed_count: 1,
        failed_count: 0,
        lint_passed: true,
        build_passed: true,
        command: "node index.js",
        duration_seconds: 0.1,
        cases: [],
      }),
    });

    assert.equal(res.status, "REVIEW_REQUIRED");
    assert.equal(callbacks.some((c) => c.file_activity?.file_path === "index.js"), true);
    assert.equal(callbacks.some((c) => c.cloud_workspace_update?.workspace_path === projectDir), true);

    // Verify Antigravity IDE open-window & active-tab parsing (live vs saved distinction)
    const parsedWin = parseIdeWindowTitle("sample-project - Antigravity IDE - index.js");
    assert.equal(parsedWin.projectName, "sample-project");
    assert.equal(parsedWin.activeTab, "index.js");

    const fakeStorage = path.join(tmpRoot, "storage.json");
    const folderUri = `file:///${projectDir.replace(/\\/g, "/")}`;
    await fs.writeFile(
      fakeStorage,
      JSON.stringify({
        windowsState: {
          lastActiveWindow: { folder: folderUri },
          openedWindows: [{ folder: folderUri }],
        },
      }),
      "utf8",
    );

    const openIde = await inspectAntigravityIdeState({
      storagePaths: [fakeStorage],
      windowTitlesOverride: ["sample-project - Antigravity IDE - index.js"],
    });
    assert.equal(openIde.ideRunning, true);
    const liveDiscovered = await discoverLocalWorkspaces([tmpRoot], { dataDir: tmpRoot, ideState: openIde });
    assert.equal(liveDiscovered[0].is_live_open, true);
    assert.equal(liveDiscovered[0].is_focused_window, true);
    assert.equal(liveDiscovered[0].active_editor_file, "index.js");

    const closedIde = await inspectAntigravityIdeState({
      storagePaths: [fakeStorage],
      windowTitlesOverride: [],
    });
    assert.equal(closedIde.ideRunning, false);
    const savedOnly = await discoverLocalWorkspaces([tmpRoot], { dataDir: tmpRoot, ideState: closedIde });
    assert.equal(savedOnly.length, 1);
    assert.equal(savedOnly[0].is_live_open, false);
    assert.equal(savedOnly[0].active_editor_file, null);
  } finally {
    await fs.rm(tmpRoot, { recursive: true, force: true });
  }
});

test("multi-window discovery, close/reopen lifecycle, and isolated concurrent ACP permission routing across Window A and Window B", async () => {
  const tmpRoot = await fs.mkdtemp(path.join(os.tmpdir(), "sf-multiwin-"));
  try {
    const dirA = path.join(tmpRoot, "proj-a");
    const dirB = path.join(tmpRoot, "proj-b");
    await fs.mkdir(dirA, { recursive: true });
    await fs.mkdir(dirB, { recursive: true });
    await fs.writeFile(path.join(dirA, "package.json"), JSON.stringify({ name: "proj-a" }), "utf8");
    await fs.writeFile(path.join(dirB, "package.json"), JSON.stringify({ name: "proj-b" }), "utf8");
    const sentinelFileA = path.join(dirA, "README.md");
    await fs.writeFile(sentinelFileA, "keep me safe\n", "utf8");

    const uriA = `file:///${dirA.replace(/\\/g, "/")}`;
    const uriB = `file:///${dirB.replace(/\\/g, "/")}`;
    const storagePath = path.join(tmpRoot, "storage.json");

    // 1. Both windows open simultaneously under the same Antigravity browser PID (21492)
    await fs.writeFile(
      storagePath,
      JSON.stringify({
        windowsState: {
          lastActiveWindow: { folder: uriA, backupPath: "C:\\Backups\\aaaaaaaaaaaa1111" },
          openedWindows: [
            { folder: uriA, backupPath: "C:\\Backups\\aaaaaaaaaaaa1111" },
            { folder: uriB, backupPath: "C:\\Backups\\bbbbbbbbbbbb2222" },
          ],
        },
      }),
      "utf8",
    );

    const ideBothOpen = await inspectAntigravityIdeState({
      storagePaths: [storagePath],
      workerName: "win-test",
      windowTitlesOverride: [
        { hwnd: "1001", pid: 21492, title: "proj-a - Antigravity IDE - AppA.swift" },
        { hwnd: "1002", pid: 21492, title: "proj-b - Antigravity IDE - AppB.tsx" },
      ],
    });
    assert.equal(ideBothOpen.ideRunning, true);
    assert.equal(ideBothOpen.openFolders.size, 2);

    const sessionsMap = new Map([
      [path.resolve(dirA).toLowerCase(), ["sess-A-111"]],
      [path.resolve(dirB).toLowerCase(), ["sess-B-222"]],
    ]);
    const bothDiscovered = await discoverLocalWorkspaces([tmpRoot], {
      dataDir: tmpRoot,
      ideState: ideBothOpen,
      activeSessionsByWorkspace: sessionsMap,
      workerName: "win-test",
    });
    const recA = bothDiscovered.find((w) => w.name === "proj-a");
    const recB = bothDiscovered.find((w) => w.name === "proj-b");
    assert.ok(recA && recB);
    assert.equal(recA.is_live_open, true);
    assert.equal(recA.is_focused_window, true);
    assert.equal(recA.window_id, "win_aaaaaaaaaaaa");
    assert.equal(recA.process_id, 21492);
    assert.equal(recA.active_editor_file, "AppA.swift");
    assert.deepEqual(recA.active_session_ids, ["sess-A-111"]);

    assert.equal(recB.is_live_open, true);
    assert.equal(recB.is_focused_window, false);
    assert.equal(recB.window_id, "win_bbbbbbbbbbbb");
    assert.equal(recB.process_id, 21492);
    assert.equal(recB.active_editor_file, "AppB.tsx");
    assert.deepEqual(recB.active_session_ids, ["sess-B-222"]);

    // 2. Close Window A while Window B remains open (even if storage.json lagged on crash)
    const ideOnlyBOpen = await inspectAntigravityIdeState({
      storagePaths: [storagePath],
      workerName: "win-test",
      windowTitlesOverride: [
        { hwnd: "1002", pid: 21492, title: "proj-b - Antigravity IDE - AppB.tsx" },
      ],
    });
    const afterCloseA = await discoverLocalWorkspaces([tmpRoot], {
      dataDir: tmpRoot,
      ideState: ideOnlyBOpen,
      workerName: "win-test",
    });
    const recAClosed = afterCloseA.find((w) => w.name === "proj-a");
    const recBStillOpen = afterCloseA.find((w) => w.name === "proj-b");
    assert.equal(recAClosed?.is_live_open, false);
    assert.equal(recBStillOpen?.is_live_open, true);
    assert.equal(await fs.readFile(sentinelFileA, "utf8"), "keep me safe\n");

    // 3. Reopen Window A -> returns with identical stable window_id
    const ideReopened = await inspectAntigravityIdeState({
      storagePaths: [storagePath],
      workerName: "win-test",
      windowTitlesOverride: [
        { hwnd: "1003", pid: 21492, title: "proj-a - Antigravity IDE - AppA.swift" },
        { hwnd: "1002", pid: 21492, title: "proj-b - Antigravity IDE - AppB.tsx" },
      ],
    });
    const reopenedList = await discoverLocalWorkspaces([tmpRoot], {
      dataDir: tmpRoot,
      ideState: ideReopened,
      workerName: "win-test",
    });
    assert.equal(reopenedList.find((w) => w.name === "proj-a")?.window_id, recA.window_id);
    assert.equal(reopenedList.find((w) => w.name === "proj-a")?.is_live_open, true);

    // 4. Deterministic fallback window ID without Electron backupPath
    const fallbackA = computeStableWindowId({ workerName: "win-test", workspacePath: dirA });
    const fallbackB = computeStableWindowId({ workerName: "win-test", workspacePath: dirB });
    assert.notEqual(fallbackA, fallbackB);
    assert.match(fallbackA, /^win_[a-f0-9]{12}$/);

    // 5. Concurrent permission routing rejects cross-window/cross-session mismatches
    const w = createWorkerServer({
      workerName: "win-test",
      callbackSecret: "secret-1234567890123456",
      supabaseClient: {
        async emitCallback() { return { ok: true }; },
        async fetchInterruptedTasks() { return []; },
      },
    });
    w.permissionBroker.bindRequest("perm-a", {
      task_id: "task-a",
      window_id: "win_aaaaaaaaaaaa",
      acp_session_id: "sess-A-111",
    });
    w.permissionBroker.bindRequest("perm-b", {
      task_id: "task-b",
      window_id: "win_bbbbbbbbbbbb",
      acp_session_id: "sess-B-222",
    });

    // Reject cross-task or cross-session attempt
    assert.equal(
      w.permissionBroker.deliver("perm-a", { task_id: "task-b", acp_session_id: "sess-A-111", decision: "ACCEPTED" }),
      false,
    );
    assert.equal(
      w.permissionBroker.deliver("perm-a", { task_id: "task-a", acp_session_id: "sess-B-222", decision: "ACCEPTED" }),
      false,
    );

    // Exact match delivers cleanly
    assert.equal(
      w.permissionBroker.deliver("perm-a", { task_id: "task-a", acp_session_id: "sess-A-111", decision: "ACCEPTED" }),
      true,
    );
    assert.equal(
      w.permissionBroker.deliver("perm-b", { task_id: "task-b", acp_session_id: "sess-B-222", decision: "REJECTED" }),
      true,
    );
    assert.equal(w.permissionBroker.consumeDecision("perm-a")?.decision, "ACCEPTED");
    assert.equal(w.permissionBroker.consumeDecision("perm-b")?.decision, "REJECTED");

    // 6. Live Antigravity conversation_summaries.db + presence.lock + transcript snippet discovery
    const agHome = path.join(tmpRoot, ".gemini", "antigravity");
    const cidLive = "5de6da33-1111-2222-3333-444444444444";
    await fs.mkdir(path.join(agHome, "presence"), { recursive: true });
    await fs.mkdir(path.join(agHome, "brain", cidLive, ".system_generated", "logs"), { recursive: true });
    await fs.writeFile(
      path.join(agHome, "presence", `${cidLive}.lock`),
      JSON.stringify({ pid: process.pid }),
      "utf8",
    );
    await fs.writeFile(
      path.join(agHome, "brain", cidLive, ".system_generated", "logs", "transcript.jsonl"),
      JSON.stringify({ tool_calls: [{ name: "replace_file_content" }] }) + "\n",
      "utf8",
    );
    const db = new DatabaseSync(path.join(agHome, "conversation_summaries.db"));
    db.exec(`CREATE TABLE conversation_summaries (
      conversation_id TEXT PRIMARY KEY,
      title TEXT,
      workspace_uris TEXT,
      status TEXT,
      not_fully_idle INTEGER,
      step_count INTEGER,
      last_modified_time TEXT
    )`);
    db.prepare(
      "INSERT INTO conversation_summaries VALUES (?, ?, ?, ?, ?, ?, ?)",
    ).run(cidLive, "Live Multi-Window Session", JSON.stringify([uriA]), "CASCADE_RUN_STATUS_RUNNING", 1, 7, "2026-12-15T07:00:00Z");
    db.close();

    const liveSessions = discoverLiveAntigravitySessions({ antigravityHome: agHome, antigravityCliHome: path.join(tmpRoot, ".none") });
    const withConv = await discoverLocalWorkspaces([tmpRoot], {
      dataDir: tmpRoot,
      ideState: ideBothOpen,
      liveConversationSessions: liveSessions,
      workerName: "win-test",
    });
    const recWithConv = withConv.find((x) => x.name === "proj-a");
    assert.ok(recWithConv.active_session_ids.some((s) => s.includes("Live Multi-Window Session")));
    assert.ok(recWithConv.recent_file_events.some((e) => e.file_path.includes("Running tool: replace_file_content")));

    // 6b. When Antigravity IDE is closed (ideRunning: false), stale SQLite conversation rows must NOT keep workspace is_live_open = true
    const closedIdeState = await inspectAntigravityIdeState({
      storagePaths: [storagePath],
      workerName: "win-test",
      windowTitlesOverride: [],
    });
    assert.equal(closedIdeState.ideRunning, false);
    const withClosedIde = await discoverLocalWorkspaces([tmpRoot], {
      dataDir: tmpRoot,
      ideState: closedIdeState,
      liveConversationSessions: liveSessions,
      workerName: "win-test",
    });
    const recClosed = withClosedIde.find((x) => x.name === "proj-a");
    assert.equal(recClosed.is_live_open, false);
    assert.equal(recClosed.status, "READY");
    assert.equal(recClosed.active_session_ids.length, 0);

    // 7. Live Antigravity IDE where openedWindows is [] until exit, while EnumWindows + backupWorkspaces/lastActiveWindow hold live windows
    const storageRuntimePath = path.join(tmpRoot, "storage-runtime.json");
    await fs.writeFile(
      storageRuntimePath,
      JSON.stringify({
        windowsState: {
          lastActiveWindow: { folder: uriA, backupPath: "C:\\Backups\\edb6a9684cb2765bbf05c372d1d359bc" },
          openedWindows: [],
        },
        backupWorkspaces: {
          folders: [{ folderUri: uriA }, { folderUri: uriB }],
        },
        profileAssociations: {
          workspaces: { [uriA]: "default", [uriB]: "default" },
        },
      }),
      "utf8",
    );
    const runtimeIde = await inspectAntigravityIdeState({
      storagePaths: [storageRuntimePath],
      workerName: "win-test",
      windowTitlesOverride: [
        { hwnd: "66542", pid: 21492, title: "proj-a - Antigravity IDE - Golden Retriever Sakura Code Icon.png" },
      ],
    });
    assert.equal(runtimeIde.openFolders.size, 1);
    const liveRuntimeEntry = Array.from(runtimeIde.openFolders.values())[0];
    assert.equal(liveRuntimeEntry.path, path.resolve(dirA));
    assert.equal(liveRuntimeEntry.pid, 21492);
    assert.equal(liveRuntimeEntry.activeTab, "Golden Retriever Sakura Code Icon.png");
    assert.equal(liveRuntimeEntry.focused, true);
  } finally {
    await fs.rm(tmpRoot, { recursive: true, force: true });
  }
});

test("createWorkerServer pollQueuedTasks picks up QUEUED/REVISION_REQUESTED once and skips duplicates", async () => {
  const launched = [];
  let releaseFirst;
  const firstGate = new Promise((resolve) => {
    releaseFirst = resolve;
  });

  const fakeClient = {
    async fetchQueuedTasks() {
      return [
        { id: "task-q-1", status: "QUEUED", execution_target: "container_worker" },
        { id: "task-r-2", status: "REVISION_REQUESTED", execution_target: "container_worker" },
      ];
    },
    async fetchInterruptedTasks() {
      return [];
    },
    async emitCallback() {
      return { ok: true };
    },
  };

  const server = createWorkerServer({
    supabaseClient: fakeClient,
    executeFn: async ({ taskId, action }) => {
      launched.push({ taskId, action });
      if (taskId === "task-q-1") {
        await firstGate;
      }
    },
  });

  try {
    const firstBatch = await server.pollQueuedTasks();
    assert.deepEqual(firstBatch, ["task-q-1", "task-r-2"]);
    await new Promise((r) => setTimeout(r, 10));

    // task-q-1 is still in flight; pollQueuedTasks must not launch it a second time.
    const secondBatch = await server.pollQueuedTasks();
    assert.ok(!secondBatch.includes("task-q-1"));
    assert.equal(launched.filter((x) => x.taskId === "task-q-1").length, 1);
    assert.equal(launched.find((x) => x.taskId === "task-q-1")?.action, "start");
    assert.equal(launched.find((x) => x.taskId === "task-r-2")?.action, "revise");
  } finally {
    releaseFirst();
    await server.gracefulShutdown();
  }
});

test("SupabaseWorkerClient fetchTaskBundle handles null repository_id using local_workspace_id", async () => {
  const requestedPaths = [];
  const fakeFetch = async (url) => {
    const parsed = new URL(url);
    const full = `${parsed.pathname}${parsed.search}`;
    requestedPaths.push(full);
    if (full.includes("/rest/v1/tasks?")) {
      return new Response(
        JSON.stringify([{ id: "task-local-1", repository_id: null, local_workspace_id: "lw-1" }]),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }
    if (full.includes("/rest/v1/cloud_workspaces?")) {
      return new Response(
        JSON.stringify([{ id: "lw-1", workspace_path: "C:\\Users\\tallu\\Downloads\\Kairo\\antigravity-ios-app" }]),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }
    if (full.includes("/rest/v1/task_messages?")) {
      return new Response("[]", { status: 200, headers: { "Content-Type": "application/json" } });
    }
    return new Response("[]", { status: 400 });
  };

  const client = new SupabaseWorkerClient({
    supabaseUrl: "https://example.supabase.co",
    serviceRoleKey: "sb_secret_test",
    fetchImpl: fakeFetch,
  });

  const bundle = await client.fetchTaskBundle("task-local-1");
  assert.equal(bundle.task.id, "task-local-1");
  assert.equal(bundle.repository, null);
  assert.equal(bundle.localWorkspace.id, "lw-1");
  assert.ok(!requestedPaths.some((p) => p.includes("repositories?id=eq.null")));
});
