#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck source-path=SCRIPTDIR/../scripts/shared
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 shutdown-validator.sh - Beargrease Validator Shutdown Script
# ----------------------------------------------------------------------
# Gracefully shuts down the Solana validator container and cleans up ledger
# and lingering volumes. Provides rigorous evidentiary proof in both
# success and failure cases, with actionable next steps.
#
# ❗ LOCAL-ONLY script. Exits immediately in CI environments.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/docker/shutdown-validator.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic output.
#               Without this flag, only essential status messages are shown.
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script is called by Beargrease orchestration scripts (such as
#   run-tests.sh) to gracefully stop the validator and clean up disk space.
#   It can also be run directly for manual teardown.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ docker/
#               └─ shutdown-validator.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success
# 31    - Missing dependency (docker)
# 35    - Docker compose down failure
# 36    - Ledger directory cleanup failure
# 37    - Docker volume listing failure
# 38    - Docker volume removal failure
#
# ----------------------------------------------------------------------


# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/../scripts/shared"
# shellcheck source=../scripts/shared/fallback_log_verbose_ts.sh
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"
COMPOSE_FILE="$SCRIPT_DIR/docker-compose.yml"
LEDGER_DIR="$SCRIPT_DIR/ledger"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "📄 COMPOSE_FILE: $COMPOSE_FILE"
log_verbose_ts "📁 LEDGER_DIR: $LEDGER_DIR"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"

# ----------------------------------------------------------------------
# 📛 EXIT CODE CONSTANTS (shared exit_codes.sh)
# ----------------------------------------------------------------------
if [[ -r "$SHARED_DIR/exit_codes.sh" ]]; then
    # shellcheck source=../scripts/shared/exit_codes.sh
    . "$SHARED_DIR/exit_codes.sh"
else
    echo "❌ Missing $SHARED_DIR/exit_codes.sh" >&2
    exit 31 # EXIT_SHARED_MODULE_MISSING
fi

# verify required codes are defined
missing=()
for k in EXIT_SUCCESS EXIT_DOCKER_DOWN_FAILURE EXIT_LEDGER_CLEANUP_FAILURE EXIT_VOLUME_LIST_FAILURE EXIT_VOLUME_REMOVAL_FAILURE; do
    [[ ${!k+x} ]] || missing+=("$k")
done
if ((${#missing[@]})); then
    log_ts "❌ Missing exit codes in exit_codes.sh: ${missing[*]}"
    exit 31
fi

# ----------------------------------------------------------------------
# 📝 Beargrease Shared Module Sourcing
# ----------------------------------------------------------------------
# shellcheck source=../scripts/shared/logging.sh
source "$SHARED_DIR/logging.sh"
# shellcheck source=../scripts/shared/parse_cli.sh
source "$SHARED_DIR/parse_cli.sh"
# shellcheck source=../scripts/shared/check_dependencies.sh
source "$SHARED_DIR/check_dependencies.sh"
# shellcheck source=../scripts/shared/ci_guard.sh
source "$SHARED_DIR/ci_guard.sh"

# ----------------------------------------------------------------------
# 📝 CLI Flags Parsing via shared parse_cli.sh
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"

# Restore positional parameters from ARGS array
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure 'docker' is available
# ----------------------------------------------------------------------

check_dependencies docker

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard shutdown-validator.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [shutdown-validator.sh] Starting Beargrease Validator Shutdown Script"

# ----------------------------------------------------------------------
# 📝 Docker Version Logging (Verbose Only)
# ----------------------------------------------------------------------

DOCKER_VERSION=$(docker --version | awk '{print $3}' | tr -d ',')
DOCKER_COMPOSE_VERSION=$(docker compose version --short)

log_verbose_ts "🐳 Docker version: $DOCKER_VERSION"
log_verbose_ts "🐳 Docker Compose version: $DOCKER_COMPOSE_VERSION"

# ----------------------------------------------------------------------
# 🛑 Step 1: Graceful Shutdown via Docker Compose
# ----------------------------------------------------------------------

log ""
log_ts "🛑 Attempting to shut down validator container..."

if docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    DOWN_OUTPUT=$(docker compose -f "$COMPOSE_FILE" down --remove-orphans 2>&1)
    DOWN_EXIT=$?

    log_verbose_ts "📦 docker compose down exit code: $DOWN_EXIT"
    log_verbose_ts "🔍 docker compose down output:"
    log_verbose "$DOWN_OUTPUT"

    if [[ $DOWN_EXIT -ne 0 ]]; then
        log_block <<EOF
❌ Failed to shut down validator container via docker compose.
💡 NEXT STEPS:
  1. Verify Docker is running:
      docker info
  2. Check compose file syntax:
      docker compose -f $COMPOSE_FILE config
  3. Retry this script after resolving any issues:
      docker/shutdown-validator.sh
EOF
        exit $EXIT_DOCKER_DOWN_FAILURE
    else
        log_ts "✅ Validator container stopped and removed via docker compose."
    fi
else
    log_ts "⚠️ Validator container '$CONTAINER_NAME' not running."
fi

# ----------------------------------------------------------------------
# 🧹 Step 2. Clean up the Ledger Directory if it Exists
# ----------------------------------------------------------------------

log ""
log_ts "🧹 Checking for ledger directory at $LEDGER_DIR..."

if [ -d "$LEDGER_DIR" ]; then
    log_ts "🧹 Cleaning up ledger directory..."
    if ! RM_OUTPUT=$(rm -rf "$LEDGER_DIR" 2>&1); then
        log_ts "❌ Failed to remove ledger directory."
        log_verbose_ts "🔍 rm output:"
        log_verbose "$RM_OUTPUT"
        log_block <<EOF
💡 NEXT STEPS:
  1. Check directory permissions:
      ls -ld $LEDGER_DIR
  2. Retry manual removal:
      rm -rf $LEDGER_DIR
EOF
        exit $EXIT_LEDGER_CLEANUP_FAILURE
    fi
    log_ts "✅ Ledger directory cleaned."
else
    log_ts "ℹ️ Ledger directory does not exist. No cleanup needed."
fi

# ----------------------------------------------------------------------
# 🧼 Step 3: Remove Lingering Docker Validator Volumes
# ----------------------------------------------------------------------

log ""
log_ts "🧼 Checking for lingering Docker volumes related to validator..."

VOLUME_LIST_OUTPUT=$(docker volume ls --format '{{.Name}}' 2>&1)
VOLUME_LIST_EXIT=$?

log_verbose_ts "📦 docker volume ls exit code: $VOLUME_LIST_EXIT"
log_verbose_ts "🔍 docker volume ls output:"
log_verbose "$VOLUME_LIST_OUTPUT"

if [[ $VOLUME_LIST_EXIT -ne 0 ]]; then
    log_ts "❌ Failed to list docker volumes."
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is installed:
      docker --version
  2. Confirm the Docker daemon is running:
      docker info
  3. Check user permissions for Docker commands (may require adding user to docker group).
      Refer to the Docker Install and Beginner's Guide documents.
      https://github.com/rgmelvin/beargrease-by-cabrillo
  4. Retry this script after resolving Docker issues:
      docker/shutdown-validator.sh
EOF
    exit $EXIT_VOLUME_LIST_FAILURE
fi

VALIDATOR_VOLUMES=$(echo "$VOLUME_LIST_OUTPUT" | grep "$CONTAINER_NAME" || true)

if [[ -n "$VALIDATOR_VOLUMES" ]]; then
    log_verbose_ts "⚠️ Validator-related volumes found:"
    log "$VALIDATOR_VOLUMES"

    REMOVE_OUTPUT=$(echo "$VALIDATOR_VOLUMES" | xargs -r docker volume rm -f 2>&1)
    REMOVE_EXIT=$?

    log_verbose_ts "📦 docker volume rm exit code: $REMOVE_EXIT"
    log_verbose_ts "🔍 docker volume rm output:"
    log_verbose "$REMOVE_OUTPUT"

    if [[ $REMOVE_EXIT -ne 0 ]]; then
        log_ts "❌ Failed to remove validator-related volumes."
        log_block <<EOF
💡 NEXT STEPS:
  1. List all running containers to identify any using validator volumes:
      docker ps -a --format '{{.ID}}: {{.Names}}'
  2. Check which containers use the specific validator volumes:
      docker ps -a --filter volume=<volume_name>
      Replace <volume_name> with each validator volume name from the list below.
🔍 Validator volumes attempted for removal:
$VALIDATOR_VOLUMES
  3. Stop and remove dependent containers as needed:
      docker stop <container_id>
      docker rm <container_id>
  4. Retry removal manually:
      docker volume rm <volume_name>
  5. If removal still fails, restart the Docker daemon:
      sudo systemctl restart docker
  6. If issues persist, consult Beargrease troubleshooting appendices in the Beginner's Guide and Docker Install documents.
EOF
        exit $EXIT_VOLUME_REMOVAL_FAILURE
    else
        log_ts "✅ Validator-related volumes removed successfully."
    fi
else
    log_ts "ℹ️ No validator-related volumes found."
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log ""
log_ts "✅ [$(basename "$0")] completed successfully."
exit $EXIT_SUCCESS
