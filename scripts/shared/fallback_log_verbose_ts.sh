#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 fallback_log_verbose_ts.sh - Beargrease Logging Fallback Module
# ----------------------------------------------------------------------
#
# Provides a minimal fallback definition for log_verbose_ts during
# early script execution before the full logging module is sourced.
#
# This fallback is safe to source in all contexts. It defines
# log_verbose_ts only if not already defined.
#
# ❗ This module should be sourced immediately after SCRIPT_DIR is set,
#    in scripts that perform early logging before shared modules load.
#
# ❌ This script does not log its own inclusion to avoid echo noise.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-23)
# ----------------------------------------------------------------------

# Only define if not already defined
if ! declare -f log_debug_bootstrap_ts >/dev/null 2>&1; then
    # Defaults so 'set -u' doesn't bit
    : "${BEARGREASE_BOOTSTRAP_VERBOSE:=false}"

    # Temporary log buffer
    export BEARGREASE_BOOTSTRAP_LOG_BUFFER=""

    # Queue log lines in a buffer
    log_debug_bootstrap_ts() {
        local ts
        ts="$(date +'%Y-%m-%d %H:%M:%S')"
        BEARGREASE_BOOTSTRAP_LOG_BUFFER+="$ts [bootstrap] $*\n"
    }

    # 👇 Compatibility shim: old scripts that still call log_verbose_ts won't crash
    if ! declare -f log_verbose_ts >/dev/null 2>&1; then
        log_verbose_ts() {
            log_debug_bootstrap_ts "$@"
        }
    fi

    # Flush logs if verbose mode is enabled
    flush_debug_bootstrap_logs() {
        if [[ "${BEARGREASE_BOOTSTRAP_VERBOSE}" == "true" ]]; then
        # -e to expand \n we stored
        echo -e "$BEARGREASE_BOOTSTRAP_LOG_BUFFER"
        fi
        # Clear buffer either way
        unset BEARGREASE_BOOTSTRAP_LOG_BUFFER
    }

    # Helper to set bootstrap verbose mode (used by parse_cli.sh)
    enable_bootstrap_verbose() {
        BEARGREASE_BOOTSTRAP_VERBOSE="true"
        export BEARGREASE_BOOTSTRAP_VERBOSE="true"
    }
fi
