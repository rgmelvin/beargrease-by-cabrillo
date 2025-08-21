#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 logging.sh - Beargrease Shared Logging Functions
# ----------------------------------------------------------------------
# Provides standardized logging functions for all Beargrease scripts.
# Designed for modular sourcing to keep scripts clean and maintainable.
#
# Beargrease Logging Directive (2025-07-10)
# ----------------------------------------------------------------------
#
# Usage:
#   source scripts/shared/logging.sh
#
# Notes:
#   This script is intended to be sourced, not executed directly.
#
# ----------------------------------------------------------------------

# Prevent direct execution (use shared exit codes)
# shellcheck source=./exit_codes.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/exit_codes.sh"
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "❌ This script is a shared module and must be sourced, not executed directly."
    exit "${EXIT_SHARED_MODULE_DIRECT}"
fi

# Timestamp function (always prints, no newline)
# (Optional Switch to ISO-8601 UTC for consistent cross-host logs.)
timestamp() {
  # ISO-8601 UTC (e.g., 2025-08-20T16:22:45Z)
    printf '%s' "$(date '+%Y-%m-%d %H:%M:%SZ')"
}

# Standard log (no timestamp by default for clarity)
log() {
    echo "$@"
}

# Timestamped log
log_ts() {
    printf '%s ' "$(timestamp)"
    printf '%s ' "$@"
    printf '\n'
}

# Verbose log (prints only if VERBOSE=true)
log_verbose() {
    if [[ "${VERBOSE:-false}" == true ]]; then
      log "$@"
    fi
}

# Verbose log with timestamp
log_verbose_ts() {
    if [[ "${VERBOSE:-false}" == true ]]; then
      log_ts "$@"
    fi
}

# Multi-line block log (no timestamp to keep clean)
log_block() {
  cat -
}

# Multi-line block log with timestamp prefix on each line
log_block_ts() {
    while IFS= read -r line; do
      log_ts "$line"
    done
}

# Verbose multi-line block log
log_block_verbose() {
    if [[ "${VERBOSE:-false}" == true ]]; then
      cat -
    fi
}

# Verbose multi-line block log with timestamp
log_block_verbose_ts() {
    if [[ "${VERBOSE:-false}" == true ]]; then
      while IFS= read -r line; do
        log_ts "$line"
      done
    fi
}

# ----------------------------------------------------------------------
# 📄 Utility: Surface captured test output location (if verbose mode)
# ----------------------------------------------------------------------

print_test_log_location() {
  if [[ -n "${BEARGREASE_TEST_OUTPUT_FILE:-}" ]]; then
    log_ts "📄 Full test logs captured at: $BEARGREASE_TEST_OUTPUT_FILE"
  fi
}
