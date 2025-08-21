#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🧹 cleanup-wallet.sh - Beargrease Wallet Cleanup Script
# ----------------------------------------------------------------------
#
# ✅ **Purpose:**
#    - Removes injected CI wallets after test execution.
#    - Ensures no sensitive keys persist in `.wallet/` after CI runs.
#
# ✅ **Usage Context:**
#    - Called at the end of `run-tests.sh` or custom test orchestrators.
#    - Supports both local and CI environments.
#
# Provides rigorous evidentiary proof of wallet cleanup actions.
# Safe to run multiple times (idempotent).
#
# ❗ LOCAL-AND-CI COMPATIBLE. Safe for pipelines and local use.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   ./scripts/cleanup-wallet.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic output.
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#   0   - Success (wallet cleaned or no cleanup needed)
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
PROJECT_ROOT="${PROJECT_ROOT:-$(pwd)}"
INJECTED_WALLET_MARKER="$PROJECT_ROOT/.wallet/_was_injected"
WALLET_FILE="$PROJECT_ROOT/.wallet/id.json"

log_verbose_ts "📁 PROJECT_ROOT: $PROJECT_ROOT"
log_verbose_ts "📄 WALLET_FILE: $WALLET_FILE"
log_verbose_ts "📄 INJECTED_WALLET_MARKER: $INJECTED_WALLET_MARKER"

# ----------------------------------------------------------------------
# 📝 Beargrease Shared Module Sourcing
# ----------------------------------------------------------------------

source "$SHARED_DIR/logging.sh"
source "$SHARED_DIR/parse_cli.sh"
source "$SHARED_DIR/check_dependencies.sh"

# ----------------------------------------------------------------------
# 📝 CLI Flags Parsing via shared parse_cli.sh
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure Required Commands Are Available
# ----------------------------------------------------------------------

check_dependencies rm

# ----------------------------------------------------------------------
# 🛡️ CI Guard
# ----------------------------------------------------------------------
#
# No CI guard is required here.
# Cleanup scripts **MUST run in both local and CI environments**.
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 📝 Initialization Logging
# ----------------------------------------------------------------------

log_ts "🧹 Starting Beargrease Wallet Cleanup"


# ----------------------------------------------------------------------
# 🧹 Wallet Cleanup Logic
# ----------------------------------------------------------------------

if [ -f "$INJECTED_WALLET_MARKER" ]; then
  log_ts "🔍 Detected injected CI wallet marker. Proceeding with cleanup."

  if [ -f "$WALLET_FILE" ]; then
    log_ts "🗑️ Removing injected wallet file: $WALLET_FILE"
    rm -f "$WALLET_FILE"
  else
    log_verbose_ts "⚠️ Wallet file $WALLET_FILE not found. Skipping removal."
  fi

  log_ts "🗑️ Removing marker file: $INJECTED_WALLET_MARKER"
  rm -f "$INJECTED_WALLET_MARKER"

  log_ts "✅ Injected wallet and marker removed successfully."

else
  log_ts "ℹ️ No injected CI wallet detected. Cleanup not required."
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log_ts "✅ [$(basename "$0")] completed successfully."
exit 0
