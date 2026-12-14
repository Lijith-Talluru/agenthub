import { BaseCodingProvider } from "./provider-interface.mjs";

/**
 * Reserved adapter for a future Google managed Remote Agents API.
 * Kept strictly separate from AntigravitySDKProvider.
 */
export class FutureManagedAntigravityProvider extends BaseCodingProvider {
  constructor() {
    super({ kind: "FutureManagedAntigravityProvider", isManagedRemoteAgentsAPI: true });
  }

  async execute() {
    throw new Error(
      "FutureManagedAntigravityProvider is a reserved future adapter for managed remote agents and is separate from AntigravitySDKProvider.",
    );
  }
}
