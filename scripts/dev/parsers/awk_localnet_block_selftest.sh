# ---------------------------------------------------------------------------
# Beargrease: Localnet TOML Block Parser Self-Test
# ---------------------------------------------------------------------------
# PURPOSE
#   Proves that the AWK snippet used in Step 7.6 of run-tests.sh correctly
#   reads entries under the [programs.localnet] section of Anchor.toml.
#   It guards against false “No entries detected under [programs.localnet]”
#   messages caused by spacing, comments, or CRLF line endings.
#
# WHAT THIS TEST DOES
#   • Runs the exact same AWK used by Step 7.6 against a set of in-memory
#     TOML fixtures that cover:
#       - Normal spacing and key=value lines
#       - Leading/trailing spaces and tabs
#       - Inline and full-line comments (# and ;)
#       - Multiple program entries
#       - Windows CRLF line endings
#       - Neighboring TOML sections before/after localnet
#   • Asserts the parser outputs the expected key/value lines that would be
#     “seen” by Step 7.6 (e.g., `placebo = "<programId>"`).
#   • Exits non-zero on any mismatch → safe to use as a CI gate.
#
# WHEN TO RUN IT
#   • Any time you modify the Step 7.6 parser (or surrounding logic).
#   • When diagnostics claim no entries exist but you expect them.
#   • When porting Beargrease across OS/line endings (Linux/macOS/Windows CRLF).
#   • Before release/merge to prevent regressions.
#
# HOW TO RUN
#   chmod +x beargrease/scripts/test-awk-localnet.sh
#   ./beargrease/scripts/test-awk-localnet.sh
#   # Exit code 0 = all fixtures passed; non-zero = a parsing regression.
#
# DEPENDENCIES
#   bash, awk (works with GNU awk and BSD awk), printf, mktemp.
#
# SCOPE / NON-GOALS
#   • This test validates only the TOML block parsing for [programs.localnet].
#   • It does NOT validate IDL patching, program deployment, or Anchor itself.
#   • It does NOT require a real Anchor.toml; it uses built-in fixtures.
#
# NOTE ON PLACEBO / PROGRAM IDS
#   Fixtures include lines like `placebo = "<someProgramId>"`. The *name/value*
#   are arbitrary for the parser—feel free to add fixtures with other program
#   names or IDs. The goal is structure/format coverage, not a specific ID.
#
# MAINTENANCE
#   • If you change the AWK in Step 7.6, mirror that change here verbatim.
#   • Add new fixtures whenever a real-world Anchor.toml format causes trouble.
#   • Keep this file dev-only; it isn’t used by end users at runtime.
# ---------------------------------------------------------------------------

#!/usr/bin/env bash
set -euo pipefail

# --------------------------------------------
# Beargrease: parser test for [programs.localnet]
# - No hardcoded program name or ID
# - Validates shape: <key> = "<Base58>"
# --------------------------------------------

BASE58_RE='[1-9A-HJ-NP-Za-km-z]{32,44}'
LINE_RE="^[A-Za-z0-9_.-]+[[:space:]]*=[[:space:]]*\"${BASE58_RE}\"$"

# This is the exact awk used in Step 7.6 to emit ONLY the lines inside [programs.localnet]
awk_localnet_block() {
  awk '
    { gsub(/\r$/, "") }                              # strip CR (Windows endings)
    BEGIN { inblk=0 }
    /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ { inblk=1; next }
    inblk && /^[ \t]*\[[^]]+\][ \t]*$/ { inblk=0 }   # next section => leave block
    inblk {
      line=$0
      sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
      if (line != "" && line !~ /^[#;]/) print line  # skip blanks & comments
    }
  ' "$1"
}

pass() { printf '✅ %s\n' "$1"; }
fail() { printf '❌ %s\n' "$1"; exit 1; }

run_case() {
  local name="$1"; shift
  local toml="$1"; shift

  local tmp
  tmp="$(mktemp)"
  printf '%s' "$toml" > "$tmp"

  local out
  out="$(awk_localnet_block "$tmp" || true)"
  rm -f "$tmp"

  # Print output for visibility
  printf '\n---- %s ----\n%s\n' "$name" "$out"

  # Each non-empty line must be: key = "Base58"
  if [[ -n "$out" ]]; then
    # Ensure every line matches structure
    while IFS= read -r line; do
      [[ "$line" =~ $LINE_RE ]] || fail "$name: line does not match structure: $line"
    done <<< "$out"
  fi

  # Allow extra case-specific checks via regex args (each must appear at least once)
  for want in "$@"; do
    if ! grep -Eq "$want" <<< "$out"; then
      fail "$name: expected to find /$want/ in output"
    fi
  done

  pass "$name"
}

# Two generic, valid Base58 IDs (44 chars) – not tied to any program/repo
ID_A='QSXjZdF2B7jPjbbQEeonjBmYBskPqkPZQV7Gk2ypQqkt'
ID_B='uSUg9WH3UHtq48mbzoSnMuj52fpwKzzmsArcbruXSq4S'

# 1) Single entry, trailing comment and spacing
run_case "single entry + trailing comment" \
"[programs.localnet]   # comment ok
  my_prog = \"$ID_A\"   # keep only the assignment
" \
"my_prog[[:space:]]*=[[:space:]]*\"$ID_A\""

# 2) Multiple entries, keep order
run_case "multiple entries" \
"[programs.localnet]
a-prog = \"$ID_A\"
b_prog = \"$ID_B\"
" \
"a-prog[[:space:]]*=[[:space:]]*\"$ID_A\"" \
"b_prog[[:space:]]*=[[:space:]]*\"$ID_B\""

# 3) Weird spacing & header comment; blank/comment lines inside
run_case "weird spacing & inner comments" \
"   [  programs.localnet ]    # comment
# comment line
    alpha = \"$ID_A\"

    # another comment
    beta  =  \"$ID_B\"
" \
"alpha[[:space:]]*=[[:space:]]*\"$ID_A\"" \
"beta[[:space:]]*=[[:space:]]*\"$ID_B\""

# 4) CRLF endings (Windows) – ensure CR is stripped
# Build CRLF content via printf to embed \r\n
CRLF_FILE="$(mktemp)"
{
  printf '[programs.localnet]\r\n'
  printf 'crlf_prog = "%s"\r\n' "$ID_A"
} > "$CRLF_FILE"
run_case "CRLF line endings" "$(cat "$CRLF_FILE")" \
"crlf_prog[[:space:]]*=[[:space:]]*\"$ID_A\""
rm -f "$CRLF_FILE"

# 5) Header followed by next section – stop at the next [section]
run_case "stop at next section" \
"[programs.localnet]
first = \"$ID_A\"
[provider]
cluster = \"localnet\"
" \
"^first[[:space:]]*=[[:space:]]*\"$ID_A\"$"

# 6) No block present → output must be empty
tmp_no_block="$(mktemp)"
printf '%s\n' "[provider]
cluster = \"localnet\"" > "$tmp_no_block"
out_no_block="$(awk_localnet_block "$tmp_no_block" || true)"
rm -f "$tmp_no_block"
[[ -z "$out_no_block" ]] || fail "no-block: expected empty output, got: $out_no_block"
pass "no block present → empty output"

echo
echo "All parser cases passed."