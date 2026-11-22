#!/usr/bin/env bash
# Regression test for rp-sync's two invocation forms. No pod, no network: runpodctl, ssh and rsync are
# stubbed, so this pins the *branch taken* rather than the transfer.
#
# Why it exists: the pull form is `rp-sync <pod> --pull <remote> <local>` -- the pod id comes FIRST and
# `--pull` second. Passing `--pull` first used to fall through to the push branch and silently rsync a
# path named after the pod id, i.e. the wrong operation with no error. An agent reading the usage line
# got the order wrong once already; a silent wrong action is worse than a loud usage error.
#
#   bash tests/rp-sync.test.sh
set -uo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
RP_SYNC="$REPO/skills/runpod/scripts/rp-sync"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/dest" "$T/src"
echo hi > "$T/src/file.txt"

cat > "$T/bin/runpodctl" <<'EOF'
#!/usr/bin/env bash
[ "$1 $2" = "pod get" ] && { echo '{"ssh":{"ip":"10.0.0.1","port":"2222"}}'; exit 0; }
exit 0
EOF
cat > "$T/bin/ssh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$T/bin/rsync" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "${RSYNC_LOG:?}"
exit 0
EOF
chmod +x "$T/bin"/*
export PATH="$T/bin:$PATH" RP_STATE="$T/state" RP_KEY="$T/fakekey"
unset RP_HOST RP_PORT || true

fail=0
check() { # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 (expected '$2', got '$3')"; fail=1; fi
}

# 1. documented pull form -> the pull branch, i.e. -rltz (no -p) and no push excludes
: > "$T/calls"; RSYNC_LOG="$T/calls" "$RP_SYNC" demopod --pull /workspace/logs "$T/dest" >/dev/null 2>&1; rc=$?
check "pull form exits 0" 0 "$rc"
check "pull form rsync calls" 1 "$(wc -l < "$T/calls")"
check "pull form uses -rltz" "yes" "$(grep -q -- '-rltz ' "$T/calls" && echo yes || echo no)"
check "pull form has no push excludes" "no" "$(grep -q -- '--exclude .git' "$T/calls" && echo yes || echo no)"
check "pull form sends remote then local" "yes" \
  "$(grep -q "root@10.0.0.1:/workspace/logs $T/dest" "$T/calls" && echo yes || echo no)"

# 2. push form still works
: > "$T/calls"; RSYNC_LOG="$T/calls" "$RP_SYNC" demopod "$T/src" /workspace/dest >/dev/null 2>&1; rc=$?
check "push form exits 0" 0 "$rc"
check "push form uses -rlptz" "yes" "$(grep -q -- '-rlptz ' "$T/calls" && echo yes || echo no)"

# 3. reversed form must fail loudly and must NOT transfer anything
: > "$T/calls"; RSYNC_LOG="$T/calls" "$RP_SYNC" --pull demopod /workspace/logs "$T/dest" >/dev/null 2>"$T/err"; rc=$?
check "reversed form exits non-zero" 2 "$rc"
check "reversed form calls rsync zero times" 0 "$(wc -l < "$T/calls")"
check "reversed form explains the order" "yes" "$(grep -qi 'comes after the pod' "$T/err" && echo yes || echo no)"

[ "$fail" -eq 0 ] && echo "all rp-sync tests passed"
exit "$fail"
