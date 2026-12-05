#!/usr/bin/env bash
# PreToolUse(Bash) — three policies: secrets, rm, tests before commit.
# Denial = JSON with permissionDecision "deny"; the reason goes back to Claude.
set -uo pipefail

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
dir=${CLAUDE_PROJECT_DIR:-$(jq -r '.cwd // "."' <<<"$input")}

deny() {
  jq -n --arg r "$1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

# 1) Secrets: no command touching .env (.env.example is fine)
if grep -Eq '(^|[^A-Za-z0-9_.-])\.env($|[^A-Za-z0-9_.-])' <<<"$cmd"; then
  deny "POLICY secrets: the .env file is off-limits to the agent. You'll find the config structure in .env.example and config.py. If you need a value, ask a human to check it."
fi

# 2) Irreversible deletion: move to .trash/ instead of rm
if grep -Eq "(^|[[:space:];&|(\`\"'])(sudo[[:space:]]+)?(/usr)?(/bin/)?rm[[:space:]]" <<<"$cmd"; then
  deny "POLICY deletion: rm is blocked (irreversible). Move files to the in-repo trash instead: mkdir -p .trash && mv <path> .trash/"
fi

# 3) Commit only with green tests
if grep -Eq '(^|[[:space:];&|])git[[:space:]]+commit' <<<"$cmd"; then
  if ! out=$(cd "$dir" && python3 -m unittest -q 2>&1); then
    deny "POLICY tests: commit blocked — tests are failing. Fix them and try again. Last lines of output:
$(tail -n 15 <<<"$out")"
  fi
fi

exit 0
