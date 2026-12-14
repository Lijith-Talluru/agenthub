"""Official Google Antigravity Python SDK headless runner for AgentHub Cloud Worker.

Uses `google-antigravity` (`Agent`, `LocalAgentConfig`, `CapabilitiesConfig`) inside an
isolated repository workspace. Never falls back to ordinary Gemini REST calls inside this script.
"""

import argparse
import asyncio
import json
import os
import sys
from pathlib import Path


def build_agent_prompt(payload: dict) -> str:
    messages = payload.get("messages") or []
    history = "\n\n".join(
        f"[{str(m.get('sender', 'user')).upper()} - {m.get('author_label', 'User')}]: {m.get('body', '')}"
        for m in messages
    )
    fw = payload.get("frameworkInfo") or {}
    return (
        "You are Google Antigravity running autonomously inside an isolated repository checkout.\n"
        f"Detected framework: {fw.get('framework', 'Unknown')}\n"
        f"Build command: {fw.get('buildCommand') or 'auto-detect'}\n"
        f"Test command: {fw.get('testCommand') or 'auto-detect'}\n\n"
        "Inspect the codebase first, plan minimal clean changes preserving existing architecture, "
        "edit the required files directly in the workspace, and run relevant build/test checks.\n\n"
        "Conversation history (oldest to newest):\n"
        f"{history}\n\n"
        "When finished, summarize the exact files modified and verification outcomes concisely."
    )


async def run_antigravity(payload: dict) -> dict:
    try:
        from google.antigravity import Agent, CapabilitiesConfig, LocalAgentConfig
    except ImportError as exc:
        raise RuntimeError(
            "google-antigravity Python SDK is not installed. Run `pip install google-antigravity` in the cloud worker."
        ) from exc

    api_key = os.environ.get("ANTIGRAVITY_API_KEY") or os.environ.get("GEMINI_API_KEY") or ""
    if not api_key:
        raise RuntimeError(
            "Missing headless Antigravity authentication: set ANTIGRAVITY_API_KEY or GEMINI_API_KEY in server secrets."
        )

    workspace_dir = Path(payload["workspaceDir"]).resolve()
    os.chdir(workspace_dir)

    instructions = (payload.get("instructions") or "").strip()
    system_instructions = (
        "You are AgentHub's primary Google Antigravity coding agent. "
        "Operate only inside the current working directory. Preserve existing code and architecture.\n\n"
        + instructions
    )

    # Vertex AI Express keys start with "AQ."; AI Studio keys use default api_key mode.
    config_kwargs = {
        "system_instructions": system_instructions,
        "capabilities": CapabilitiesConfig(),
        "api_key": api_key,
    }
    if api_key.startswith("AQ."):
        config_kwargs["vertex"] = True

    config = LocalAgentConfig(**config_kwargs)
    prompt = build_agent_prompt(payload)

    chunks = []
    async with Agent(config) as agent:
        response = await agent.chat(prompt)

        # Log tool calls to stderr if exposed by SDK stream
        tool_calls = getattr(response, "tool_calls", None)
        if tool_calls is not None:
            try:
                async for call in tool_calls:
                    name = getattr(call, "name", "tool")
                    print(f"[Antigravity Tool] {name}", file=sys.stderr, flush=True)
            except Exception:
                pass

        async for token in response:
            chunks.append(str(token))

    summary = "".join(chunks).strip() or "Completed coding task using Google Antigravity SDK."
    return {
        "summary": summary[:2000],
        "edits": [],
        "execution_mode": "antigravity-python-sdk",
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Run Google Antigravity SDK in headless cloud workspace")
    parser.add_argument("--input", required=True, help="Path to JSON input payload")
    args = parser.parse_args()

    with open(args.input, "r", encoding="utf-8") as fh:
        payload = json.load(fh)

    try:
        result = asyncio.run(run_antigravity(payload))
        print(json.dumps(result))
        return 0
    except Exception as exc:
        print(json.dumps({"error": str(exc)}), file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
