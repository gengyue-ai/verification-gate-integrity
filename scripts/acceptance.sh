#!/usr/bin/env bash
# acceptance.sh — run the automatable rows of ACCEPTANCE.md against a repo.
#
#   bash scripts/acceptance.sh [repo_root] [dist_dir]
#   DEPLOY_URL=https://example.com bash scripts/acceptance.sh   # also checks row 7
#
# Exit codes (fail closed, same convention as examples/gate.sh):
#   0  every mandatory row decided PASS
#   1  at least one row FAILED
#   2  a mandatory row could not be decided (missing input, no dist, not a git repo)
#
# Read-only: this script never writes to the repo it inspects.

set -u

ROOT="${1:-.}"
DIST="${2:-$ROOT/dist}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FAILS=0
UNKNOWN=0
PASSES=0

ok()   { printf 'PASS  %-28s %s\n' "$1" "$2"; PASSES=$((PASSES+1)); }
bad()  { printf 'FAIL  %-28s %s\n' "$1" "$2"; FAILS=$((FAILS+1)); }
unk()  { printf 'UNKNOWN %-26s %s\n' "$1" "$2"; UNKNOWN=$((UNKNOWN+1)); }
skip() { printf 'SKIP  %-28s %s\n' "$1" "$2"; }

cd "$ROOT" 2>/dev/null || { echo "GATE ERROR: cannot cd to $ROOT" >&2; exit 2; }

# ---------------------------------------------------------------- row 3
# Inventory: sitemap <loc> count must equal the number of built HTML files.
if [ ! -d "$DIST" ]; then
  unk "artifact/sitemap" "no dist at $DIST — build first, then re-run"
elif [ ! -f "$DIST/sitemap-0.xml" ]; then
  unk "artifact/sitemap" "dist has no sitemap-0.xml"
else
  loc_n=$(grep -o '<loc>' "$DIST/sitemap-0.xml" | wc -l | tr -d ' ')
  # 404.html is built but never listed in a sitemap — excluding it is the difference
  # between a real mismatch and a false red (this check flagged itself on 2026-11-22).
  html_n=$(find "$DIST" -name '*.html' ! -name '404.html' | wc -l | tr -d ' ')
  if [ "$loc_n" -eq "$html_n" ]; then
    ok "artifact/sitemap" "sitemap $loc_n = $html_n html files"
  else
    bad "artifact/sitemap" "sitemap says $loc_n, built $html_n html files"
  fi
fi

# ---------------------------------------------------------------- row 2
# Artifact newer than sources: if any src file is newer than dist, the artifact is stale.
if [ -d "$DIST" ] && [ -d src ]; then
  newest_src=$(find src -type f -newer "$DIST" -print -quit 2>/dev/null)
  if [ -n "${newest_src:-}" ]; then
    bad "artifact/freshness" "src newer than dist: $newest_src — rebuild before judging"
  else
    ok "artifact/freshness" "dist is at least as new as src/"
  fi
else
  skip "artifact/freshness" "needs both src/ and dist/"
fi

# ---------------------------------------------------------------- row 4
# The tree you built from is the tree under review.
if git rev-parse --git-dir >/dev/null 2>&1; then
  dirty=$(git status --porcelain | wc -l | tr -d ' ')
  if [ "$dirty" -eq 0 ]; then
    ok "tree/clean" "working tree clean at $(git rev-parse --short HEAD)"
  else
    bad "tree/clean" "$dirty uncommitted path(s) — the artifact may not match the commit"
  fi
else
  unk "tree/clean" "not a git repo"
fi

# ---------------------------------------------------------------- row 1
# Pipe-swallow: a status check reading $? after a pipe reports the pipe's last command.
# Heuristic, deliberately narrow: flag `| tail|head|grep` on a line whose next 3 lines
# read $? without also reading PIPESTATUS.
swallow=""
for f in $(find . -maxdepth 3 -type f \( -name '*.sh' -o -name '*.mjs' -o -name '*.js' \) \
            -not -path './node_modules/*' -not -path './dist/*' -not -path './.git/*' 2>/dev/null); do
  hits=$(grep -nE '\|[[:space:]]*(tail|head|grep)\b' "$f" 2>/dev/null | cut -d: -f1)
  for ln in $hits; do
    window=$(sed -n "$((ln+1)),$((ln+3))p" "$f" 2>/dev/null)
    case "$window" in
      *PIPESTATUS*) : ;;
      *'$?'*) swallow="$swallow $f:$ln" ;;
    esac
  done
done
if [ -n "$swallow" ]; then
  bad "status/pipe-swallow" "reads \$? after a pipe:$swallow"
else
  ok "status/pipe-swallow" "no \$?-after-pipe pattern in scripts"
fi

# ---------------------------------------------------------------- row 6
# Fail closed: the gate itself must exit non-zero when it has nothing to scan.
if [ -f examples/gate.sh ]; then
  empty=$(mktemp -d)
  bash examples/gate.sh "$empty" >/dev/null 2>&1
  rc=$?
  rm -rf "$empty"
  if [ "$rc" -eq 0 ]; then
    bad "gate/fail-closed" "examples/gate.sh exited 0 on an empty directory"
  else
    ok "gate/fail-closed" "examples/gate.sh exited $rc on an empty directory"
  fi
else
  unk "gate/fail-closed" "no examples/gate.sh to test"
fi

# ---------------------------------------------------------------- row 7
# Deployed bytes == built bytes, for the URLs the sitemap claims.
if [ -z "${DEPLOY_URL:-}" ]; then
  skip "deploy/bytes" "set DEPLOY_URL to check 3 sampled URLs"
elif [ ! -d "$DIST" ] || [ ! -f "$DIST/sitemap-0.xml" ]; then
  unk "deploy/bytes" "no local artifact to compare against"
else
  checked=0; mismatched=0
  for loc in $(grep -o '<loc>[^<]*' "$DIST/sitemap-0.xml" | sed 's|<loc>||' | head -3); do
    path="${loc#${DEPLOY_URL}}"
    [ -z "$path" ] && path="/"
    local_file="$DIST${path%/}/index.html"
    [ -f "$local_file" ] || local_file="$DIST${path}"
    if [ ! -f "$local_file" ]; then continue; fi
    remote=$(curl -sS --compressed "$loc" 2>/dev/null | sha256sum | cut -d' ' -f1)
    localh=$(sha256sum "$local_file" | cut -d' ' -f1)
    checked=$((checked+1))
    if [ "$remote" != "$localh" ]; then
      mismatched=$((mismatched+1))
      echo "      mismatch $loc"
    fi
  done
  if [ "$checked" -eq 0 ]; then
    unk "deploy/bytes" "could not map any sitemap URL to a local file"
  elif [ "$mismatched" -eq 0 ]; then
    ok "deploy/bytes" "$checked/$checked sampled URLs identical"
  else
    bad "deploy/bytes" "$mismatched of $checked sampled URLs differ"
  fi
fi

printf '\n-- %d pass, %d fail, %d unknown\n' "$PASSES" "$FAILS" "$UNKNOWN"

if [ "$FAILS" -gt 0 ]; then exit 1; fi
if [ "$UNKNOWN" -gt 0 ]; then exit 2; fi
exit 0
