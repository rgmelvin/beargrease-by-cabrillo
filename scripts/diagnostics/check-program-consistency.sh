#!/usr/bin/env bash
# (optional)shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🧪 Beargrease Diagnostics - Program Consistency Check
# ----------------------------------------------------------------------
# Purpose:
#   Read-only, warn-only pre-test diagnostics that validate consistency between:
#       • IDL .metadata.address (authoritative)
#       • programs/<name>/src/lib.rs declare_id!(...)
#       • Anchor.toml [programs.localnet] block
#       • Tests do NOT hardcode programId
#
# Behavior:
#   - Prints clear, timestamped logs via beargrease logging helpers.
#   - Never hard-fails (exit 0). Intended for advisory output only.
#   - Uses jq/awk/grep/sed; tolerant of whitespace & inline comments.
#
# Inputs (flags):
#   --program <name>        (required) program name (e.g. placebo)
#   --project-root <path>   (optional) repo root; defaults to cwd
#   --anchor-toml <path>    (optional) default: $project_root/Anchor.toml
#   --idl <path>            (optional) default: $project_root/target/idl/<program>.json
#   --update-id-script <p>  (optional) path to update-program-id.sh (for hints)
#   --verbose               (optional) verbose logging
#
# Exit:
#   Always 0 (warn-only). Designed to be safe inside CI/local runs.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Last Modified: 14-08-2025 by R.G. Melvin
# ----------------------------------------------------------------------

# ---------- Resolve script + shared libs ----------
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
SCRIPTS_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Logging helpers (required)
if [[ -f "$SCRIPTS_ROOT/shared/logging.sh" ]]; then
    # shellcheck source=../shared/logging.sh
    . "$SCRIPTS_ROOT/shared/logging.sh"
else
    # Minimal fallback if running standalone
    log_ts() { printf '%s %s\n' "$(date -u +'%Y-%m-%d %H:%M:%S')" "$*"; }
    log_verbose_ts() {
        if [[ "${VERBOSE:-false}" == true ]]; then
             log_ts "$@"
        fi
    }
    log_block() { cat; }
fi

# ---------- Parse args ----------
PROGRAM_NAME=""
PROJECT_ROOT="$(pwd)"
ANCHOR_TOML_PATH=""
IDL_PATH=""
UPDATE_ID_SCRIPT=""
VERBOSE_FLAG=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --program)          PROGRAM_NAME="$2"; shift 2 ;;
        --project-root)     PROJECT_ROOT="$2"; shift 2 ;;
        --anchor-toml)      ANCHOR_TOML_PATH="$2"; shift 2 ;;
        --idl)              IDL_PATH="$2"; shift 2 ;;
        --update-id-script) UPDATE_ID_SCRIPT="$2"; shift 2 ;;
        --verbose)          VERBOSE_FLAG=true; shift ;;
        *)                  log_ts "⚠️ Unknown flag: $1"; shift ;;
    esac
done

# Map CLI flag to the shared logging switch eliminating a caller's setting.
if [[ "$VERBOSE_FLAG" == true ]]; then
    VERBOSE=true            # enable verbose if user passed --verbose to THIS script
else
    : "${VERBOSE:=false}"    # if a caller (e.g., run-tests.sh already set VERBOSE=true, keep it; otherwise default false)
fi

# ---------- Defaults for paths ----------
if [[ -z "$PROGRAM_NAME" ]]; then
    log_ts "❌ --program <name> is required"; exit 0
fi

if [[ -z "${ANCHOR_TOML_PATH:-}" ]]; then
    ANCHOR_TOML_PATH="$PROJECT_ROOT/Anchor.toml"
fi

if [[ -z "${IDL_PATH:-}" ]]; then
    IDL_PATH="$PROJECT_ROOT/target/idl/${PROGRAM_NAME}.json"
fi

# ---------- 1. IDL: read .metadata.address ----------
log_ts "🧪 === DIAGNOSTIC: IDL Program ID ==="
IDL_PROG_ID=""
if [[ -f "$IDL_PATH" ]]; then
    if command -v jq >/dev/null 2>&1; then
        IDL_PROG_ID="$(jq -r '.metadata.address // empty' "$IDL_PATH" 2>/dev/null || true)"
    fi
    if [[ -n "$IDL_PROG_ID" && "$IDL_PROG_ID" != "null" ]]; then
        log_ts "📦 IDL Program ID: ${IDL_PROG_ID}"
    else
        log_ts "❌ Could not read .metadata.address from IDL: ${IDL_PATH}"
        [[ -n "$UPDATE_ID_SCRIPT" ]] && log_block <<EOF
💡 NEXT STEPS:
    • Confirm lib.rs has a valid declare_id!(...).
    • Re-run the patch:
        ${UPDATE_ID_SCRIPT}
EOF
    fi
else
    log_ts "❌ IDL not found at expected path: ${IDL_PATH}"
fi

# ---------- 2. lib.rs declare_id! ----------
LIB_RS_PATH="$PROJECT_ROOT/programs/${PROGRAM_NAME}/src/lib.rs"
LIB_RS_PROG_ID=""
if [[ -f "$LIB_RS_PATH" ]]; then
    LIB_RS_PROG_ID="$(
        awk '
            { gsub(/\r/, ""); buf = buf $0 }
            END { if (match(buf, /declare_id![ \t]*\([ \t]*"([1-9A-HJ-NP-Za-km-z]{32,44})"[ \t]*\)[ \t]*;?/, m)) { print m[1] }}
        ' "$LIB_RS_PATH" 2>/dev/null || true
    )"
    if [[ -z "$LIB_RS_PROG_ID" ]]; then
        FIRST_DECL_LINE="$(grep -n 'declare_id!(' "$LIB_RS_PATH" 2>/dev/null | head -n1 || true)"
        if [[ -n "$FIRST_DECL_LINE" ]]; then
            log_verbose_ts "📄 declare_id! line: ${FIRST_DECL_LINE}"
            LIB_RS_PROG_ID="$(printf '%s\n' "$FIRST_DECL_LINE" | sed -E 's/.*"([1-9A-HJ-NP-Za-km-z]{32,44})".*/\1/')"
        fi
    fi
    if [[ -n "$LIB_RS_PROG_ID" ]]; then
        log_verbose_ts "📄 lib.rs declare_id!: ${LIB_RS_PROG_ID}"
    else
        log_verbose_ts "📄 lib.rs declare_id! not found or not parseable in: ${LIB_RS_PATH}"
    fi
else
    log_verbose_ts "📄 lib.rs not present at: ${LIB_RS_PATH}"
fi

# Mismatch warning (advisory only)
if [[ -n "${IDL_PROG_ID:-}" && -n "${LIB_RS_PROG_ID:-}" && "${LIB_RS_PROG_ID}" != "${IDL_PROG_ID}" ]]; then
    log_ts "⚠️ Mismatch: IDL (${IDL_PROG_ID}) vs lib.rs (${LIB_RS_PROG_ID}). Step 7.4 should have patched both."
    log_block <<EOF
💡 NEXT STEPS:
    • Re-run the program ID patch:
        ${UPDATE_ID_SCRIPT}
    • Verify success in logs:
        "✅ Program ID patch succeeded." then "✅ IDL check passed for '<program> ..."
    • Confirm lib.rs contains the expected declare_id! value:
        ${LIB_RS_PATH}
EOF
fi

# ---------- 3. Anchor.toml [programs.localnet] ----------
TOML_PROG_ID=""
if [[ -f "$ANCHOR_TOML_PATH" ]]; then
    TOML_PROG_ID="$(
        awk -v prog="${PROGRAM_NAME}" '
            BEGIN { inblk=0 }
            { gsub(/\r/, "") }                               # normalize CRLF
            /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\]/ {    # enter block
                inblk=1; next
            }
            inblk && /^[ \t]*\[/ {                           # next header → leave
                inblk=0
            }
            inblk {
                line = $0
                sub(/[ \t]*[#;].*$/, "", line)                 # strip trailing comments
                if (line ~ /^[ \t]*$/) next                    # skip blanks

                key = line
                sub(/[ \t]*=.*/, "", key)                      # take text before =
                sub(/^[ \t"]+/, "", key); sub(/[ \t"]+$/, "", key)  # trim + strip quotes

                if (key == prog) {
                    val = line
                    sub(/.*=/, "", val)                          # text after =
                    sub(/^[ \t"]+/, "", val); sub(/[ \t"]+$/, "", val)
                    print val; exit
                }
            }
        ' "$ANCHOR_TOML_PATH" 2>/dev/null || true
    )"
    if [[ -n "$TOML_PROG_ID" ]]; then
        log_verbose_ts "📝 Anchor.toml program id: ${TOML_PROG_ID}"
    else
        log_verbose_ts "📝 Anchor.toml parse didn't find '${PROGRAM_NAME}' under [programs.localnet] (dumping raw lines):"
        awk '
            /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ {inblk=1; next }
            inblk && /^[ \t]*\[[^]]+\][ \t]*$/    { inblk=0 }
            inblk && $0 !~ /^[ \t]*([#;]|$)/      { printf("🔎 raw: %d: %s\n", NR, $0) }
        ' "$ANCHOR_TOML_PATH" 2>/dev/null | while IFS= read -r line; do
            log_verbose_ts "$line"
        done
    fi
else
    log_verbose_ts "📝 Anchor.toml not present at: ${ANCHOR_TOML_PATH}"
fi

# Mismatch warning (advisory only)
if [[ -n "${IDL_PROG_ID:-}" && -n "${TOML_PROG_ID:-}" && "${TOML_PROG_ID}" != "${IDL_PROG_ID}" ]]; then
    log_ts "⚠️ Mismatch: IDL (${IDL_PROG_ID}) vs Anchor.toml (${TOML_PROG_ID})."
    log_block <<EOF
💡 NEXT STEPS:
    • Re-run the program ID patch:
        ${UPDATE_ID_SCRIPT}
    • Verify success in logs:
        "✅ Program ID patch succeeded." then "✅ IDL check passed for '<program>' ..."
    • Verify [programs.localnet] entry for '${PROGRAM_NAME}' IN:
        ${ANCHOR_TOML_PATH}
EOF
fi

# ---------- 4. Tests: ensure no static programId ----------
log_ts "🧪 === DIAGNOSTIC: Checking for static programId in test file ==="
TEST_FILE_PATH=""
for CANDIDATE in \
    "$PROJECT_ROOT/tests/${PROGRAM_NAME}.test.mts" \
    "$PROJECT_ROOT/tests/${PROGRAM_NAME}.test.ts" \
    "$PROJECT_ROOT/tests/${PROGRAM_NAME}.spec.ts" \
    "$PROJECT_ROOT/tests/${PROGRAM_NAME}.spec.mts"
do
    [[ -f "$CANDIDATE" ]] && TEST_FILE_PATH="$CANDIDATE" && break
done

if [[ -f "$TEST_FILE_PATH" ]]; then
    if grep -nE '^[ \t]*[^/].*programId' "$TEST_FILE_PATH" >/dev/null 2>&1; then
        log_ts "⚠️ Possible static programId reference found in: ${TEST_FILE_PATH}"
        grep -nE '^[ \t]*[^/].*programId' "$TEST_FILE_PATH" | awk '{print "    "$0}'
    else
        log_ts "✔ No non-comment programId references found in: ${TEST_FILE_PATH}"
    fi
else
    log_ts "ℹ️ No known test file found under ${PROJECT_ROOT}/tests for '${PROGRAM_NAME}'."
fi

# ---------- 5. Print the [programs.localnet] block (advisory) ----------
log_ts "🧪 === DIAGNOSTIC: Anchor.toml [programs.localnet] ==="
LOCALNET_BLOCK="$(
    awk '
        { gsub(/\r$/, "") }
        BEGIN { inblk=0 }
        /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ { inblk=1; next }
        inblk && /^[ \t]*\[[^]]+\][ \t]*([#;].*)?$/                 { inblk=0 }
        inblk {
            line=$0
            sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
            sub(/[ \t]*[#;].*$/, "", line)
            if (line!= "") print line
        }
    ' "$ANCHOR_TOML_PATH" 2>/dev/null || true
)"

if [[ -z "$LOCALNET_BLOCK" ]]; then
    log_ts "ℹ️ No entries detected under [programs.localnet]."
    log_ts "   (Not fatal; IDL.metadata.address is set. Anchor.toml should remain authoritative.)"
else
    log_ts "📝 Detected entries under [programs.localnet]:"
    log_block <<<"$LOCALNET_BLOCK"
fi

exit 0
