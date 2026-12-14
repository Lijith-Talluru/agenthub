export class CompanionSupabaseClient {
  constructor({ supabaseUrl, publishableKey, session = null, onSessionUpdated = null, fetchImpl = fetch } = {}) {
    this.supabaseUrl = String(supabaseUrl || "").replace(/\/+$/, "");
    this.publishableKey = String(publishableKey || "");
    this.session = session;
    this.onSessionUpdated = onSessionUpdated;
    this.fetchImpl = fetchImpl;
  }

  get isAuthenticated() {
    return Boolean(this.supabaseUrl && this.publishableKey && this.session?.access_token);
  }

  async signIn({ email, password }) {
    const resp = await this.fetchImpl(`${this.supabaseUrl}/auth/v1/token?grant_type=password`, {
      method: "POST",
      headers: {
        apikey: this.publishableKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ email, password }),
    });
    if (!resp.ok) {
      const errText = await resp.text();
      throw new Error(`Sign-in failed (${resp.status}): ${errText}`);
    }
    const data = await resp.json();
    this.session = {
      access_token: data.access_token,
      refresh_token: data.refresh_token,
      user_id: data.user?.id,
      email: data.user?.email ?? email,
      expires_at: Date.now() + Number(data.expires_in ?? 3600) * 1000,
    };
    await this.onSessionUpdated?.(this.session);
    return this.session;
  }

  async refreshIfNeeded() {
    if (!this.session?.refresh_token) return;
    if (this.session.expires_at && Date.now() < this.session.expires_at - 60_000) return;
    const resp = await this.fetchImpl(`${this.supabaseUrl}/auth/v1/token?grant_type=refresh_token`, {
      method: "POST",
      headers: {
        apikey: this.publishableKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ refresh_token: this.session.refresh_token }),
    });
    if (!resp.ok) {
      throw new Error(`Session refresh failed (${resp.status}); sign in again.`);
    }
    const data = await resp.json();
    this.session = {
      ...this.session,
      access_token: data.access_token,
      refresh_token: data.refresh_token ?? this.session.refresh_token,
      expires_at: Date.now() + Number(data.expires_in ?? 3600) * 1000,
    };
    await this.onSessionUpdated?.(this.session);
  }

  async _request(pathAndQuery, { method = "GET", body = null, headers = {} } = {}) {
    if (!this.isAuthenticated) {
      throw new Error("Companion is not authenticated.");
    }
    await this.refreshIfNeeded();
    const resp = await this.fetchImpl(`${this.supabaseUrl}/rest/v1/${pathAndQuery}`, {
      method,
      headers: {
        apikey: this.publishableKey,
        Authorization: `Bearer ${this.session.access_token}`,
        "Content-Type": "application/json",
        ...headers,
      },
      body: body ? JSON.stringify(body) : undefined,
    });
    if (!resp.ok) {
      const errText = await resp.text();
      throw new Error(`Supabase REST ${method} ${pathAndQuery} failed (${resp.status}): ${errText}`);
    }
    const text = await resp.text();
    return text ? JSON.parse(text) : null;
  }

  async listWorkspaceProfiles() {
    return (await this._request("workspace_profiles?select=*&order=created_at.asc")) ?? [];
  }

  async listPendingCloneRequests(profileId = null) {
    const filter = profileId ? `&workspace_profile_id=eq.${encodeURIComponent(profileId)}` : "";
    return (await this._request(`local_clone_requests?select=*&status=eq.PENDING${filter}&order=created_at.desc`)) ?? [];
  }

  async updateCloneRequest(requestId, updates) {
    return this._request(`local_clone_requests?id=eq.${encodeURIComponent(requestId)}`, {
      method: "PATCH",
      headers: { Prefer: "return=representation" },
      body: updates,
    });
  }

  async reportSyncEvent(event) {
    return this._request("companion_sync_events?on_conflict=user_id,repository_id,device_id", {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates,return=representation" },
      body: {
        ...event,
        user_id: this.session.user_id,
        last_seen_at: new Date().toISOString(),
      },
    });
  }
}
