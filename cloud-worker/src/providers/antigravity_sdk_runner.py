"""Official Google Antigravity Python SDK headless runner for AgentHub Cloud Worker.

Uses `google-antigravity` (`Agent`, `LocalAgentConfig`, `CapabilitiesConfig`, `RunCommandConfig`,
`SessionContinuationMode`) inside an isolated repository workspace with persistent session history
and real-time NDJSON event streaming over stderr.
"""

import argparse
import asyncio
import json
import os
import re
import sys
import uuid
from pathlib import Path


def emit_event(kind: str, message: str, *, severity: str = "INFO", metadata: dict | None = None) -> None:
    payload = {
        "kind": kind,
        "severity": severity,
        "message": str(message)[:1800],
        "metadata": metadata or {},
    }
    print(f"[AGY_EVENT] {json.dumps(payload)}", file=sys.stderr, flush=True)


def extract_plan_section(text: str) -> str | None:
    match = re.search(
        r"(?:^|\n)#{1,3}\s*(?:Implementation\s+Plan|Plan)\s*\n([\s\S]{10,1600}?)(?:\n#{1,3}\s|\Z)",
        text,
        re.IGNORECASE,
    )
    if match:
        return match.group(1).strip()
    return None


def extract_usage_telemetry(usage_metadata) -> dict | None:
    if usage_metadata is None:
        return None
    total = (
        getattr(usage_metadata, "total_token_count", None)
        or getattr(usage_metadata, "total_tokens", None)
    )
    if total is None and isinstance(usage_metadata, dict):
        total = usage_metadata.get("total_token_count") or usage_metadata.get("total_tokens")
    if total is None:
        return None
    return {
        "tokens_used": int(total),
        "telemetry_available": True,
    }


def build_agent_prompt(payload: dict) -> str:
    messages = payload.get("messages") or []
    history = "\n\n".join(
        f"[{str(m.get('sender', 'user')).upper()} - {m.get('author_label', 'User')}]: {m.get('body', '')}"
        for m in messages
    )
    fw = payload.get("frameworkInfo") or {}
    return (
        "You are Google Antigravity running inside an isolated repository workspace for AgentHub.\n"
        f"Detected framework: {fw.get('framework', 'Unknown')}\n"
        f"Build command: {fw.get('buildCommand') or 'auto-detect'}\n"
        f"Test command: {fw.get('testCommand') or 'auto-detect'}\n\n"
        "Workflow:\n"
        "1. Inspect the repository files before making edits.\n"
        "2. Start your response with a brief `## Implementation Plan` section listing the concrete steps.\n"
        "3. Create, edit, or organize files in the workspace directly.\n"
        "4. Install dependencies when required and run terminal build/test checks with `run_command`.\n"
        "5. If requirements are genuinely ambiguous, call `ask_question` cleanly.\n"
        "6. End with a concise summary of exact modified files and verification outputs.\n\n"
        "Conversation history (oldest to newest):\n"
        f"{history}"
    )


async def run_antigravity(payload: dict) -> dict:
    try:
        from google.antigravity import Agent, CapabilitiesConfig, LocalAgentConfig
        from google.antigravity.types import (
            AgentBehavior,
            RunCommandConfig,
            SessionContinuationMode,
            ToolCall,
            ToolResult,
        )
    except ImportError as exc:
        raise RuntimeError(
            "google-antigravity Python SDK is not installed. Run `pip install google-antigravity` in the cloud worker."
        ) from exc

    auth_mode = os.environ.get("AGENTHUB_ANTIGRAVITY_AUTH_MODE", "").strip()
    api_key = os.environ.get("ANTIGRAVITY_API_KEY") or os.environ.get("GEMINI_API_KEY") or ""
    adc_path = os.environ.get("GOOGLE_APPLICATION_CREDENTIALS", "").strip()
    agy_session_file = os.environ.get("AGENTHUB_AGY_SESSION_FILE", "").strip()

    if auth_mode == "agy_cli_session" and agy_session_file:
        import shutil
        import subprocess
        agy_bin = shutil.which("agy")
        if not agy_bin:
            raise RuntimeError(
                "Antigravity CLI (`agy`) binary is not installed in this worker container; "
                "use a Gemini/Vertex API key or Cloud ADC account mode, or install `agy` in the container."
            )
        status_proc = subprocess.run([agy_bin, "login", "--status"], capture_output=True, text=True)
        if status_proc.returncode != 0:
            raise RuntimeError("Antigravity CLI session expired or locked (authentication required).")

    if not api_key and not adc_path:
        raise RuntimeError(
            "Missing headless Antigravity authentication: configure a Gemini/Vertex API key or Cloud ADC for this profile."
        )

    workspace_dir = Path(payload["workspaceDir"]).resolve()
    os.chdir(workspace_dir)

    instructions = (payload.get("instructions") or "").strip()
    system_instructions = (
        "You are AgentHub's primary Google Antigravity coding agent. "
        "Operate only inside the workspace directory. Preserve existing code and architecture.\n\n"
        + instructions
    )

    task_id = str(payload.get("taskId") or "").strip()
    session_dir = str(payload.get("sessionDir") or "").strip()

    capabilities = CapabilitiesConfig(
        enable_subagents=True,
        agent_behavior=AgentBehavior.AUTONOMOUS,
        run_command_config=RunCommandConfig(timeout_seconds=180),
    )

    config_kwargs: dict = {
        "system_instructions": system_instructions,
        "capabilities": capabilities,
        "workspaces": [str(workspace_dir)],
    }
    if payload.get("model") and payload["model"] != "antigravity-agent-sdk-v1":
        config_kwargs["model"] = str(payload["model"])
    if task_id and session_dir:
        Path(session_dir).mkdir(parents=True, exist_ok=True)
        normalized_conv_id = task_id if len(task_id) >= 32 else str(uuid.uuid5(uuid.NAMESPACE_URL, f"agenthub:{task_id}"))
        config_kwargs["conversation_id"] = normalized_conv_id
        config_kwargs["save_dir"] = session_dir
        config_kwargs["session_continuation_mode"] = SessionContinuationMode.CREATE_OR_RESUME

    if api_key:
        config_kwargs["api_key"] = api_key
        if api_key.startswith("AQ."):
            config_kwargs["vertex"] = True
    elif adc_path:
        config_kwargs["vertex"] = True

    config = LocalAgentConfig(**config_kwargs)
    prompt = build_agent_prompt(payload)

    text_chunks: list[str] = []
    thought_buffer: list[str] = []
    pending_tool_commands: dict[str, dict] = {}
    captured_question: str | None = None
    terminal_lines: list[str] = []

    emit_event("log", "Spawning Google Antigravity SDK session.", severity="STEP")

    async with Agent(config) as agent:
        response = await agent.chat(prompt)

        async for chunk in response.chunks:
            chunk_cls = type(chunk).__name__
            if isinstance(chunk, ToolCall):
                tool_name = getattr(getattr(chunk, "name", None), "value", getattr(chunk, "name", "tool"))
                tool_args = getattr(chunk, "args", {}) or {}
                call_id = getattr(chunk, "id", None) or tool_name
                pending_tool_commands[call_id] = {"name": str(tool_name), "args": tool_args}

                if str(tool_name) == "run_command":
                    cmd = str(tool_args.get("CommandLine") or tool_args.get("command") or "")
                    emit_event("terminal", f"$ {cmd}", severity="STEP", metadata={"tool": "run_command", "command": cmd})
                    terminal_lines.append(f"$ {cmd}")
                elif str(tool_name) == "ask_question":
                    questions = tool_args.get("questions") or []
                    if questions and isinstance(questions, list):
                        first_q = questions[0] if isinstance(questions[0], dict) else {"question": str(questions[0])}
                        captured_question = str(first_q.get("question") or "")
                    elif tool_args.get("question"):
                        captured_question = str(tool_args["question"])
                    if captured_question:
                        emit_event("log", f"Antigravity paused with question: {captured_question}", severity="INFO")
                else:
                    target = tool_args.get("Path") or tool_args.get("path") or ""
                    detail = f"{tool_name}({target})" if target else str(tool_name)
                    emit_event("tool", detail, severity="INFO", metadata={"tool": str(tool_name), "path": str(target)})

            elif isinstance(chunk, ToolResult):
                tool_name = str(getattr(getattr(chunk, "name", None), "value", getattr(chunk, "name", "tool")))
                call_id = getattr(chunk, "id", None) or tool_name
                err = getattr(chunk, "error", None)
                res_text = str(getattr(chunk, "result", "") or "")
                if tool_name == "run_command":
                    excerpt = (err or res_text).strip().splitlines()[-15:]
                    output_block = "\n".join(excerpt) if excerpt else "(no output)"
                    emit_event(
                        "terminal",
                        output_block,
                        severity="ERR" if err else "PASS",
                        metadata={"tool": "run_command", "error": bool(err)},
                    )
                    terminal_lines.append(output_block)
                elif err:
                    emit_event("tool", f"{tool_name} error: {err}", severity="WARN")

            elif chunk_cls == "Thought":
                t = str(getattr(chunk, "text", "") or "")
                thought_buffer.append(t)
                joined = "".join(thought_buffer)
                if "\n" in joined or len(joined) >= 240:
                    emit_event("thought", joined.strip(), severity="INFO")
                    thought_buffer.clear()

            elif chunk_cls == "Text":
                text_chunks.append(str(getattr(chunk, "text", "") or ""))

        if thought_buffer:
            emit_event("thought", "".join(thought_buffer).strip(), severity="INFO")

        usage_info = extract_usage_telemetry(getattr(response, "usage_metadata", None))

    full_text = "".join(text_chunks).strip()
    plan_summary = extract_plan_section(full_text)
    if plan_summary:
        emit_event("plan", plan_summary, severity="STEP")

    summary = full_text or "Completed coding task using Google Antigravity SDK."
    return {
        "summary": summary[:2500],
        "plan_summary": plan_summary,
        "agent_explanation": summary[:2500],
        "agent_question": captured_question,
        "antigravity_session_id": task_id or None,
        "usage_telemetry": usage_info,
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
