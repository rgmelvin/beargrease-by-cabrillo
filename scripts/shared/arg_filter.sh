#!/usr/bin/env bash
# shellcheck shell=bash

# ----------------------------------------------------------------------
# 🐻 arg_filter.sh - Beargrease shared arg forwarding helpers
# ----------------------------------------------------------------------
# Provides a safe way to forward a whitelisted subset of CLI flags from
# a parent orchestrator to a child script.
#
# Usage (example from run-tests.sh):
#   wait_forward=()
#   filter_forward_args wait_forward ALLOWED_WAIT_BOOL[@] ALLOWED_WAIT_VAL[@] -- "${ARGS[@]-}"
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# ----------------------------------------------------------------------
# Prevent direct execution
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "❌ This script is a shared module and must be sourced, not executed directly."
    exit 99
fi

# ----------------------------------------------------------------------
# Whitelists used by wait-for-validator.sh forwarding
#   • Boolean flags: no value follows
#   • Value flags:  require a value (or allow --flag=value)
# Extend if wait-for-validator.sh supports more.
# ----------------------------------------------------------------------
ALLOWED_WAIT_BOOL=( --verbose )
ALLOWED_WAIT_VAL=( --rpc-attempts --rpc-sleep )

# Mark as used for static analyzers (no side effects)
: "${ALLOWED_WAIT_BOOL[@]:-}" "${ALLOWED_WAIT_VAL[@]:-}"

# ----------------------------------------------------------------------
# Helper: membership test for arrays (requires bash ≥4)
#  _bg_in_array "<needle>" <array-name-by-nameref>
# ----------------------------------------------------------------------
_bg_in_array() {
    local needle="$1"
    local -n _arr="$2"
    for x in "${_arr[@]}"; do
        [[ "$x" == "$needle" ]] && return 0
    done
    return 1
}

# ----------------------------------------------------------------------
# filter_forward_args
#   Build an output array with only whitelisted flags.
#
# Signature:
#   filter_forward_args <outvar> <allowed_bool[@]> <allowed_val[@]> -- "$@"
# ----------------------------------------------------------------------
filter_forward_args() {
    local outvar="$1"; shift
    local -n _allowed_bool="$1"; shift
    local -n _allowed_val="$1"; shift

    # Consume the literal '--' separator if provided
    [[ "${1:-}" == "--" ]] && shift

    local OUT=()

    while (( $# )); do
        case "$1" in
            # Handle --flag=value
            --?*=*)
                local key="${1%%=*}"
                if _bg_in_array "$key" _allowed_val; then
                    OUT+=("$1")
                fi
                ;;
            # Handle long flags (bool or value-taking)
            --*)
                local key="$1"
                if _bg_in_array "$key" _allowed_bool; then
                    OUT+=("$key")
                elif _bg_in_array "$key" _allowed_val; then
                    if [[ -n "${2:-}" && "${2}" != --* ]]; then
                        OUT+=("$key" "$2")
                        shift
                    else
                        # Forward bare key and let callee validate if value is required
                        OUT+=("$key")
                    fi
                fi
                ;;
            # Stop on first non-flag (positional)
            *)
                break
                ;;
        esac
        shift
    done

    # Assign to caller's array variable
    local -n _ret="$outvar"
    _ret=("${OUT[@]}")
}
