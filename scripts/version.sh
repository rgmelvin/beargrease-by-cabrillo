#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 version.sh - Beargrease Version Info Script
# ----------------------------------------------------------------------
#
# PURPOSE:
#    - Displays Beargrease version banner from VERSION file.
#    - Optionally shows recent CHANGELOG entries.
#
# USAGE CONTEXT:
#    - Used in CI metadata, local diagnostics, and audit trails.
#    - Compatible with both local and CI environments.
#
# ❗ LOCAL-AND-CI COMPATIBLE. No environment restrictions.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-10)
#
# ----------------------------------------------------------------------
#
# Usage:
#   beargrease/scripts/version.sh [--verbose] [--help]
#
# Options:
#   --verbose   Enables detailed diagnostic outpput.
#   --help      Displays this help message and exits.
#
# ----------------------------------------------------------------------
#
# Exit Code Reference:
#  0    - Success
#  50   - VERSION file missing
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🪜 Bootstrap Logging for Early Output
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SHARED_DIR="$SCRIPT_DIR/shared"
source "$SHARED_DIR/fallback_log_verbose_ts.sh"

log_debug_bootstrap_ts "📁 SCRIPT_DIR: $SCRIPT_DIR"

# ----------------------------------------------------------------------
# 🧩 Shared Modules (CLI, Logging, Version)
# ----------------------------------------------------------------------

source "$SHARED_DIR/logging.sh"
source "$SHARED_DIR/parse_cli.sh"
source "$SHARED_DIR/check_dependencies.sh"
source "$SHARED_DIR/version_metadata.sh"

# ----------------------------------------------------------------------
# 📝 CLI Flags Parsing
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"
handle_help_and_version

# ----------------------------------------------------------------------
# 📝 Flush any early bootstrap logs if verbose mode is enabled
# ----------------------------------------------------------------------

if [[ "$VERBOSE" == "true" ]]; then
  flush_debug_bootstrap_logs
fi

# ----------------------------------------------------------------------
# 📝 Dependency Check - Ensure required commands are available
# ----------------------------------------------------------------------

check_dependencies cat head sed

# ----------------------------------------------------------------------
# 📄 Path Resolution
# ----------------------------------------------------------------------

PROJECT_NAME="Beargrease"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
CHANGELOG_FILE="$PROJECT_ROOT/CHANGELOG.md"

# ----------------------------------------------------------------------
# 🚨 Fail If Version Metadata Is Unavailable
# ----------------------------------------------------------------------

if [[ -z "${BEARGREASE_VERSION:-}" || "${BEARGREASE_VERSION}" == "UNKNOWN" ]]; then
  log_ts "❌ VERSION metadata not found or unreadable."
  log_block <<EOF
💡 NEXT STEPS:
  1. Ensure the VERSION file exists at: $PROJECT_ROOT/VERSION
  2. Retry this script:
      ./scripts/version.sh
EOF
  exit 50
fi

# ----------------------------------------------------------------------
# 🎨 Display Version Banner
# ----------------------------------------------------------------------

log
log "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
log "┃ 🐻 $PROJECT_NAME Version: $BEARGREASE_VERSION"
log "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
log

# ----------------------------------------------------------------------
# 📝 Display Recent CHANGELOG Entries (if available)
# ----------------------------------------------------------------------

if [[ -f "$CHANGELOG_FILE" ]]; then
  log_ts "📝 Latest changelog entries:"
  log
  head -n 10 "$CHANGELOG_FILE" | sed 's/^/  /' | while read -r line; do
    log "$line"
  done
else
  log_ts "⚠️ No CHANGELOG.md found at: $CHANGELOG_FILE"
fi

# ----------------------------------------------------------------------
# ✅ Completion
# ----------------------------------------------------------------------

log
log_ts "✅ [$(basename "$0")] completed successfully. Version info displayed."
exit 0
