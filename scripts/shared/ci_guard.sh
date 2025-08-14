#!/usr/bin/env bash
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

# Prevent direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "❌ This script is a shared module and must be sourced, not executed directly."
    exit 99
fi

ci_guard() {
  local script_name="${1:-unknown-script.sh}"

  if [[ "${CI:-}" == "true" ]]; then
    log_ts "🏃‍♂️ Skipping $script_name in CI environment."
    exit 0
  fi
}