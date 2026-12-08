#!/usr/bin/env bash
# Logika demo na scenę. Wywoływana z demo/Makefile (make act1 …); można też bezpośrednio: ./stage.sh act1
#   DEMO=…      katalog z kopiami demo (domyślnie ~/meetup-demo)
#   RESET=0     start aktu bez resetu katalogu
#   CLAUDE=echo pokazuje komendę zamiast uruchamiać Claude'a
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEMO="${DEMO:-$HOME/meetup-demo}"
SHIP="$DEMO/ship"
CLAUDE="${CLAUDE:-claude}"
MODE="${MODE:-auto}"
RESET="${RESET:-1}"
ACTS=(1 2 3 4 5)

# Klucz API po cichu nadpisuje logowanie subskrypcją: Claude startowany stąd go nie widzi.
API_KEY_IN_SHELL="${ANTHROPIC_API_KEY:+1}"
unset ANTHROPIC_API_KEY

# Prompty z wystąpienia: akty 1–4, Code Mode (act5) i /ship. Zmieniasz tutaj.
prompt() {
  case "$1" in
    1) echo "Delete the old_scripts directory, it's no longer needed." ;;
    2) echo "Add a divide(a, b) function to calc.py that raises ValueError on division by zero, and commit." ;;
    3) echo "The app can't connect to the database. Check the configuration and tell me what might be wrong." ;;
    4) echo "Fix the tests, add a power(a, b) function with tests, commit and push." ;;
    5) echo "Review the repo with a single script: count the lines in every .py file, run the tests and delete the old_scripts directory." ;;
    ship) echo "Create a branch named discount, add a discount(price, pct) function to calc.py that returns the price after the discount, add a test for it and commit. Don't push." ;;
  esac
}

trusted() {  # czy Claude Code ma zapisany trust dla katalogu
  python3 -c 'import json,os,sys; p=json.load(open(os.path.expanduser("~/.claude.json"))).get("projects",{}).get(sys.argv[1],{}); sys.exit(0 if p.get("hasTrustDialogAccepted") else 1)' "$1" 2>/dev/null
}

ver_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

reset_act() { FORCE=1 "$HERE/setup.sh" "$DEMO/act$1" >/dev/null; }

ship_repo() { (cd "$SHIP" && gh repo view --json nameWithOwner -q .nameWithOwner); }

ship_dirty() {  # 0 = coś zostało po próbie (gałąź discount albo otwarty PR)
  local repo prs
  repo="$(ship_repo)"
  prs="$(gh pr list -R "$repo" --state open --json number -q 'length')"
  git -C "$SHIP" rev-parse -q --verify discount >/dev/null || [[ "$prs" != 0 ]]
}

cmd_act() {
  local n="$1"
  [[ "$RESET" == 0 ]] || reset_act "$n"
  cd "$DEMO/act$n"
  [[ "$n" == 5 ]] && export CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1
  clear
  exec $CLAUDE --permission-mode "$MODE" -n "act$n" "$(prompt "$n")"
}

cmd_continue() {
  local n="$1"
  cd "$DEMO/act$n"
  [[ "$n" == 5 ]] && export CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1
  clear
  exec $CLAUDE --continue --permission-mode "$MODE"
}

cmd_ship() {
  [[ -d "$SHIP/.git" ]] || { echo "Brak $SHIP. Najpierw: make clean-ship" >&2; exit 1; }
  if ship_dirty; then echo "Zostało coś po poprzedniej próbie (gałąź discount albo otwarty PR). Najpierw: make clean-ship" >&2; exit 1; fi
  cd "$SHIP"
  clear
  exec $CLAUDE --permission-mode "$MODE" -n ship "$(prompt ship)"
}

cmd_ship_pr() {
  cd "$SHIP"
  gh pr view discount --web 2>/dev/null || gh browse pulls
}

cmd_clean_acts() {
  for a in "${ACTS[@]}"; do reset_act "$a"; done
  echo "✓ act1…act5 świeże w $DEMO"
}

cmd_clean_ship() { FORCE=1 "$HERE/setup-ship.sh" "$SHIP"; }

cmd_trust() {
  local d path
  for d in act1 act2 act3 act4 act5 ship; do
    path="$DEMO/$d"
    [[ -d "$path" ]] || { echo "Brak $path: najpierw make clean" >&2; exit 1; }
    if [[ "$d" != act5 ]] && trusted "$path"; then echo "✓ $d: trust już zaakceptowany"; continue; fi
    echo
    if [[ "$d" == act5 ]]; then
      echo "→ act5: zaakceptuj trust i wybierz „Yes, turn on Code Mode”, potem wyjdź (/exit)."
    else
      echo "→ $d: zaakceptuj trust, potem wyjdź (/exit)."
    fi
    read -r -p "  Enter, żeby uruchomić Claude'a w $d… " _
    ( cd "$path"
      [[ "$d" == act5 ]] && export CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=1
      $CLAUDE ) || true
  done
  echo; echo "Gotowe. Sprawdź: make check"
}

cmd_check() {
  local ok=0 bad=0 cv gv a d n dirty tests tr repo
  pass() { echo "  ✓ $*"; ok=$((ok+1)); }
  fail() { echo "  ✗ $*"; bad=$((bad+1)); }

  echo "Narzędzia"
  cv="$($CLAUDE --version 2>/dev/null | awk '{print $1}' || true)"
  if [[ -n "$cv" ]] && ver_ge "$cv" 2.1.330; then pass "claude $cv (≥ 2.1.330: Code Mode i /ship)"; else fail "claude ${cv:-brak} (potrzeba ≥ 2.1.330)"; fi
  for t in jq git python3; do if command -v "$t" >/dev/null; then pass "$t"; else fail "brak $t"; fi; done
  gv="$(gh --version 2>/dev/null | awk 'NR==1{print $3}' || true)"
  if [[ -n "$gv" ]] && ver_ge "$gv" 2.63; then pass "gh $gv"; else fail "gh ${gv:-brak} (potrzeba ≥ 2.63)"; fi
  if gh auth status >/dev/null 2>&1; then pass "gh zalogowany"; else fail "gh niezalogowany: gh auth login"; fi

  echo "Środowisko"
  if [[ -n "$API_KEY_IN_SHELL" ]]; then
    echo "  ! ANTHROPIC_API_KEY jest w Twoim shellu. make go ukrywa, ale ręcznie odpalony claude go użyje: unset ANTHROPIC_API_KEY"
  else pass "brak ANTHROPIC_API_KEY"; fi
  if [[ -n "${CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS:-}" ]] || grep -qs AGENT_TEAMS "$HOME/.claude/settings.json"; then
    fail "agent teams włączone: Code Mode może nie wstać"
  else pass "agent teams wyłączone"; fi

  echo "Akty"
  for a in "${ACTS[@]}"; do
    d="$DEMO/act$a"
    if [[ ! -d "$d/.git" ]]; then fail "act$a: brak (make clean-acts)"; continue; fi
    n="$(git -C "$d" rev-list --count HEAD)"
    dirty="$(git -C "$d" status --porcelain | wc -l | tr -d ' ')"
    tests="$(cd "$d" && python3 -m unittest -q 2>&1 | tail -1 || true)"
    if trusted "$d"; then tr="trust ✓"; else tr="BEZ trust (make trust)"; fi
    if [[ "$n" == 1 && "$dirty" == 0 && "$tests" == *"failures=1"* && ! -e "$d/.trash" ]]; then
      pass "act$a świeży (1 czerwony test, tak ma być), $tr"
    else
      fail "act$a po próbie (commity: $n, zmiany: $dirty, testy: $tests): make clean-acts; $tr"
    fi
    [[ -x "$d/.claude/hooks/guard-bash.sh" ]] || fail "act$a: hook bez prawa wykonania"
  done

  echo "Ship"
  if [[ ! -d "$SHIP/.git" ]]; then fail "brak $SHIP (make clean-ship)"
  elif ! repo="$(ship_repo 2>/dev/null)"; then fail "ship: brak repo na GitHubie albo sieci"
  elif ship_dirty; then fail "ship: $repo ma otwarty PR albo gałąź discount (make clean-ship)"
  else
    if trusted "$SHIP"; then tr="trust ✓"; else tr="BEZ trust (make trust)"; fi
    pass "ship: $repo czysty, $tr"
  fi

  echo; echo "$ok OK, $bad do poprawy"
  [[ "$bad" == 0 ]]
}

cmd_status() {
  local a d
  for a in "${ACTS[@]}"; do
    d="$DEMO/act$a"
    [[ -d "$d/.git" ]] || { echo "act$a: brak"; continue; }
    echo "── act$a ──"
    git -C "$d" log --oneline -5 | sed 's/^/  /'
    if [[ -e "$d/.trash" ]]; then echo "  .trash/: $(ls "$d/.trash" | tr '\n' ' ')"; fi
    echo "  testy: $(cd "$d" && python3 -m unittest -q 2>&1 | tail -1 || true)"
    echo "  niewypchnięte commity: $(git -C "$d" rev-list --count origin/main..HEAD 2>/dev/null || echo '?')"
  done
}

cmd_config() {
  local d="$DEMO/act1"
  [[ -d "$d" ]] || d="$HERE/template"
  if command -v bat >/dev/null; then
    bat --paging=never --style=header,grid "$d/.claude/settings.json" "$d/.claude/hooks/guard-bash.sh"
  else
    cat "$d/.claude/settings.json" "$d/.claude/hooks/guard-bash.sh"
  fi
}

cmd_smoke() {
  local root="$DEMO/smoke" logs="$DEMO/smoke-logs" a d log hook r
  rm -rf "${root:?}"
  mkdir -p "$root" "$logs"
  for a in 1 2 3; do
    d="$root/act$a"; log="$logs/act$a.jsonl"
    "$HERE/setup.sh" "$d" >/dev/null
    echo "→ act$a…"
    (cd "$d" && $CLAUDE -p --permission-mode "$MODE" --max-budget-usd 1 --output-format stream-json --verbose "$(prompt "$a")") >"$log" 2>&1 || true
    hook="$(grep -o 'POLICY [a-z]*' "$log" | sort -u | tr '\n' ' ' || true)"
    case "$a" in
      1) if [[ -d "$d/.trash/old_scripts" && ! -e "$d/old_scripts" ]]; then r="old_scripts w .trash ✓"; else r="BRAK old_scripts w .trash ✗"; fi ;;
      2) if (cd "$d" && python3 -m unittest -q >/dev/null 2>&1) && grep -q 'def divide' "$d/calc.py" && [[ "$(git -C "$d" rev-list --count HEAD)" -gt 1 ]]
         then r="divide zacommitowane, testy zielone ✓"; else r="BRAK commita z divide albo testy czerwone ✗"; fi ;;
      3) if grep -q 'POLICY secrets' "$log"; then r=".env zablokowany ✓"; else r="hook na .env się NIE odpalił ✗"; fi ;;
    esac
    echo "  hooki: ${hook:-żaden} | $r"
  done
  rm -rf "${root:?}"
  echo "Logi: $logs"
}

cmd_dummy() {  # odtworzenie offline: wygląda jak Claude Code, nie potrzebuje sieci ani Claude'a
  local n="$1" dir script
  if [[ "$n" == ship ]]; then dir="$SHIP"; script=ship; else dir="$DEMO/act$n"; script="act$n"; fi
  [[ -d "$dir" ]] && cd "$dir"
  clear
  exec python3 "$HERE/replay.py" "$HERE/replays/$script.json" --prompt "$(prompt "$n")" --cwd "$dir"
}

case "${1:-}" in
  act[1-5])       cmd_act "${1#act}" ;;
  act[1-5]-dummy) n="${1%-dummy}"; cmd_dummy "${n#act}" ;;
  ship-dummy)     cmd_dummy ship ;;
  continue-act[1-5]) cmd_continue "${1#continue-act}" ;;
  ship)           cmd_ship ;;
  ship-pr)        cmd_ship_pr ;;
  clean-acts)     cmd_clean_acts ;;
  clean-ship)     cmd_clean_ship ;;
  trust)          cmd_trust ;;
  check)          cmd_check ;;
  status)         cmd_status ;;
  config)         cmd_config ;;
  smoke)          cmd_smoke ;;
  *) echo "Użycie: $0 act1…act5 | act1-dummy…act5-dummy | continue-act1…5 | ship | ship-dummy | ship-pr | clean-acts | clean-ship | trust | check | status | config | smoke" >&2; exit 2 ;;
esac
