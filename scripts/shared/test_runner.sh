#!/usr/bin/env/ bash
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

resolve_test_command() {
    TEST_COMMAND=""
    TEST_COMMAND_DESC=""

    case "${TEST_RUNNER:-}" in
        anchor)
            TEST_COMMAND="anchor test --skip-local-validator"
            TEST_COMMAND_DESC="TEST_RUNNER=anchor specified."
            ;;
        yarn|npm|pnpm)
            TEST_COMMAND="${TEST_RUNNER} test"
            TEST_COMMAND_DESC="TEST_RUNNER=${TEST_RUNNER} specified."
            ;;
        *)
            if [[ -f "package.json" ]] && [[ "$(jq -r '.scripts.test // empty' < package.json)" != "" ]]; then
                local PM
                PM="$(_detect_pkg_manager)"
                [[ "$VERBOSE" == "true" ]] && log_verbose_ts "🧰 Detected package manager: $PM"
                TEST_COMMAND="$PM test"
                TEST_COMMAND_DESC="Detected test script in packag.json; using $PM"
            else
                TEST_COMMAND="anchor test --skip-local-validator"
                TEST_COMMAND_DESC="No test runner specified or test script missing. Defaulting to anchor test."
            fi
            ;;
    esac
}
