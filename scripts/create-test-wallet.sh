#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 create-test-wallet.sh - Beargrease Test Wallet Creation Script
# ----------------------------------------------------------------------
# Generates a new Solana wallet keypair for testing purposes.
# Creates the keypair either inside the validator container or locally,
# depending on container state. Also sets up .env for Anchor tests.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/create-test-wallet.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic output.
#               Without this flag, only essential status messages are shown.
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Context:
#   This script creates a new test wallet for Beargrease-based test workflows.
#   It is called by orchestration scripts or used directly by developers.
#   It creates a wallet either inside the validator container or locally,
#   performs an airdrop, and generates a .env file for Anchor compatibility.
#
#   Example project structure:
#
#   project-home/
#       └─ beargrease/
#           └─ scripts/
#               └─ create-test-wallet.sh
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success
# 31    - Missing dependency (docker, solana-keygen, solana, grep)
# 32    - User aborted wallet overwrite
# 33    - No wallet name entered
# 34    - docker exec solana-keygen failure
# 35    - local solana-keygen failure
# 36    - Exceeded maximum attempts to input airdrop amount.
# 37    - airdrop script failure
# 38    - .env file write failure
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔖 Constants and Path Setup
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"
PROJECT_ROOT="${PROJECT_ROOT:-$(pwd)}"
WALLETS_DIR="$PROJECT_ROOT/.ledger/wallets"
CONTAINER_NAME="${CONTAINER_NAME:-solana-test-validator}"

log_verbose_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"
log_verbose_ts "📁 WALLETS_DIR: $WALLETS_DIR"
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

check_dependencies docker solana-keygen solana grep

# ----------------------------------------------------------------------
# 📝 CI Guard
# ----------------------------------------------------------------------

ci_guard create-test-wallet.sh

# ----------------------------------------------------------------------
# 📝 Initialization
# ----------------------------------------------------------------------

log_ts "🐻 [$(basename "$0")] Starting Beargrease test wallet creation script."

# ----------------------------------------------------------------------
# 🔖 Step 1: Prompt for Wallet Name and Handle Existing Wallet
# ----------------------------------------------------------------------

printf '🔖 Enter a name for your test wallet (e.g. alice, test-user): ' >&2
IFS= read -r WALLET_NAME
WALLET_NAME="$(echo "$WALLET_NAME" | xargs)"

if [[ -z "$WALLET_NAME" ]]; then
    log_ts "❌ No wallet name entered."
    log_block <<EOF
💡 NEXT STEPS:
  1. Re-run this script and provide a valid wallet name:
      ./scripts/create-test-wallet.sh
EOF
    exit 33
fi

KEYPAIR_FILE="$WALLETS_DIR/$WALLET_NAME.json"

if [[ -f "$KEYPAIR_FILE" ]]; then
    log_ts "⚠️ Wallet '$WALLET_NAME' already exists at $KEYPAIR_FILE"
    read -r -p "❓ Overwrite? [y/N]: " CONFIRM
    CONFIRM="$(echo "$CONFIRM" | xargs)"
    if [[ "$CONFIRM" != "y" && "$CONFIRM" != "Y" ]]; then
        log_ts "❌ Aborted by user. Wallet not overwritten."
        exit 32
    fi
    rm -f "$KEYPAIR_FILE"
    log_ts "🗑️ Existing wallet file removed."
fi

# Ensure the wallets directory exists (prevents cd failure under set -e)
mkdir -p "$WALLETS_DIR"

# Compute absolute path to the keypair file
ABS_KEYPAIR_FILE="$(cd -P -- "$(dirname -- "$KEYPAIR_FILE")" && pwd)/$(basename -- "$KEYPAIR_FILE")"

# ----------------------------------------------------------------------
# 🔐 Step 2: Generate Keypair - Container vs. Local Fallback
# ----------------------------------------------------------------------

if docker ps --format '{{.Names}}' | grep -q "^${CONTAINER_NAME}\$"; then
    # ----------------------------------------------------------------------
    # 🐳 Container Mode: Generate Keypair Inside Validator
    # ----------------------------------------------------------------------

    log_ts "🐳 Validator container detected. Generating new keypair inside container..."

    KEYGEN_OUTPUT=$(docker exec solana-test-validator solana-keygen new --no-bip39-passphrase --outfile "/root/.config/solana/$WALLET_NAME.json" --force 2>&1)
    EXEC_EXIT=$?

    log_verbose_ts "📦 docker exec solana-keygen exit code: $EXEC_EXIT"
    log_verbose_ts "🔍 docker exec solana-keygen output:"
    log_verbose "$KEYGEN_OUTPUT"

    if [[ $EXEC_EXIT -ne 0 ]]; then
        log_ts "❌ docker exec solana-keygen failed with exit code: $EXEC_EXIT"
        log_block <<EOF
💡 NEXT STEPS:
  1. Verify the container is running: docker ps
  2. Retry this script:
      ./scripts/create-test-wallet.sh
EOF
        exit 34
    fi

    CP_OUTPUT=$(docker cp "solana-test-validator:/root/.config/solana/$WALLET_NAME.json" "$KEYPAIR_FILE" 2>&1)
    CP_EXIT=$?

    log_verbose_ts "📦 docker cp exit code: $CP_EXIT"
    log_verbose_ts "🔍 docker cp output:"
    log_verbose "$CP_OUTPUT"

    PUBKEY_OUTPUT=$(docker exec solana-test-validator solana-keygen pubkey "/root/.config/solana/$WALLET_NAME.json" 2>&1)
    PUBKEY_EXIT=$?

    log_verbose_ts "📦 docker exec solana-keygen pubkey exit code: $PUBKEY_EXIT"
    log_verbose_ts "🔍 docker exec solana-keygen pubkey output:"
    log_verbose "$PUBKEY_OUTPUT"

    PUBKEY="$PUBKEY_OUTPUT"
else
    # ----------------------------------------------------------------------
    # 💻 Local Mode: Generate Keypair on Host
    # ----------------------------------------------------------------------

    log_ts "⚠️ Container not running. Falling back to local solana-keygen..."

    KEYGEN_OUTPUT=$(solana-keygen new --no-bip39-passphrase --outfile "$KEYPAIR_FILE" --force 2>&1)
    LOCAL_EXIT=$?

    log_verbose_ts "📦 solana-keygen new exit code: $LOCAL_EXIT"
    log_verbose_ts "🔍 solana-keygen new output:"
    log_verbose "$KEYGEN_OUTPUT"

    if [[ $LOCAL_EXIT -ne 0 ]]; then
        log_ts "❌ Local solana-keygen failed with exit code: $LOCAL_EXIT"
        log_block <<EOF
💡 NEXT STEPS:
  1. Verify solana CLI is installed: solana --version
  2. Retry this script:
      ./scripts/create-test-wallet.sh
EOF
        exit 35
    fi

    PUBKEY_OUTPUT=$(solana-keygen pubkey "$KEYPAIR_FILE" 2>&1)
    PUBKEY_EXIT=$?

    log_verbose_ts "📦 solana-keygen pubkey exit code: $PUBKEY_EXIT"
    log_verbose_ts "🔍 solana-keygen pubkey output:"
    log_verbose "$PUBKEY_OUTPUT"

    PUBKEY="$PUBKEY_OUTPUT"
fi

log_ts "📬 Public Key: $PUBKEY"

# ----------------------------------------------------------------------
# 💰 Step 3: Prompt for SOL Airdrop Amount with Validation
# ----------------------------------------------------------------------
MAX_ATTEMPTS=3
ATTEMPT=1

log_ts "💡 You will have $MAX_ATTEMPTS attempts to enter a valid SOL amount."

while [[ $ATTEMPT -le $MAX_ATTEMPTS ]]; do
    printf '💰 How much SOL to airdrop? (default: 2): ' >&2
    IFS= read -r AMOUNT_SOL_RAW
    AMOUNT_SOL="${AMOUNT_SOL_RAW:-2}"
    AMOUNT_SOL="$(echo "$AMOUNT_SOL" | xargs)"

    if [[ "$AMOUNT_SOL" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
        log_verbose_ts "🔢 Valid SOL amount parsed: $AMOUNT_SOL"
        break
    fi

    log_ts "❌ '$AMOUNT_SOL' is not a valid number. Attempt $ATTEMPT of $MAX_ATTEMPTS."
    log "💡 Please enter a numeric value like 1, 2.5, or 100."

    ATTEMPT=$((ATTEMPT+1))
done

if [[ $ATTEMPT -gt $MAX_ATTEMPTS ]]; then
    log_ts "❌ Maximum input attempts ($MAX_ATTEMPTS) exceeded."
    log_block <<EOF
💡 NEXT STEPS:
  1. re-run this script:
      scripts/create-test-wallet.sh
EOF
    exit 36
fi

# ----------------------------------------------------------------------
# 🚁 Step 4: Invoke Airdrop Script with Error Handling
# ----------------------------------------------------------------------

log_ts "🚁 Airdropping $AMOUNT_SOL SOL to wallet: $PUBKEY"

AIRDROP_OUTPUT=$("$SCRIPT_DIR/airdrop.sh" "$PUBKEY" "$AMOUNT_SOL" 2>&1)
AIRDROP_EXIT=$?

log_verbose_ts "📦 airdrop.sh exit code: $AIRDROP_EXIT"
log_verbose_ts "🔍 airdrop.sh output:"
log_verbose "$AIRDROP_OUTPUT"

if [[ $AIRDROP_EXIT -ne 0 ]]; then
    log_ts "❌ Airdrop script failed with exit code: $AIRDROP_EXIT"
    log_block <<EOF
💡 NEXT STEPS:
  1. Review airdrop.sh output above for failure details.
  2. Retry this script after resolving airdrop issues:
      ./scripts/create-test-wallet.sh
EOF
    exit 37
fi

# ----------------------------------------------------------------------
# 📝 Step 5: Write .env Configuration for Anchor
# ----------------------------------------------------------------------

ENV_FILE=".env"

log_ts "📝 Writing wallet environment to $ENV_FILE..."

{
  echo "BG_WALLET_NAME=$WALLET_NAME"
  echo "ANCHOR_WALLET=$ABS_KEYPAIR_FILE"
  echo "ANCHOR_PROVIDER_URL=http://localhost:8899"
} > "$ENV_FILE"

WRITE_EXIT=$?

 if [[ $WRITE_EXIT -ne 0 ]]; then
  log_ts "❌ Failed to write $ENV_FILE, Exit code: $WRITE_EXIT"
  log_block <<EOF
💡 NEXT STEPS:
  1. Check file system permissions:
      ls -ld $(pwd)
  2. Retry the script or manually create $ENV_FILE if needed.
EOF
  exit 38
fi

log_verbose_ts "🔍 .env file contents:"
log_verbose "$(cat "$ENV_FILE")"

# ----------------------------------------------------------------------
# ✅ Final Success Log
# ----------------------------------------------------------------------

log ""
log_ts "✅ Wallet '$WALLET_NAME' created successfully."
log_ts "🔑 Path: $KEYPAIR_FILE"
log_ts "📬 Public Key: $PUBKEY"
log_ts "📁 .env configured for Anchor tests."

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log ""
log_ts "✅ [$(basename "$0")] completed successfully."
exit 0
