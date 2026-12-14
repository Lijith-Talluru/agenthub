#!/usr/bin/env node
import readline from "node:readline/promises";
import os from "node:os";
import path from "node:path";
import { stdin as input, stdout as output } from "node:process";
import { loadSession, saveSession, readJsonFile, writeJsonFile, defaultStateDir } from "./auth-store.mjs";
import { CompanionSupabaseClient } from "./supabase-client.mjs";
import { AgentHubCompanionDaemon } from "./companion-daemon.mjs";
import { createCompanionUIServer } from "./local-ui-server.mjs";

async function loadConfig() {
  const cfgPath = path.join(defaultStateDir(), "config.json");
  const saved = await readJsonFile(cfgPath, {});
  return {
    cfgPath,
    supabaseUrl: process.env.SUPABASE_URL || saved.supabaseUrl || "",
    publishableKey: process.env.SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || saved.publishableKey || "",
  };
}

async function promptLine(rl, q) {
  return (await rl.question(q)).trim();
}

async function main() {
  const cmd = process.argv[2] || "daemon";
  const config = await loadConfig();
  const savedSession = await loadSession();

  const client = new CompanionSupabaseClient({
    supabaseUrl: config.supabaseUrl,
    publishableKey: config.publishableKey,
    session: savedSession,
    onSessionUpdated: (sess) => saveSession(sess),
  });

  if (cmd === "login") {
    const rl = readline.createInterface({ input, output });
    try {
      const supabaseUrl = config.supabaseUrl || (await promptLine(rl, "Supabase Project URL: "));
      const publishableKey = config.publishableKey || (await promptLine(rl, "Supabase Publishable Key: "));
      const email = await promptLine(rl, "SparkFlow Email: ");
      const password = await promptLine(rl, "Password: ");

      await writeJsonFile(config.cfgPath, { supabaseUrl, publishableKey });
      client.supabaseUrl = supabaseUrl;
      client.publishableKey = publishableKey;
      const sess = await client.signIn({ email, password });
      console.log(`Signed in as ${sess.email}. Profiles:`);
      const profiles = await client.listWorkspaceProfiles();
      for (const p of profiles) console.log(`  - ${p.name} (${p.id})`);
    } finally {
      rl.close();
    }
    return;
  }

  if (!client.isAuthenticated) {
    console.error("Not signed in. Run `agenthub-companion login` first.");
    process.exit(1);
  }

  const daemon = new AgentHubCompanionDaemon({ client });
  await daemon.init();

  if (cmd === "clones") {
    const pending = await daemon.refreshPendingClones();
    if (pending.length === 0) {
      console.log("No pending local clone requests.");
      return;
    }
    const rl = readline.createInterface({ input, output });
    try {
      for (const req of pending) {
        console.log(`\nPending clone: ${req.repo_full_name} (branch: ${req.default_branch})`);
        const suggested = path.join(os.homedir(), "Documents", "AgentHubProjects", req.target_folder_suggestion);
        const answer = await promptLine(rl, `Confirm folder [${suggested}] or enter 'skip': `);
        if (answer.toLowerCase() === "skip") continue;
        const folder = answer || suggested;
        const res = await daemon.confirmCloneRequest({ request: req, destinationFolder: folder });
        console.log(`Cloned safely to ${res.localPath} (HEAD ${res.headSha.slice(0, 7)})`);
      }
    } finally {
      rl.close();
    }
    return;
  }

  if (cmd === "sync") {
    await daemon.tick();
    for (const w of daemon.watches) {
      console.log(`${w.repoFullName} -> ${w.lastStatus?.syncStatus ?? "UNKNOWN"} (${w.localPath})`);
    }
    return;
  }

  // Default: daemon + local web companion dashboard on 127.0.0.1:4318
  const port = Number(process.env.AGENTHUB_COMPANION_PORT || 4318);
  const uiServer = createCompanionUIServer({ daemon });
  daemon.start();
  uiServer.listen(port, "127.0.0.1", () => {
    console.log(`SparkFlow Desktop Companion running on http://127.0.0.1:${port}`);
    console.log("Watching local repositories safely (uncommitted changes are never overwritten).");
  });

  const shutdown = () => {
    daemon.stop();
    uiServer.close(() => process.exit(0));
  };
  process.on("SIGINT", shutdown);
  process.on("SIGTERM", shutdown);
}

main().catch((err) => {
  console.error(err?.message ?? err);
  process.exit(1);
});
