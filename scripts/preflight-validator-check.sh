#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 preflight-validator-check.sh - Beargrease Validator Preflight Safety Check
# ----------------------------------------------------------------------
# Ensures no manually-started validator container is running before tests.
#
# ✅ **Local Mode (developer machine only):**
#    - Detects and removes any manually-started `solana-test-validator` container.
#    - Prevents container conflicts before Beargrease orchestrates its own lifecycle.
#
# ✅ **CI Mode:**
#    - Skips automatically when CI=true is set.
#
# Provides rigorous evidentiary proof and actionable next steps when automation cannot resolve an issue.
#
# 📦 LOCAL-ONLY OPERATION. Exits immediately in CI environments.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# === HELP START ===
# Usage:
#   beargrease/scripts/preflight-validator-check.sh [--verbose] [--help]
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
#   This script is called before Beargrease test runs to prevent Docker conflicts.
#   If a manually-started Solana validator is running, this script removes it.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ scripts/
#               └─ preflight-validator-check.sh
# === HELP END ===
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success
# 31    - Missing dependency (docker)
# 38    - Help displayed
# 39    - docker ps command failure
# 40    - Container removal failure
# 41    - Final check failure (container still present)
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🕒 Execution Timer
# ----------------------------------------------------------------------

SECONDS=0

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"

# ----------------------------------------------------------------------
# 📝 Beargrease Shared Module Sourcing
# ----------------------------------------------------------------------

source "$SHARED_DIR/logging.sh"
source "$SHARED_DIR/parse_cli.sh"
source "$SHARED_DIR/check_dependencies.sh"
source "$SHARED_DIR/ci_guard.sh"

# ----------------------------------------------------------------------
# 📝 CLI Flags Parsing via shared parse_cli.sh
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"
handle_help_and_version

# Restore positional parameters from ARGS array
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies docker

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard preflight-validator-check.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease Preflight Validator Safety Check"

# --------------------------------------------------------------------------------
# 🔍 Step 1: Check for Manually-Started Validator Container
# --------------------------------------------------------------------------------

log_ts "🔍 Checking for manually-started validator container: $CONTAINER_NAME"

DOCKER_PS_OUTPUT=$(docker ps --format '{{.Names}}' 2>&1)
DOCKER_PS_EXIT=$?

log_verbose_ts "📦 docker ps exit code: $DOCKER_PS_EXIT"
log_verbose_ts "🔍 docker ps output:"
if [[ -z "$DOCKER_PS_OUTPUT" ]]; then
    log_verbose "(No running containers found)"
else
    log_verbose "$DOCKER_PS_OUTPUT"
fi

# CHandle docker ps failure
if [[ $DOCKER_PS_EXIT -ne 0 ]]; then
    log_ts "❌ docker ps failed with exit code: $DOCKER_PS_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is running:
      docker info
  2. Retry this script after resolving Docker daemon issues:
      ./scripts/preflight-validator-check.sh
EOF
    exit 39
fi

# Check for container presence
if echo "$DOCKER_PS_OUTPUT" | grep -q "^$CONTAINER_NAME$"; then
    log_ts "⚠️ Found manually-started container: $CONTAINER_NAME"
else
    log_ts "✅ No manually-started container found. Preflight check passed."
    exit 0
fi

# --------------------------------------------------------------------------------
# 📝 Pre-Removal Diagnostic Evidence
# --------------------------------------------------------------------------------

log
log_ts "📋 docker ps -a (all containers) BEFORE removal attempt:"
docker ps -a

# --------------------------------------------------------------------------------
# 🔧 Forced Container Removal
# --------------------------------------------------------------------------------

log
log_ts "🔧 Attempting forced removal of container: $CONTAINER_NAME"

REMOVE_OUTPUT=$(docker rm -f "$CONTAINER_NAME" 2>&1)
REMOVE_EXIT=$?

log_verbose_ts "📦 docker rm -f exit code: $REMOVE_EXIT"
log_verbose_ts "🔍 docker rm -f output:"
log_verbose "$REMOVE_OUTPUT"

if [[ $REMOVE_EXIT -ne 0 ]]; then
    log_ts "❌ Failed to remove container '$CONTAINER_NAME'."
    log_block <<EOF
💡 NEXT STEPS:
  1. Run command manually to diagnose:
      docker rm -f $CONTAINER_NAME
  2. If the container remains stuck, restart the Dockerr daemon:
      sudo systemctl restart docker
  3. retry this script after resolving Docker issues.
EOF
    exit 40
else
    log_ts "✅ Container '$CONTAINER_NAME' removed successfully."
fi

# --------------------------------------------------------------------------------
# 📝 Post-Removal Diagnostic Evidence
# --------------------------------------------------------------------------------

log
log_ts "📋 docker ps -a (all containers) AFTER removal:"
docker ps -a

# --------------------------------------------------------------------------------
# 🔍 Final Confirmation Check
# --------------------------------------------------------------------------------

DOCKER_PS_FINAL_OUTPUT=$(docker ps --format '{{.Names}}' 2>&1)
DOCKER_PS_FINAL_EXIT=$?

log_verbose_ts "📦 docker ps exit code (final check): $DOCKER_PS_FINAL_EXIT"
log_verbose_ts "🔍 docker ps output (final check):"
if [[ -z "$DOCKER_PS_FINAL_OUTPUT" ]]; then
    log_verbose "(No output)"
else
    log_verbose "$DOCKER_PS_FINAL_OUTPUT"
fi

if [[ $DOCKER_PS_FINAL_EXIT -ne 0 ]]; then
    log_ts "❌ docker ps command failed during final check with exit code: $DOCKER_PS_FINAL_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is running:
      'docker info'
  2. Retry this script:
      ./scripts/preflight-validator-check.sh
EOF
    exit 39
fi

if echo "$DOCKER_PS_FINAL_OUTPUT" | grep -q "^$CONTAINER_NAME$"; then
    log_ts "❌ Container '$CONTAINER_NAME' still present after removal attempt."
    log_block <<EOF
💡 NEXT STEPS:
  1. Retry manual removal:
      docker rm -f $CONTAINER_NAME
  2. Restart Docker daemon if removal continues to fail.
EOF
    exit 41
else
    log_ts "✅ Final check passed. No validator container present."
fi

# --------------------------------------------------------------------------------
# 📝 Completion
# --------------------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] completed successfully. Preflight validator safety check passed."
log_ts "⏱️ Duration: ${SECONDS}s"
exit 0
