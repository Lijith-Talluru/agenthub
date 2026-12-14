# AgentHub Desktop Companion (Windows & macOS)

Cross-platform companion daemon and local UI that connects your Windows or macOS computer to your AgentHub Supabase backend without ever overwriting uncommitted local work.

## Capabilities
- **Supabase Auth & Profile Scopes:** Signs in cleanly and stores refreshable session tokens in `~/.agenthub-companion/session.json` (`0600`).
- **Pending Local Clone Requests:** Detects new projects created from AgentHub iOS (`local_clone_requests`) and asks you to confirm the destination folder before cloning.
- **Safe Bidirectional Git Sync:** Monitors local folders with `fs.watch` + periodic reconciliation (`SYNCED`, `LOCAL_AHEAD`, `CLOUD_AHEAD`, `DIRTY_UNCOMMITTED`, `CONFLICT`, `OFFLINE`).
- **Non-Destructive Guarantee:** Never overwrites uncommitted changes (`DIRTY_UNCOMMITTED`) or diverged commits (`CONFLICT`); creates backup branches (`backup/local-*`) if you choose to isolate diverged local work.

## Usage
```bash
cd desktop-companion
node src/cli.mjs login
node src/cli.mjs clones
node src/cli.mjs daemon   # Opens local dashboard on http://127.0.0.1:4318
```
