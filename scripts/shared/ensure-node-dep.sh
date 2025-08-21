#!/usr/bin/env bash
#shellcheck shell=bash

# ----------------------------------------------------------------------
# 🐻 Beargrease Helper: ensure-node-dep.sh
# ----------------------------------------------------------------------
# Purpose:
#   Ensure a Node dependency is resolvable (e.g., @coral-xyz/anchor);
#   optionally prompt-install in local interactive mode.
#
# Context:
#   Sourced by run-tsts.sh and other helpers.
#
# API:
# ensure_node_dep "<package>" # returns 0 if present/installed, 1 otherwise
#
# Behavior:
#   • In CI: never installs; prints guidance and rturns non-zero if missing
#   • Locally: offers to install via detecgted PM (pnpm|yarn|npm)
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version v1.1.1 (follows run-tests.sh)
# Last Modified: 16-08-2025 by R.G. Melvin
# ----------------------------------------------------------------------

ensure_node_dep() {
    local pkg="$1"
    if node -e "require.resolve('$pkg')" >/dev/null 2>&1; then
        return 0
    fi

    if [[ -z "${CI:-}" && -t 1 ]]; then
        local PM INSTALL_CMD
        PM="$(_detect_pkg_manager)"
        case "$PM" in
            pnpm) INSTALL_CMD="pnpm add -D $pkg" ;;
            yarn) INSTALL_CMD="yarn add -D $pkg" ;;
            *)    INSTALL_CMD="npm i -D $pkg" ;;
        esac
        log_ts "❓ Node dependency '$pkg' is missing."
        printf "Install it now with '%s'? [Y/n] " "$INSTALL_CMD"
        read -r REPLY
        if [[ -z "$REPLY" || "$REPLY" =~ ^[Yy]$ ]]; then
            log_ts "📦 Installing: $INSTALL_CMD"
            if bash -lc "$INSTALL_CMD"; then
                log_ts "✅ '$pkg' installed successfully."
                return 0
            else
                log_ts "❌ Installation failed."
                return 1
            fi
        else
            log_ts "❌ '$pkg' not installed by user choice."
            return 1
        fi
    else
        log_ts "❌ Node dependency '$pkg' is missing (non-interactive environment)."
        log_block <<EOF
💡 NEXT STEPS:
    • Add the dev dependency before running Beargrease:
        npm i -D $pkg
        # or:
        yarn add -D $pkg
        pnpm add -D $pkg
    • Ensure your CI installs dependencies (e.g., npm ci) before invoking this script.
EOF
        return 1
    fi
}
