#!/usr/bin/env bash
# Demo /ship: ten sam projekt co akty 1–4, ale z prawdziwym GitHubem, CI i branch protection.
# Repo publiczne: na darmowym koncie GitHub branch protection działa tylko w publicznych repo. Bez sekretów (.env w .gitignore).
# Użycie: ./demo/hooki/setup-ship.sh [dir] [owner/repo]   (domyślnie ~/meetup-demo/ship, <twój login>/ship-demo)
#         FORCE=1 ...  nadpisuje lokalny katalog (repo na GitHubie zostaje; przy FORCE dostaje force-push main)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
dest="${1:-$HOME/meetup-demo/ship}"
repo="${2:-$(gh api user --jq .login)/ship-demo}"

if [[ -e "$dest" ]]; then
  [[ "${FORCE:-0}" == "1" ]] || { echo "Już istnieje: $dest (FORCE=1 nadpisuje)" >&2; exit 1; }
  rm -rf "$dest"
fi
mkdir -p "$(dirname "$dest")"
cp -R "$here/template/." "$dest"
# CI (GitHub Actions) wymaga tokenu gh z uprawnieniem workflow: gh auth refresh -s workflow
# ship-extra: zielone testy (naprawione percent), bez reguł ask (płynny push i PR), CI
cp -R "$here/ship-extra/." "$dest"
if gh auth status 2>&1 | grep -q "'workflow'"; then ci=1; else ci=0; rm -rf "$dest/.github"; echo "Uwaga: bez CI (brak uprawnienia workflow w gh)"; fi
cd "$dest"
mv gitignore.template .gitignore
chmod +x .claude/hooks/*.sh old_scripts/*.sh

git init -q -b main
git add -A
git -c user.name="Demo" -c user.email="demo@example.com" commit -q -m "Initial demo project"

if gh repo view "$repo" >/dev/null 2>&1; then
  git remote add origin "https://github.com/$repo.git"
  # sprzątanie po poprzedniej próbie: zamknij otwarte PR-y i usuń ich gałęzie
  for n in $(gh pr list -R "$repo" --state open --json number --jq '.[].number'); do
    gh pr close "$n" -R "$repo" --delete-branch >/dev/null 2>&1 || true
  done
  # reset main na stan początkowy (ochrona main musi być chwilowo zdjęta)
  gh api -X DELETE "repos/$repo/branches/main/protection" >/dev/null 2>&1 || true
  git push -q --force -u origin main
else
  gh repo create "$repo" --public --source . --push >/dev/null
fi

# Branch protection: PR + 1 akceptacja + zielone testy, także dla właściciela (enforce_admins)
checks='{"strict": false, "contexts": ["unittest"]}'; [[ $ci == 1 ]] || checks=null
gh api -X PUT "repos/$repo/branches/main/protection" --input - >/dev/null <<JSON
{
  "required_status_checks": $checks,
  "enforce_admins": true,
  "required_pull_request_reviews": {"required_approving_review_count": 1},
  "restrictions": null
}
JSON

echo "Gotowe: $dest  →  https://github.com/$repo"
echo "Start:  cd $dest && claude --permission-mode auto"
