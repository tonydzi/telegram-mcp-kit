#!/usr/bin/env bash
# Check that every patch in patches/ still applies to the upstream server.
#
#   bash scripts/check-patches.sh            # each patch against the commit it was cut for
#   bash scripts/check-patches.sh main       # every patch against one ref (drift check)
#   bash scripts/check-patches.sh <sha|tag>  # same, any ref
#
# Prints one line per patch: "OK <patch>" or "FAIL <patch>" plus git's error lines
# (they name the file and line). Exits 1 if any patch fails, 2 if the setup failed.
# Read-only: uses `git apply --check`, never changes a file. Needs git and network.
set -u

UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/chigwell/telegram-mcp}"
DEFAULT_PIN="a008ac2"   # commit the unsuffixed patches were cut for
REF="${1:-}"

kit_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)" || exit 2
trap 'rm -rf "$work"' EXIT

git clone --quiet "$UPSTREAM_URL" "$work/upstream" || { echo "cannot clone $UPSTREAM_URL" >&2; exit 2; }
cd "$work/upstream" || exit 2

shopt -s nullglob
patches=("$kit_dir"/patches/*.patch)
[ "${#patches[@]}" -gt 0 ] || { echo "no patches found in $kit_dir/patches" >&2; exit 2; }

current=""
failed=0
for p in "${patches[@]}"; do
  name="$(basename "$p")"
  if [ -n "$REF" ]; then
    target="$REF"
  elif [[ "$name" =~ \.upstream-([0-9a-f]{7,40})\.patch$ ]]; then
    target="${BASH_REMATCH[1]}"   # rebuilt patches name their commit
  else
    target="$DEFAULT_PIN"
  fi
  if [ "$target" != "$current" ]; then
    git checkout --quiet --detach "$target" 2>/dev/null \
      || git checkout --quiet --detach "origin/$target" 2>/dev/null \
      || { echo "cannot check out '$target' in $UPSTREAM_URL" >&2; exit 2; }
    current="$target"
    echo "== upstream $target ($(git rev-parse --short HEAD))"
  fi
  if err="$(git apply --check "$p" 2>&1)"; then
    echo "OK $name"
  else
    echo "FAIL $name"
    printf '%s\n' "$err" | sed 's/^/     /'
    # 0001 only added env-selectable transport; newer upstream has that natively.
    if [ "$name" = "0001-transport-sse-env.patch" ] && grep -q 'getenv("MCP_TRANSPORT"' telegram_mcp/runner.py 2>/dev/null; then
      echo "     hint: upstream now reads MCP_TRANSPORT natively; this patch is obsolete here, skip it."
    fi
    failed=1
  fi
done

if [ "$failed" -ne 0 ]; then
  echo "RESULT: at least one patch no longer applies" >&2
  exit 1
fi
echo "RESULT: all patches apply"
