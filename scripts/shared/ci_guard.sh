#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 ci_guard.sh - Beargrease Shared CI Guard
# ----------------------------------------------------------------------
#
# Prevents accidental execution of local-only scripts in CI environments.
# Designed for modular sourcing to keep scripts clean and maintainable.
#
# Beargrease CI Directive (2025-07-16)
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#   0   - CI guard triggered (intentional skip)
#   99  - Sourcing guard triggered (script executed directly)
#
# ----------------------------------------------------------------------
#
# Usage:
#   source scripts/shared/ci_guard.sh
#   ci_guard script-name.sh
#
# ----------------------------------------------------------------------

# Prevent direct execution (use shared exit codes)
# shellcheck source=./exit_codes.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/exit_codes.sh"
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "❌ This script is a shared module and must be sourced, not executed directly."
    exit "${EXIT_SHARED_MODULE_DIRECT}"
fi

ci_guard() {
  local script_name="${1:-unknown-script.sh}"
  # Allow when orchestrated, otherwise skip in CI
  if [[ "${CI:-}" == "true" && "${BG_ORCHESTRATED:-0}" != "1" ]]; then
    log_ts "🏃‍♂️ Skipping $script_name in CI environment (local-only script)."
    # Non-fatal skip by default:
    exit "${EXIT_CI_GUARD}"
  fi
}
