#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 wait-for-validator.sh - Beargrease Validator Health Wait Script
# ----------------------------------------------------------------------
#
# ✅ **Purpose:**
#    - Waits for the Solana validator RPC to become available.
#    - Confirms that `getHealth` returns "ok" before tests begin.
#
# ✅ **Usage Context**
#    - Prevents race conditions where tests run before the validator is ready.
#    - Compatible with both local and CI environments. Automatically adjusts timing.
#
# Provides rigorous evidentiary proof for both success and failure cases.
# Offers actionable next steps where automation cannot resolve the issue.
#
# ❗ LOCAL-AND-CI COMPATIBLE. Safe for pipelines and local runs.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/wait-for-validator.sh [--verbose] [--help]
#
# Options:
#   --verbose           Enables detailed diagnostic output.
#   --help              Displays this help message and exits.
#   --rpc-attempts <N>  Max attempts for RPC readiness probe (default: 60)
#   --rpc-sleep <sec>   Sleep between RPC attempts (default: 1)
#
# ----------------------------------------------------------------------
#
# Context:
#   Solana validators may take time to become fully healthy after startup.
#   This script ensures Beargrease test runs do not begin prematurely.
#
#   The script performs:
#     - Phase A: RPC reachability probe
#     - Phase B: `getHealth` readiness loop
#
#   Example project structure:
#
#   project-home/
#     └─ beargrease/
#           └─ scripts/
#                 └─ wait-for-validator.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#   0   - Success (validator healthy)
#   42  - RPC endpoint never reachable (Phase A failure)
#   43  - Validator unhealthy after retries (Phase B failure)
#   44  - General curl failure during health check
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
PROJECT_ROOT="${PROJECT_ROOT:-$(pwd)}"
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"
RPC_URL="http://localhost:8899"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "📁 PROJECT_ROOT: $PROJECT_ROOT"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"
log_verbose_ts "🌐 RPC_URL: $RPC_URL"

#-----------------------------------------------------------------------
# 📛 EXIT CODE CONSTANTS
# ----------------------------------------------------------------------

EXIT_SUCCESS=0                              # Success (validator healthy)
EXIT_RPC_UNREACHABLE=42                     # Phase A failure
EXIT_VALIDATOR_UNHEALTHY_AFTER_RETRIES=43   # Phase B failure
EXIT_CURL_FAILURE=44                        # curl command failure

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
# 🎛️ RPC readiness tuning (flags > env > defaults)
#  Flags (from parse_cli.sh): --rpc-attempts, --rpc-sleep
#  Env fallbacks: BEARGREASE_RPC_ATTEMPTS, BEARGREASE_RPC_SLEEP
#  Defaults: attempts=60, sleep=1s
# ----------------------------------------------------------------------
DEFAULT_RPC_ATTEMPTS=60
DEFAULT_RPC_SLEEP=1

ATTEMPTS="${RPC_ATTEMPTS:-${BEARGREASE_RPC_ATTEMPTS:-$DEFAULT_RPC_ATTEMPTS}}"
SLEEP_SECS="${RPC_SLEEP:-${BEARGREASE_RPC_SLEEP:-$DEFAULT_RPC_SLEEP}}"

if ! [[ "$ATTEMPTS" =~ ^[1-9][0-9]*$ ]]; then
  log_ts "❌ Invalid --rpc-attempts/BEARGREASE_RPC_ATTEMPTS value: '$ATTEMPTS' (must be an integer ≥ 1)"
  exit $EXIT_RPC_UNREACHABLE
fi
if ! [[ "$SLEEP_SECS" =~ ^[0-9]+$ ]]; then
  log_ts "❌ Invalid --rpc-sleep/BEARGREASE_RPC_SLEEP value: '$SLEEP_SECS' (must be integer ≥ 0)"
  exit $EXIT_RPC_UNREACHABLE
fi

# Allow callers to fetch the resolved tuning and exit (used by run-tests.sh pre-log)
if [[ "${BEARGREASE_PRINT_TUNING_LINE:-}" == "1" ]]; then
  echo "🎯 RPC probe tuning: attempts=$ATTEMPTS, sleep=${SLEEP_SECS}s"
  exit 0
fi

log_verbose_ts "🎯 RPC probe tuning: attempts=$ATTEMPTS, sleep=${SLEEP_SECS}s"

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🔍 Running Beargrease Validator Health Check Wait Script"
log "🔗 Target RPC URL: $RPC_URL"

# ----------------------------------------------------------------------
# ⏳ Step 1: Initial Wait Before Health Checks
# ----------------------------------------------------------------------

sleep 2

# ----------------------------------------------------------------------
# 🔍 Phase A: RPC Reachability Probe Loop
# ----------------------------------------------------------------------
# 🔧 Configuration: RPC Probe vs Main Health Check
# ----------------------------------------------------------------------
# RPC_PROBE_MAX_RETRIES:
#   Number of quick attempts to detect basic RPC reachability before
#   entering the full health check loop.
#
# MAX_RETRIES and SLEEP_INTERVAL:
#   Used in the main validator health check loop to wait for validator readiness.
#
# ----------------------------------------------------------------------

RPC_PROBE_MAX_RETRIES=5
RPC_PROBE_SLEEP_INTERVAL=0.5

log
log_ts "🔍 Phase A: Probing RPC endpoint via getHealth..."

PHASE_A_OK=false
for ((i=1; i<=RPC_PROBE_MAX_RETRIES; i++)); do
  if curl --silent --show-error \
      --header "Content-Type: application/json" \
      --data '{"jsonrpc":"2.0","id":1,"method":"getHealth"}' \
      "$RPC_URL" | grep -q '"result":"ok"'; then
    log_ts "✅ RPC getHealth responded 'ok' (attempt $i/RPC_PROBE_MAX_RETRIES)"
    PHASE_A_OK=true
    break
  fi
  log_verbose_ts "⚠️ getHealth not ready (attempt $i/$RPC_PROBE_MAX_RETRIES). Sleeping $RPC_PROBE_SLEEP_INTERVAL s..."
    sleep "$RPC_PROBE_SLEEP_INTERVAL"
done

if [[ "$PHASE_A_OK" != "true" ]]; then
  log_ts "ℹ️ RPC did not return 'ok' in Phase A - proceeding to full wait loop."
fi

# ----------------------------------------------------------------------
# 🔍 Phase B: Main Validator Health Check Loop
# ----------------------------------------------------------------------

for ((i=1; i<=ATTEMPTS;i++)); do
  log
  log_ts "🔍 Phase B: Attempt $i/$ATTEMPTS - Checking validator health..."

  RESPONSE=$(curl --silent --show-error \
    --header "Content-Type: application/json" \
    --data '{"jsonrpc":"2.0", "id":1, "method":"getHealth"}' \
    "$RPC_URL")
  CURL_EXIT=$?

  log_verbose_ts "📦 curl exit code: $CURL_EXIT"
  log_verbose_ts "🔍 Raw getHealth response:"
  log_verbose "$RESPONSE"

  # ❌ Curl Failure (Network or RPC problem)
  if [[ $CURL_EXIT -ne 0 ]]; then
    log_ts "❌ curl failed on attempt $i/$ATTEMPTS (exit $CURL_EXIT)."
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify the validator RPC endpoint is reachable at $RPC_URL
  2. Inspect container logs for RPC startup errors:
      docker logs $CONTAINER_NAME
  3. Retry this script after resolving network or container issues:
      ./scripts/wait-for-validator.sh
EOF
    exit $EXIT_CURL_FAILURE
  fi

  # ✅ Validator Healthy
  if echo "$RESPONSE" | grep -q '"result":"ok"'; then
    log_ts "✅ Validator is healthy (attempt $i/$ATTEMPTS)"
    exit $EXIT_SUCCESS
  fi

  # ⚠️ Validator RPC Responding but Not Yet Healthy
  log_verbose_ts "⏳ Not yet healthy. Sleeping ${SLEEP_SECS}s..."
  sleep "$SLEEP_SECS"
done

# ----------------------------------------------------------------------
# ❌  Failure: Validator Did Not Become Healthy
# ----------------------------------------------------------------------

log
log_ts "❌ Validator did not become healthy after $ATTEMPTS attempts."
log_block <<EOF
💡 NEXT STEPS:
  1. Confirm that the validator container is still running:
      docker ps | grep $CONTAINER_NAME
  2. View validator logs for startup, indexing, or consensus issues:
      docker logs $CONTAINER_NAME
  3. Restart the validator container if needed:
      docker restart $CONTAINER_NAME
  4. Retry this script to check validator health again:
      ./scripts/wait-for-validator.sh
EOF
exit $EXIT_VALIDATOR_UNHEALTHY_AFTER_RETRIES
