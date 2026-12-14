/**
 * Base contract shared by all cloud coding providers.
 * Implementations must keep AntigravitySDKProvider and FutureManagedAntigravityProvider strictly separate.
 */
export class BaseCodingProvider {
  constructor({ kind, isManagedRemoteAgentsAPI }) {
    this.kind = kind;
    this.isManagedRemoteAgentsAPI = isManagedRemoteAgentsAPI;
  }

  /**
   * @param {object} context
   * @param {string} context.workspaceDir
   * @param {string} context.model
   * @param {string} context.instructionsText
   * @param {Array<{sender: string, author_label: string, body: string}>} context.messages
   * @param {Array<string>} context.repoFiles
   * @param {function(string, string): Promise<void>} context.onLog
   * @returns {Promise<{summary: string, edits: Array<{path: string, action: 'write'|'delete', content?: string, summary?: string}>}>}
   */
  // eslint-disable-next-line no-unused-vars
  async execute(context) {
    throw new Error(`${this.kind}.execute() must be implemented by subclass`);
  }
}
