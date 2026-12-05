#!/usr/bin/env bash
# PreToolUse(Read|Edit|Write|Grep) — blocks access to secret files.
set -uo pipefail

input=$(cat)
path=$(jq -r '.tool_input.file_path // .tool_input.path // ""' <<<"$input")
base=$(basename "$path" 2>/dev/null || true)

if [[ "$base" == ".env" || "$base" =~ ^\.env\.(local|prod|production|dev)$ ]]; then
  jq -n --arg r "POLICY secrets: $base is off-limits to the agent. Use .env.example and config.py, and ask a human for the value." \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
fi
exit 0
