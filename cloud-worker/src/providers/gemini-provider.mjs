import { BaseCodingProvider } from "./provider-interface.mjs";

/**
 * Executes coding tasks via the Google Gemini API using server-side GEMINI_API_KEY.
 */
export class GeminiProvider extends BaseCodingProvider {
  constructor({
    apiKey = process.env.GEMINI_API_KEY,
    projectName = process.env.GEMINI_PROJECT_NAME,
    fetchImpl = fetch,
  } = {}) {
    super({ kind: "GeminiProvider", isManagedRemoteAgentsAPI: false });
    this.apiKey = apiKey;
    this.projectName = projectName;
    this.fetchImpl = fetchImpl;
  }

  resolveEndpoint(model) {
    // Vertex AI Express mode API keys begin with "AQ." and use aiplatform.googleapis.com.
    if (String(this.apiKey ?? "").startsWith("AQ.")) {
      return `https://aiplatform.googleapis.com/v1/publishers/google/models/${encodeURIComponent(model)}:generateContent`;
    }
    return `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`;
  }

  buildPromptPayload({ instructionsText, messages, repoFiles, frameworkInfo }) {
    const conversation = messages
      .map((m) => `[${m.sender.toUpperCase()} · ${m.author_label}]: ${m.body}`)
      .join("\n\n");

    return [
      "You are AgentHub's autonomous cloud coding agent.",
      "Respond ONLY with valid JSON matching this schema:",
      '{"summary": "short explanation", "edits": [{"path": "relative/path", "action": "write" | "delete", "content": "full file content when action=write", "summary": "what changed"}]}',
      "",
      `Detected Framework: ${frameworkInfo.framework}`,
      `Repository File Sample (${repoFiles.length} total):`,
      repoFiles.slice(0, 120).join("\n"),
      "",
      "Project Instructions:",
      instructionsText || "(None provided)",
      "",
      "Conversation History (oldest to newest):",
      conversation,
    ].join("\n");
  }

  async execute(context) {
    if (!this.apiKey) {
      throw new Error("GEMINI_API_KEY is missing in cloud worker environment.");
    }

    const model = context.model || "gemini-2.5-pro";
    const endpoint = this.resolveEndpoint(model);

    await context.onLog?.("INFO", `Calling GeminiProvider (${model}) with ${context.messages.length} conversation messages`);

    const promptText = this.buildPromptPayload(context);
    const response = await this.fetchImpl(endpoint, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": this.apiKey,
      },
      body: JSON.stringify({
        contents: [{ role: "user", parts: [{ text: promptText }] }],
        generationConfig: {
          responseMimeType: "application/json",
          temperature: 0.2,
        },
      }),
    });

    if (!response.ok) {
      const detail = await response.text();
      throw new Error(`Gemini API failed (${response.status}): ${detail.slice(0, 400)}`);
    }

    const data = await response.json();
    const rawText = data?.candidates?.[0]?.content?.parts?.[0]?.text;
    if (!rawText) {
      throw new Error("Gemini API returned an empty response.");
    }

    const parsed = JSON.parse(rawText);
    if (!Array.isArray(parsed.edits)) {
      throw new Error("Gemini API response did not contain an edits array.");
    }

    const totalTokenCount = typeof data?.usageMetadata?.totalTokenCount === "number"
      ? data.usageMetadata.totalTokenCount
      : null;

    return {
      summary: String(parsed.summary ?? "Applied requested changes via GeminiProvider."),
      edits: parsed.edits,
      usageRecord: {
        provider_kind: "GeminiProvider",
        model,
        tokens_used: totalTokenCount,
        requests_count: 1,
        estimated_cost_usd: totalTokenCount !== null ? Number(((totalTokenCount / 1_000_000) * 1.25).toFixed(4)) : null,
        telemetry_available: totalTokenCount !== null,
        notes: totalTokenCount !== null
          ? "Token usage reported by Gemini usageMetadata."
          : "Usage metadata unavailable from API response.",
      },
    };
  }
}
