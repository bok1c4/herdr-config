#!/usr/bin/env bash
# Usage: bash tests/run.sh [tests/test_x.sh ...]
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT
fail=0
if [ $# -gt 0 ]; then files=("$@"); else files=("$ROOT"/tests/test_*.sh); fi
for f in "${files[@]}"; do
  f="$(cd "$(dirname "$f")" && pwd)/$(basename "$f")"
  # shellcheck disable=SC1090
  source "$ROOT/tests/lib.sh"
  source "$f"
  for fn in $(declare -F | awk '{print $3}' | grep '^test_'); do
    ( set -e; "$fn" ) >/tmp/herd-test-out.$$ 2>&1; rc=$?
    if [ "$rc" -eq 0 ]; then
      echo "ok $fn"
    else
      echo "FAIL $fn"; sed 's/^/    /' /tmp/herd-test-out.$$; fail=1
    fi
    unset -f "$fn"
  done
done
rm -f /tmp/herd-test-out.$$
exit $fail
