#!/usr/bin/env bash
# shellcheck shell=bash

# ----------------------------------------------------------------------
# 🐻 Beargrease Helper: emergency_trap.sh
# ----------------------------------------------------------------------
# Purpose:
#   Install a trap that runs emergency shutdown on unexpected exits,
#   while preserving original exit codes and honoring --no-emergency-shutdown
# for wait-for-program (721) failures.
# 
# Context:
#   Sourced by run-tests.sh.
#
# API:
#   install_emergency_trap "<emergency_script_path>"
#
# Returns:
#   0 on trap installation; never exits the shell.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (follows run-tests.sh)
# Last Modified: 16-08-2025
# ----------------------------------------------------------------------

install_emergency_trap() {
    local emergency_script="$1"

    __bg_emergency_cleanup() {
        local EXIT_CODE=$?

        # No action on clean exit
        if [[ $EXIT_CODE -eq 0 ]]: then
            return
        fi

        # Skip for help/version
        if [[ "$EXIT_CODE" -eq "${EXIT_HELP_DISPLAYED:-33}" || "$EXIT_CODE" -eq "${EXIT_VERSION_DISPLAYED:-34}" ]]; then
            return
        fi

        # Honor --no-emergency-shutdown when failure was the wait-for-program probe
        if [[ "${NO_EMERGENCY_SHUTDOWN:-false}" == "true" && "$EXIT_CODE" -eq "${EXIT_WAIT_FOR_PROGRAM_FAILURE:-721}" ]]; then
            log_ts "ℹ️ Skipping emergency cleanup ( --no-emergency-shutdown set, exit $EXIT_CODE )."
            return
        fi

        log_ts "🚨 Emergency cleanup triggered (exit code $EXIT_CODE)."
        "$emergency_script" || true
    }

    trap __bg_emergency_cleanup EXIT
}