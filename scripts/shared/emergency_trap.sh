#!/usr/bin/env bash
# shellcheck shell=bash

# ----------------------------------------------------------------------
# 🐻 Beargrease Helper: emergency_trap.sh
# ----------------------------------------------------------------------
# Purpose:
#   Install a trap that runs emergency shutdown on unexpected exits,
#   while preserving original exit codes and honoring --no-emergency-shutdown
#   for wait-for-program (121) failures.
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
# Conventional signal exit statuses (128+signal)
# HUP=129, INT=130, QUIT=131, TERM=143
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (follows run-tests.sh)
# Last Modified: 16-08-2025
# ----------------------------------------------------------------------

install_emergency_trap() {
    local emergency_script="${1-}"
    readonly emergency_script

    if [[ -z "$emergency_script" ]]; then
        log_ts "⚠️ install_emergency_trap called with empty path; skipping."
        return 0
    fi

    # Prevent double-install if this file is sourced twice or the function is called again.
    if [[ "${BG_EMERGENCY_TRAP_INSTALLED:-0}" == "1" ]]; then
        return 0
    fi

    __bg_emergency_cleanup() {
        local exit_code=$?
        local reason="${1-EXIT}"; shift || true
        local script_path="${1-}"
        
        trap - EXIT INT TERM HUP QUIT      # prevent re-entry if the emergency script exits or signals fire again

        if [[ "$reason" == "EXIT" ]]; then
            if [[ $exit_code -eq 0 ]] \
                || [[ "$exit_code" -eq "${EXIT_HELP_DISPLAYED:-33}" ]] \
                || [[ "$exit_code" -eq "${EXIT_VERSION_DISPLAYED:-34}" ]]; then
                return
            fi
            if [[ ${NO_EMERGENCY_SHUTDOWN:-false} == "true" \
                && $exit_code -eq ${EXIT_WAIT_FOR_PROGRAM_FAILURE:-121} ]]; then
                log_ts "ℹ️ Skipping emergency cleanup ( --no-emergency-shutdown set, exit $exit_code)."
                return
            fi
        else
            # Signal path → force cleanup even if $? was 0
            case "$reason" in
                INT)    exit_code=130 ;;
                HUP)    exit_code=129 ;;
                QUIT)   exit_code=131 ;;
                TERM)   exit_code=143 ;;
                *)      exit_code=128 ;;
            esac
        fi

        log_ts "🚨 Emergency cleanup triggered (${reason}, exit code $exit_code)."
        if [[ -n "$script_path" && -x "$script_path" ]]; then
            # Pass original exit via env; pass ARGS only if set (safe under set -u)
            BG_ORIGINAL_EXIT_CODE="$exit_code" "$script_path" ${ARGS+"${ARGS[@]}"} || log_ts "⚠️ Emergency script exited non-zero"
        else
            log_ts "⚠️ Emergency script not found or not executable: ${script_path:-<empty>}"
        fi

        # If invoked from a signal trap, terminate now with the mapped code.
        if [[ "$reason" != "EXIT" ]]; then
            exit "$exit_code"
        fi
    }

    # shellcheck disable=SC2064
    trap "__bg_emergency_cleanup EXIT '$emergency_script'" EXIT
    trap "__bg_emergency_cleanup INT '$emergency_script'" INT
    trap "__bg_emergency_cleanup TERM '$emergency_script'" TERM
    trap "__bg_emergency_cleanup HUP '$emergency_script'" HUP
    trap "__bg_emergency_cleanup QUIT '$emergency_script'" QUIT
    BG_EMERGENCY_TRAP_INSTALLED=1
    return 0
}

# Public helper: disarm the emergency trap (used when the validator is intentionally kept running)
disarm_emergency_trap() {
    trap - EXIT INT TERM HUP QUIT
    BG_EMERGENCY_TRAP_INSTALLED=0
}