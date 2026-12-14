import { exec } from "node:child_process";
import { promisify } from "node:util";
import { redactSecrets } from "./security.mjs";

const execAsync = promisify(exec);

export async function runShellStep(command, { cwd, timeoutMs = 180_000, secrets = [] }) {
  const start = Date.now();
  try {
    const { stdout, stderr } = await execAsync(command, {
      cwd,
      timeout: timeoutMs,
      maxBuffer: 10 * 1024 * 1024,
      env: { ...process.env, CI: "true" },
    });
    return {
      ok: true,
      durationMs: Date.now() - start,
      output: redactSecrets(`${stdout}\n${stderr}`.trim(), secrets),
    };
  } catch (error) {
    return {
      ok: false,
      durationMs: Date.now() - start,
      output: redactSecrets(`${error.stdout ?? ""}\n${error.stderr ?? ""}\n${error.message}`.trim(), secrets),
    };
  }
}

export async function runVerificationPipeline(workspaceDir, frameworkInfo, { onLog, secrets = [] } = {}) {
  const cases = [];
  let lintPassed = true;
  let buildPassed = true;
  const startedAt = Date.now();

  if (frameworkInfo.installCommand) {
    await onLog?.("STEP", `Installing dependencies: ${frameworkInfo.installCommand}`);
    const res = await runShellStep(frameworkInfo.installCommand, { cwd: workspaceDir, secrets });
    cases.push({
      suite_name: "Dependencies",
      test_name: frameworkInfo.installCommand,
      passed: res.ok,
      duration_ms: res.durationMs,
      failure_message: res.ok ? null : res.output.slice(0, 400),
    });
    if (!res.ok) {
      return {
        total_count: cases.length,
        passed_count: 0,
        failed_count: 1,
        lint_passed: false,
        build_passed: false,
        command: frameworkInfo.installCommand,
        duration_seconds: (Date.now() - startedAt) / 1000,
        cases,
        failureOutput: res.output,
      };
    }
  }

  if (frameworkInfo.lintCommand) {
    await onLog?.("STEP", `Running lint: ${frameworkInfo.lintCommand}`);
    const res = await runShellStep(frameworkInfo.lintCommand, { cwd: workspaceDir, secrets });
    lintPassed = res.ok;
    cases.push({
      suite_name: "Lint",
      test_name: frameworkInfo.lintCommand,
      passed: res.ok,
      duration_ms: res.durationMs,
      failure_message: res.ok ? null : res.output.slice(0, 400),
    });
  }

  if (frameworkInfo.testCommand) {
    await onLog?.("STEP", `Running tests: ${frameworkInfo.testCommand}`);
    const res = await runShellStep(frameworkInfo.testCommand, { cwd: workspaceDir, secrets });
    cases.push({
      suite_name: "AutomatedTests",
      test_name: frameworkInfo.testCommand,
      passed: res.ok,
      duration_ms: res.durationMs,
      failure_message: res.ok ? null : res.output.slice(0, 400),
    });
  }

  if (frameworkInfo.buildCommand) {
    await onLog?.("STEP", `Running build: ${frameworkInfo.buildCommand}`);
    const res = await runShellStep(frameworkInfo.buildCommand, { cwd: workspaceDir, secrets });
    buildPassed = res.ok;
    cases.push({
      suite_name: "Build",
      test_name: frameworkInfo.buildCommand,
      passed: res.ok,
      duration_ms: res.durationMs,
      failure_message: res.ok ? null : res.output.slice(0, 400),
    });
  }

  const passedCount = cases.filter((c) => c.passed).length;
  const failedCount = cases.length - passedCount;
  const executedCmds = [
    frameworkInfo.lintCommand,
    frameworkInfo.testCommand,
    frameworkInfo.buildCommand,
  ].filter(Boolean).join(" && ") || "no-op";

  return {
    total_count: cases.length,
    passed_count: passedCount,
    failed_count: failedCount,
    lint_passed: lintPassed,
    build_passed: buildPassed,
    command: executedCmds,
    duration_seconds: Number(((Date.now() - startedAt) / 1000).toFixed(2)),
    cases,
    failureOutput: failedCount > 0 ? cases.find((c) => !c.passed)?.failure_message : null,
  };
}
