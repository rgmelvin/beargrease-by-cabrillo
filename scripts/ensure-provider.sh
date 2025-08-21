#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 Beargrease Helper: ensure-provider.sh
# ----------------------------------------------------------------------
# Purpose:
#   Export ANCHOR_WALLET / ANCHOR_PROVIDER_URL / ANCHOR_TOML_PATH  and
#   idempotently patch Anchor.toml [provider] → cluster="localnet", wallet="<path>".
#
# Context:
#   Sourced by run-tests.sh (not executed directly).
#
# Responsibilities:
#   • Detect/create local wallet when AUTO_WALLET=true (non-CI)
#   • Resolve PROJECT_ROOT, set ANCHOR_TOML_PATH
#   • Patch/insert [provider] block in Anchor.toml
#
# Exports:
#   ANCHOR_WALLET, ANCHOR_PROVIDER_URL, ANCHOR_TOML_PATH
#
# Returns:
#   0 on success
#   $EXIT_WALLET_SETUP_FAILED, $EXIT_WALLET_NOT_FOUND, $EXIT_ANCHOR_TOML_MISSING on failure
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (follows run-tests.sh)
# Last Updated: 16-08-2025 by R.G. Melvin
# ----------------------------------------------------------------------

ensure_provider() {
    local project_root="$1"
    cd "$project_root" || { log_ts "❌ Could not cd to '$project_root'"; return "${EXIT_PROJECT_ROOT_UNAVAILABLE:-26}"; }

    # Auto create a local wallet if requested (local only)
    if [[ -z "${CI:-}" && "${AUTO_WALLET:-false}" == "true" ]]; then
        if [[ ! -f ".wallet/id.json" && ! -f ".ledger/wallets/test-user.json" ]]; then
            log_ts "🔑 --auto-wallet enabled and no wallet found. Creating .wallet/id.json ..."
            mkdir -p ".wallet"
            if solana-keygen new --no-bip39-passphrase --silent -o ".wallet/id.json"; then
                chmod 600 ".wallet/id.json" || true
                log_ts "✅ Local wallet generated at .wallet/id.json"
            else
                log_ts "❌ Failed to generate local wallet with solana-keygen."
                log_block <<EOF
💡 NEXT STEPS:
    1. Ensure 'solana-keygen' is installed and on your PATH.
    2. Generate manually as a fallback:
        mkdir -p .wallet
        solana-keygen new --no-bip39-passphrase -o .wallet/id.json
    3. Re-run with: ${BG_ENTRYPOINT:-$0} --auto-wallet
EOF
                return "$EXIT_WALLET_SETUP_FAILED"
            fi
        else
            log_ts "ℹ️ --auto-wallet requested but a wallet already exists. Skipping generation."
        fi
    fi

    # Resolve ANCHOR_WALLET
    if [[ -z "${ANCHOR_WALLET:-}" ]]; then
        if [[ -f ".wallet/id.json" && ! -f ".wallet/_was_injected" ]]; then
            export ANCHOR_WALLET="$project_root/.wallet/id.json"
            log_ts "💼 Using local wallet copy at: $ANCHOR_WALLET"
        elif [[ -f ".ledger/wallets/test-user.json" ]]; then
            export ANCHOR_WALLET="$project_root/.ledger/wallets/test-user.json"
            log_ts "💼 Using .ledger test wallet: $ANCHOR_WALLET"
        else
            log_ts "❌ No valid ANCHOR_WALLET found"
            log_block <<'EOF'
📂 Checked the following locations:
    • .wallet/id.json
    • .ledger/wallets/test-user.json

💡 NEXT STEPS:
    1. Run beargrease/scripts/init-wallet.sh to generate a local test wallet.
    2. Retry this script after wallet initialization.
EOF
            return "$EXIT_WALLET_NOT_FOUND"
        fi
    else
        log_ts "💼 ANCHOR_WALLET already set: $ANCHOR_WALLET"
    fi

    # Anchor.toml patching
    export ANCHOR_TOML_PATH="$project_root/Anchor.toml"
    if [[ ! -f "$ANCHOR_TOML_PATH" ]]; then
        log_ts "❌ Anchor.toml not found at expected path: $ANCHOR_TOML_PATH"
        return "$EXIT_ANCHOR_TOML_MISSING"
    fi

    local CURRENT_CLUSTER CURRENT_WALLET
    CURRENT_CLUSTER="$(awk '
        BEGIN{inside=0}
        { sub(/\r$/, "") }
        /^[ \t]*\[provider\][ \t]*$/        {inside=1; next}
        inside && /^[ \t]*\[[^]]+\][ \t]*$/ {inside=0; next}
        inside && /^[ \t]*cluster[ \t]*=/ {
            line=$0
            sub(/^[^=]*=[ \t]*"/,"", line)
            sub(/"[ \t]*$/,"", line)
            print line; exit
        }
    ' "$ANCHOR_TOML_PATH")"

    CURRENT_WALLET="$(awk '
        BEGIN{inside=0}
        { sub(/\r$/, "") }
        /^[ \t]*\[provider\][ \t]*$/        {inside=1; next}
        inside && /^[ \t]*\[[^]]+\][ \t]*$/ {inside=0; next}
        inside && /^[ \t]*wallet[ \t]*=/ {
            line=$0
            sub(/^[^=]*=[ \t]*"/,"", line)
            sub(/"[ \t]*$/,"", line)
            print line; exit
        }
    ' "$ANCHOR_TOML_PATH")"

    if grep -qE '^[ \t]*\[provider\][ \t]*$' "$ANCHOR_TOML_PATH" \
        && [[ "$CURRENT_CLUSTER" == "localnet" ]] \
        && [[ "$CURRENT_WALLET" == "$ANCHOR_WALLET" ]]; then
        log_ts "📝 Anchor.toml [provider] already correct. No changes needed."
    else
        [[ -f "${ANCHOR_TOML_PATH}.BAK" ]] || cp -a "$ANCHOR_TOML_PATH" "${ANCHOR_TOML_PATH}.BAK" || true


        if ! grep -qE '^[ \t]*\[provider\][ \t]*$' "$ANCHOR_TOML_PATH"; then
            cat >> "$ANCHOR_TOML_PATH" <<EOF

[provider]
cluster = "localnet"
wallet = "${ANCHOR_WALLET}"
EOF
            log_ts "📝 Added [provider] with cluster=localnet, wallet=\"${ANCHOR_WALLET}\""
        else
            awk -v w="${ANCHOR_WALLET}" '
            BEGIN { inside=0; seen_wallet=0; seen_cluster=0 }
            /^[ \t]*\[provider\][ \t]*$/ { print; inside=1; seen_wallet=0; seen_cluster=0; next }
            /^[ \t]*\[[^]]+\][ \t]*$/ { if (inside) { if (!seen_cluster) print "cluster = \"localnet\""; if (!seen_wallet) print "wallet = \"" w "\""; inside=0 } ; print; next }
            {
                if (inside) {
                    if ($0 ~ /^[ \t]*cluster[ \t]*=/) { print "cluster = \"localnet\""; seen_cluster=1; next }
                    if ($0 ~ /^[ \t]*wallet[ \t]*=/) { print "wallet = \"" w "\"";      seen_wallet=1;  next }
                }
                print
            }
            END {
                if (inside) {
                    if (!seen_cluster) print "cluster = \"localnet\""
                    if (!seen_wallet) print "wallet = \"" w "\""
                }
            }' "$ANCHOR_TOML_PATH" > "${ANCHOR_TOML_PATH}.tmp" && mv "${ANCHOR_TOML_PATH}.tmp" "$ANCHOR_TOML_PATH"

            log_ts "📝 Updated [provider] to cluster=localnet, wallet=\"${ANCHOR_WALLET}\""
        fi

        if ! grep -qE '^[ \t]*\[provider\][ \t]*$' "$ANCHOR_TOML_PATH"; then
            log_ts "❌ Post-edit check: [provider] block missing; reverting."
            if [[ -f "${ANCHOR_TOML_PATH}.BAK" ]]; then
                cp -a "${ANCHOR_TOML_PATH}.BAK" "$ANCHOR_TOML_PATH" || :
            fi
            return "$EXIT_ANCHOR_TOML_MISSING"
        fi
    fi

    export ANCHOR_PROVIDER_URL="http://localhost:8899"
    log_ts "🔌 ANCHOR_PROVIDER_URL set to: $ANCHOR_PROVIDER_URL"

    log_ts "🔍 Effective RPC for Anchor (env override): ${ANCHOR_PROVIDER_URL:-<unset>}"
    if command -v solana >/dev/null 2>&1; then
        SOLANA_CLI_RPC="$(solana config get 2>/dev/null | sed -n 's/^RPC URL: //p' | head -n1)"
        if [[ -n "$SOLANA_CLI_RPC" ]]; then
            log_ts "🔍 Solana CLI RPC (solana config): $SOLANA_CLI_RPC"
        else
            log_ts "🔍 Solana CLI RPC (solana config): <unavailable>"
        fi
    fi

    return 0
}
