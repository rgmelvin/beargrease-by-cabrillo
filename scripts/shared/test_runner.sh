#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 Beargrease Helper: test_runner.sh
# ----------------------------------------------------------------------
# Purpose:
#   Resolve the test command based on TEST_RUNNER and package.json.
#
# Context:
#   Sourced by run-tests.sh.
#
# Usage:
#   resolve_test_command TEST_COMMAND TEST_COMMAND_DESC
#   bash -c "$TEST_COMMAND"
#
# API:
#   resolve_test_command
#       → sets TEST_COMMAND and TEST_COMMAND_DESC; echos nothing; returns 0
#
# Notes:
#   Uses _detect_pkg_manager (pnpm → yarn → npm fallback).
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (follows run-tests.sh)
# Last Modified: 16-08-2025 by R.G. Melvin
# ----------------------------------------------------------------------

# ❌ must be sourced, not executed
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    echo "This module must be sourced."; exit 99
fi

declare -F log_verbose_ts >/dev/null 2>&1 || log_verbose_ts() { :; }

# Detect a package manager (pnpm → yarn → npm), default npm.
_detect_pkg_manager() {
    command -v pnpm >/dev/null 2>&1 && { echo pnpm; return; }
    command -v yarn >/dev/null 2>&1 && { echo yarn; return; }
    echo npm
}

resolve_test_command() {
    local out_cmd=$1 out_desc=$2
    local cmd="" desc=""

    case "${TEST_RUNNER:-}" in
        anchor)
            cmd="anchor test --skip-local-validator"
            desc="TEST_RUNNER=anchor specified."
            ;;
        yarn|npm|pnpm)
            cmd="${TEST_RUNNER} test"
            desc="TEST_RUNNER=${TEST_RUNNER} specified."
            ;;
        *)
            local has_test=""
            if command -v jq >/dev/null 2>&1; then
                if jq -e '.scripts.test? and .scripts.test != ""' package.json >/dev/null 2>&1; then
                    has_test=1
                fi
            else
                if [[ -f "package.json" ]] && grep -qE '"test"[[:space:]]*:' package.json; then
                    has_test=1
                fi
            fi

            if [[ -n "$has_test" ]]; then
                local PM
                PM="$(_detect_pkg_manager)"
                [[ "${VERBOSE:-false}" == "true" ]] && log_verbose_ts "🧰 Detected package manager: $PM"
                cmd="$PM test"
                desc="Detected test script in package.json; using $PM"
            else
                cmd="anchor test --skip-local-validator"
                desc="No test runner specified or test script missing. Defaulting to anchor test."
            fi
            ;;
    esac

    # Assign back to caller's variables (portable; works on Bash 3.2)
    printf -v "$out_cmd" '%s' "$cmd"
    printf -v "$out_desc" '%s' "$desc"
}
