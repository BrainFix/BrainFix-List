#!/usr/bin/env bash
# Build from the latest main, never force-push an obsolete generated file.
set -euo pipefail

core=$(realpath "$1")
event_sha=$2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'

fetch_main() {
  git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
}
normalize() {
  sed 's/\r$//;s/^[[:space:]]*//;s/[[:space:]]*$//' "$1" |
    awk 'NF && $0 !~ /^#/' | LC_ALL=C sort -u
}

for attempt in 1 2 3 4 5; do
  fetch_main
  base=$(git rev-parse refs/remotes/origin/main)
  if ! git diff --quiet "$event_sha" "$base" -- .github/workflows/build-direct.yml scripts/build-direct-mrs.sh scripts/test-direct-build.sh; then
    echo "Build definition changed; skipping superseded run."
    exit 0
  fi
  # This is an isolated CI worktree. Start each attempt at the remote tip.
  git checkout --detach "$base"
  git reset --hard "$base"
  rm -f "$tmp/new.mrs" "$tmp/decoded.list"
  "$core" convert-ruleset domain text Direct.list "$tmp/new.mrs"
  test -s "$tmp/new.mrs"
  "$core" convert-ruleset domain mrs "$tmp/new.mrs" "$tmp/decoded.list"
  test -s "$tmp/decoded.list"
  normalize Direct.list > "$tmp/expected"
  normalize "$tmp/decoded.list" > "$tmp/actual"
  test -s "$tmp/expected"
  diff -u "$tmp/expected" "$tmp/actual"
  cp "$tmp/new.mrs" Direct.mrs

  # Verify that the source snapshot is still current, even for no-op builds.
  fetch_main
  if [ "$(git rev-parse refs/remotes/origin/main)" != "$base" ]; then
    echo "Main advanced during conversion; rebuilding (attempt $attempt/5)."
    continue
  fi
  git add Direct.mrs
  if git diff --cached --quiet; then
    echo 'MRS is already current; no commit needed.'
    exit 0
  fi
  git commit -m 'Update Direct.mrs'
  if git push origin HEAD:refs/heads/main; then
    echo "Published verified MRS from $base."
    exit 0
  fi
  # A non-fast-forward race is recoverable; other push errors are not hidden.
  fetch_main
  if [ "$(git rev-parse refs/remotes/origin/main)" = "$base" ]; then
    echo 'Push failed without a newer remote commit; investigate permissions or connectivity.' >&2
    exit 1
  fi
  echo "Main advanced during publication; rebuilding (attempt $attempt/5)."
done
# Excessively busy branch: leave the old MRS untouched; the latest push queues a new run.
echo 'Main changed repeatedly; no stale file published. A newer source-triggered run can rebuild.' >&2
exit 1
