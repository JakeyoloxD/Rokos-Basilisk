#!/usr/bin/env bash
# Guard: refuse to let a secret into the repo. Runs as a pre-commit hook
# (see ./up.sh, which installs it) and can be run by hand:  scripts/secret-scan.sh
#
# Scans staged content when committing, else all tracked files. Exits non-zero
# on a hit so a commit is blocked.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" 2>/dev/null || { echo "not a git repo"; exit 0; }

# High-signal secret patterns. Add your own as you learn them.
patterns=(
  'sk-ant-[A-Za-z0-9_-]{20,}'            # Anthropic key
  'sk-[A-Za-z0-9]{20,}'                  # OpenAI-style key
  'AKIA[0-9A-Z]{16}'                     # AWS access key id
  'ghp_[A-Za-z0-9]{36}'                  # GitHub PAT
  'gho_[A-Za-z0-9]{36}'
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'   # private key blocks
  'xox[baprs]-[A-Za-z0-9-]{10,}'         # Slack token
  '(POSTGRES_PASSWORD|ARTEX_RUNNER_TOKEN|ARTEX_SECRET_KEY)=[A-Za-z0-9+/]{12,}'  # a FILLED secret (not $VAR, not blank)
  # --- real names / org: this is a PUBLIC repo, keep them out ---
  '[Ss]ecurus'
  '[Gg]ordon'
  '\b[Jj]ake\b'                          # the standalone name (NOT the Jakeyolox repo handle)
)

# What to look at: staged blob content if mid-commit, else tracked files.
if git diff --cached --quiet 2>/dev/null; then
  files=$(git ls-files)
  getcontent() { cat "$1" 2>/dev/null; }
else
  files=$(git diff --cached --name-only --diff-filter=ACM)
  getcontent() { git show ":$1" 2>/dev/null; }
fi

hits=0
for f in $files; do
  # .env.example is allowed to carry empty placeholders only
  content=$(getcontent "$f")
  [ -z "$content" ] && continue
  for p in "${patterns[@]}"; do
    # allow blank placeholder assignments like FOO= in .env.example
    if [ "$f" = ".env.example" ] && echo "$p" | grep -q 'PASSWORD\|TOKEN\|SECRET'; then
      continue
    fi
    if echo "$content" | grep -nEq -e "$p"; then
      echo "SECRET-LIKE MATCH in $f  (pattern: $p)"
      echo "$content" | grep -nE -e "$p" | sed 's/^/    /'
      hits=1
    fi
  done
done

if [ "$hits" -ne 0 ]; then
  echo ""
  echo "Blocked: looks like a secret is about to be committed. This repo is PUBLIC."
  echo "Move it into your local .env (gitignored). Override only if you are certain:"
  echo "    git commit --no-verify"
  exit 1
fi
echo "secret-scan: clean"
exit 0
