#!/usr/bin/env bash
# Exercise real git non-fast-forward races against an isolated temporary bare repo.
set -euo pipefail
core=$(realpath "$1")
root=$(git rev-parse --show-toplevel)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

git init --bare --initial-branch=main "$tmp/remote.git"
git clone "$tmp/remote.git" "$tmp/seed"
git -C "$tmp/seed" config user.name test
git -C "$tmp/seed" config user.email test@example.invalid
mkdir -p "$tmp/seed/scripts" "$tmp/seed/.github/workflows"
cp "$root/scripts/build-direct-mrs.sh" "$root/scripts/test-direct-build.sh" "$tmp/seed/scripts/"
cp "$root/.github/workflows/build-direct.yml" "$tmp/seed/.github/workflows/"
printf '%s\n' '+.example.invalid' 'api.other.invalid' > "$tmp/seed/Direct.list"
git -C "$tmp/seed" add .
git -C "$tmp/seed" commit -m 'Initial fixture'
git -C "$tmp/seed" push origin main
event=$(git -C "$tmp/seed" rev-parse HEAD)
git clone "$tmp/remote.git" "$tmp/worker"
git clone "$tmp/remote.git" "$tmp/editor"
git -C "$tmp/editor" config user.name editor
git -C "$tmp/editor" config user.email editor@example.invalid
export TEST_EDITOR="$tmp/editor"
export TEST_MARKER="$tmp/advanced"
# Inject a real remote change after the worker's pre-push freshness check.
cat > "$tmp/worker/.git/hooks/pre-push" <<'HOOK'
#!/usr/bin/env bash
set -euo pipefail
if [ ! -e "$TEST_MARKER" ]; then
  touch "$TEST_MARKER"
  printf '%s\n' '+.new.invalid' >> "$TEST_EDITOR/Direct.list"
  git -C "$TEST_EDITOR" add Direct.list
  git -C "$TEST_EDITOR" commit -m 'Concurrent list edit'
  git -C "$TEST_EDITOR" push origin main
fi
HOOK
chmod +x "$tmp/worker/.git/hooks/pre-push"
(cd "$tmp/worker" && bash scripts/build-direct-mrs.sh "$core" "$event") | tee "$tmp/race.log"
test -f "$TEST_MARKER"
grep -q 'Main advanced during publication; rebuilding' "$tmp/race.log"
git -C "$tmp/editor" pull --ff-only
"$core" convert-ruleset domain mrs "$tmp/editor/Direct.mrs" "$tmp/check.list"
diff -u <(LC_ALL=C sort "$tmp/editor/Direct.list") <(LC_ALL=C sort "$tmp/check.list")
before=$(git -C "$tmp/editor" rev-parse HEAD)
(cd "$tmp/worker" && bash scripts/build-direct-mrs.sh "$core" "$event") | tee "$tmp/noop.log"
grep -q 'MRS is already current' "$tmp/noop.log"
test "$(git --git-dir="$tmp/remote.git" rev-parse refs/heads/main)" = "$before"
# An obsolete workflow must not publish after the build definition changes.
printf '\n# newer workflow\n' >> "$tmp/editor/.github/workflows/build-direct.yml"
git -C "$tmp/editor" add .github/workflows/build-direct.yml
git -C "$tmp/editor" commit -m 'Change build definition'
git -C "$tmp/editor" push origin main
before=$(git -C "$tmp/editor" rev-parse HEAD)
(cd "$tmp/worker" && bash scripts/build-direct-mrs.sh "$core" "$event") | tee "$tmp/stale.log"
grep -q 'skipping superseded run' "$tmp/stale.log"
test "$(git --git-dir="$tmp/remote.git" rev-parse refs/heads/main)" = "$before"
echo 'Race, no-op and superseded workflow tests passed.'
