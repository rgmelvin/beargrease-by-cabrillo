#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 fund-wallets.sh - Beargrease Wallet Funding Script
# ----------------------------------------------------------------------
# Funds one or more test wallets with SOL for local development or testing.
#
# ✅ **Single Wallet Mode** (default):
#    - Funds the deploy wallet specified in Anchor.toml.
#    - Alternatively, accepts a wallet path as a direct positional argument.
#
# ✅ **All Wallets Mode**:
#    - Use the --all-wallets flag to fund every wallet in .ledger/wallets/.
#
# Provides rigorous evidentiary proof in both success and failure cases.
# Offers actionable next steps where automation cannot resolve an issue.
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
#   beargrease/scripts/fund-wallets.sh [wallet-path] [--all-wallets] [--verbose] [--help]
#
# Options:
#   wallet-path     Optional positional argument for single wallet mode.
#                   If omitted, the wallet path is extracted from Anchor.toml.
#
#   --all-wallets   Fund all wallets in .ledger/wallets instead of only one.
#
#   --verbose       Enables detailed diagnostic output.
#                   Without this flag, only essential status messages are shown.
#
#   --help          Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script ensures that the deploy wallet (and optionally all test wallets)
#   have sufficient SOL balance to run tests or perform contract deployment.
#
#   All Beargrease wallet scripts must accept a direct wallet path as $1
#   for use in orchestration or bulk funding workflows.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ scripts/
#               └─ fund-wallets.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#   0   - Success
#   24  - Anchor.toml wallet path extraction failed
#   25  - Wallet public key read failure
#   26  - Wallet balance read failure
#   27  - Airdrop failure
#   28  - Wallet directory not found (when --all-wallets is used)
#   31  - Missing dependency (bc, docker, grep, solana)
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
WALLETS_DIR=".ledger/wallets"
REQUIRED_BALANCE=1.5

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "📁 PROJECT_ROOT: $PROJECT_ROOT"
log_verbose_ts "🐳 CONTAINER_NAME: $CONTAINER_NAME"
log_verbose_ts "🌐 RPC_URL: $RPC_URL"
log_verbose_ts "📁 WALLETS_DIR: $WALLETS_DIR"
log_verbose_ts "💰 REQUIRED_BALANCE: ${REQUIRED_BALANCE} SOL"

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

# Restore postitional parameters from ARGS array
set -- "${ARGS[@]}"

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies docker grep bc solana

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard fund-wallets.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease wallet funding script."

# ----------------------------------------------------------------------
# 🔍 Optional Mode: Fund All Wallets in .ledger/wallets/
# ----------------------------------------------------------------------

if [[ "${ALL_WALLETS:-false}" == "true" ]]; then
    log_ts "📚 Beargrease All Wallet Funding Mode Initiated"
    log_ts "📂 Scanning: $WALLETS_DIR"

    for WALLET_FILE in "$WALLETS_DIR"/*.json; do
        if [[ -f "$WALLET_FILE" ]]; then
            WALLET_NAME=$(basename "$WALLET_FILE" .json)
            log_ts "🔄 Funding wallet: $WALLET_NAME"

            "$SCRIPT_DIR/fund-wallets.sh" "$WALLET_FILE"
        fi
    done

    log_ts "✅ All wallets funded. Exiting."
    exit 0
fi

# ----------------------------------------------------------------------
# 🔍 Step 1: Resolve Wallet Path (Positional or anchor.toml Fallback)
# ----------------------------------------------------------------------

if [[ $# -ge 1 ]]; then
    WALLET_PATH="$1"
    log_ts "📥 Wallet path provided via argument: $WALLET_PATH"
else
    WALLET_PATH=$(grep -E '^wallet[ \t]*=[ \t]*"' "$PROJECT_ROOT/Anchor.toml" | sed -E 's/wallet[ \t]*=[ \t]*"(.*)"/\1/')
    GREP_EXIT=$?

    log_verbose_ts "📦 grep exit code: $GREP_EXIT"
    log_verbose_ts "🔍 Extracted wallet path from Anchor.toml:"
    log_verbose "$WALLET_PATH"

    if [[ $GREP_EXIT -ne 0 || -z "$WALLET_PATH" ]]; then
        log_ts "❌ Failed to extract wallet path from Anchor.toml."
        log_block <<EOF
💡 NEXT STEPS:
  1. Provide a wallet path as an argument:
      ./scripts/fund-wallets.sh path/to/wallet.json
  2. Or ensure your Anchor.toml contains:
      wallet = "path/to/wallet.json
EOF
        exit 24
    fi

    log_ts "💼 Wallet path extracted from Anchor.toml: $WALLET_PATH"
fi

# Resolve to absolute path if relative
if [[ "$WALLET_PATH" != /* ]]; then
    WALLET_PATH="$PROJECT_ROOT/$WALLET_PATH"
fi

log_ts "💼 Resolved wallet path: $WALLET_PATH"

# ----------------------------------------------------------------------
# 🔍 Step 2: Retrieve Public Key and Current Balance
# ----------------------------------------------------------------------

DEPLOY_PUBKEY=$(solana address -k "$WALLET_PATH" 2>&1)
ADDRESS_EXIT=$?

log_verbose_ts "📦 solana address exit code: $ADDRESS_EXIT"
log_verbose_ts "🔑 Wallet public key: $DEPLOY_PUBKEY"

if [[ $ADDRESS_EXIT -ne 0 || -z "$DEPLOY_PUBKEY" ]]; then
    log_ts "❌ Failed to read wallet public key using solana address."
    log_block <<EOF
💡 NEXT STEPS:
  1. Confirm the wallet file exists and is valid JSON:
      cat $WALLET_PATH
  2. Retry reading the address manually:
      solana address -k $WALLET_PATH
EOF
    exit 25
fi

BALANCE_OUTPUT=$(solana balance -k "$WALLET_PATH" --url "$RPC_URL" 2>&1)
BALANCE_EXIT=$?

log_verbose_ts "📦 solana balance exit code: $BALANCE_EXIT"
log_verbose_ts "🔍 solana balance output:"
log_verbose "$BALANCE_OUTPUT"

if [[ $BALANCE_EXIT -ne 0 ]]; then
    log_ts "❌ Failed to retrieve wallet balance from RPC."
    log_block <<EOF
💡 NEXT STEPS:
  1. Verify that the validator is running:
      solana cluster-version --url $RPC_URL
  2. Retry this script after resolving connectivity issues:
EOF
    exit 26
fi

BALANCE_SOL=$(echo "$BALANCE_OUTPUT" | awk '{print $1}')

log_ts "💰 Current balance: ${BALANCE_SOL} SOL"
log_ts "💰 Required minimum: ${REQUIRED_BALANCE} SOL"

# ----------------------------------------------------------------------
# 🔧 Step 3: Airdrop Funds if Balance Insufficient
# ----------------------------------------------------------------------

if [[ $(echo "$BALANCE_SOL < $REQUIRED_BALANCE" | bc -l) -eq 1 ]]; then
    log_ts "🌉 Airdropping SOL to wallet: $DEPLOY_PUBKEY (current: ${BALANCE_SOL} SOL)"

    AIRDROP_OUTPUT=$(solana airdrop 2 "$DEPLOY_PUBKEY" --url "$RPC_URL" 2>&1)
    AIRDROP_EXIT=$?

    log_verbose_ts "📦 solana airdrop exit code: $AIRDROP_EXIT"
    log_verbose_ts "🔍 solana airdrop output:"
    log_verbose "$AIRDROP_OUTPUT"

    if [ $AIRDROP_EXIT -ne 0 ]; then
        log_ts "❌ Airdrop failed."
        log_block <<EOF
💡 NEXT STEPS:
    1. Confirm the validator RPC is ready and accepting requests:
        solana cluster-version --url $RPC_URL
    2. Retry this script after resolving any validator startup or account errors:
        scripts/fund-wallets.sh
EOF
        exit 27
    fi

    # ----------------------------------------------------------------------
    # 🔄 Step 3b: Wait loop to confirm balance update post-airdrop
    # ----------------------------------------------------------------------

    log_ts "⏳ Waiting for airdrop to finalize..."

    for i in {1..10}; do
        BALANCE_OUTPUT=$(solana balance -k "$WALLET_PATH" --url "$RPC_URL" 2>&1)
        BALANCE_SOL=$(echo "$BALANCE_OUTPUT" | awk '{print $1}')

        log_ts "🔁 Attempt $i: Balance = $BALANCE_SOL SOL"

        if [[ $(echo "$BALANCE_SOL >= $REQUIRED_BALANCE" | bc -l) -eq 1 ]]; then
            log_ts "🎉 Airdrop confirmed. Wallet balance is now sufficient: ${BALANCE_SOL} SOL"
            break
        fi

        sleep 1
    done

    # Final check to ensure loop succeeded
    if [[ $(echo "$BALANCE_SOL < $REQUIRED_BALANCE" | bc -l) -eq 1 ]]; then
        log_ts "❌ Balance still below required threshold after airdrop attempts."
        log_block <<EOF
💡 NEXT STEPS:
  1. Manually inspect validator logs for airdrop issues:
      docker logs $CONTAINER_NAME
  2. Retry the script after resolving any errors.
EOF
        exit 27
    fi

else
    log_ts "✅ Wallet already has sufficient funds: ${BALANCE_SOL} SOL"
fi

# ----------------------------------------------------------------------
# ✅ Step 4: Completion
# ----------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] completed successfully. Wallet funding verified."
exit 0
