#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 diagnose-validator.sh - Beargrease Validator Disk Cache Diagnostic Tool
# ----------------------------------------------------------------------
#
# Checks for lingering Docker volumes and disk usage associated with the
# Solana validator container. Provides rigorous evidentiary proof for both
# positive and negative results, and actionable next steps where automation
# cannot resolve issues.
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
#   beargrease/scripts/diagnose-validator.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic output.
#               Without this flag, only essential status messages are shown.
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script is primarily invoked by Beargrease orchestration scripts
#   (such as run-tests.sh). It can also be run directly for manual
#   diagnostics if needed.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ scripts/
#               └─ diagnose-validator.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#
#   0   - Success (all diagnostic steps passed)
#   31  - Missing dependency (docker, grep, du)
#   55  - docker volume ls failure
#   56  - grep failure (volume filtering)
#   57  - docker volume inspect failure
#   58  - docker volume rm failure
#   59  - grep failure (post-removal verification)
#   60  - Volume still detected after removal attempt
#   61  - Residual disk cache removal failure
#   62  - User aborted residual disk cache removal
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
# 📝 CLI Flags Parsing via Shared parse_cli.sh
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"

# Restore positional parameters from ARGS array (if needed later)
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies docker grep du

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard diagnose-validator.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease Validator Disk Cache Diagnostic Tool"

# ----------------------------------------------------------------------
# 🔍 Step 1: Locate Validator Volume
# ----------------------------------------------------------------------

VOLUME_LIST_OUTPUT=$(docker volume ls --format '{{.Name}}' 2>&1)
VOLUME_LIST_EXIT=$?

log_verbose_ts "📦 docker volume ls exit code: $VOLUME_LIST_EXIT"
log_verbose_ts "🔍 docker volume ls output:"
log_verbose "$VOLUME_LIST_OUTPUT"

if [[ $VOLUME_LIST_EXIT -ne 0 ]]; then
    log_ts "❌ docker volume ls failed with exit code: $VOLUME_LIST_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is running:
      docker info
  2. Retry this script after resolving Docker daemon issues:
      ./scripts/diagnose-validator.sh
EOF
    exit 55
fi

# Filter for validator volumes
log
log_ts "🔍 Filtering for validator volumes matching '$CONTAINER_NAME':"
VOLUME_NAME=$(echo "$VOLUME_LIST_OUTPUT" | grep "$CONTAINER_NAME" || true)
FILTER_EXIT=$?

log_verbose_ts "📦 grep exit code: $FILTER_EXIT"
log_verbose_ts "🔍 grep output:"
log_verbose "$VOLUME_NAME"

if [[ $FILTER_EXIT -gt 1 ]]; then
    log_ts "❌ grep command failed with exit code: $FILTER_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify grep is functional:
      echo test | grep test
  2. Retry this diagnostic script:
      ./scripts/diagnose-validator.sh
EOF
    exit 56
fi

if [[ -z "$VOLUME_NAME" ]]; then
    log_ts "✅ No validator volume found. Cleanup not required."
    exit 0
else
    log_ts "📦 Found validator volume: $VOLUME_NAME"
fi

# ----------------------------------------------------------------------
# 🔍 Step 2: Inspect Volume Mount Path
# ----------------------------------------------------------------------

MOUNT_PATH_OUTPUT=$(docker volume inspect "$VOLUME_NAME" --format '{{.Mountpoint}}' 2>&1)
MOUNT_PATH_EXIT=$?

log_verbose_ts "📦 docker volume inspect exit code: $MOUNT_PATH_EXIT"
log_verbose_ts "🔍 docker volume inspect output:"
log_verbose "$MOUNT_PATH_OUTPUT"

if [[ $MOUNT_PATH_EXIT -ne 0 ]]; then
    log_ts "❌ docker volume inspect failed for volume $VOLUME_NAME"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify volume existence:
      docker volume ls
  2. Retry inspect command manually:
      docker volume inspect $VOLUME_NAME
EOF
    exit 57
fi

MOUNT_PATH="$MOUNT_PATH_OUTPUT"
log_ts "📍 Volume mount path: $MOUNT_PATH"

# ----------------------------------------------------------------------
# 📊 Step 3: Measure Disk Usage Before Removal
# ----------------------------------------------------------------------

DISK_BEFORE=$(du -sh "$MOUNT_PATH" 2>/dev/null | cut -f1 || echo "0")
log_ts "📊 Disk usage before removal: $DISK_BEFORE"

# ----------------------------------------------------------------------
# 🧹 Step 4: Attempt Volume Removal
# ----------------------------------------------------------------------

log_ts "🧹 Attempting to remove validator volume..."
REMOVE_OUTPUT=$(docker volume rm "$VOLUME_NAME" 2>&1)
REMOVE_EXIT=$?

log_verbose_ts "📦 docker volume rm exit code: $REMOVE_EXIT"
log_verbose_ts "🔍 docker volume rm output:"
log_verbose "$REMOVE_OUTPUT"

if [[ $REMOVE_EXIT -ne 0 ]]; then
    log_ts "❌ docker volume rm failed with exit code: $REMOVE_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Check for containers (running or stopped) using the volume:
      docker ps -a --filter volume=$VOLUME_NAME --format '{{.ID}}: {{.Names}}'
  2. Stop or remove any container using the volume:
      docker stop <container_id>
  3. To remove the container after stopping it:
      docker rm <container_id>
 4. Retry removal manually:
      docker volume rm $VOLUME_NAME
  5. If still blocked, restart the Docker daemon:
      sudo systemctl restart docker
EOF
    exit 58
else
    log_ts "✅ Validator volume removed successfully."
fi

# ----------------------------------------------------------------------
# 🔍 Step 5: Verify Removal
# ----------------------------------------------------------------------

log
log_ts "🔍 Verifying volume removal..."
VOLUME_EXISTS=$(docker volume ls --format '{{.Name}}' | grep "$VOLUME_NAME" || true)
FILTER_EXIT=$?

log_verbose_ts "📦 grep exit code (post-removal verification): $FILTER_EXIT"
log_verbose_ts "🔍 grep output (post-removal verification):"
log_verbose "$VOLUME_EXISTS"

if [[ $FILTER_EXIT -gt 1 ]]; then
    log_ts "❌ grep command failed during post-removal verification with exit code: $FILTER_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify grep is functional:
      echo test | grep test
  2. Retry this script:
      ./scripts/diagnose-validator.sh
EOF
    exit 59
fi

if [[ -n "$VOLUME_EXISTS" ]]; then
    log_ts "❌ Volume still present after removal attempt: $VOLUME_EXISTS"
    log_block <<EOF
💡 NEXT STEPS:
  1. Retry removal manually:
      docker volume rm $VOLUME_NAME
  2. Check for running containers using the volume:
      docker ps -a --filter volume=$VOLUME_NAME
  3. Stop/remove dependent containers and reattempt removal.
      docker stop <container_id>
      docker rm <container_id>
  4. Restart Docker daemon if removal continues to fail.
EOF
    exit 60
else
    log_ts "✅ Volume no longer listed. Removal verified."
fi

# ----------------------------------------------------------------------
# 📊 Step 6: Check Lingering Disk Usage
# ----------------------------------------------------------------------

if [[ -d "$MOUNT_PATH" ]]; then
    DISK_AFTER=$(du -sh "$MOUNT_PATH" 2>/dev/null | cut -f1 || echo "0")
    log_ts "📊 Disk usage after removal: $DISK_AFTER"

    if [[ "$DISK_AFTER" != "0" ]]; then
        log_ts "⚠️ Residual disk usage detected at $MOUNT_PATH: $DISK_AFTER"
        printf '🧹 Do you want to clear this residual cache? (Y/n) [default: Y]: ' >&2
        IFS= read -r confirm
        confirm=${confirm:-Y}
        if [[ "$confirm" =~ ^[Yy]$ ]]; then
            sudo rm -rf "$MOUNT_PATH"
            RM_EXIT=$?
            if [[ $RM_EXIT -ne 0 ]]; then
                log_ts "❌ Failed to remove residual cache. sudo rm -rf exited with $RM_EXIT"
                exit 61
            fi
            log_ts "✅ Residual cache cleared."
        else
            log_ts "⚠️ Cache was not cleared. You may experience test issues."
            log_block <<EOF
💡 NEXT STEPS:
  1. Remove residual files manually:
      sudo rm -rf \"$MOUNT_PATH\"
  2. Confirm disk space has been reclaimed:
      du -sh \"$MOUNT_PATH\"
EOF
            exit 62
        fi
    else
        log_ts "✅ Disk usage successfully reclaimed."
    fi
else
    log_ts "✅ Mount path no longer exists. Disk reclaimed."
fi

# ----------------------------------------------------------------------
# 📝 Step 7: Optional Verbose Diagnostics
# ----------------------------------------------------------------------

if [[ "$VERBOSE" == true ]]; then
    log
    log_ts "📁 VERBOSE MODE: Post-cleanup validator diagnostics"

    log_ts "🔍 docker volume ls (showing all current volumes):"
    log_verbose "$(docker volume ls)"
    log

    log_ts "🔍 docker volume ls | grep 'validator' (searching for validator volumes):"
    if  MATCHES=$(docker volume ls | grep 'validator'); then
        log_verbose "$MATCHES"
    else
        log_verbose "(No validator volumes matched)"
    fi
    log

    log_ts "🔍 Attempting docker volume inspect on: $VOLUME_NAME"
    if INSPECT_OUT=$(docker volume inspect "$VOLUME_NAME" 2>/dev/null); then
        log_verbose "$INSPECT_OUT"
    else
        log_verbose "(Volume $VOLUME_NAME no longer exists)"
    fi
    log

    log_ts "🔍 Listing former mount path (ls -ld): $MOUNT_PATH"
    if LS_OUT=$(ls -ld "$MOUNT_PATH" 2>/dev/null); then
        log_verbose "$LS_OUT"
    else
        log_verbose "(Mount path does not exist)"
    fi
    log

    log_ts "🔍 Disk usage at former mount path (du -sh):"
    if DU_OUT=$(du -sh "$MOUNT_PATH" 2>/dev/null); then
        log_verbose "$DU_OUT"
    else
        log_verbose "(Path not found or usage = 0)"
    fi
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] completed successfully. All diagnostic steps passed."
