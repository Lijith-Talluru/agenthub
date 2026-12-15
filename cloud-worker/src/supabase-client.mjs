import { isValidCloudPreviewUrl, redactSecrets, signCallbackPayload } from "./security.mjs";

export class SupabaseWorkerClient {
  constructor({
    supabaseUrl = process.env.SUPABASE_URL,
    serviceRoleKey = process.env.SUPABASE_SERVICE_ROLE_KEY || process.env.SUPABASE_SECRET_KEY,
    callbackSecret = process.env.AGENTHUB_WORKER_CALLBACK_SECRET || process.env.AGENTHUB_TOKEN,
    fetchImpl = fetch,
  } = {}) {
    this.supabaseUrl = supabaseUrl;
    this.serviceRoleKey = serviceRoleKey;
    this.callbackSecret = callbackSecret;
    this.fetchImpl = fetchImpl;
  }

  async restGet(pathAndQuery) {
    const resp = await this.fetchImpl(`${this.supabaseUrl}/rest/v1/${pathAndQuery}`, {
      headers: {
        apikey: this.serviceRoleKey,
        Authorization: `Bearer ${this.serviceRoleKey}`,
      },
    });
    if (!resp.ok) {
      throw new Error(`Supabase REST GET failed (${resp.status}): ${await resp.text()}`);
    }
    return resp.json();
  }

  async fetchTaskBundle(taskId) {
    if (this.callbackSecret && !this.serviceRoleKey) {
      const rawBody = JSON.stringify({ task_id: taskId });
      const signature = signCallbackPayload(this.callbackSecret, rawBody);
      const resp = await this.fetchImpl(`${this.supabaseUrl}/functions/v1/worker-bundle`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-AgentHub-Signature": signature,
        },
        body: rawBody,
      });
      if (!resp.ok) {
        throw new Error(`worker-bundle failed (${resp.status}): ${await resp.text()}`);
      }
      return resp.json();
    }

    if (this.callbackSecret) {
      try {
        const rawBody = JSON.stringify({ task_id: taskId });
        const signature = signCallbackPayload(this.callbackSecret, rawBody);
        const resp = await this.fetchImpl(`${this.supabaseUrl}/functions/v1/worker-bundle`, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "X-AgentHub-Signature": signature,
          },
          body: rawBody,
        });
        if (resp.ok) return resp.json();
      } catch {
        // Fall through to service-role REST if worker-bundle isn't reachable
      }
    }

    const tasks = await this.restGet(`tasks?id=eq.${encodeURIComponent(taskId)}&select=*`);
    const task = tasks[0];
    if (!task) throw new Error(`Task ${taskId} not found.`);

    let repository = null;
    if (task.repository_id) {
      const repos = await this.restGet(`repositories?id=eq.${encodeURIComponent(task.repository_id)}&select=*`);
      repository = repos[0] ?? null;
    }

    let localWorkspace = null;
    if (task.local_workspace_id) {
      const wss = await this.restGet(`cloud_workspaces?id=eq.${encodeURIComponent(task.local_workspace_id)}&select=*`).catch(() => []);
      localWorkspace = wss[0] ?? null;
    }

    let installation = null;
    if (repository?.installation_id) {
      const insts = await this.restGet(
        `github_installations?id=eq.${encodeURIComponent(repository.installation_id)}&select=*`,
      );
      installation = insts[0] ?? null;
    }

    const messages = await this.restGet(
      `task_messages?task_id=eq.${encodeURIComponent(taskId)}&order=created_at.asc`,
    );

    let projectMemory = null;
    if (task.repository_id) {
      const memories = await this.restGet(
        `project_memories?repository_id=eq.${encodeURIComponent(task.repository_id)}&user_id=eq.${encodeURIComponent(task.user_id)}&limit=1`,
      ).catch(() => []);
      projectMemory = memories[0] ?? null;
    }

    return {
      task,
      repository,
      localWorkspace,
      installation,
      messages,
      projectMemory,
      antigravityCredentials: null,
      githubToken: null,
    };
  }

  async pollPermissionDecision(permissionRequestId) {
    if (this.callbackSecret) {
      const rawBody = JSON.stringify({ permission_request_id: permissionRequestId });
      const signature = signCallbackPayload(this.callbackSecret, rawBody);
      const resp = await this.fetchImpl(`${this.supabaseUrl}/functions/v1/worker-bundle`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-AgentHub-Signature": signature,
        },
        body: rawBody,
      });
      if (resp.ok) {
        const data = await resp.json();
        return data.permission ?? null;
      }
    }
    if (this.serviceRoleKey) {
      const rows = await this.restGet(
        `permission_requests?id=eq.${encodeURIComponent(permissionRequestId)}&select=*`,
      );
      return rows[0] ?? null;
    }
    return null;
  }

  async fetchInterruptedTasks() {
    if (!this.serviceRoleKey) return [];
    return this.restGet(
      "tasks?status=in.(STARTING,CLONING,CODING,WAITING_PERMISSION,TESTING,BUILDING_PREVIEW)&cancel_requested=eq.false&is_paused=eq.false&order=updated_at.desc&limit=10&select=id,status,antigravity_session_id,acp_cwd,updated_at",
    ).catch(() => []);
  }

  async fetchQueuedTasks() {
    if (!this.serviceRoleKey) return [];
    return this.restGet(
      "tasks?status=in.(QUEUED,REVISION_REQUESTED)&execution_target=eq.container_worker&cancel_requested=eq.false&is_paused=eq.false&order=created_at.asc&limit=10&select=id,status,worker_id,execution_target,created_at",
    ).catch(() => []);
  }

  async isCancellationRequested(taskId) {
    if (!this.serviceRoleKey && this.callbackSecret) {
      try {
        const bundle = await this.fetchTaskBundle(taskId);
        return Boolean(bundle?.task?.cancel_requested || bundle?.task?.status === "CANCELLED");
      } catch {
        return false;
      }
    }
    const rows = await this.restGet(`tasks?id=eq.${encodeURIComponent(taskId)}&select=cancel_requested,status`);
    const row = rows[0];
    return Boolean(row?.cancel_requested || row?.status === "CANCELLED");
  }

  async emitCallback(payload, explicitSecrets = []) {
    if (payload.preview?.url && !isValidCloudPreviewUrl(payload.preview.url)) {
      throw new Error(`Refusing to report non-HTTPS or localhost preview URL: ${payload.preview.url}`);
    }

    const sanitized = {
      ...payload,
      logs: Array.isArray(payload.logs)
        ? payload.logs.map((entry) => ({
            ...entry,
            message: redactSecrets(entry.message, explicitSecrets),
          }))
        : undefined,
      error_message: payload.error_message
        ? redactSecrets(payload.error_message, explicitSecrets)
        : payload.error_message,
    };

    const rawBody = JSON.stringify(sanitized);
    const signature = signCallbackPayload(this.callbackSecret, rawBody);

    const resp = await this.fetchImpl(`${this.supabaseUrl}/functions/v1/worker-callback`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-AgentHub-Signature": signature,
      },
      body: rawBody,
    });

    if (!resp.ok) {
      throw new Error(`worker-callback failed (${resp.status}): ${await resp.text()}`);
    }
    return resp.json();
  }
}
