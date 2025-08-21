#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 update-program-id.sh - Beargrease Program ID Update Script
# ----------------------------------------------------------------------
# Updates your project's Program ID across all relevant files.
#
# ✅ **Single Source of Truth Enforcement**
#    - Reads deployed Program ID from target/deploy/<program>-keypair.json.
#    - Patches the following locations:
#         • Anchor.toml   -> [programs.localnet]
#         • lib.rs        -> declare_id!("...");
#         • IDL           -> metadata.address field
#
# ✅ **Backup Behavior**
#    - Creates .bak backups for Anchor.toml and lib.rs before patching.
#    - In CI mode, backups are automatically removed.
#    - Use --no-backup flag to remove backups in local mode if desired.
#
# Provides rigorous evidentiary proof for both success and failure cases.
# Offers actionable next steps where automation cannot resolve an issue.
#
# ❗ LOCAL-AND-CI COMPATIBLE. Safe for both developer use and pipeline integration.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/update-program-id.sh [--no-backup] [--verbose] [--help]
#
# Options:
#   --no-backup   Removes .bak backup files after patching.
#                 Recommended for CI. Default is to keep backups in local mode.
#
#   --verbose     Enables detailed diagnostic output.
#                 Without this flag, only essential status messages are shown.
#
#   --help        Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script ensures that your deployed program ID is correctly synced
#   across Anchor.toml, lib.rs, and the IDL.
#
#   Keeping these in sync is mandatory to prevent mismatched deployments,
#   test failures, or anchor client errors.
#
#   Example project structure:
#
#   project-home/
#     └─ beargrease/
#           └─ scripts/
#                 └─ update-program-id.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0  - Success
# 36  - Missing dependency (jq, sed, grep, solana)
# 44  - Failed to parse program name from Anchor.toml
# 45  - Keypair file missing
# 46  - Failed to resolve program ID from keypair
# 47  - Failed to update Anchor.toml
# 48  - Failed to update declare_id! in lib.rs
# 49  - Failed to update metadata.address in IDL
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 📛 Exit codes
# ----------------------------------------------------------------------
EXIT_DEPENDENCY_MISSING=36                # Missing dependency (jq/sed/grep/solana)
EXIT_PARSE_PROGRAM_NAME_FAILED=44         # Failed to parse program name from Anchor.toml
EXIT_KEYPAIR_MISSING=45                   # target/deploy/<program>-keypair.json missing
EXIT_RESOLVE_PROGRAM_ID_FAILED=46         # solana address -k failed
EXIT_UPDATE_ANCHOR_TOML_FAILED=47         # sed failed writing Anchor.toml
EXIT_UPDATE_LIB_RS_FAILED=48              # sed failed writing lib.rs
EXIT_UPDATE_IDL_FAILED=49                 # jq failed writing IDL metadata.address

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
ANCHOR_TOML="$PROJECT_ROOT/Anchor.toml"
TARGET_DEPLOY="$PROJECT_ROOT/target/deploy"
TARGET_IDL="$PROJECT_ROOT/target/idl"

CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "📁 PROJECT_ROOT: $PROJECT_ROOT"
log_verbose_ts "📄 ANCHOR_TOML: $ANCHOR_TOML"
log_verbose_ts "📂 TARGET_DEPLOY: $TARGET_DEPLOY"
log_verbose_ts "📂 TARGET_IDL: $TARGET_IDL"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"

# ----------------------------------------------------------------------
# 📝 Beargrease Shared Module Sourcing
# ----------------------------------------------------------------------

source "$SHARED_DIR/logging.sh"
source "$SHARED_DIR/parse_cli.sh"
source "$SHARED_DIR/check_dependencies.sh"
source "$SHARED_DIR/ci_guard.sh"

# ----------------------------------------------------------------------
# 📝 CLI Flags Parsing via Shared parse_cli.sh
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"

# Restore positional parameters from ARGS array
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies jq sed grep solana

# ----------------------------------------------------------------------
# 📝 CI Mode Handling and Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease Program ID Update Script"

if [[ "${CI:-}" == "true" ]]; then
  IS_CI=true
  log_ts "👷 CI environment detected: automatic backup removal enabled."
else
  IS_CI=false
  log_ts "💻 Local environment detected: backups will be kept unless --no-backup is set."
fi

# ----------------------------------------------------------------------
# 🔍 Extract Program Name from Anchor.toml
# ----------------------------------------------------------------------

log_ts "🔍 Extracting program name from Anchor.toml"

PROGRAM_NAME=$(grep -A1 '^\[programs\.localnet\]' "$ANCHOR_TOML" | grep -v '\[' | cut -d'=' -f1 | xargs)
GREP_EXIT=$?

log_verbose_ts "📦 grep exit code: $GREP_EXIT"
log_verbose_ts "🔍 Program name extracted: $PROGRAM_NAME"

if [[ $GREP_EXIT -ne 0 || -z "$PROGRAM_NAME" ]]; then
  log_ts "❌ Failed to extract program name from [programs.localnet] in Anchor.toml"
  log_block <<EOF
💡 NEXT STEPS:
  1. Confirm that Anchor.toml contains a [programs.localnet] section with at least one program entry.
  2. Example format:

      [programs.localnet]
      my_program = "SomePublicKey"

  3. Retry this script after correction.
EOF
  exit $EXIT_PARSE_PROGRAM_NAME_FAILED
fi

# ----------------------------------------------------------------------
# 🔍 Resolve Program ID from Keypair
# ----------------------------------------------------------------------

KEYPAIR_PATH="$PROJECT_ROOT/target/deploy/${PROGRAM_NAME}-keypair.json"

log_ts "🔍 Looking for program keypair at: $KEYPAIR_PATH"

if [[ ! -f "$KEYPAIR_PATH" ]]; then
  log_ts "❌ Keypair file not found: $KEYPAIR_PATH"
  log_block <<EOF
💡 NEXT STEPS:
  1. Run 'anchor build' or 'anchor deploy' to generate the keypair file:
      target/deploy/${PROGRAM_NAME}-keypair.json
  2. Retry this script after successful build or deploy.
EOF
  exit $EXIT_KEYPAIR_MISSING
fi

PROGRAM_ID=$(solana address -k "$KEYPAIR_PATH" 2>&1)
ADDRESS_EXIT=$?

log_verbose_ts "📦 solana address exit code: $ADDRESS_EXIT"
log_verbose_ts "🔑 Resolved program ID: $PROGRAM_ID"

if [[ $ADDRESS_EXIT -ne 0 || -z "$PROGRAM_ID" ]]; then
  log_ts "❌ Failed to resolve program ID from keypair file"
  log_block <<EOF
💡 NEXT STEPS:
  1. Confirm that the keypair file is valid JSON and correctly formatted.
      cat $KEYPAIR_PATH
  2. Retry this script after correcting any issues.
EOF
  exit $EXIT_RESOLVE_PROGRAM_ID_FAILED
fi

# ----------------------------------------------------------------------
# ✏️ Update Anchor.toml with Program ID (idempotent, section-aware)
# ----------------------------------------------------------------------

log_ts "✏️ Ensuring [programs.localnet] contains '$PROGRAM_NAME' and updating program ID."

# Back up once (only if not present already)
[[ -f "${ANCHOR_TOML}.bak" ]] || cp -a "$ANCHOR_TOML" "${ANCHOR_TOML}.bak" || true

TMP_TOML="${ANCHOR_TOML}.tmp"

# Write: create [programs.localnet] if missing; set/replace <program> = "<id>"
if awk -v prog="$PROGRAM_NAME" -v id="$PROGRAM_ID" '
  BEGIN { inside=0; wrote=0; saw_section=0 }
  # Enter [programs.localnet]
  /^[ \t]*\[programs\.localnet\][ \t]*$/ { print; inside=1; saw_section=1; next }
  # Leave current section
  inside && /^[ \t]*\[[^]]+\][ \t]*$/ {
    if (!wrote) { print prog " = \"" id "\"" ; wrote=1 }
    inside=0; print; next
  }
  {
    if (inside) {
      line=$0
      key=line
      gsub(/^[ \t]*/, "", key)
      sub(/[ \t]*=.*/, "", key)
      if (key == prog) {
        print prog " = \"" id "\""
        wrote=1
        next
      }
    }
    print
  }
  END {
    if (!saw_section) {
      print ""
      print "[programs.localnet]"
      print prog " = \"" id "\""
    } else if (inside && !wrote) {
    print prog " = \"" id "\""
    }
  }
' "$ANCHOR_TOML" > "$TMP_TOML"; then
  mv "$TMP_TOML" "$ANCHOR_TOML"
else
  log_ts "❌ Failed to write updated Anchor.toml (awk stage)."
  rm -f "$TMP_TOML" || true
  exit $EXIT_UPDATE_ANCHOR_TOML_FAILED
fi

# Post-write verification: section exists and program line present
if ! awk -v prog="$PROGRAM_NAME" -v id="$PROGRAM_ID" '
  BEGIN { inside=0; ok=0 }
  /^[ \t]*\[programs\.localnet\][ \t]*$/ { inside=1; next }
  inside && /^[ \t]*\[[^]]+\][ \t]*$/ { inside=0 }
  inside {
    # accept any whitespace around equals; require double-quoted id
    if ($0 ~ "^[ \t]*" prog "[ \t]*=[ \t]*\"" id "\"[ \t]*$") ok=1
  }
  END { exit(ok?0:1) }
' "$ANCHOR_TOML"; then
  log_ts "❌ Post-write verification failed: [programs.localnet]/$PROGRAM_NAME not set to $PROGRAM_ID."
  exit $EXIT_UPDATE_ANCHOR_TOML_FAILED
fi

log_ts "✅ Anchor.toml updated successfully."

# Backup retention policy
if [[ "${NO_BACKUP:-false}" == true || "${IS_CI:-false}" == true ]]; then
  rm -f "${ANCHOR_TOML}.bak" || true
  log_ts "🗑️ Removed Anchor.toml backup (.bak)."
else
  log_ts "📝 Backup created: ${ANCHOR_TOML}.bak."
fi

# ----------------------------------------------------------------------
# ✏️ Update declare_id! in lib.rs
# ----------------------------------------------------------------------

LIB_RS_PATH="$PROJECT_ROOT/programs/$PROGRAM_NAME/src/lib.rs"

if [[ -f "$LIB_RS_PATH" ]]; then
  log_ts "✏️ Updating declare_id! in $LIB_RS_PATH"

  SED_LIB_OUTPUT=$(sed -i.bak -E "s|^[[:space:]]*declare_id!\(\"[^\"]+\"\);|declare_id!(\"$PROGRAM_ID\");|" "$LIB_RS_PATH" 2>&1)
  SED_LIB_EXIT=$?

  log_verbose_ts "📦 sed exit code (lib.rs): $SED_LIB_EXIT"

  if [[ $SED_LIB_EXIT -ne 0 ]]; then
    log_ts "❌ Failed to update declare_id! in lib.rs"
    log_ts "🔍 sed output:"
    log_ts "$SED_LIB_OUTPUT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify that $LIB_RS_PATH exists and is writable:
      ls -l $LIB_RS_PATH
  2. Ensure the file contains a declare_id! macro in the expected format.
  3. Retry this script after resolving formatting or permission issues:
      scripts/update-program-id.sh
EOF
    exit $EXIT_UPDATE_LIB_RS_FAILED
  fi

  log_ts "✅ declare_id! updated successfully in lib.rs"


  if [[ "$NO_BACKUP" == true || "$IS_CI" == true ]]; then
    rm -f "${LIB_RS_PATH}.bak"
    log_ts "🗑️ Removed lib.rs backup (.bak)."
  else
    log_ts "📝 Backup created: ${LIB_RS_PATH}.bak"
  fi
else
  log_ts "⚠️ lib.rs not found at $LIB_RS_PATH. Skipping declare_id! update."
fi

# ----------------------------------------------------------------------
# ✏️ Update IDL metadata.address (idempotent)
# ----------------------------------------------------------------------

IDL_PATH="$PROJECT_ROOT/target/idl/${PROGRAM_NAME}.json"

if [[ -f "$IDL_PATH" ]]; then
  log_ts "✏️ Updating .metadata.address in IDL: $IDL_PATH"

  [[ -f "${IDL_PATH}.bak" ]] || cp -a "$IDL_PATH" "${IDL_PATH}.bak" || true

  if ! command -v jq >/dev/null 2>&1; then
    log_ts "⚠️ 'jq' not found; skipping IDL metadata.address injection."
    log_block <<EOF
💡 NEXT STEPS:
  1. Install jq:
        • macOS: brew install jq
        • Ubuntu/Debian: sudo apt-get install jq
        • Fedora: sudo dnf install jq
  2. Re-run Beargrease:
        ${SCRIPT_DIR}/run-tests.sh
EOF
  else
    TMP_IDL="${IDL_PATH}.tmp"
    if jq --arg addr "$PROGRAM_ID" \
          '.metadata = (.metadata // {}) | .metadata.address = $addr' \
          "$IDL_PATH" > "$TMP_IDL"; then
      mv "$TMP_IDL" "$IDL_PATH"
      log_ts "✅ IDL metadata.address set to: $PROGRAM_ID"
    else
      log_ts "⚠️ Could not update IDL with jq (leaving original intact)."
      log_block <<EOF
💡 NEXT STEPS:
  1. Validate your IDL JSON is well-formed:
        cat "$IDL_PATH" | jq .
      (Fix any JSON errors reported.)
  2. Regenerate the IDL cleanly:
        anchor build
  3. Re-run the tests:
        ${SCRIPT_DIR}/run-tests.sh
EOF
      exit "$EXIT_UPDATE_IDL_FAILED"
    fi
  fi
else
  log_ts "⚠️ IDL not found at $IDL_PATH; skipping IDL update."
  log_block <<EOF
💡 NEXT STEPS:
  1. Build your program to generate the IDL:
        anchor build
  2. Verify the IDL path exists:
        ls "$PROJECT_ROOT/target/idl/${PROGRAM_NAME}.json"
  3. Re-run:
        ${SCRIPT_DIR}/run-tests.sh
EOF
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] Program ID update completed successfully."
exit 0
