#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 cleanup-validator-volumes.sh - Beargrease Docker Validator Volume Cleanup
# ----------------------------------------------------------------------
# Detects and removes stale Solana validator volumes in local mode.
# Provides rigorous evidentiary proof for all actions and exit codes,
# and actionable next steps where automation cannot resolve issues.
#
# ❗ This script is LOCAL-ONLY. It exits immediately in CI environments.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/cleanup-validator-volumes.sh [--verbose] [--help]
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
#   shutdown-validator.sh) to ensure Docker volumes are properly removed.
#   It can also be run directly for manual validator volume cleanup.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ scripts/
#               └─ cleanup-validator-volumes.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success (all cleanup verified)
# 31    - Missing dependency (docker, grep, du)
# 55    - docker volume ls failure
# 56    - grep failure (volume filtering)
# 57    - docker volume rm failure
# 58    - docker volume ls failure (post-removal)
# 59    - grep failure (post-removal)
# 60    - Volumes still detected after attempted removal
# 61    - docker volume inspect failure
# 62    - du command failure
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
# 📛 EXIT CODE CONSTANTS (Local Mirror)
# ----------------------------------------------------------------------
# Temporary symbolic constants for this script only.
# Will be replaced by shared exit_codes.sh when fully adopted.
# ----------------------------------------------------------------------

EXIT_SUCCESS=0
EXIT_DOCKER_VOLUME_LIST_FAILED=55
EXIT_VOLUME_FILTER_GREP_FAILED=56
EXIT_DOCKER_VOLUME_REMOVE_FAILED=57
EXIT_DOCKER_VOLUME_LIST_POST_FAILED=58
EXIT_VOLUME_FILTER_POST_GREP_FAILED=59
EXIT_VOLUME_REMOVAL_VERIFICATION_FAILED=60
EXIT_DOCKER_VOLUME_INSPECT_FAILED=61
EXIT_DU_COMMAND_FAILED=62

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

# Restore positional parameters from ARGS array
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies docker grep du

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard cleanup-validator-volumes.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🧹 [$(basename "$0")] Starting Beargrease Validator Volume Cleanup"

# ----------------------------------------------------------------------
# 🔍 Step 1: List All Volumes Before Removal
# ----------------------------------------------------------------------

VOLUME_LIST_OUTPUT=$(docker volume ls --format '{{.Name}}')
VOLUME_LIST_EXIT=$?

log_verbose_ts "📦 docker volume ls exit code: $VOLUME_LIST_EXIT"
log_verbose_ts "🔍 docker volume ls output:"
log_verbose "$VOLUME_LIST_OUTPUT"

if [[ $VOLUME_LIST_EXIT -ne 0 ]]; then
    log_ts "❌ docker volume ls returned non-zero exit code: $VOLUME_LIST_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is running:
      docker info
  2. Retry the cleanup script:
      ./scripts/cleanup-validator-volumes.sh
EOF
    exit $EXIT_DOCKER_VOLUME_LIST_FAILED
fi

if [[ -z "$VOLUME_LIST_OUTPUT" ]]; then
    log_ts "✅ No Docker volumes detected. Nothing to remove."
    exit $EXIT_SUCCESS
fi

# ----------------------------------------------------------------------
# 🔍 Step 2: Filter for Validator Volumes
# ----------------------------------------------------------------------

log ""
log_ts "🔍 Filtering for validator volumes matching '$CONTAINER_NAME'..."

FILTERED_OUTPUT=$(echo "$VOLUME_LIST_OUTPUT" | grep "$CONTAINER_NAME" || true)
FILTER_EXIT=$?

log_verbose_ts "📦 grep exit code: $FILTER_EXIT"
log_verbose_ts "🔍 grep output:"
log_verbose "$FILTERED_OUTPUT"

if [[ $FILTER_EXIT -gt 1 ]]; then
    log_ts "❌ grep command failed with exit code: $FILTER_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify grep is functional:
      echo test | grep test
  2. Retry the cleanup script:
      ./scripts/cleanup-validator-volumes.sh
EOF
    exit $EXIT_VOLUME_FILTER_GREP_FAILED
fi

if [[ -z "$FILTERED_OUTPUT" ]]; then
    log_ts "✅ No validator volumes found. Cleanup not required."
    exit $EXIT_SUCCESS
else
    log_ts "⚠️ Validator volumes detected and scheduled for removal:"
    log "$FILTERED_OUTPUT"
fi

# ----------------------------------------------------------------------
# 🧹 Step 3: Remove Identified Validator Volumes
# ----------------------------------------------------------------------

log ""
log_ts "🧹 Removing identified validator volumes..."

PRUNED_VOLUMES_COUNT=$(echo "$FILTERED_OUTPUT" | wc -l)
log_ts "🔢 Number of validator volumes to remove: $PRUNED_VOLUMES_COUNT"

log_verbose ""
log_verbose_ts "📋 Volumes scheduled for removal:"
log_verbose "$FILTERED_OUTPUT"

REMOVE_OUTPUT=$(echo "$FILTERED_OUTPUT" | xargs -r docker volume rm 2>&1)
REMOVE_EXIT=$?

log_verbose ""
log_verbose_ts "📦 docker volume rm exit code: $REMOVE_EXIT"
log_verbose_ts "🔍 docker volume rm output:"
log_verbose "$REMOVE_OUTPUT"

if [[ $REMOVE_EXIT -ne 0 ]]; then
    log_ts "❌ docker volume rm failed with exit code: $REMOVE_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Check if volumes are in use by running containers:
      docker ps -a --filter volume=<volume_name>
  2. Stop or remove any container using the volume.
  3. Retry removal manually:
      docker volume rm <volume_name>
  4. If still blocked, restart the Docker daemon:
      sudo systemctl restart docker
EOF
    exit $EXIT_DOCKER_VOLUME_REMOVE_FAILED
else
    log_ts "✅ docker volume rm command reported success."
fi

# ----------------------------------------------------------------------
# 🔍 Step 4: Verify Volumes Removed
# ----------------------------------------------------------------------

log ""
log_ts "🔍 Verifying Docker volumes after removal:"
VOLUME_LIST_OUTPUT_POST=$(docker volume ls --format '{{.Name}}' 2>&1)
VOLUME_LIST_EXIT_POST=$?

log_verbose_ts "📦 docker volume ls exit code (post-removal): $VOLUME_LIST_EXIT_POST"
log_verbose_ts "🔍 docker volume ls output (post-removal):"
log_verbose "$VOLUME_LIST_OUTPUT_POST"

if [[ $VOLUME_LIST_EXIT_POST -ne 0 ]]; then
    log_ts "❌ docker volume ls failed post-removal with exit code: $VOLUME_LIST_EXIT_POST"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is still running:
      docker info
  2. Retry the cleanup script:
      ./scripts/cleanup-validator-volumes.sh
EOF
    exit $EXIT_DOCKER_VOLUME_LIST_POST_FAILED
fi

FILTERED_OUTPUT_POST=$(echo "$VOLUME_LIST_OUTPUT_POST" | grep "$CONTAINER_NAME" || true)
FILTER_EXIT_POST=$?

log_verbose_ts "📦 grep exit code (post-removal): $FILTER_EXIT_POST"
log_verbose_ts "🔍 grep output (post-removal):"
log_verbose "$FILTERED_OUTPUT_POST"

if [[ $FILTER_EXIT_POST -gt 1 ]]; then
    log_ts "❌ grep command failed post-removal with exit code: $FILTER_EXIT_POST"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify grep is functional:
      echo test | grep test
  2. Retry the cleanup script:
      ./scripts/cleanup-validator-volumes.sh
EOF
    exit $EXIT_VOLUME_FILTER_POST_GREP_FAILED
fi

if [[ -z "$FILTERED_OUTPUT_POST" ]]; then
    log_ts "✅ Validator volumes no longer present. Removal verified."
else
    log_ts "⚠️ WARNING: Validator volumes still detected after removal attempt:"
    log "$FILTERED_OUTPUT_POST"
    log_block <<EOF
💡 NEXT STEPS:
  1. Manually attempt volume removal:
      docker volume rm <volume_name>
  2. Check for running containers using the volume:
      docker ps -a --filter volume=<volume_name>
  3. Stop dependent containers using the volume:
      docker ps -a --filter volume=<volume_name>
      docker stop <container_id>
  4. Remove the stopped containers to fully release the volume lock:
      docker rm <container_id>
  5. Retry the volume removal command manually:
      docker volume rm <volume_name>
  6. If removal continues to fail, restart the Docker daemon to clear system-level locks:
      sudo systemctl restart docker
  7. After restart, re-run this script to verify full cleanup:
      ./scripts/cleanup-validator-volumes.sh
EOF
    exit $EXIT_VOLUME_REMOVAL_VERIFICATION_FAILED
fi

# ----------------------------------------------------------------------
# 🧪 Step 5: Optional Disk Usage Evidence
# ----------------------------------------------------------------------

log ""
log_ts "🧪 Checking disk usage at former validator mount paths (if mount points remain)..."

for V in $FILTERED_OUTPUT; do
    log ""
    log_ts "🔍 Inspecting volume: $V"
    MOUNT_PATH_OUTPUT=$(docker volume inspect "$V" --format '{{ .Mountpoint }}' 2>&1)
    MOUNT_PATH_EXIT=$?

    log_verbose_ts "📦 docker volume inspect exit code: $MOUNT_PATH_EXIT"
    log_verbose_ts "🔍 docker volume inspect output:"
    log_verbose "$MOUNT_PATH_OUTPUT"

    if [[ $MOUNT_PATH_EXIT -ne 0 ]]; then
        log_ts "⚠️ docker volume inspect failed for volume $V (possibly removed)."

        log_block <<EOF
💡 NEXT STEPS:
  1. Verify volume existence:
      docker volume ls
  2. Retry inspect command manually:
      docker volume inspect $V
EOF
        exit $EXIT_DOCKER_VOLUME_INSPECT_FAILED
    fi

    if [[ -d "$MOUNT_PATH_OUTPUT" ]]; then
        log_ts "🔍 Directory exists. Checking disk usage..."

        DU_OUTPUT=$(du -sh "$MOUNT_PATH_OUTPUT" 2>&1)
        DU_EXIT=$?

        log_verbose_ts "📦 du exit code: $DU_EXIT"
        log_verbose_ts "🔍 du output:"
        log_verbose "$DU_OUTPUT"
        if [[ $DU_EXIT -ne 0 ]]; then
            log_ts "❌ du command failed with exit code: $DU_EXIT"

            log_block <<EOF
💡 NEXT STEPS:
  1. Verify du is installed and functional:
      du --version
  2. Retry the cleanup script:
      ./scripts/cleanup-validator-volumes.sh
EOF
            exit $EXIT_DU_COMMAND_FAILED
        fi
    else
        log_ts "✅ Mount path no longer exists. Disk space reclaimed for volume $V."
    fi
done

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log ""
log_ts "✅ [$(basename "$0")] completed successfully. All cleanup steps passed."
