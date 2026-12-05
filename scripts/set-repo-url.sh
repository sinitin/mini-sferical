#!/usr/bin/env bash
# Replaces the placeholder repo URL in the GitOps files with your own GitHub repo.
# Usage: ./scripts/set-repo-url.sh https://github.com/<you>/mini-sferical.git
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "Usage: $0 <your-git-repo-url>" >&2
  exit 1
fi

REPO_URL="$1"
cd "$(dirname "$0")/.."

files=$(grep -rl "REPLACE_WITH_YOUR_REPO_URL" gitops || true)
if [ -z "$files" ]; then
  echo "No placeholders left - already set."
  exit 0
fi

for f in $files; do
  # Portable in-place edit (works on macOS and Linux)
  sed "s|REPLACE_WITH_YOUR_REPO_URL|${REPO_URL}|g" "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  echo "Updated $f"
done
