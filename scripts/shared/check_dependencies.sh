#!/usr/bin/env bash
# shellcheck shell=bash

# ----------------------------------------------------------------------
# 🐻 check_dependencies.sh - Beargrease Shared Dependency Check
# ----------------------------------------------------------------------
#
# Provides a standard function to check for required CLI dependencies.
# Designed for modular sourcing to keep scripts clean and maintainable.
#
# Beargrease Dependency Directive (2025-07-16)
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#   36  - Missing dependency detected
#
# ----------------------------------------------------------------------
#
# Usage:
#   source scripts/shared/check_dependencies.sh
#   check_dependencies docker solana jq
#
# ----------------------------------------------------------------------

# Prevent direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "❌ This script is a shared module and must be sourced, not executed directly."
    exit 99
fi

# Exit code fallback (prefer centralized constants if sourced)
: "${EXIT_DEPENDENCY_MISSING:=36}"

__log_ts() {
  if command -v log_ts >/dev/null 2>&1; then
    log_ts "$@"
  else
    echo "$@"
  fi
}

_log_verbose_ts() {
  if command -v log_verbose_ts >/dev/null 2>&1; then
    log_verbose_ts "$@"
  fi
}

_log_block() {
  if command -v log_block >/dev/null 2>&1; then
    log_block "$@"
  else
    # simple fallback block
    printf '%s\n' "$@"
  fi
}

check_dependencies() {
    local missing=()

    for dep in "$@"; do
      case "$dep" in
        tsx)
          # Accept either:
          # 1) global "tsx" on PATH, or
          # 2)"npx" present AND a local node_modules/.bin/tsx exists (project devDependency)
          if command -v tsx >/dev/null 2>&1; then
            _log_verbose_ts "✅ Dependency check passed: tsx (global)"
          elif command -v npx >/dev/null 2>&1 && [[ -n "${PROJECT_ROOT:-}" && -x "$PROJECT_ROOT/node_modules/.bin/tsx" ]]; then
            _log_verbose_ts "✅ Dependency check passed: tsx (via npx + local node_modules/.bin)"
          else
            missing+=("tsx")
          fi
          ;;
        *)
          if command -v "$dep" >/dev/null 2>&1; then
            _log_verbose_ts "✅ Dependency check passed: $dep"
          else
            missing+=("$dep")
          fi
          ;;
      esac
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
      log_ts "❌ Missing required dependencies: ${missing[*]}"
      log_block <<EOF
💡 NEXT STEPS:
  1. Install each missing dependency using your package manager (e.g., apt, brew):
EOF

      for dep in "${missing[@]}"; do
        log "     - $dep"
      done

      log_block <<EOF
  2. Ensure local project dependencies are installed if applicable:
        nmpm install    # or: yarn, pnpm i, etc.

  3. Retry the script after installing the missing dependencies.
EOF

     exit "$EXIT_DEPENDENCY_MISSING"
  fi
}
