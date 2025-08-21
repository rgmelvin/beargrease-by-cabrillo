#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 emergency-shutdown.sh - Beargrease Validator Emergency Shutdown
# ----------------------------------------------------------------------
# Forcefully removes the solana-test-validator container and cleans up volumes.
# Provides **rigorous evidentiary proof** in both success and failure cases.
# Offers actionable next steps when automation cannot resolve an issue.
#
# ❗ LOCAL-ONLY script. Exits immediately in CI environments.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/emergency-shutdown.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic output.
#               Without this flag, only essential status messages are shown.
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#    This script performs a forced emergency shutdonw of the validator.
#    It removes the `solana-test-validator` container regardless of state.
#    It is typically used when normal shutdown fails or the validator is stuck.
#    After container removal, it calls `cleanup-validator-volumes.sh` to
#    ensure all related Docker volumes are also removed.
#
#    Example project structure:
#
#    project-home/
#        └─ beargrease/
#            └─ scripts/
#                └─ emergency-shutdown.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
# These codes integrate with Beargrease harness-wide conventions for programmatic detection.
#  0    - Success
# 31    - Missing dependency (docker)
# 32    - Container presence check failure
# 33    - Forced removal failure
# 34    - Removal confirmation failure
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"

# ----------------------------------------------------------------------
# 📝 Beargrease Shared Module Sourcing
# ----------------------------------------------------------------------

source "$SHARED_DIR/logging.sh"
source "$SHARED_DIR/parse_cli.sh"
source "$SHARED_DIR/check_dependencies.sh"
source "$SHARED_DIR/ci_guard.sh"

# ----------------------------------------------------------------------
# 📝 CLI Flags Parsing
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"

# Restore positional parameters from ARGS array (if needed later)
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure that required commands are available
# ----------------------------------------------------------------------

check_dependencies docker grep

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard emergency-shutdown.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease validator Emergency Shutdown script."


# ----------------------------------------------------------------------
# 🔍 Step 1: Check for Container Presence (Evidentiary Proof)
# ----------------------------------------------------------------------

log
log_ts "🔍 Checking for container presence '$CONTAINER_NAME':"

CHECK_OUTPUT=$(docker ps -a --format '{{.Names}}' | grep "^${CONTAINER_NAME}$" || true)
CHECK_EXIT=$?

log_verbose_ts "📦 docker ps -a | grep exit code: $CHECK_EXIT"
log_verbose_ts "🔍 grep output:"
log_verbose "$CHECK_OUTPUT"

if [[ -z "$CHECK_OUTPUT" ]]; then
    log_ts "✅ No container found: $CONTAINER_NAME. Nothing to remove."
    exit 0
else
    log_ts "⚠️ Container '$CONTAINER_NAME' detected. Proceeding with forced removal."
fi

# ----------------------------------------------------------------------
# 🔧 Step 2: Attempt Forced Removal (Evidentiary Proof)
# ----------------------------------------------------------------------

log
log_ts "🔧 Attempting forced removal of container '$CONTAINER_NAME'..."

REMOVE_OUTPUT=$(docker rm -f "$CONTAINER_NAME" 2>&1)
REMOVE_EXIT=$?

log_verbose_ts "📦 docker rm -f exit code: $REMOVE_EXIT"
log_verbose_ts "🔍 docker rm -f output:"
log_verbose "$REMOVE_OUTPUT"

if [[ $REMOVE_EXIT -ne 0 ]]; then
    log_ts "❌ Failed to remove container '$CONTAINER_NAME'."
    log_block <<EOF
💡 NEXT STEPS:
  1. Attempt manual removal:
      docker rm -f $CONTAINER_NAME
  2. If stuck, restart the Docker daemon:
      sudo systemctl restart docker
  3. As a last resort, restart the host machine.
EOF
    exit 33
else
    log_ts "✅ Container '$CONTAINER_NAME' removed successfully."
fi

# ----------------------------------------------------------------------
# 🔍 Step 3: Confirm Container Removal (Evidentiary Proof)
# ----------------------------------------------------------------------

log
log_ts "🔍 Confirming container removal: '$CONTAINER_NAME'..."

FINAL_CHECK_OUTPUT=$(docker ps -a --format '{{.Names}}' | grep "^${CONTAINER_NAME}$" || true)
FINAL_CHECK_EXIT=$?

log_verbose_ts "📦 docker ps -a | grep exit code: $FINAL_CHECK_EXIT"
log_verbose_ts "🔍 grep output:"
log_verbose "$FINAL_CHECK_OUTPUT"

if [[ -z "$FINAL_CHECK_OUTPUT" ]]; then
    log_ts "✅ Container '$CONTAINER_NAME' confirmed removed."
else
    log_ts "❌ Container '$CONTAINER_NAME' still present after removal attempt."
    log_block <<EOF
💡 NEXT STEPS:
  1. Atempt manual removal:
      docker rm -f $CONTAINER_NAME
  2. Check container logs for possible hangs:
      docker logs $CONTAINER_NAME
  3. Restart Docker daemon if removal continues to fail:
      sudo systemctl restart docker
EOF
    exit 34
fi

# ----------------------------------------------------------------------
# 🧹 Step 4: Cleanup Validator Volumes via External Script
# ----------------------------------------------------------------------

log
log_ts "🧹 Calling cleanup-validator-volumes.sh to remove any lingering Docker volumes..."

"$SCRIPT_DIR/cleanup-validator-volumes.sh" "$@"

# ----------------------------------------------------------------------
# ✅ Step 6: Completion
# ----------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] completed successfully. All emergency shutdown steps passed."
exit 0
