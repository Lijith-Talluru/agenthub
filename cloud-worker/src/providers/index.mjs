import { GeminiProvider } from "./gemini-provider.mjs";
import { AntigravitySDKProvider } from "./antigravity-sdk-provider.mjs";
import { AntigravityCLIProvider } from "./antigravity-cli-provider.mjs";
import { AntigravityACPProvider } from "./antigravity-acp-provider.mjs";
import { FutureManagedAntigravityProvider } from "./future-managed-provider.mjs";

export {
  AntigravityACPProvider,
  AntigravityCLIProvider,
  AntigravitySDKProvider,
  GeminiProvider,
  FutureManagedAntigravityProvider,
};

export function createCodingProvider(kind, options = {}) {
  switch (kind) {
    case "GeminiProvider":
      return new GeminiProvider(options);
    case "AntigravitySDKProvider": {
      if (options.runner === "agy_cli") {
        return new AntigravityCLIProvider(options);
      }
      const useAcp =
        options.runner === "acp" ||
        options.authMode === "agy_cli_session" ||
        (!options.sdkEndpoint && !options.sdkCommand && ["acp", "agy_cli"].includes(String(process.env.ANTIGRAVITY_RUNNER || "")));
      if (useAcp) {
        return process.env.ANTIGRAVITY_RUNNER === "agy_cli_headless"
          ? new AntigravityCLIProvider(options)
          : new AntigravityACPProvider(options);
      }
      return new AntigravitySDKProvider(options);
    }
    case "FutureManagedAntigravityProvider":
      return new FutureManagedAntigravityProvider();
    default:
      throw new Error(`Unsupported coding provider: ${kind}`);
  }
}
