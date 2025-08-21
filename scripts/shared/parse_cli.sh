#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 parse_cli.sh - Beargrease Shared CLI Flag Parsing
# ----------------------------------------------------------------------
# Public API (call from your script, after sourcing this file):
#
#   parse_standard_cli_flags "$@"
#   handle_help_and_version
#
# Exports:
#   VERBOSE, NON_INTERACTIVE, SHOW_VERSION, SHOW_HELP, SKIP_DIAGNOSTICS, NO_BACKUP, NO_EMERGENCY_SHUTDOWN
#   ARGS (positional args with std flags stripped)
#   SLEEP_SECONDS   (if set via --sleep <N>)
#   LOG_FILE        (if set via --log-tests <filename>)
#   BEARGREASE_TEST_OUTPUT_FILE (back-compat mirror of LOG_FILE)
#
# Also sets:
#     BEARGREASE_BOOTSTRAP_VERBOSE=true   if --verbose is passed
#
# ----------------------------------------------------------------------
#
# Exit Code Conventions (returned from handle_help_and_version; defined in exit_codes.sh):
#   EXIT_SUCCESS             (0) - No early exit requested
#   EXIT_HELP_DISPLAYED     (33) - Help printed; caller should exit with this
#   EXIT_VERSION_DISPLAYED  (34) - Version printed; caller should exit with this
# Parser error on unknown option:
#   EXIT_UNKNOWN_OPTION       (1)
#
# ----------------------------------------------------------------------

# Prevent direct execution
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    echo "❌ This script is a shared module and must be sourced, not executed directly."
    exit 99
fi

# ----------------------------------------------------------------------
# 📛 Exit codes: source centralized constants (with safe fallback)
# ----------------------------------------------------------------------
# Allow callers to override where exit_codes.sh lives by setting EXIT_CODES_PATH.
# Default: next to this file.
#
# ----------------------------------------------------------------------
EXIT_CODES_PATH="${EXIT_CODES_PATH:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/exit_codes.sh}"

# shellcheck source=./exit_codes.sh
if [[ -f "$EXIT_CODES_PATH" ]]; then
  . "$EXIT_CODES_PATH"
else
  # Fallback so this module remains usable even if exit_codes.sh is not present.
  : "${EXIT_SUCCESS:=0}"              # explicit success
  : "${EXIT_HELP_DISPLAYED:=33}"
  : "${EXIT_VERSION_DISPLAYED:=34}"
  : "${EXIT_UNKNOWN_OPTION:=1}"
fi

# ----------------------------------------------------------------------
# 🧮 Defaults (safe for `set -u`)
# ----------------------------------------------------------------------

: "${BEARGREASE_BOOTSTRAP_VERBOSE:="false"}"

VERBOSE=false
NON_INTERACTIVE=false
SHOW_VERSION=false
SHOW_HELP=false
SKIP_DIAGNOSTICS=false
NO_BACKUP=false
NO_EMERGENCY_SHUTDOWN=false
AUTO_WALLET=false

SLEEP_SECONDS=""
LOG_FILE=""
BEARGREASE_TEST_OUTPUT_FILE=""
RPC_ATTEMPTS=""
RPC_SLEEP=""

ARGS=()

PARSE_NEXT_AS_SLEEP_SECONDS=false
PARSE_NEXT_AS_LOG_FILE=false
PARSE_NEXT_AS_RPC_ATTEMPTS=false
PARSE_NEXT_AS_RPC_SLEEP=false

# ----------------------------------------------------------------------
# 🧰 Helpers
# ----------------------------------------------------------------------

_err() {
  if command -v log_ts >/dev/null 2>&1; then
    log_ts "$@"
  else
    echo "$@"
  fi
}

_show_help() {
  local caller="${1:-$0}"

  if grep -q "^# === HELP START ===" "$caller"; then
    awk '
      /^# === HELP START ===/ { in_block=1; next}
      /^# === HELP END ===/ { in_block=0; exit}
      in_block { sub(/^# ?/, ""); print }
    ' "$caller"
  else
    # Fallback: print all header comments at the top
    awk '/^#/ { sub(/^# ?/, ""); print; next } !/^#/ { exit }' "$caller"
  fi
}


_show_version() {
  # Find a sibling version.sh next to the caller
  local caller_dir version_script
  caller_dir="$(cd "$(dirname "${BASH_SOURCE[2]:-${BASH_SOURCE[1]}}")" && pwd)"
  version_script="$caller_dir/version.sh"

  if [[ -x "$version_script" ]]; then
    if [[ "$VERBOSE" == "true" ]]; then
      "$version_script" --verbose
    else
      "$version_script"
    fi
  else
    echo "❌ Cannot locate version.sh at expected path: $version_script"
    echo "💡 Ensure Beargrease is checked out with full script tree intact."
  fi

}

handle_help_and_version() {
  local caller_file
  if command -v realpath >/dev/null 2>&1; then
    caller_file="$(realpath "${BASH_SOURCE[1]:-$0}")"
  else
    caller_file="${BASH_SOURCE[1]:-$0}"
  fi

  if [[ "$SHOW_VERSION" == "true" ]]; then
    _show_version
    return "$EXIT_VERSION_DISPLAYED"
  fi

  if [[ "$SHOW_HELP" == "true" ]]; then
    _show_help "$caller_file"
    return "$EXIT_HELP_DISPLAYED"
  fi

  return "$EXIT_SUCCESS"
}

# ----------------------------------------------------------------------
# 🏁 Main Parser
# ----------------------------------------------------------------------

parse_standard_cli_flags() {
  for arg in "$@"; do
    case "$arg" in
      --verbose)
        VERBOSE=true
        BEARGREASE_BOOTSTRAP_VERBOSE="true"
        # let the fallback bootstrap logger know ASAP
        if declare -f enable_bootstrap_verbose >/dev/null 2>&1; then
          enable_bootstrap_verbose
        fi
        ;;
      --non-interactive)
        NON_INTERACTIVE=true
        ;;
      --version)
        SHOW_VERSION=true
        ;;
      --help)
        SHOW_HELP=true
        ;;
      --log-tests)
        PARSE_NEXT_AS_LOG_FILE=true
        ;;
      --sleep)
        PARSE_NEXT_AS_SLEEP_SECONDS=true
        ;;
      --skip-diagnostics)
        SKIP_DIAGNOSTICS=true
        ;;
      --no-backup)
        NO_BACKUP=true
        ;;
      --no-emergency-shutdown)
        NO_EMERGENCY_SHUTDOWN=true
        ;;
      --rpc-attempts)
        PARSE_NEXT_AS_RPC_ATTEMPTS=true
        ;;
      --rpc-sleep)
        PARSE_NEXT_AS_RPC_SLEEP=true
        ;;
      --auto-wallet)
        AUTO_WALLET=true
        ;;
      -*)
        _err "❌ Unknown option: $arg"
        _err "Use --help to see available options."
        exit "$EXIT_UNKNOWN_OPTION"
        ;;
      *)
        if [[ "$PARSE_NEXT_AS_LOG_FILE" == "true" ]]; then
          LOG_FILE="$arg"
          PARSE_NEXT_AS_LOG_FILE=false
        elif [[ "$PARSE_NEXT_AS_SLEEP_SECONDS" == "true" ]]; then
          SLEEP_SECONDS="$arg"
          PARSE_NEXT_AS_SLEEP_SECONDS=false
        elif [[ "$PARSE_NEXT_AS_RPC_ATTEMPTS" == "true" ]]; then
          RPC_ATTEMPTS="$arg"
          PARSE_NEXT_AS_RPC_ATTEMPTS=false
        elif [[ "$PARSE_NEXT_AS_RPC_SLEEP" == "true" ]]; then
          RPC_SLEEP="$arg"
          PARSE_NEXT_AS_RPC_SLEEP=false
        else
          ARGS+=("$arg")
        fi
        ;;
    esac
  done

  # Back-compat:  mirror LOG_FILE to the legacy var name
  if [[ -n "$LOG_FILE" ]]; then
    BEARGREASE_TEST_OUTPUT_FILE="$LOG_FILE"
  fi

  # Hardened validation for numeric flags
  if [[ -n "$RPC_ATTEMPTS" ]]; then
    if ! [[ "$RPC_ATTEMPTS" =~ ^[1-9][0-9]*$ ]]; then
      _err "❌ Invalid value for --rpc-attempts: '$RPC_ATTEMPTS' (must be an integer ≥ 1)"
      exit "$EXIT_UNKNOWN_OPTION"
    fi
  fi

  if [[ -n "$RPC_SLEEP" ]]; then
    if ! [[ "$RPC_SLEEP" =~ ^[0-9]+$ ]]; then
      _err "❌ Invalid value for --rpc-sleep: '$RPC_SLEEP' (must be an integer ≥ 0 seconds)"
      exit "$EXIT_UNKNOWN_OPTION"
    fi
  fi

  export VERBOSE NON_INTERACTIVE SHOW_VERSION SHOW_HELP SKIP_DIAGNOSTICS NO_BACKUP NO_EMERGENCY_SHUTDOWN
  export SLEEP_SECONDS LOG_FILE BEARGREASE_TEST_OUTPUT_FILE ARGS BEARGREASE_BOOTSTRAP_VERBOSE
  export RPC_ATTEMPTS RPC_SLEEP AUTO_WALLET
}
