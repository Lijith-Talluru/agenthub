import { GeminiProvider } from "./gemini-provider.mjs";
import { AntigravitySDKProvider } from "./antigravity-sdk-provider.mjs";
import { FutureManagedAntigravityProvider } from "./future-managed-provider.mjs";

export function createCodingProvider(kind, options = {}) {
  switch (kind) {
    case "GeminiProvider":
      return new GeminiProvider(options);
    case "AntigravitySDKProvider":
      return new AntigravitySDKProvider(options);
    case "FutureManagedAntigravityProvider":
      return new FutureManagedAntigravityProvider();
    default:
      throw new Error(`Unsupported coding provider: ${kind}`);
  }
}
