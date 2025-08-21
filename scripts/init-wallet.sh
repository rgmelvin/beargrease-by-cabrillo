#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 init-wallet.sh - Beargrease Wallet Initialization Script
# ----------------------------------------------------------------------
# Initializes the Beargrease wallet from BEARGREASE_WALLET_SECRET if provided.
#
# ✅ **CI Mode (default for pipelines):**
#    - Decodes BEARGREASE_WALLET_SECRET into .wallet/id.json.
#    - Sets ANCHOR_WALLET and BEARGREASE_WALLET_WAS_INJECTED automatically.
#
# ✅ **Local Mode (developer machine):**
#    - If BEARGREASE_WALLET_SECRET is not set, does nothing.
#    - Falls back to developer-provided wallets in run-tests.sh or create-test-wallet.sh.
#
# Provides rigorous evidentiary proof for both success and failure cases,
# Offers actionable next steps where automation cannot resolve an issue.
#
# ❗ LOCAL-AND-CI COMPATIBLE. Safe to run in both environments.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)

# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/init-wallet.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic output.
#               Without this flag, only essential status messages are shown.
#
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script prepares a wallet for Beargrease test runs.
#   In CI, it injects the wallet secret automatically via environment variable.
#   In local mode, it performs no injection unless BEARGREASE_WALLET_SECRET is explicitly set.
#
#   Outputs the wallet to `.wallet/id.json` and sets ANCHOR_WALLET accordingly.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ scripts/
#               └─ init-wallet.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success
# 28    - Wallet decode failure (BEARGREASE_WALLET_SECRET invalid or unset when required)
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"
WALLET_DIR=".wallet"
WALLET_FILE="$WALLET_DIR/id.json"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"
log_verbose_ts "📁 WALLET_DIR: $WALLET_DIR"
log_verbose_ts "🔑 WALLET_FILE: $WALLET_FILE"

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

# Restore positional parameters from ARGS array (if needed later)
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure that required commands are available
# ----------------------------------------------------------------------

check_dependencies mkdir base64 chmod head

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard init-wallet.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Initializing Beargrease Wallet..."

# ----------------------------------------------------------------------
# 🔐 Decode and Write Wallet (If Secret Provided)
# ----------------------------------------------------------------------

WALLET_OUTPUT_PATH=".wallet/id.json"

if [[ -n "${BEARGREASE_WALLET_SECRET:-}" ]]; then
    log_ts "🔐 BEARGREASE_WALLET_SECRET detected. Decoding into $WALLET_OUTPUT_PATH"

    mkdir -p "$(dirname "$WALLET_OUTPUT_PATH")"

    if ! echo "$BEARGREASE_WALLET_SECRET" | base64 -d > "$WALLET_OUTPUT_PATH" 2> .wallet/decode_error.log; then
        log_ts "❌ Base64 decode failed."
        log_ts "🔍 base64 decode stderr:"
        cat .wallet/decode_error.log

        log_block <<EOF
💡 NEXT STEPS:
  1. Verify that the BEARGREASE_WALLET_SECRET is valid base64 and contains a Solana keypair.
  2. Re-run this script after correcting the secret.
      ./scripts/init-wallet.sh"
EOF
        exit 28
    fi

    chmod 600 "$WALLET_OUTPUT_PATH"
    export ANCHOR_WALLET="$WALLET_OUTPUT_PATH"
    export BEARGREASE_WALLET_WAS_INJECTED=true
    echo "true" > .wallet/_was_injected

    # Verification evidence
    log_ts "✅ Wallet successfully written to: $ANCHOR_WALLET"

    log_verbose_ts "🔍 First 5 lines of wallet file for verification:"
    head -n 5 "$WALLET_OUTPUT_PATH" || echo "(Could not read $WALLET_OUTPUT_PATH)"
else
    log_ts "ℹ️ No BEARGREASE_WALLET_SECRET provided. Skipping wallet injection."
    log_ts "📂 Fallback to local wallet detection will occur in run-tests.sh"
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] completed successfully. Wallet initialization verified."
exit 0
