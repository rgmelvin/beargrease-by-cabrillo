#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck source-path=SCRIPTDIR/../scripts/shared
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 start-validator.sh - Beargrease Validator Startup Script
# ----------------------------------------------------------------------
#
# Shuts down any existing validator container and starts a clean, fresh instance.
# In  standalone use, it can optionally wait for RPC health. When invoked from
# run-tests.sh, the orchestrator usually passes --no-wait and performs the
# authoritative readiness wait itself.
#
# ❗ LOCAL-ONLY script. Exits immediately in CI environments (when ci_guard enforces it).
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
# Last Modified: 2025-08-20
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/docker/start-validator.sh [--options]
#
# Local options (owned by this script):
#   --no-wait               Do not run the validator health wait step.
#   --wait                  Explicitly run the wait step (default for standalone).
#   --rpc-attempts <N>      Forwarded to wait-for-validator.sh when waiting.
#   --rpc-sleep <seconds>   Forwarded to wait-for-validator.sh when waiting.
#
# Standard options (shared suite, handled by parse_cli.sh):
#   --verbose               Enable detailed diagnostics.
#   --help                  Show help and exit.
#   --version               Show version and exit.
#
# Environment:
#    START_VALIDATOR_WAIT=1|0|true|false|yes|no    (defaults to "wait" if unset)
# ----------------------------------------------------------------------
#
# Context:
#   This script is called by Beargrease orchestration scripts (such as
#   run-tests.sh) to launch a clean Solana validator instance before tests.
#   It can also be run directly for manual validator startup.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ docker/
#               └─ start-validator.sh
#
# ----------------------------------------------------------------------
#
# Exit Codes:
#  0    - Success
# 31    - Missing dependency (docker)[from shared/check_dependencies.sh]
# 52    - docker compose down failed
# 53    - docker compose up failed
# 21    - wait-for-validator.sh reported validator not healthy
#
# ------------------------------------------------------------------------

# ----------------------------------------------------------------------
# 📝 Early minimal logging (before shared modules)
# ----------------------------------------------------------------------
# Early path setup (self-relative; do NOT rely on BEARGREASE_ROOT yet)
SCRIPT_PATH="${BASH_SOURCE[0]}"
SCRIPT_DIR="$(cd -- "$(dirname -- "$SCRIPT_PATH")" &>/dev/null && pwd)"
PROJECT_ROOT="$(cd -- "$SCRIPT_DIR/.." &>/dev/null && pwd)"             # beargrease/
SHARED_DIR="$PROJECT_ROOT/scripts/shared"                               # beargrease/scripts/shared
DOCKER_DIR="$PROJECT_ROOT/docker"

# Minimal logging fallbacks (before shared/logging.sh is available)
if ! declare -F log_verbose_ts >/dev/null 2>&1; then
    if [[ -f "$SHARED_DIR/fallback_log_verbose_ts.sh" ]]; then
        # shellcheck source=../scripts/shared/fallback_log_verbose_ts.sh
        . "$SHARED_DIR/fallback_log_verbose_ts.sh"
    else
        log_verbose_ts() { printf '[%s] %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" "$*"; }
        log_verbose_ts "fallback: inline fallback logging active (file missing)"
    fi
fi

if ! declare -F log_ts >/dev/null 2>&1; then
    log_ts() { printf '[%s] %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" "$*"; }
fi
if ! declare -F log >/dev/null 2>&1; then
    log() { printf '%s\n' "$*"; }
fi

log_verbose_ts "bootstrap: start-validator.sh early logging online"

# ------------------------------------------------------------------------
# 📛 EXIT CODE CONSTANTS (Centralized)
# ------------------------------------------------------------------------
EXIT_CODES_PATH="$SHARED_DIR/exit_codes.sh"
if [[ -f "$EXIT_CODES_PATH" ]]; then
    # shellcheck source=../scripts/shared/exit_codes.sh
    . "$EXIT_CODES_PATH"
else
    log_ts "❌ Missing exit code definitions at: $EXIT_CODES_PATH"
    # 31 == EXIT_SHARED_MODULE_MISSING
    exit 31
fi

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"
COMPOSE_FILE="$DOCKER_DIR/docker-compose.yml"
WAIT_SCRIPT="$PROJECT_ROOT/scripts/wait-for-validator.sh"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "📁 PROJECT_ROOT: $PROJECT_ROOT"
log_verbose_ts "📄 COMPOSE_FILE: $COMPOSE_FILE"
log_verbose_ts "📄 WAIT_SCRIPT: $WAIT_SCRIPT"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"

# ----------------------------------------------------------------------
# 📝 Beargrease Shared Module Sourcing
# ----------------------------------------------------------------------
# shellcheck source=../scripts/shared/logging.sh
# shellcheck source=../scripts/shared/parse_cli.sh
# shellcheck source=../scripts/shared/check_dependencies.sh
# shellcheck source=../scripts/shared/ci_guard.sh

for SH in \
    "$SHARED_DIR/logging.sh" \
    "$SHARED_DIR/parse_cli.sh" \
    "$SHARED_DIR/check_dependencies.sh" \
    "$SHARED_DIR/ci_guard.sh"
do
    if [[ ! -f "$SH" ]]; then
        log_ts "❌ Missing shared module: $SH"
        exit "${EXIT_SHARED_MODULE_MISSING:-31}"
    fi
    # shellcheck disable=SC1090
    . "$SH"
done

# ----------------------------------------------------------------------
# 📝 Phase 1: Pre-parse script-local options (so shared parser never sees them)
# ----------------------------------------------------------------------
# Default wait behavior (standalone -friendly)
WAIT_MODE=true
case "${START_VALIDATOR_WAIT:-}" in
    0|false|False|FALSE|no|NO)  WAIT_MODE=false ;;
    1|true|True|TRUE|yes|YES)   WAIT_MODE=true  ;;
esac

LOCAL_ARGS=("$@")
WAIT_ARGS=()        # forwarded to wait-for-validator.sh if wait
REMAINING_ARGS=()   # handed to parse_standard_cli_flags

i=0
while (( i < ${#LOCAL_ARGS[@]} )); do
    arg="${LOCAL_ARGS[i]}"
    case "$arg" in
        --no-wait)  WAIT_MODE=false ;;
        --wait)     WAIT_MODE=true  ;;
        --rpc-attempts|--rpc-sleep)
            if (( i+1 < ${#LOCAL_ARGS[@]} )) && [[ "${LOCAL_ARGS[i+1]}" != --* ]]; then
                WAIT_ARGS+=("$arg" "${LOCAL_ARGS[i+1]}"); (( i+=1 ))
            else
                # still forward the bare switch; the wait script will validate
                WAIT_ARGS+=("$arg")
            fi
            ;;
        --rpc-attempts=*|--rpc-sleep=*)
            WAIT_ARGS+=("$arg")
            ;;
        --help)
            # Provide local help that documents both shared and local flags.
            cat <<'EOF'
Usage: beargrease/docker/start-validator.sh [options]

Local options (owned by this script):
    --no-wait               Do not run the validator health wait step.
    --wait                  Explicitly run the wait step (default for standalone).
    --rpc-attempts <N>      Forward to wait-for-validator.sh when waiting.
    --rpc-sleep <seconds>   Forward to wait-for-validator.sh when waiting.

Standard options (shared suite):
    --verbose               Enable detailed diagnostics.
    --help                  Show this help and exit.
    --version               Show version and exit.

Environment:
    START_VALIDATOR_WAIT=1|0|true|false|yes|no (defaults to "wait" if unset)

Notes:
    • run-tests.sh will typically invoke this script with --no-wait and then
      perform the authoritative wait itself.
    • Standalone use (manual runs) can rely on the default "wait" behavior.
EOF
            exit 0
            ;;
        *)
            # Defer unknowns + shared flags to the shared parser
            REMAINING_ARGS+=("$arg")
            ;;
    esac
    (( i+=1 ))
done

# ----------------------------------------------------------------------
# 📝 Phase 2: Shared flags parsing (help/version/verbose etc.)
# ----------------------------------------------------------------------
parse_standard_cli_flags "${REMAINING_ARGS[@]}"
# set -u safe: ARGS may be empty
set -- "${ARGS[@]-}"

# ----------------------------------------------------------------------
# 📝 CI Guard (local-only script)
# ----------------------------------------------------------------------
if [[ -z "${BG_ORCHESTRATED:-}" ]]; then
    ci_guard start-validator.sh
else
    log_verbose_ts "🛡️ BG_ORCHESTRATED=1 → bypassing CI guard for start-validator.sh"
fi
# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure 'docker' is  available
# ----------------------------------------------------------------------

check_dependencies docker

# ----------------------------------------------------------------------
# 📝 Initialization Header
# ----------------------------------------------------------------------

log_ts "🐻 [start-validator.sh] Starting Beargrease Validator Startup Script"

# ----------------------------------------------------------------------
# 📝 Docker Version Logging (Verbose Only)
# ----------------------------------------------------------------------

if DOCKER_VERSION=$(docker --version 2>/dev/null | awk '{print $3}' | tr -d ','); then
    log_verbose_ts "🐳 Docker version: $DOCKER_VERSION"
fi
if DOCKER_COMPOSE_VERSION=$(docker compose version --short 2>/dev/null); then
    log_verbose_ts "🐳 Docker Compose version: $DOCKER_COMPOSE_VERSION"
fi

# ----------------------------------------------------------------------
# 🛑 Step 1: Shut Down Existing Validator
# ----------------------------------------------------------------------

log ""
log_ts "🛑 Checking for existing validator container to shut down..."

if docker ps -a --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
    DOWN_OUTPUT=$(docker compose -f "$COMPOSE_FILE" down --remove-orphans 2>&1) || true
    DOWN_EXIT=$?

    log_verbose_ts "📦 docker compose down exit code: $DOWN_EXIT"
    log_verbose_ts "🔍 docker compose down output:"
    while IFS= read -r line; do log_verbose_ts "$line"; done <<<"$DOWN_OUTPUT"

    if [[ $DOWN_EXIT -ne 0 ]]; then
        log_ts "❌ docker compose down failed with exit code: $DOWN_EXIT"
        log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is running:
      'docker info'
  2. Check docker-compose file validity:
      'docker compose -f $COMPOSE_FILE config'
  3. Retry this script after resolving issues:
      docker/start-validator.sh
EOF
        exit "$EXIT_DOCKER_DOWN_FAILURE"
    fi
    log_ts "✅ Existing validator container stopped and removed via docker compose."
else
    log_ts "ℹ️ No existing validator container found. Skipping shutdown step."
fi

# ----------------------------------------------------------------------
# 🚀 Step 2: Start New Validator Container
# ----------------------------------------------------------------------

log ""
log_ts "🚀 Starting new validator using docker compose..."

UP_OUTPUT=$(docker compose -f "$COMPOSE_FILE" up -d 2>&1) || true
UP_EXIT=$?

log_verbose_ts "📦 docker compose up exit code: $UP_EXIT"
log_verbose_ts "🔍 docker compose up output:"
while IFS= read -r line; do log_verbose_ts "$line"; done <<<"$UP_OUTPUT"

if [[ $UP_EXIT -ne 0 ]]; then
    log_ts "❌ docker compose up failed with exit code: $UP_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify Docker is running:
      'docker info'
  2. Validate the compose file:
      'docker compose -f $COMPOSE_FILE config'
  3. Inspect container logs:
      docker logs "$CONTAINER_NAME"
  4. Retry:
      docker/start-validator.sh
EOF
    exit "$EXIT_DOCKER_UP_FAILURE"
fi

log_ts "✅ New validator container started successfully."
log_verbose_ts "📋 Current docker compose status:"
 docker compose -f "$COMPOSE_FILE" ps || true

# ----------------------------------------------------------------------
# ⏳ Step 3: (Optional) Wait for Validator Health (standalone friendly)
# ----------------------------------------------------------------------
if [[ "$WAIT_MODE" == "true" ]]; then
    log ""
    log_ts "⏳ Waiting for validator to pass healthcheck..."

    # show resolved RPC tuning
    if TUNE_LINE="$(BEARGREASE_PRINT_TUNING_LINE=1 "$WAIT_SCRIPT" 2>/dev/null)"; then
        [[ -n "$TUNE_LINE" ]] && log_verbose_ts "$TUNE_LINE"
    fi

    "$WAIT_SCRIPT" "${WAIT_ARGS[@]}"
    WAIT_EXIT=$?

    if [[ $WAIT_EXIT -ne 0 ]]; then
        log_ts "❌ Validator health check script failed with exit code: $WAIT_EXIT"
        log_block <<EOF
💡 NEXT STEPS:
  1. Review the health check script output above for failure details.
  2. Manually inspect validator container logs:
      docker logs "$CONTAINER_NAME"
  3. Retry this script after resolving validator startup issues:
      docker/start-validator.sh
EOF
        exit "$EXIT_VALIDATOR_HEALTHCHECK_FAILED"
    fi
else
    log ""
    log_ts "⏭️ Skipping validator wait (requested via --no-wait)."
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log ""
log_ts "✅ [$(basename "$0")] completed successfully."
exit "$EXIT_SUCCESS"
