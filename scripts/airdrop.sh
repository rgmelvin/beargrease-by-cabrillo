#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail
# ----------------------------------------------------------------------
# 🐻 airdrop.sh - Beargrease Wallet Airdrop Script
# ----------------------------------------------------------------------
#
# Airdrops SOL to a specified wallet with interactive amount prompt.
# Provides rigorous evidentiary proof in both success and failure cases,
# with actionable next steps for all failure conditions.
#
# ❗ LOCAL SCRIPT. Requires local Solana CLI or validator container.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/airdrop.sh <WALLET_ADDRESS> [AMOUNT_SOL] [--verbose] [--help] [--non-interactive]
#
# Options:
#   --verbose           Enables detailed diagnostic output.
#                       Without this flag, only essential status messages are shown.
#   --help              Displays this help message and exits.
#   --non-interactive   Uses provided amount or defaults to 2 SOL without prompting.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script is called by Beargrease orchestration scripts (such as
#   run-tests.sh) when SOL is needed for testing. It can also be run
#   directly for manual airdrops during development or debugging.
#
#   Example project structure:
#
#   project-home/
#     └─ beargrease/
#         └─ scripts
#             └─ airdrop.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success
#  1    - Missing wallet address argument
# 31    - Missing dependency (docker or solana)
# 50    - Invalid SOL amount input
# 51    - Airdrop command failure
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
# 📝 CLI Flags Parsing via shared parse_cli.sh
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"

# Restore positional parameters from ARGS array
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies docker solana

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard airdrop.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease Wallet Airdrop Script"

# ----------------------------------------------------------------------
# 📝 Step 1: Parse Wallet Address Argument
# ----------------------------------------------------------------------

WALLET_ADDRESS="${1:-}"

# Validate wallet address input
if [[ -z "$WALLET_ADDRESS" ]]; then
    log_ts "❌ No wallet address provided as required first argument."
    log_block <<EOF
💡 NEXT STEPS:
  1. Provide a wallet address as the first argument.
  2. Example usage:
      scripts/airdrop.sh <WALLET_ADDRESS> [AMOUNT_SOL]
EOF
    exit 1
fi

log_verbose_ts "🎯 WALLET_ADDRESS parsed: $WALLET_ADDRESS"

# ----------------------------------------------------------------------
# 📝 Step 1.5: Parse SOL Amount Positional Argument (Optional)
# ----------------------------------------------------------------------

AMOUNT_SOL_ARG="${2:-}"

log_verbose_ts "🔢 AMOUNT_SOL_ARG parsed: ${AMOUNT_SOL_ARG:-<not provided>}"

# ----------------------------------------------------------------------
# 🔢 Step 2: SOL Amount Input with Max Attempts or Non-Interactive Default
# ----------------------------------------------------------------------

MAX_ATTEMPTS=3
ATTEMPT=1

if [[ "$NON_INTERACTIVE" == true ]]; then
  AMOUNT_SOL="${AMOUNT_SOL_ARG:-2}"   # Uses parsed AMOUNT_SOL_ARG or defaults to 2
  log_ts "🤖 Non-interactive mode: Using ${AMOUNT_SOL} SOL without prompt."
else
  log "💡 You will have $MAX_ATTEMPTS attempts to enter a valid SOL amount for the airdrop."

  while [[ $ATTEMPT -le $MAX_ATTEMPTS ]]; do
      read -r -p "💰 How much SOL to airdrop? (default: 2): " AMOUNT_SOL_RAW
      AMOUNT_SOL="${AMOUNT_SOL_RAW:-2}"
      AMOUNT_SOL="$(echo "$AMOUNT_SOL" | xargs)"

      if [[ "$AMOUNT_SOL" =~ ^[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$ ]]; then
        log_verbose_ts "🔢 Valid SOL amount parsed: $AMOUNT_SOL"
        break
      fi

      log_ts "❌ '$AMOUNT_SOL' is not a valid numeric amount. Attempt $ATTEMPT of $MAX_ATTEMPTS."
      log "💡 Please enter a numeric value like 1, 2.5, or 100."

      ATTEMPT=$((ATTEMPT+1))
  done

  if [[ $ATTEMPT -gt $MAX_ATTEMPTS ]]; then
      log_ts "❌ Maximum input attempts ($MAX_ATTEMPTS) exceeded."
      log_block <<EOF
💡 NEXT STEPS:
  1. Re-run this script:
      scripts/airdrop.sh <WALLET_ADDRESS> [AMOUNT_SOL]
EOF
    exit 50
  fi
fi

# ----------------------------------------------------------------------
# 🚁 Step 3: Perform Airdrop
# ----------------------------------------------------------------------

log_ts "🚁 Airdropping ${AMOUNT_SOL} SOL to wallet: $WALLET_ADDRESS"

# 🧠 Detect if validator container is running
if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}$"; then
  log_ts "🐳 Validator container detected. Checking health status..."

  # 🩺 Retrieve container health status
  HEALTH_STATUS=$(docker inspect --format='{{.State.Health.Status}}' "$CONTAINER_NAME" 2>/dev/null || echo "unknown")

  if [[ "$HEALTH_STATUS" != "healthy" ]]; then
    log_ts "❌ Validator container is running but health status is '$HEALTH_STATUS'."
    log_block <<EOF
💡 NEXT STEPS:
  1. Inspect container logs for errors:
      docker logs "$CONTAINER_NAME"
  2. Restart the validator container:
      scripts/start-validator.sh
EOF
    exit 51
  fi

  log_ts "✅ Validator container health status is healthy. Proceeding with airdrop..."

  if ! docker exec "$CONTAINER_NAME" \
    solana airdrop "$AMOUNT_SOL" "$WALLET_ADDRESS" --url http://localhost:8899; then

    log_ts "❌ Container-based airdrop command failed."
    log_block <<EOF
💡 NEXT STEPS:
  1. Ensure the validator container is healthy:
      docker ps -a
      docker logs "$CONTAINER_NAME"
  2. Retry this script after resolving container or network issues:
      scripts/airdrop.sh <WALLET_ADDRESS> [AMOUNT_SOL]
EOF
    exit 51
  fi

else
  log_ts "💻 No validator container detected. Attempting local airdrop using Solana CLI..."

  if ! solana airdrop "$AMOUNT_SOL" "$WALLET_ADDRESS" --url http://localhost:8899; then
    log_ts "❌ Local airdrop command failed."
    log_block <<EOF
💡 NEXT STEPS:
  1. Ensure "$CONTAINER_NAME" is running locally or that your cluster is accessible.
  2. Verify your Solana CLI is configured correctly:
      solana config get
  3. Retry this script after resolving local or cluster issues:
      scripts/airdrop.sh <WALLET_ADDRESS> [AMOUNT_SOL]
EOF
    exit 51
  fi
fi

log_ts "✅ Airdrop of ${AMOUNT_SOL} SOL to $WALLET_ADDRESS completed successfully."

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log ""
log_ts "✅ [$(basename "$0")] completed successfully."
exit 0
