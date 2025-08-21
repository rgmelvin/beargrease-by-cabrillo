#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 version_metadata.sh - Load Beargrease Version String
# ----------------------------------------------------------------------
#
# PURPOSE:
#   • Sets the BEARGREASE_VERSION environment variable from the VERSION file.
#   • Used in scripts that need version context without full banner output.
#
# USAGE CONTEXT:
#   • Designed to be sourced (not executed) by other Beargrease scripts.
#   • No CLI parsing, no console output, no side effects.
#
# ❗ SAFE FOR CI AND LOCAL USE
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-17)
# Last Modified: 2025-07-31 by rgmelvin
# ----------------------------------------------------------------------

# Derive root relative to shared/ directory
VERSION_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/VERSION"

if [[ -f "$VERSION_FILE" ]]; then
    BEARGREASE_VERSION="$(<"$VERSION_FILE" tr -d '[:space:]')"
else
    BEARGREASE_VERSION="UNKNOWN"
fi

export BEARGREASE_VERSION
