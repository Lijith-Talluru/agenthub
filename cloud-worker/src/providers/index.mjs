import { GeminiProvider } from "./gemini-provider.mjs";
import { AntigravitySDKProvider } from "./antigravity-sdk-provider.mjs";
import { AntigravityCLIProvider } from "./antigravity-cli-provider.mjs";
import { FutureManagedAntigravityProvider } from "./future-managed-provider.mjs";

export { AntigravityCLIProvider, AntigravitySDKProvider, GeminiProvider, FutureManagedAntigravityProvider };

export function createCodingProvider(kind, options = {}) {
  switch (kind) {
    case "GeminiProvider":
      return new GeminiProvider(options);
    case "AntigravitySDKProvider": {
      const useCli =
        options.runner === "agy_cli" ||
        options.authMode === "agy_cli_session" ||
        (!options.sdkEndpoint && !options.sdkCommand && process.env.ANTIGRAVITY_RUNNER === "agy_cli");
      return useCli ? new AntigravityCLIProvider(options) : new AntigravitySDKProvider(options);
    }
    case "FutureManagedAntigravityProvider":
      return new FutureManagedAntigravityProvider();
    default:
      throw new Error(`Unsupported coding provider: ${kind}`);
  }
}
