#!/usr/bin/env bash
set -euo pipefail

# ----------------------------------------------------------------------
# 🐻 Beargrease Test Harness Orchestrator (run-tests.sh)
# ----------------------------------------------------------------------
#
# **Overview:**
# This script orchestrates the **full Beargrease test lifecycle**. It ensures
# that Solana programs can be built, deployed, and tested in a reproducible,
# containerized environment. Both local development and CI pipelines are
# fully supported, with automatic adaptation to the runtime context.
# 
# **Key Responsibilities:**
#   • Perform **preflight safety checks** (validator conflicts, volume integrity)
#   • Launch and manage a **Solana test-validator container** (via Docker)
#   • Verify **validator health** (RPC readiness and `getHealth`)
#   • Build, deploy, and patch **Anchor programs** (including `Anchor.toml`,
#      `lib.rs`, and IDL `metadata.address` updates)
#   • Run **tests** (Anchor or TypeScript) using the configured test strategy
#   • Conduct **diagnostics** (volumes, logs) and **perform cleanup**
#
# **Usage Context:**
#   • Designed as the **primary entry point** for Beargrease test runs.
#   • Safe for both **interactive local use** and **non-interactive CI pipelines**.
#   • Intended to provide **clear, timestamped logging** and actionable
#       diagnostics to aid in troubleshooting.
#
# ❗ **Environment Compatibility:**
#    - Local development (manual runs).
#    - GitHub Actions and other CI/CD environments.
#    - Linux and macOS (GNU coreutils recommended for `readlink -f`).
#    - ⚠️ Some minimal terminals (especially inside CI) may not
#         render emoji output correctly. An emoji-free mode is under
#         consideration for future versions.
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (2025-07-17)
# Last Modified: 2025-07-28 by rgmelvin
#
# ----------------------------------------------------------------------
#
# === HELP START ===
# Usage:
#   ./scripts/run-tests.sh [options]
#
# Options:
#   --help                    Displays this help message and exit.
#   --log-tests <filename>    Tee test output to both console and <filename>.
#   --skip-diagnostics        Skip final pre-test diagnostic verification.
#   --sleep <seconds>         Override validator indexing delay (CI: 40s, local: 2s).
#   --verbose                 Enables detailed diagnostics.
#   --version                 Display Beargrease version and exit.
#   --no-emergency-shutdown   Do not run emergency shutdown if wait-for-program fails.
#   --rpc-attempts <N>        Max attempts for RPC readiness probe (default: 60).
#   --rpc-sleep <seconds>     Sleep between RPC attempts (default: 1s).
#   --auto-wallet             If no local wallet is found, generate .wallet/id.json automatically (local only).
#
# Behavior:
#   • Without --log-tests             Output is streamed to console only.
#   • With --log-tests                Output is streamed and written to <filename> via `tee`.
#   • With  --no-emergency-shutdown   On failure in Step 7.7, exits immediately (no cleanup, validator left running).
#
# Example: 
#   ./beargrease/scripts/run-tests.sh --verbose \
#       --log-tests beargrease-test-output.log
#
# See docs/BeginnerGuide.md for full usage instructions.
# === HELP END ===
# ----------------------------------------------------------------------
# 📛 EXIT CODE CONSTANTS
# ----------------------------------------------------------------------
# Centralized symbolic names for all exit codes used in this script.
# DO NOT use numeric values directly elsewhere in the script.
# ----------------------------------------------------------------------

EXIT_SUCCESS=0                            # Normal completion
EXIT_VALIDATOR_HEALTHCHECK_FAILED=21      # Validator did not become healthy (RPC or getHealth failed)
EXIT_VALIDATOR_CONFLICT=25                # Manually started validator container found
EXIT_UPDATE_PROGRAM_ID_FAILED=705         # update-program-id.sh failed (file write/syntax)
EXIT_WALLET_NOT_FOUND=27                  # No wallet file found in expected locations
EXIT_WALLET_SETUP_FAILED=28               # Wallet setup failure
EXIT_ANCHOR_TOML_MISSING=29               # Anchor.toml not found at expected path
EXIT_SHARED_MODULE_MISSING=31             # Missing shared module or CLI dependency
EXIT_VERSION_METADATA_MISSING=32          # Missing version metadata script or file
EXIT_HELP_DISPLAYED=33                    # --help requested (caller printed help)
EXIT_VERSION_DISPLAYED=34                 # --version requested (caller printed version)
EXIT_DEPENDENCY_MISSING=36                # One or more required CLI tools missing
EXIT_ANCHOR_BUILD_FAILED=701              # anchor build failed (Step 7.1)
EXIT_ANCHOR_DEPLOY_FAILED=702             # anchor deploy failed (step 7.2)
EXIT_ANCHOR_IDL_REFRESH_FAILED=703        # post-deploy anchor build failed (Step 7.2)
EXIT_PROGRAM_VERIFICATION_FAILED=704      # Step 7.5: name/IDL/address verification failed
EXIT_WAIT_FOR_PROGRAM_SCRIPT_MISSING=720  # wait-for-program.ts missing
EXIT_WAIT_FOR_PROGRAM_FAILURE=721         # Script ran, logs not detected in time
EXIT_WAIT_FOR_PROGRAM_SHUTDOWN=722        # Failure → emergency shutdown succeeded
EXIT_EMERGENCY_SHUTDOWN_FAILED=723        # Emergency shutdown ran but failed
EXIT_EMERGENCY_SCRIPT_MISSING=724         # emergency-shutdown.sh missing

# ----------------------------------------------------------------------
# 📖 Exit Code Usage Map (for Reference Only)
# ----------------------------------------------------------------------
# Maps symbolic constants to numeric codes and usage locations.
# Maintainers: update this table as codes are added or reassigned.
# ----------------------------------------------------------------------
# | Constant Name                      | Code | Description                                     |  Step             |
# |------------------------------------|------|-------------------------------------------------|-------------------|
# | EXIT_SUCCESS                       |  0   | All steps completed successfully                |  Global           |
# | EXIT_VALIDATOR_HEALTHCHECK_FAILED  |  21  | Validator failed health check (RPC/ getHealth)  |  [Step 5.2]       |
# | EXIT_VALIDATOR_CONFLICT            |  25  | Manually started validator container found      |  [Step 3.3]       |
# | EXIT_WALLET_NOT_FOUND              |  27  | No wallet found in expected paths               |  [Step 6.2.1]     |
# | EXIT_WALLET_SETUP_FAILED           |  28  | Wallet setup failure                            |  [Step 6.1]       |
# | EXIT_ANCHOR_TOML_MISSING           |  29  | Anchor.toml not found at expected path          |  [Step 6.2.2]     |
# | EXIT_SHARED_MODULE_MISSING         |  31  | Missing shared module or CLI dependency         |  [Step 2.3]       |
# | EXIT_VERSION_METADATA_MISSING      |  32  | Missing version metadata script or file         |  [Step 2.4]       |
# | EXIT_HELP_DISPLAYED                |  33  | --help displayed and exit                       |  [Step 2.5]       |
# | EXIT_VERSION_DISPLAYED             |  34  | --version displayed and exit                    |  [Step 2.5]       |
# | EXIT_DEPENDENCY_MISSING            |  36  | One or more required CLI tools missing          |  [Step 3.4]       |
# | EXIT_ANCHOR_BUILD_FAILED           |  701 | anchor build failed                             |  [Step 7.1]       |
#
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# STEP 1: BOOTSTRAP & EARLY TIMER
# ----------------------------------------------------------------------
# ----------------------------------------------------------------------
# 🪵 Step 1.1: Early Logging Bootstrap
# ----------------------------------------------------------------------
# Provides a minimal fallback log_verbose_ts for early execution.
# ----------------------------------------------------------------------

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
LIB_DIR="$SCRIPT_DIR/shared"  

if ! declare -F log_verbose_ts >/dev/null 2>&1; then
  if [[ -f "$LIB_DIR/fallback_log_verbose_ts.sh" ]]; then
  # shellcheck source=../scripts/shared/fallback_log_verbose_ts.sh
  . "$LIB_DIR/fallback_log_verbose_ts.sh"
  else
    # Fallback: ensures minimal logging before the full environment is sourced
    log_verbose_ts() {
      printf '[%s] %s\n' "$(date -u +'%Y-%m-%dT%H:%M:%SZ')" "$*"
    }
    log_verbose_ts "fallback: inline fallback logging active (file missing)"
  fi
fi

log_verbose_ts "bootstrap: run-tests.sh early logging online"

# ----------------------------------------------------------------------
# 🕒 Step 1.2: Execution Timer Initialization
# ----------------------------------------------------------------------
# SECONDS tracks runtime duration for the summary at script completion
# ----------------------------------------------------------------------

SECONDS=0

# ----------------------------------------------------------------------
# 🧪 STEP 2: PREFLIGHT & DEPENDENCY SETUP
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔖 Step 2.1: Path Detection and Root Resolution
# ----------------------------------------------------------------------
# - Detects and sets project root, script path, and Beargrease root.
# - Required for resolving relative paths in all Beargrease scripts.
# - Compatible with macOS (requires coreutils: 'brew install coreutils').
# ----------------------------------------------------------------------

# Resolve this script's absolute path
if command -v greadlink >/dev/null 2>&1; then
  SCRIPT_PATH="$(greadlink -f "${BASH_SOURCE[0]}")"
elif command -v readlink >/dev/null 2>&1 && readlink -f . >/dev/null 2>&1; then
  SCRIPT_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
else
  log_verbose_ts "⚠️ 'readlink -f' not available. Path resolution may fail."
  SCRIPT_PATH="${BASH_SOURCE[0]}"
fi

# Directories
SCRIPT_DIR="$(cd "$(dirname "$SCRIPT_PATH")" && pwd)"   # Directory containing this script
BEARGREASE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"         # Root of Beargrease (where scripts/ lives)

# Resolve project root: the parent of beargrease/, unless user explicitly set PROJECT_ROOT
if [[ -n "${PROJECT_ROOT:-}" ]]; then
  PROJECT_ROOT="$(cd "$PROJECT_ROOT" && pwd)"
else
  CANDIDATE="$(cd "$BEARGREASE_ROOT/.." && pwd)"
  if [[ -f "$CANDIDATE/Anchor.toml" ]]; then
    PROJECT_ROOT="$CANDIDATE"
  else
    log_ts "❌ Could not find Anchor.toml at expected project root: $CANDIDATE/anchor.toml"
    log_ts "   Beargrease expects Anchor.toml in the parent of beargrease/."
    exit $EXIT_ANCHOR_TOML_MISSING
  fi
fi

# ----------------------------------------------------------------------
# 🧭 Step 2.2: Script Path Constants
# ----------------------------------------------------------------------
# - Defines reusable variables for commonly invoked Beargrease scripts.
# - Ensures path consistency throughout lifecycle.
# - Improves clarity in error reporting and logging.
# ----------------------------------------------------------------------

SCRIPTS_DIR="$BEARGREASE_ROOT/scripts"    # For invoking Beargrease subtools

DIAG_SCRIPT="$SCRIPTS_DIR/diagnose-validator.sh"
EMERGENCY_SCRIPT="$SCRIPTS_DIR/emergency-shutdown.sh"
FUND_WALLETS_SCRIPT="$SCRIPTS_DIR/fund-wallets.sh"
INITIALIZE_WALLET_SCRIPT="$SCRIPT_DIR/init-wallet.sh"
PREVALIDATOR_CHECK_SCRIPT="$SCRIPTS_DIR/preflight-validator-check.sh"
UPDATE_ID_SCRIPT="$SCRIPTS_DIR/update-program-id.sh"
VOLUME_CLEANUP_SCRIPT="$SCRIPTS_DIR/cleanup-validator-volumes.sh"
WALLET_CLEANUP_SCRIPT="$SCRIPTS_DIR/cleanup-wallet.sh"
WAIT_FOR_PROGRAM_SCRIPT="$SCRIPTS_DIR/wait-for-program.ts"
WAIT_FOR_VALIDATOR_SCRIPT="$SCRIPTS_DIR/wait-for-validator.sh"

DOCKER_DIR="$BEARGREASE_ROOT/docker"	  # For invoking Beargrease Docker tools

START_VALIDATOR_SCRIPT="$DOCKER_DIR/start-validator.sh"
VALIDATOR_SHUTDOWN_SCRIPT="$DOCKER_DIR/shutdown-validator.sh"

# ---- Shared helper: package manager detection (available to all steps)
if ! declare -F _detect_pkg_manager >/dev/null 2>&1; then
  _detect_pkg_manager() {
    local root="${PROJECT_ROOT:-$PWD}"
    if [[ -f "$root/pnpm-lock.yaml" ]] && command -v pnpm >/dev/null 2>&1; then
      printf '%s\n' pnpm; return 0
    fi
    if [[ -f "$root/yarn.lock" ]] && command -v yarn >/dev/null 2>&1; then
      printf '%s\n' yarn; return 0
    fi
    printf '%s\n' npm; return 0
  }
fi

# ----------------------------------------------------------------------
# 🧩 Step 2.3: Shared Module Sourcing
# ----------------------------------------------------------------------
# - Imports logging, CLI parser, and dependency checks from Beargrease shared modules.
# 
# Exit Code Reference:
#   EXIT_SHARED_MODULE_MISSING  - One or more required shared modules is missing
# ----------------------------------------------------------------------

for SHARED_MODULE in \
  "$BEARGREASE_ROOT/scripts/shared/logging.sh" \
  "$BEARGREASE_ROOT/scripts/shared/parse_cli.sh" \
  "$BEARGREASE_ROOT/scripts/shared/check_dependencies.sh"
do
  if [[ ! -f "$SHARED_MODULE" ]]; then
    echo "[FATAL] Missing shared module: $SHARED_MODULE"
    echo "💡 Ensure Beargrease is checked out correctly and all scripts exist."
    exit $EXIT_SHARED_MODULE_MISSING
  fi
  source "$SHARED_MODULE"
done

# ----------------------------------------------------------------------
# 📝 Step 2.4: Version Metadata Injection
# ----------------------------------------------------------------------
# - Sources version string for use in --version and diagnostics.
#
# Exit Code Reference:
#   EXIT_VERSION_METADATA_MISSING   - version_metadata.sh not found or unreadable
# ----------------------------------------------------------------------

VERSION_METADATA="$BEARGREASE_ROOT/scripts/shared/version_metadata.sh"

if [[ ! -f "$VERSION_METADATA" ]]; then
  log_ts "❌ Missing version metadata script: $VERSION_METADATA"
  log_ts "💡 Ensure VERSION file and version_metadata.sh exist."
  exit $EXIT_VERSION_METADATA_MISSING
fi

source "$VERSION_METADATA"

# Warn if BEARGREASE_VERSION is unset or empty
if [[ -z "${BEARGREASE_VERSION:-}" || "$BEARGREASE_VERSION" == "UNKNOWN" ]]; then
  log_ts "⚠️ BEARGREASE_VERSION is not set. Check scripts/shared/version_metadata.sh and VERSION file."
fi

# ----------------------------------------------------------------------
# 📝 Step 2.5: CLI Flags Parsing and Help Handling
# ----------------------------------------------------------------------
# - Parses --verbose, --help, and --log-tests.
# - Handles early exits for help/ version in a test-observable manner.
#
# Exit Code Reference:
#   EXIT_HELP_DISPLAYED      - Help text shown; script exited
#   EXIT_VERSION_DISPLAYED   - Version info shown; script exited
# ----------------------------------------------------------------------

parse_standard_cli_flags "$@"
handle_help_and_version
HANDLE_EXIT=$?

if [[ "$HANDLE_EXIT" -eq "$EXIT_HELP_DISPLAYED" ]]; then
  log_ts "ℹ️ Help displayed. Exiting with EXIT_HELP_DISPLAYED."
  exit "$EXIT_HELP_DISPLAYED"
elif [[ "$HANDLE_EXIT" -eq "$EXIT_VERSION_DISPLAYED" ]]; then
  log_ts "ℹ️ Version displayed. Exiting with EXIT_VERSION_DISPLAYED."
  exit "$EXIT_VERSION_DISPLAYED"
fi

set -- "${ARGS[@]}"             # Replace $@ with parsed args for remainder of script

log_verbose_ts "Parsed CLI arguments (post-parse): ${ARGS[*]}"

# ----------------------------------------------------------------------
# 📝 STEP 3: VALIDATOR CONFLICT DETECTION & CLEANUP
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🛡️ Step 3.1: Emergency Cleanup Trap
# ----------------------------------------------------------------------
# Ensures that if the script exits unexpectedly, Beargrease performs
# emergency shutdown to clean up the validator container and volumes.
# Prevents orphaned Docker resources and test environment conflicts.
#
# This trap preserves the original failure exit code and does not apply
# a symbolic exit constant, to avoid masking the true root cause of failure.
# ----------------------------------------------------------------------

emergency_cleanup() {
  local EXIT_CODE=$?

  # No action on clean exit
  if [[ $EXIT_CODE -eq 0 ]]; then
    return
  fi

  # Do not run emergency shutdown for intentional, non-error exits
  if [[ "$EXIT_CODE" -eq "${EXIT_HELP_DISPLAYED:-33}" || "$EXIT_CODE" -eq "${EXIT_VERSION_DISPLAYED:-34}"  ]]; then
    return
  fi

  # Honor --no-emergency-shutdown when the failure was the wait-for-program probe (721)
  if [[ "${NO_EMERGENCY_SHUTDOWN:-false}" == "true" && "$EXIT_CODE" -eq "${EXIT_WAIT_FOR_PROGRAM_FAILURE:-721}" ]]; then
    log_ts "ℹ️ Skipping emergency cleanup ( --no-emergency-shutdown set, exit $EXIT_CODE )."
    return
  fi

  # Default: perform emergency cleanup
    log_ts "🚨 Emergency cleanup triggered (exit code $EXIT_CODE)."
    "$EMERGENCY_SCRIPT" || true
}

trap emergency_cleanup EXIT

# ----------------------------------------------------------------------
# 📝 Step 3.2: Version & Environment Diagnostics
# ----------------------------------------------------------------------
# Prints Beargrease version, project paths, and execution context.
# Provides early-stage output to confirm correct directory resolution
# and build environment before proceeding.
# ----------------------------------------------------------------------

if [[ -z "${BEARGREASE_VERSION:-}" || "$BEARGREASE_VERSION" == "UNKNOWN" ]]; then
  log_ts "⚠️ Beargrease version metadata unavailable."
else
  log_ts "🐻 Beargrease Version: $BEARGREASE_VERSION"
fi

log "ℹ️ Use './scripts/run-tests.sh --verbose' to show volume cleanup evidence (Local Mode Only)"
log "📁 Project root: $PROJECT_ROOT"
log "📁 Beargrease root: $BEARGREASE_ROOT"
log ""

# ----------------------------------------------------------------------
# 🛫 Step 3.3: Preflight Validator Safety Check
# ----------------------------------------------------------------------
# Ensures no manually-started validator container is running.
# Detects container conflicts and prevents unsafe test launches.
#
# Exit Code Reference:
#   EXIT_VALIDATOR_CONFLICT   - A conflicting validator container was detected.
# ----------------------------------------------------------------------

log_ts "🔍 Running validator preflight check..."
"$PREVALIDATOR_CHECK_SCRIPT" "${ARGS[@]}"
PREVALIDATOR_EXIT=$?

if [[ $PREVALIDATOR_EXIT -ne 0 ]]; then
  log_ts "🛑 Preflight validator check failed (exit code: $PREVALIDATOR_EXIT)"
  log_block <<EOF
💡 NEXT STEPS:
    1. Check if a validator is already running:

        docker ps | grep solana-test-validator

    2. Stop any manually started validators:

        docker stop solana-test-validator

    3. Re-run this script:

        ./scripts/run-tests.sh
EOF
  exit $EXIT_VALIDATOR_CONFLICT
fi

# ----------------------------------------------------------------------
# 📝 Step 3.4: Dependency Check - Ensure Required Commands Are Available
# ----------------------------------------------------------------------
# Performs a top-level dependency check here, even though individual
# Beargrease scripts perform their own checks.
#
# This ensures that all critical tools are available **before starting the test run**.
# It prevents wasted time by failing early if a developer environment is misconfigured.
#
# ✅ Checked Tools:
#    - jq       : JSON parsing (used for IDL and package.json verification)
#    - docker   : Solana validator container lifecycle management
#    - curl     : RPC health checks and validator readiness probes
#    - sed      : Wallet injection and file patching
#    - anchor   : build, deploy, and test orchestration
#    - tee      : Optional CLI output piping (e.g. --log-tests)
#    - solana   : CLI client for configuration and keypair handling
#    - node     : Required for ESM-based TypeScript tests
#   (tsx is resolved via `npx tsx` and is soft-checked below.)
#
# Exit Code Reference:
#   EXIT_DEPENDENCY_MISSING - One or more required CLI tools not found in PATH
# ----------------------------------------------------------------------

check_dependencies jq docker curl sed anchor tee solana node

# Soft check for tsx: we use `npx tsx`, so a global binary is not required.
# If neither PATH nor a local install is present, log a heads-up (no-fail).
if ! command -v tsx >/dev/null 2>&1 && [[ ! -x "$PROJECT_ROOT/node_modules/.bin/tsx" ]]; then
  log_ts "ℹ️ tsx not found on PATH or in node_modules/.bin - proceeding with npx."
  log_ts "   For faster/offline runs, add it to devDependencies: npm i -D tsx"
fi

# If auto-create a wallet, make sure solana-keygen is available
if [[ "$AUTO_WALLET" == "true" ]]; then
  check_dependencies solana-keygen
fi

# ----------------------------------------------------------------------
# 🛡️ Step 3.5: CI Guard (Not Required)
# ----------------------------------------------------------------------
# This script is CI-aware and adjusts behavior automatically.
# No CI guard is required, runs in both local and CI environments
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 📝 Step 3.6: Test Result Handling Configuration
# ----------------------------------------------------------------------
# - Captures the user test runner exit code.
# - Optionally outputs test results to BEARGREASE_TEST_OUTPUT_FILE.
# - Ensures Beargrease exits with the same code as the test suite.
# - If --log-tests is used, BEARGREASE_TEST_OUTPUT_FILE is set by parse_cli.sh
# ----------------------------------------------------------------------

BEARGREASE_TEST_OUTPUT_FILE="${BEARGREASE_TEST_OUTPUT_FILE:-}"
TEST_EXIT_CODE=0

# ----------------------------------------------------------------------
# 📝 Step 3.7: Log Transition from Preflight to Main Logic Flow
# ----------------------------------------------------------------------
# Marks the successful end of preflight checks and announces the start
# of the full Beargrease test harness lifecycle.
# ----------------------------------------------------------------------

log
log_ts "✅ Preflight complete."
log "🐻 Beargrease Test Harness: Start → Validate → Test → Shutdown"
log

# ----------------------------------------------------------------------
# 📝 STEP 4: VERBOSE MODE DIAGNOSTICS (OPTIONAL)
# ----------------------------------------------------------------------
# Runs extended pre-launch diagnostics only in:
#   • Local mode (not CI)
#   • When the --verbose flag is explicitly passed
#
# Uses the `VERBOSE` variable set by parse_cli.sh, not manual flag parsing.
# ----------------------------------------------------------------------

if [[ -z "${CI:-}" && "$VERBOSE" == "true" ]]; then
  log
  log_ts "🧪 Running extended validator diagnostics (verbose mode)"
  log_ts "____________________________________________________________"

  "$DIAG_SCRIPT" --verbose  # Verbose mode only

  log_ts "____________________________________________________________"
  log_ts "✅ Extended diagnostics complete."
  log
else
  log_ts "ℹ️ Skipping extended diagnostics (CI mode or --verbose not set)."
  log ""
fi

# ----------------------------------------------------------------------
# STEP 5: VALIDATOR STARTUP & HEALTH CHECK
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🚀 Step 5.1: Start Validator Container
# ----------------------------------------------------------------------
# Launches the Solana validator container via Beargrease's
# start-validator.sh script, which manages Docker lifecycle.
#
# Exit Code Reference (passed through from start-validator.sh):
#   • 21  - Validator health check failure
#   • 52  - Docker down failure
#   • 53  - Docker up failure
# ----------------------------------------------------------------------

log_ts "🔧 Launching Solana validator container (solana-test-validator) via Docker..."

"$START_VALIDATOR_SCRIPT"
START_VALIDATOR_EXIT=$?

if [[ $START_VALIDATOR_EXIT -ne 0 ]]; then
  log_ts "🛑 Solana validator container failed to start. Exit code: $START_VALIDATOR_EXIT"

  log_block <<EOF
💡 NEXT STEPS:
    1. Inspect Docker logs for error output:
        docker logs solana-test-validator

    2. Run $EMERGENCY_SCRIPT to ensure a clean state.

    3. Retry this script after resolving container issues.
EOF
  # Exit with the exact error code from start-validator.sh (preserves source of failure)
  exit $START_VALIDATOR_EXIT
fi

log_ts "✅ Solana validator container started successfully."

# ----------------------------------------------------------------------
# ⏳ Step 5.2: Wait for Validator Readiness (with immediate failure handling)
# ----------------------------------------------------------------------
# Runs wait-for-validator.sh to ensure RPC and getHealth readiness.
# Fails early if validator is unresponsive or misconfigured.
#
# On failure:
#   - Performs emergency shutdown.
#   - Provides port diagnostics and retry guidance.
#
# Exit Code Reference:
#   21  - Validator failed health check (RPC or getHealth unavailable).
# ----------------------------------------------------------------------

log_ts "⏳ Waiting for validator readiness..."
# Ask wait-for-validator.sh to print the exact resolved tuning (flags/env/defaults), then log it
if TUNE_LINE="$(BEARGREASE_PRINT_TUNING_LINE=1 "$WAIT_FOR_VALIDATOR_SCRIPT" 2>/dev/null)"; then
  [[ -n "$TUNE_LINE" ]] && log_verbose_ts "$TUNE_LINE"
fi

"$WAIT_FOR_VALIDATOR_SCRIPT"
WAIT_FOR_VALIDATOR_EXIT=$?

if [[ $WAIT_FOR_VALIDATOR_EXIT -ne 0 ]]; then
  log_ts "🧾 wait-for-validator.sh exited with code: $WAIT_FOR_VALIDATOR_EXIT"
  log_ts "🛑 Validator failed health check. Triggering emergency shutdown..."

  "$EMERGENCY_SCRIPT" "${ARGS[@]}"
  EMERGENCY_SHUTDOWN_EXIT=$?

  log_ts "ℹ️ Emergency shutdown completed (exit code: $EMERGENCY_SHUTDOWN_EXIT)"

  log_block <<EOF
💡 NEXT STEPS:
    1. Inspect validator logs:
          docker logs solana-test-validator

    2. Check for port conflicts on 8899 and 8900:
          lsof -i :8899 -sTCP:LISTEN
          lsof -i :8900 -sTCP:LISTEN

       If you see a process using these ports, stop it with:
          kill -9 <PID>

      Replace <PID> with the actual process ID shown in the output.

    3. Retry this script:
        ./scripts/run-tests.sh
EOF

  log_ts "❌ Validator did not become healthy. Exiting with code 21."
  exit $EXIT_VALIDATOR_HEALTHCHECK_FAILED
fi

log_ts "✅ Validator is healthy. Proceeding with tests..."

# ----------------------------------------------------------------------
# STEP 6: WALLET SETUP
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔑 Step 6.1: Initialize Wallet (Decode CI Secret)
# ----------------------------------------------------------------------
# Runs init-wallet.sh to set up the deploy wallet.
#
# - In CI: Decodes base64 secret into .wallet/id.json
# - Locally: Uses .ledger/test-user.json or a copy in .wallet/id.json.
#
# Fails fast on error to prevent downstream keypair or config issues.
#
# Exit Code Reference:
#   28  - Wallet setup failure (init-wallet.sh failed)
# ----------------------------------------------------------------------

"$INITIALIZE_WALLET_SCRIPT"
INIT_WALLET_EXIT=$?

if [[ $INIT_WALLET_EXIT -ne 0 ]]; then
  log_ts "🛑 Wallet initialization failed (exit code: $INIT_WALLET_EXIT)."
  exit $EXIT_WALLET_SETUP_FAILED
fi

# ----------------------------------------------------------------------
# 💼 Step 6.2: Configure Wallet Environment and Anchor.toml
# ----------------------------------------------------------------------
# Sets ANCHOR_WALLET and ensures Anchor.toml uses the correct wallet.
# Also sets ANCHOR_PROVIDER_URL to target the local validator.
#
# On failure:
#   - Exits with code 28 if no valid wallet file is found.
#   - Exits with code 29 if Anchor.toml is missing or unreadable.
#
# Exit Code Reference:
#   28  - Wallet not found (neither .wallet/id.json nor .ledger/test-user.json)
#   29  - Anchor.toml not found at expected path
# ----------------------------------------------------------------------

# 📂 Step 6.2.0: Ensure that we are in the project root.
cd "$PROJECT_ROOT"

# 🔧 Step 6.2.0.1: Auto-create a local wallet if missing (guarded by --auto-wallet)
# Only in local mode (never in CI). Creates .wallet/id.json if neither an injected
# CI wallet nor a .ledger test wallet is present.
if [[ -z "${CI:-}" && "$AUTO_WALLET" == "true" ]]; then
  # Only generate if neither location already exists
  if [[ ! -f ".wallet/id.json" && ! -f ".ledger/wallets/test-user.json" ]]; then
    log_ts "🔑 --auto-wallet enabled and no wallet found. Creating a local wallet at .wallet/id.json ..."
    mkdir -p ".wallet"
    # Generate without BIP39 passphrase for simple local dev;
    # --silent suppresses mnemonicc output; permissions tightened after.
    if solana-keygen new \
        --no-bip39-passphrase \
        --silent \
        -o ".wallet/id.json"; then
      chmod 600 ".wallet/id.json" || true
      log_ts "✅ Local wallet generated at .wallet/id.json"
    else
      log_ts "❌ Failed to generate local wallet with solana-keygen."
      log_block <<EOF
💡 NEXT STEPS:
    1. Ensure 'solana-keygen' is installed and on your PATH.
        • Try: solana --version
    2. Generate manually as a fallback:
        • mkdir -p .wallet
        • solana-keygen new --no-bip39-passphrase -o .wallet/id.json
    3. Re-run:
       ./scripts/run-tests.sh --auto-wallet
EOF
      exit $EXIT_WALLET_SETUP_FAILED
    fi
  else
    log_ts "ℹ️ --auto-wallet requested but a wallet already exists. Skipping generation."
  fi
fi

# 🗄️ Step 6.2.1: Determine Wallet Path
if [[ -z "${ANCHOR_WALLET:-}" ]]; then
  if [[ -f ".wallet/id.json" && ! -f ".wallet/_was_injected" ]]; then
    export ANCHOR_WALLET="$PROJECT_ROOT/.wallet/id.json"
    log_ts "💼 Using local wallet copy at: $ANCHOR_WALLET"
  elif [[ -f ".ledger/wallets/test-user.json" ]]; then
    export ANCHOR_WALLET="$PROJECT_ROOT/.ledger/wallets/test-user.json"
    log_ts "💼 Using .ledger test wallet: $ANCHOR_WALLET"
  else
    log_ts "❌ No valid ANCHOR_WALLET found"
    log_block <<EOF
📂 Checked the following locations: 
    • .wallet/id.json
    • .ledger/wallets/test-user.json

💡 NEXT STEPS:
    1. Run $INITIALIZE_WALLET_SCRIPT to generate a local test wallet.
    2. Retry this script after wallet initialization.
EOF
    exit $EXIT_WALLET_NOT_FOUND
  fi
else
  log_ts "💼 ANCHOR_WALLET was already set to: $ANCHOR_WALLET"
fi


# 📝 Step 6.2.2: Ensure Anchor.toml has the correct [provider] config (idempotent)
# ❗ PROJECT-ONLY: This modifies the user's project Anchor.toml, not Beargrease's own files

ANCHOR_TOML_PATH="$PROJECT_ROOT/Anchor.toml"

if [[ ! -f "$ANCHOR_TOML_PATH" ]]; then
  log_ts "❌ Anchor.toml not found at expected path: $ANCHOR_TOML_PATH"
  exit $EXIT_ANCHOR_TOML_MISSING
fi

# Read current provider values (if present)
CURRENT_CLUSTER="$(awk '
  BEGIN{inside=0}
  /^[ \t]*\[provider\][ \t]*$/ {inside=1; next}
  inside && /^[ \t]*\[/ {inside=0; next}
  inside && /^[ \t]*cluster[ \t]*=/ {
    gsub(/^[^=]*=[ \t]*"/,""); gsub(/".*$/,""); print; exit
  }
' "$ANCHOR_TOML_PATH")"

CURRENT_WALLET="$(awk '
  BEGIN{inside=0}
  /^[ \t]*\[provider\][ \t]*$/ {inside=1; next}
  inside && /^[ \t]*\[/ {inside=0; next}
  inside && /^[ \t]*wallet[ \t]*=/ {
    gsub(/^[^=]*=[ \t]*"/,""); gsub(/".*$/,""); print; exit
  }
' "$ANCHOR_TOML_PATH")"

# If provider exists and already matches, skip mutation
if grep -qE '^[ \t]*\[provider\][ \t]*$' "$ANCHOR_TOML_PATH" \
  && [[ "$CURRENT_CLUSTER" == "localnet" ]] \
  && [[ "$CURRENT_WALLET" == "$ANCHOR_WALLET" ]]; then
  log_ts "📝 Anchor.toml [provider] already correct. No changes needed."
else
  # Only back up if the file will be changed; only back up once
  [[ -f "${ANCHOR_TOML_PATH}.BAK" ]] || cp -a "$ANCHOR_TOML_PATH" "${ANCHOR_TOML_PATH}.BAK" || true

  if ! grep -qE '^[ \t]*\[provider\][ \t]*$' "$ANCHOR_TOML_PATH"; then
    # No [provider] section → append a fresh one
    cat >> "$ANCHOR_TOML_PATH" <<EOF

[provider]
cluster = "localnet"
wallet = "${ANCHOR_WALLET}"
EOF
    log_ts "📝 Added [provider] with cluster=localnet, wallet=\"${ANCHOR_WALLET}\""
  else
    # Update only inside [provider]
    awk -v w="${ANCHOR_WALLET}" '
    BEGIN { inside=0; seen_wallet=0; seen_cluster=0 }
    /^[ \t]*\[provider\][ \t]*$/ { print; inside=1; seen_wallet=0; seen_cluster=0; next }
    /^[ \t]*\[[^]]+\][ \t]*$/   { if (inside) { if (!seen_cluster) print "cluster = \"localnet\""; if (!seen_wallet) print "wallet = \"" w "\""; inside=0 } ; print; next }
    {
      if (inside) {
        if ($0 ~ /^[[ \t]*cluster[ \t]*=/) { print "cluster = \"localnet\""; seen_cluster=1; next }
        if ($0 ~ /^[ \t]*wallet[ \t]*=/)  { print "wallet = \"" w "\"";     seen_wallet=1;  next }
      }
      print
    }
    END {
      if (inside) {
        if (!seen_cluster) print "cluster = \"localnet\""
        if (!seen_wallet) print "wallet = \"" w "\""
      }
    }' "$ANCHOR_TOML_PATH" > "${ANCHOR_TOML_PATH}.tmp" && mv "${ANCHOR_TOML_PATH}.tmp" "$ANCHOR_TOML_PATH"

    log_ts "📝 Updated [provider] to cluster=localnet, wallet=\"${ANCHOR_WALLET}\""
  fi

  # Sanity-check only if the file was changed
  if ! grep -qE '^[[ \t]*\[provider\][ \t]*$' "$ANCHOR_TOML_PATH"; then
    log_ts "❌ Post-edit check: [provider] block missing; reverting."
    [[ -f "${ANCHOR_TOML_PATH}.BAK" ]] && cp -a "${ANCHOR_TOML_PATH}.BAK" "$ANCHOR_TOML_PATH" || true
    exit $EXIT_ANCHOR_TOML_MISSING
  fi
fi

# 🔌 Step 6.2.3: Set provider URL for Docker-based Solana Validator
# ----------------------------------------------------------------------
# Exports ANCHOR_PROVIDER_URL so that all Anchor CLI and test commands
# target the local test-validator instance.
#
# This must occur *before* build, deploy, or test steps begin.
# Grouped here with wallet config for cohesion and clarity.
# ----------------------------------------------------------------------

export ANCHOR_PROVIDER_URL="http://localhost:8899"
log_ts "🔌 ANCHOR_PROVIDER_URL set to: $ANCHOR_PROVIDER_URL"

# 🔍 Explicit effective endpoint
log_ts "🔍 Effective RPC for Anchor (env override): ${ANCHOR_PROVIDER_URL:-<unset>}"
# Show Solana CLI context
if command -v solana >/dev/null 2>&1; then  
  SOLANA_URL=$(solana config get 2>/dev/null | awk -F': ' '/RPC_URL/{print $2}')
  log_ts "🔍 Solana CLI RPC (solana config): ${SOLANA_URL:-<unknown>}"
fi

# ----------------------------------------------------------------------
# 💰 Step 6.3: Fund Deploy Wallet
# ----------------------------------------------------------------------
# Ensures the deploy/test wallet has sufficient SOL for program deployment,
# rent exemptions, and test transactions.
#
# Uses fund-wallets.sh to:
#   - Airdrop SOL in local mode
#   - Skip funding in CI if pre-funded wallet is injected.
# ----------------------------------------------------------------------

if [[ -n "${CI:-}" ]]; then
  log_ts "💼 CI mode detected. Wallet funding script will no-op if a pre-funded wallet is injected."
else 
  log_ts "💼 Local mode detected. Verifying and airdropping SOL to test wallet if needed."
fi

log_ts "💰 Funding deploy wallet (test-user)..."

"$FUND_WALLETS_SCRIPT"
FUND_WALLETS_EXIT=$?

if [[ $FUND_WALLETS_EXIT -ne 0 ]]; then
  log_ts "❌ fund-wallets.sh failed with exit code: $FUND_WALLETS_EXIT"
  log_block <<EOF
💡 NEXT STEPS:
    1. Ensure that the Solana validator is running at $ANCHOR_PROVIDER_URL:
        • Run: ./scripts/run-tests.sh (this will auto-launch the validator)
        • Or run manually: $START_VALIDATOR_SCRIPT

    2. Check validator health status:
        • Run: $WAIT_FOR_VALIDATOR_SCRIPT

    3. Confirm the test wallet has not hit local faucet limits.
        • Run: solana balance -k "$ANCHOR_WALLET"
        • Run: solana airdrop 5 -k "$ANCHOR_WALLET"

    4. Retry this script:
        ./scripts/run-tests.sh
EOF
  exit $FUND_WALLETS_EXIT
else
  log_ts "✅ Wallet funding complete. Proceeding to build and deploy program."
  log ""
fi

# ----------------------------------------------------------------------
# STEP 7: BUILD & DEPLOY PROGRAM
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔨 Step 7.1: Build Anchor program
# ----------------------------------------------------------------------
# This step performs the following action:
#
#   1. Builds the Anchor program (anchor build).
#   
# Notes:
#   - We deploy to the **Docker container** running solana-test-validator,
#     even though Anchor may label it "localnet".
#   - This is enforced by setting ANCHOR_PROVIDER_URL to localhost:8899.
#
# Exit Code Reference:
#   0   - Success
#   9   - anchor build failed
#
# ----------------------------------------------------------------------

log_ts "🔨 Building Anchor program..."
log_ts "📦 Command: anchor build"

anchor build
BUILD_EXIT=$?

if [[ $BUILD_EXIT -ne 0 ]]; then
  log_ts "❌ anchor build failed with exit code: $BUILD_EXIT"
  log_block << EOF
💡 NEXT STEPS:
    1. Check the build output above for syntax or compiler errors.
    2. Confirm Anchor.toml is valid:
          • provider.cluster = "localnet"
          • wallet = "<correct path to your test wallet>"
    3. Ensure Solana and Anchor CLI tools are installed and on your PATH.
    4. Retry this script after resolving the issue.

🛠️ Run manually to test:
    anchor build
EOF
  exit $EXIT_ANCHOR_BUILD_FAILED
else
  log_ts "✅ Build successful."
fi

# ----------------------------------------------------------------------
# 🚀 Step 7.2: Deploy Anchor Program
# ----------------------------------------------------------------------
# Deploys the compiled Anchor program to the local Solana validator.
#
# All lifecycle actions (build, deploy, test) are routed to:
#   http://localhost:8899
# This enforces container-based testing regardless of Anchor.toml.
#
# Verifies that the deploy wallet:
#   • Is set and readable
#   • Resolves to a valid pubkey
#   • Has sufficient funds
#
# After successful deployment, runs anchor build again to refresh IDL.
# This prepares for:
#   • program ID injection (Step 7.4)
#   • log detection (Step 7.7)
#
# Exit Code Reference:
#   EXIT_WALLET_NOT_FOUND=27
#   EXIT_ANCHOR_DEPLOY_FAILED=702
#   EXIT_ANCHOR_IDL_REFRESH_FAILED=703
#
# ----------------------------------------------------------------------

log_ts "🚀 Step 7.2: Deploy Anchor Program"

log_ts "🔎 Verifying deploy wallet before deployment..."
log "🔑 Wallet path: $ANCHOR_WALLET"

# Ensure wallet file exists and is readable
if [[ ! -r "$ANCHOR_WALLET" ]]; then
  log_ts "❌ Deploy wallet not readable or missing: $ANCHOR_WALLET"
  exit $EXIT_WALLET_NOT_FOUND
fi

# Resolve pubkey and validate
if ! DEPLOY_PUBKEY="$(solana address -k "$ANCHOR_WALLET" 2>/dev/null)"; then
  log_ts "❌ Failed to resolve wallet pubkey via 'solana address'."
  exit $EXIT_WALLET_NOT_FOUND
fi

# Basic base58 sanity check (non-cryptographic)
if [[ ! "$DEPLOY_PUBKEY" =~ ^[1-9A-HJ-NP-Za-km-z]{32,44}$ ]]; then
  log_ts "❌ Wallet pubkey looks invalid: '$DEPLOY_PUBKEY'"
  exit $EXIT_WALLET_NOT_FOUND
fi

log "📬 Wallet pubkey: $DEPLOY_PUBKEY"

# Show current wallet balance for visibility
solana balance -k "$ANCHOR_WALLET" --url "$ANCHOR_PROVIDER_URL"

log_ts "🚀 Deploying program to Solana validator..."
log_ts "📦 Command: anchor deploy"

anchor deploy
DEPLOY_EXIT=$?

if [[ $DEPLOY_EXIT -ne 0 ]]; then
  log_ts "❌ anchor deploy failed with exit code: $DEPLOY_EXIT"
  log_block <<EOF
💡 NEXT STEPS:
    1. Ensure the validator is running and healthy:
        $WAIT_FOR_VALIDATOR_SCRIPT
      
    2. Check whether the wallet has sufficient SOL:
        solana balance -k "$ANCHOR_WALLET"

    3. Retry:
        anchor build && anchor deploy
EOF
  exit $EXIT_ANCHOR_DEPLOY_FAILED
else
  log_ts "✅ Program successfully deployed to local validator."
fi

log_ts "🔁 Refreshing IDL output via anchor build (no functional changes expected)"
log_ts "📦 Command: anchor build"

anchor build
POST_DEPLOY_BUILD_EXIT=$?

if [[ $POST_DEPLOY_BUILD_EXIT -ne 0 ]]; then
  log_ts "❌ anchor build (IDL refresh) failed with exit code: $POST_DEPLOY_BUILD_EXIT"
  log_block <<EOF
💡 NEXT STEPS:
    1. Check the program's source files and Anchor.toml for errors.
    2. Ensure the program compiles cleanly after deployment.

🛠️ Run manually to test:
    anchor build
EOF
  exit $EXIT_ANCHOR_IDL_REFRESH_FAILED
else
  log_ts "✅ IDL refreshed successfully."
fi

# ----------------------------------------------------------------------
# 🕓 Step 7.3: Validator Indexing Delay (CI vs local)
# ----------------------------------------------------------------------
# Pauses execution to give the Solana validator time to index the
# deployed program before probing logs or executing tests.
#
# CI mode:
#   • Defaults to 40 seconds
#
# Local mode:
#   • Defaults to 2 seconds.
#
# Both modes:
#   • --sleep <seconds> overrides the default value.
#
# ----------------------------------------------------------------------

# Validate and sanitize the override
if [[ -n "${SLEEP_SECONDS:-}" && ! "${SLEEP_SECONDS:-}" =~ ^[0-9]+$ ]]; then
  log_ts "⚠️ Invalid --sleep value: '$SLEEP_SECONDS'. Falling back to default."
  SLEEP_SECONDS=""
fi

# Determine fallback default per environment
if [[ -n "${CI:-}" ]]; then
  DEFAULT_SLEEP=40
  log_ts "🧪 CI mode detected."
else
  DEFAULT_SLEEP=2
  log_ts "🧪 Local mode detected."
fi

# Apply override or fallback
EFFECTIVE_SLEEP="${SLEEP_SECONDS:-$DEFAULT_SLEEP}"

log_ts "🕓 Sleeping for ${EFFECTIVE_SLEEP} second(s) to allow validator indexing..."

# Show override instructions (local only)
if [[ -z "${CI:-}" ]]; then
  log_block <<EOF
💡 To override this delay, use:

      ./scripts/run-tests.sh --sleep <seconds>

Example: 

      ./scripts/run-tests.sh --sleep 5
EOF
fi

sleep "$EFFECTIVE_SLEEP"


# ----------------------------------------------------------------------
# ✏️ Step 7.4: Update Program ID in Anchor.toml, lib.rs, and IDL
# ----------------------------------------------------------------------
# Ensures consistency across:
#   • Anchor.toml           [programs.localnet]
#   • lib.rs                declared_id!(...) macro
#   • IDL                   metadata.address field
#
# Required for:
#   - Anchor runtime validation
#   - TypeScript client tests.
#
# This patch is performed in place by:
#   $BEARGREASE_ROOT/scripts/update-program-id.sh
#
# Exit Code Reference:
#   EXIT_UPDATE_PROGRAM_ID_FAILED=705    # update-program-id.sh failed (file write/syntax)
#
# ----------------------------------------------------------------------

log_ts "📝 Patching Anchor.toml, lib.rs, and IDL metadata.address..."

# preflight: guard that update-program-id.sh exists & is executable
if [[ ! -x "$UPDATE_ID_SCRIPT" ]]; then
  log_ts "❌ Missing or non-executable: $UPDATE_ID_SCRIPT"
  exit $EXIT_UPDATE_PROGRAM_ID_FAILED
fi

# Log the exact command for CI/debug transparency
log_ts "📝 Running: $UPDATE_ID_SCRIPT (orchestrated mode)"

BEARGREASE_ORCHESTRATED=1 "$UPDATE_ID_SCRIPT"
UPDATE_ID_EXIT=$?

if [[ $UPDATE_ID_EXIT -ne 0 ]]; then
  log_ts "❌ update-program-id.sh failed with exit code: $UPDATE_ID_EXIT"
  log_block <<EOF
💡 NEXT STEPS:
    1. Review the error output above for syntax or permission errors.
    2. Confirm that the following files exist and are writable:
          • Anchor.toml
          • lib.rs (must include declare_id!(...))
          • target/idl/<your_program>.json
    3. Running manually to isolate the failure:

          $UPDATE_ID_SCRIPT
EOF
  exit $EXIT_UPDATE_PROGRAM_ID_FAILED
else
  log_ts "✅ Program ID patch succeeded."
fi

# ----------------------------------------------------------------------
# 🔍 Step 7.5: Program ID Verification and Diagnostics
# ----------------------------------------------------------------------
# Verifies that:
#   • Program name can be extracted from Anchor.toml
#   • IDL exists at the expected path: target/idl/<program>.json
#   • IDL contains a valid metadata.address field
#
# This sanity check helps catch failures in program ID injection
# or build output prior to log detection (Step 7.7).
#
# Exit Code Reference:
#   EXIT_PROGRAM_VERIFICATION_FAILED=704
#         • Program name not found
#         • IDL file missing
#         • metadata.address missing from IDL
#
# ----------------------------------------------------------------------

log_ts "🔍 Verifying program name and IDL metadata..."

# Extract first key from [programs.localnet] section of Anchor.toml
# Assumes structure:
# [programs.localnet]
# my_program = "..."
PROGRAM_NAME=$(grep -A1 '\[programs.localnet\]' "$ANCHOR_TOML_PATH" | grep -v '\[programs.localnet\]' | cut -d'=' -f1 | xargs)

if [[ -z "$PROGRAM_NAME" ]]; then
  log_ts "❌ Could not determine program name from Anchor.toml."
  log_block <<EOF
💡 NEXT STEPS:
    1. Ensure [programs.localnet] section exists in Anchor.toml.
    2. Confirm the format matches:

        [programs.localnet]
        your_program_name = "..."

    3. If needed, reinitialize with:

        anchor init -name your_program_name

EOF
  exit $EXIT_PROGRAM_VERIFICATION_FAILED
fi

log_ts "📦 Detected program name: $PROGRAM_NAME"

IDL_PATH="$PROJECT_ROOT/target/idl/${PROGRAM_NAME}.json"
log_ts "📄 Expected IDL path: $IDL_PATH"

if [[ ! -f "$IDL_PATH" ]]; then
  log_ts "❌ IDL file not found at expected path."
  log_block <<EOF
💡 NEXT STEPS:
    1. Rebuild the program to regenerate the IDL:

        anchor build

    2. Verify that Cargo.toml and lib.rs define the program correctly.
EOF
  exit $EXIT_PROGRAM_VERIFICATION_FAILED
fi

EMBEDDED_ID=$(jq -r '.metadata.address // empty' "$IDL_PATH")

if [[ -z "$EMBEDDED_ID" ]]; then
  log_ts "❌ IDL metadata.address not set in: $IDL_PATH"
  log_block <<EOF
💡 NEXT STEPS:
    1. Confirm that lib.rs includes a valid declare_id! macro.
    2. Verify that Step 7.4 (update-program-id.sh) completed successfully.
    3. You may inspect the raw IDL manually using:

        jq . "$IDL_PATH"
EOF
  exit $EXIT_PROGRAM_VERIFICATION_FAILED
fi

log_ts "✅ IDL check passed for '$PROGRAM_NAME'. metadata.address = $EMBEDDED_ID"

# ----------------------------------------------------------------------
# 🧪 Step 7.6: Diagnostic Checks Before Wait-for-Program
# ----------------------------------------------------------------------
# These diagnostics are designed to verify consistency and readiness
# before invoking the log-based indexing probe (`wait-for-program.ts`).
#
# Covered checks:
#   • IDL metadata.address    - Must contain a valid programId (authoritative)
#   • Test file               - Should NOT contain static `programId` assignments
#   • Anchor.toml             - [programs.localnet] should match deployed program
#
# Notes:
#   • Uses `jq` for JSON (IDL) to avoid brittle awk JSON parsing.
#   • TOML probe uses a small, block-scoped awk (non-JSON).
#   • Mismatches warn (do not hard-fail). Step 7.4 performs the actual patching. Step 7.5 verifies.
# ----------------------------------------------------------------------

if [[ "${SKIP_DIAGNOSTICS:-false}" == "true" ]]; then
  log_ts "⚙️ Skipping Step 7.6 diagnostics due to --skip-diagnostics flag."
else
  log_ts "🧪 === DIAGNOSTIC: IDL Program ID ==="

  # Inputs expected from earlier steps:
  #   PROGRAM_NAME        e.g., "placebo"
  #   IDL_PATH            e.g., "$PROJECT_ROOT/target/idl/placebo.json"
  #   PROJECT_ROOT        repo root
  #   Optional:
  #   ANCHOR_TOML_PATH    path to Anchor.toml (defaults to ./Anchor.toml below)
  
  _ANCHOR_TOML_FILE="${ANCHOR_TOML_PATH:-Anchor.toml}"

  if [[ ! -f "${IDL_PATH}" ]]; then
    log_ts "❌ IDL not found at expected path: ${IDL_PATH}"
    log_block <<EOF
💡 NEXT STEPS:
    • Rebuild to regenerate the IDL:
        anchor build
    • Verify Step 7.4 succeeded in logs (earlier in this run):
        look for: "✅ Program ID patch succeeded."
    • Verify Step 7.5 succeeded in logs:
        look for: "✅ IDL check passed for '<program>'. metadata.address = <ID>"
    • Confirm the file now exists:
        ${IDL_PATH}
EOF
    # Advisory only - Step 7.5 already hard-failed if IDL was missing
  else
    # 1. Read programId from IDL via jq (authoritative)
    IDL_PROG_ID="$(jq -r '.metadata.address // empty' "${IDL_PATH}" 2>/dev/null || true)"
    if [[ -z "${IDL_PROG_ID}" || "${IDL_PROG_ID}" == "null" ]]; then
      log_ts "❌ Could not read .metadata.address from IDL via jq: ${IDL_PATH}"
      log_block <<EOF
💡 NEXT STEPS:
    • Confirm lib.rs has a valid declare_id!(...).
    • Re-run the patch:
        ${UPDATE_ID_SCRIPT}
    • Verify success in logs:
        "✅ Program ID patch succeeded." then "✅ IDL check passed for '<program>' ..."
    • Inspect raw IDL:
        jq . "${IDL_PATH}"
EOF
    else
      log_ts "📦 IDL Program ID: ${IDL_PROG_ID}"
    fi
  fi

  # 2. (Best-effort) Read programId from lib.rs declare_id!
  LIB_RS_PATH="${PROJECT_ROOT}/programs/${PROGRAM_NAME}/src/lib.rs"
  LIB_RS_PROG_ID=""
  if [[ -f "${LIB_RS_PATH}" ]]; then
    # Make parsing robust to newlines and CRLF by concatenating lines and stripping \r
    LIB_RS_PROG_ID="$(
      awk '
        { gsub(/\r/, ""); buf = buf $0 }
        END { if (match(buf, /declare_id!\s*\(\s*"([1-9A-HJ-NP-Za-km-z]{32,44})"\s*\)\s*;?/, m)) { print m[1] }
        }
      ' "${LIB_RS_PATH}" 2>/dev/null || true
    )"
    if [[ -z "${LIB_RS_PROG_ID}" ]]; then
      FIRST_DECL_LINE="$(grep -n 'declare_id!(' "${LIB_RS_PATH}" 2>/dev/null | head -n1 || true)"
      if [[ -n "$FIRST_DECL_LINE" ]]; then
        log_verbose_ts "📄 declare id! line: ${FIRST_DECL_LINE}"
        LIB_RS_PROG_ID="$(printf '%s\n' "$FIRST_DECL_LINE" | sed -E 's/.*"([1-9A-HJ-NP-Za-km-z]{32,44})".*/\1/')"
      fi
    fi
    if [[ -n "${LIB_RS_PROG_ID}" ]]; then
      log_verbose_ts "📄 lib.rs declare_id!: ${LIB_RS_PROG_ID}"
    else
      log_verbose_ts "📄 lib.rs declare_id! not found or not parseable in: ${LIB_RS_PATH}"
      if command -v grep >/dev/null 2>&1; then
        RAW_DECLARE_LINE="$(grep -nE 'declare_id![ \t]*\(' "${LIB_RS_PATH}" | head -n 1 || true)"
        [[ -n "$RAW_DECLARE_LINE" ]] && log_verbose_ts "🔎 raw: ${RAW_DECLARE_LINE}"
      fi
    fi
  else
    log_verbose_ts "📄 lib.rs not present at: ${LIB_RS_PATH}"
  fi

  # 3. (Best-effort) Read programId from Anchor.toml [programs.localnet]
  TOML_PROG_ID=""
  if [[ -f "${_ANCHOR_TOML_FILE}" ]]; then
    TOML_PROG_ID="$(
      awk -v prog="${PROGRAM_NAME}" '
        BEGIN {
          gsub(/\r/, "", prog)
          gsub(/^[ \t]+|[ \t]+$/, "", prog)
          prog_lc = tolower(prog)
          inblk = 0
        }
        { gsub(/\r$/, "") }
        /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ { inblk=1; next }
        inblk && /^[ \t]*\[[^]]+\][ \t]*([#;].*)?$/                 { inblk=0 }    # allow comments on next section
        inblk {
          line=$0
          sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
          sub(/[ \t]*[#;].*$/, "", line)  # strip inline comments
          if (line == "") next
          if (match(line, /^([A-Za-z0-9_.-]+)[ \t]*=[ \t]*"([^"]+)"/, m)) {
            key=m[1]; val=m[2]
            if (tolower(key) == prog_lc) { print val; exit }
          }
        }
      ' "${_ANCHOR_TOML_FILE}" 2>/dev/null || true
    )"
    if [[ -n "${TOML_PROG_ID}" ]]; then
      log_verbose_ts "📝 Anchor.toml program id: ${TOML_PROG_ID}"
    else
      log_verbose_ts "📝 Anchor.toml program id not found under [programs.localnet] for '${PROGRAM_NAME}'."
      if [[ -f "${_ANCHOR_TOML_FILE}" ]]; then
        awk '
          /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ { inblk=1; next }
          inblk && /^[ \t]*\[[^]]+\][ \t]*$/    { inblk=0 }
          inblk && $0 !~ /^[ \t]*([#;]|$)/      { printf("🔎 raw: %d: %s\n", NR, $0) }
        ' "${_ANCHOR_TOML_FILE}" | while IFS= read -r line; do
          log_verbose_ts "$line"
        done
      fi
    fi
  else
    log_verbose_ts "📝 Anchor.toml not present at: ${_ANCHOR_TOML_FILE}"
  fi

  # 4. Compare (warn only) + 💡 NEXT STEPS
  if [[ -n "${IDL_PROG_ID:-}" && -n "${LIB_RS_PROG_ID:-}" && "${LIB_RS_PROG_ID}" != "${IDL_PROG_ID}" ]]; then
    log_ts "⚠️ Mismatch: IDL (${IDL_PROG_ID}) vs lib.rs (${LIB_RS_PROG_ID}). Step 7.4 should have patched both."
    log_block <<EOF
💡 NEXT STEPS:
    • Re-run the program ID patch:
        ${UPDATE_ID_SCRIPT}
    • Verify success in logs:
        "✅ Program ID patch succeeded." then "✅ IDL check passed for '<program>' ..."
    • Confirm lib.rs contains the expected declare_id! value:
        ${LIB_RS_PATH}
EOF
  fi
  if [[ -n "${IDL_PROG_ID:-}" && -n "${TOML_PROG_ID:-}" && "${TOML_PROG_ID}" != "${IDL_PROG_ID}" ]]; then
    log_ts "⚠️ Mismatch: IDL (${IDL_PROG_ID}) vs Anchor.toml (${TOML_PROG_ID})."
    log_block <<EOF
💡 NEXT STEPS:
    • Re-run the program ID patch:
        ${UPDATE_ID_SCRIPT}
    • Verify success in logs:
        "✅ Program ID patch succeeded." then "✅ IDL check passed for '<program>' ..."
    • Verify [programs.localnet] entry for '${PROGRAM_NAME}' IN:
        ${_ANCHOR_TOML_FILE}
EOF
  fi

  # 5. Check test files for static programId
  log_ts "🧪 === DIAGNOSTIC: Checking for static programId in test file ==="
  TEST_FILE_PATH=""
  for CANDIDATE in \
    "${PROJECT_ROOT}/tests/${PROGRAM_NAME}.test.mts" \
    "${PROJECT_ROOT}/tests/${PROGRAM_NAME}.test.ts" \
    "${PROJECT_ROOT}/tests/${PROGRAM_NAME}.spec.ts" \
    "${PROJECT_ROOT}/tests/${PROGRAM_NAME}.spec.mts"
  do
    if [[ -f "${CANDIDATE}" ]]; then
      TEST_FILE_PATH="${CANDIDATE}"
      break
    fi
  done

  if [[ -f "${TEST_FILE_PATH}" ]]; then
    # Heuristic: look for 'programId' ignoring obvious comment-only lines
    if grep -nE '^[ \t]*[^/].*programId' "${TEST_FILE_PATH}" >/dev/null 2>&1; then
      log_ts "⚠️ Possible static programId reference found in: ${TEST_FILE_PATH}"
      grep -nE '^[ \t]*[^/].*programId' "${TEST_FILE_PATH}" | awk '{print "    "$0}'
      log_block <<EOF
💡 NEXT STEPS:
    • Remove hard-coded programId from tests and let Beargrease inject via IDL.
    • If you must override, ensure it matches the deployed ID:
        ${IDL_PROG_ID:-<unknown>}
    • Verify success in logs:
        "✅ Program ID patch succeeded." then "✅ IDL check passed for '<program>' ..."
    • Re-run:
        ./beargrease/scripts/run-tests.sh --verbose
EOF
    else
      log_ts "✔ No non-comment programId references found in: ${TEST_FILE_PATH}"
    fi
  else
    log_ts "ℹ️ No known test file found under ${PROJECT_ROOT}/tests for '${PROGRAM_NAME}'."
  fi

  # 6. Show [programs.localnet] block (advisory)
  log_ts "🧪 === DIAGNOSTIC: Anchor.toml [programs.localnet] ==="
  LOCALNET_BLOCK="$(
    awk '
      { gsub(/\r$/, "") }       # Remove CR
      BEGIN { inblk=0 }
      /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ { inblk=1; next }
      inblk && /^[ \t]*\[[^]]+\][ \t]*([#;].*)?$/                 { inblk=0 }     #allow comments on next section
      inblk {
        line=$0
        sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
        sub(/[ \t]*[#;].*$/, "", line)    # strip inline comments
        if (line != "") print line
      }
    ' "${_ANCHOR_TOML_FILE}" 2>/dev/null || true
  )"

  if [[ -z "${LOCALNET_BLOCK}" ]]; then
    log_ts "ℹ️ No entries detected under [programs.localnet]."
    log_ts "   (Not fatal; IDL.metadata.address is set. Anchor.toml should remain authoritative.)"
  else
    log_ts "📝 Detected entries under [programs.localnet]:"
    log_block <<<"$LOCALNET_BLOCK"
  fi
fi

# ----------------------------------------------------------------------
# 🐛 Step 7.7: Call wait-for-program.ts to Confirm Execution Readiness
# ----------------------------------------------------------------------
# Confirms successful on-chain deployment by scanning the validator logs
# for messages emitted by the deployed program.
#
# This check ensures:
#   • The validator is fully indexed and ready
#   • The deployed program is visible at the expected address
#   • Log output is functional (required for test assertions)
#
# Exit Code Reference:
#   EXIT_WAIT_FOR_PROGRAM_SCRIPT_MISSING=720   - wait-for-program.ts script missing
#   EXIT_WAIT_FOR_PROGRAM_FAILURE=721          - Script ran but program logs not detected
# ----------------------------------------------------------------------

log_ts "🕵️ Running $WAIT_FOR_PROGRAM_SCRIPT to confirm program deployment..."

if [[ ! -f "$WAIT_FOR_PROGRAM_SCRIPT" ]]; then
  log_ts "❌ Missing script: wait-for-program.ts at expected location:"
  log_ts "   $WAIT_FOR_PROGRAM_SCRIPT"
  log_ts "💡 Ensure Beargrease is checked out and scripts are intact."
  exit $EXIT_WAIT_FOR_PROGRAM_SCRIPT_MISSING
fi

PROGRAM_ID="$EMBEDDED_ID"
log_ts "🧾 Using Program ID from IDL: $PROGRAM_ID"

# ---------- BEGIN PRECHECK: Ensure @coral-xyz/anchor is available ----------

RAN_TSX=0
unset WAIT_FOR_PROGRAM_EXIT || true

# Probe resolvability of the TS SDK dependency used by wait-for-program.ts
if ! node -e 'require.resolve("@coral-xyz/anchor")' >/dev/null 2>&1; then
  if [[ -z "${CI:-}" && -t 1 ]]; then
    PM="$(_detect_pkg_manager)"
    case "$PM" in
      pnpm) INSTALL_CMD="pnpm add -D @coral-xyz/anchor" ;;
      yarn) INSTALL_CMD="yarn add -D @coral-xyz/anchor" ;;
      *)    INSTALL_CMD="npm i -D @coral-xyz/anchor" ;;
    esac
    log_ts "❓ Node dependency '@coral-xyz/anchor' is missing."
    printf "Install it now with '%s'? [Y/n] " "$INSTALL_CMD"
    read -r REPLY
    if [[ -z "$REPLY" || "$REPLY" =~ ^[Yy]$ ]]; then
      log_ts "📦 Installing: $INSTALL_CMD"
      if bash -lc "$INSTALL_CMD"; then
        log_ts "✅ '@coral-xyz/anchor' installed successfully."
      else
        log_ts "❌ Installation failed."
        log_block <<EOF
💡 NEXT STEPS:
    • Try installing manually:
        $INSTALL_CMD
    • Then re-run:
        ./beargrease/scripts/run-tests.sh --verbose
EOF
        WAIT_FOR_PROGRAM_EXIT=1   # Mark failure; Step 7.8 will handle shutdown
      fi
    else
      log_ts "❌ '@coral-xyz/anchor' not installed by user choice."
      log_block <<EOF
💡 NEXT STEPS:
    • Install the required dev dependency:
        npm i -D @coral-xyz/anchor
        # or:
        yarn add -D @coral-xyz/anchor
        pnpm add -D @coral-xyz/anchor
    • Re-run:
        ./beargrease/scripts/run-tests.sh --verbose
EOF
        WAIT_FOR_PROGRAM_EXIT=1   # Mark failure; Step 7.8 will handle shutdown
    fi
  else
    # Non-interactive (e.g., CI) - do not try to install; print guidance.
    log_ts "❌ Node dependency '@coral-xyz/anchor' is missing (non-interactive environment)."
    log_block <<EOF
💡 NEXT STEPS:
    • Add the dev dependency before running Beargrease:
        npm i -D @coral-xyz/anchor
        # or:
        yarn add -D @coral-xyz/anchor
        pnpm add -D @coral-xyz/anchor
    • Ensure your CI installs dependencies (e.g., npm ci) prior to invoking this script.
    • Then re-run your job.
EOF
    WAIT_FOR_PROGRAM_EXIT=1   # Mark failure; Step 7.8 will handle shutdown
  fi
fi
# ---------- END PRECHECK ----------

# Only run tsx if the precheck did not set a failure
if [[ -z "${WAIT_FOR_PROGRAM_EXIT:-}" ]]; then
  RAN_TSX=1
  # Prefer project-local tsx (fast, deterministic); fall back to npx if missing
  TSX_BIN="$PROJECT_ROOT/node_modules/.bin/tsx"   # local binary path
  if [[ -x "$TSX_BIN" ]]; then
    "$TSX_BIN" "$WAIT_FOR_PROGRAM_SCRIPT" "$PROGRAM_ID"
  else
    npx -y tsx "$WAIT_FOR_PROGRAM_SCRIPT" "$PROGRAM_ID"
  fi
  WAIT_FOR_PROGRAM_EXIT=$?
fi

: "${WAIT_FOR_PROGRAM_EXIT:=0}"   # Ensure numeric for comparison

if [[ "$WAIT_FOR_PROGRAM_EXIT" -ne 0 ]]; then
  log_ts "❌ wait-for-program.ts failed with exit code $WAIT_FOR_PROGRAM_EXIT"
  if [[ "$RAN_TSX" -eq 1 ]]; then
    log_block <<EOF
💡 NEXT STEPS: 
    1. Confirm that the validator is still running:

          docker ps | grep solana-test-validator

    2. Inspect validator logs for emitted program activity:

          docker logs solana-test-validator | grep -i "$PROGRAM_ID"

    3. Retry this script after waiting longer or increasing sleep delay:

          ./scripts/run-tests.sh --sleep 5

    4. If failures persist, restart from a clean state:

          $EMERGENCY_SCRIPT
          docker system prune --volumes --force
          ./scripts/run-tests.sh
EOF
  fi
fi

# ----------------------------------------------------------------------
# 🛑 Step 7.8 Handle Failure if Program Logs Are Not Detected
# ----------------------------------------------------------------------
# If wait-for-program.ts fails to detect deployed program logs,
# the validator may be misconfigured, not fully indexed, or still booting.
#
# Rather than continuing in a partially ready state, Beargrease
# will invoke an emergency shutdown to:
#
#   • Prevent false test failures
#   • Clean up the validator container and volumes
#   • Exit with a diagnostic code for CI inspection
#
# Exit Code Reference:
#   722  - wait-for-program.ts failed; emergency shutdown triggered.
#   723  - Emergency shutdown ran but failed
#   724  - Emergency shutdown script missing entirely
#
# ----------------------------------------------------------------------

if [[ $WAIT_FOR_PROGRAM_EXIT -ne 0 ]]; then
  if [[ "${NO_EMERGENCY_SHUTDOWN:-false}" == "true" ]]; then
    log_ts "❌ wait-for-program.ts failed. Skipping emergency shutdown due to --no-emergency-shutdown."
    log_block <<EOF
💡 NEXT STEPS:
    1. Inspect validator logs:
          docker logs solana-test-validator | grep -i "$PROGRAM_ID"
    2. Clean up manually if needed:
          $EMERGENCY_SCRIPT
EOF
    exit $EXIT_WAIT_FOR_PROGRAM_FAILURE   # 721
  fi

  log_ts "🛑 wait-for-program.ts failed to detect deployed program logs within allowed attempts."
  log_ts "⚠️ Triggering emergency shutdown to remove validator container and reclaim disk space."

  if [[ -x "$EMERGENCY_SCRIPT" ]]; then
    "$EMERGENCY_SCRIPT" "${ARGS[@]}"
    SHUTDOWN_EXIT=$?

    if [[ $SHUTDOWN_EXIT -ne 0 ]]; then
      log_ts "❌ Emergency shutdown failed with exit code: $SHUTDOWN_EXIT"
      log_block <<EOF
💡 NEXT STEPS:
    1. Check for filesystem or Docker permission issues.
    2. Try running the shutdown manually:
          $EMERGENCY_SCRIPT
    3. Consider pruning all volumes:
          docker system prune --volumes --force
EOF
      exit $EXIT_EMERGENCY_SHUTDOWN_FAILED
    else
      log_ts "✅ Emergency shutdown completed successfully."
      log_ts "❌ Exiting due to wait-for-program.ts failure (after emergency shutdown)."
      exit $EXIT_WAIT_FOR_PROGRAM_SHUTDOWN
    fi
  else
    log_ts "❌ Missing emergency-shutdown.sh at: $EMERGENCY_SCRIPT"
    log_block <<EOF
💡 NEXT STEPS:
    1. Ensure Beargrease is checked out as a Git subdirectory of the parent repo.
    2. Re-run ./scripts/run-tests.sh from project root.

📁 Expected script location:
    $EMERGENCY_SCRIPT
EOF
  exit $EXIT_EMERGENCY_SCRIPT_MISSING
  fi
fi

# ----------------------------------------------------------------------
# STEP 8: TESTING STRATEGY
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🧪 Step 8.1: Determine and Run Test Strategy
# ----------------------------------------------------------------------
#
# Beargrease supports multiple test runners. The selection logic is:
#
#   1. If TEST_RUNNER=anchor              → run `anchor test --skip-local-validator`
#   2. If TEST_RUNNER=yarn|npm|pnpm       → run `<pm> test`
#   3. If package.json has a test script  → run `<detected pm> test` (pnpm → yarn → npm)
#   4. Default fallback                   → run `anchor test --skip-local-validator`
#
# 🧰 Usage:
#   Set the TEST_RUNNER environment variable to explicitly select a strategy.
#
#     Example (Anchor):
#       TEST_RUNNER=anchor ./scripts/run-tests.sh
#
#     Example (TypeScript):
#       TEST_RUNNER=yarn ./scripts/run-tests.sh
#
# If TEST_RUNNER is unset, Beargrease will auto-detect based on package.json.
#
# Test output is routed to the location specified by --log-tests <file>
# or defaults to stdout if no logging file is configured.
#
# Exit Code Reference:
#   0       - Test run passed
#   1-255   - Test runner failed; exact exit code is preserved
#
# ----------------------------------------------------------------------

log ""
log_ts "🧪 Determining test execution strategy..."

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
      PM="$(_detect_pkg_manager)"
      TEST_COMMAND="$PM test"
      TEST_COMMAND_DESC="Detected test script in package.json; using $PM"
    else
      TEST_COMMAND="anchor test --skip-local-validator"
      TEST_COMMAND_DESC="No test runner specified or test script missing. Defaulting to anchor test."
    fi
    ;;
esac

log_ts "🔹 $TEST_COMMAND_DESC Running: $TEST_COMMAND"
log ""

# Capture test output
if [[ -n "$BEARGREASE_TEST_OUTPUT_FILE" ]]; then
  log_ts "📝 Capturing test output to: $BEARGREASE_TEST_OUTPUT_FILE"
  bash -c "$TEST_COMMAND" 2>&1 | tee "$BEARGREASE_TEST_OUTPUT_FILE"
  TEST_EXIT_CODE=${PIPESTATUS[0]}
else
  bash -c "$TEST_COMMAND"
  TEST_EXIT_CODE=$?
fi

# Surface captured log location if verbose mode is enabled
print_test_log_location

# Helpful guidance on failure
if [[ $TEST_EXIT_CODE -ne 0 ]]; then
  log_block <<'EOF'
💡 NEXT STEPS:
    1. Review sthe test failure output above (or open the captured log if --log-tests was used).
    2. Common causes:
          • Application logic or assertion failures
          • TypeScript / ESM loader issues in your test setup
          • Validator not fully ready (increase --sleep or re-run)
    3. Try running locally with verbose diagnostics:
          ./beargrease/scripts/run-tests.sh --verbose
    4. If using TuypeScript tests, confirm your PM + lockfile alignment:
          • Stay on yarn: remove package-lock.json, commit yarn.lock
          • or use npm:   remove yarn.lock, commit package-lock.json
    5. Re-run the tests after addressing the above.
EOF
fi

# ----------------------------------------------------------------------
# 📝 Step 8.2: Test Result Summary and Diagnostic Closure
# ----------------------------------------------------------------------
#
# Reports the result of the test run based on the exit code from the
# configured test runner. On failure, surfaces an actionable summary
# with potential causes and suggested next steps.
#
# This step also surfaces the test log file path (if verbose mode
# is enabled and output was captured), giving developers immediate
# access to full tests output for analysis or sharing.
#
# Exit Code Reference:
#   0       - Test run passed
#   1-255   - Test runner failed (exit code preserved)
#
# ----------------------------------------------------------------------

log ""
log_ts "🧪 Test result summary:"

if [[ $TEST_EXIT_CODE -eq 0 ]]; then
  log_ts "✅ All tests passed (exit code 0)."
else
  log_ts "❌ Tests failed (exit code $TEST_EXIT_CODE)."
  log_ts "🔧 Test command was: $TEST_COMMAND"

  if [[ -n "$BEARGREASE_TEST_OUTPUT_FILE" ]]; then
    log_ts "📄 Captured log file: $BEARGREASE_TEST_OUTPUT_FILE"
  fi

  log_block <<EOF
💡 NEXT STEPS:
    1. Review the test failure output above or in the captured log file.
    2. Investigate whether the failure is due to:
          - Application logic errors
          - Anchor or test runtime issues
          - Incomplete validator initialization
    3. Re-run tests locally with --verbose for diagnostic output.

🧪 Beargrease completed test orchestration successfully, but the test runner reported failure.
EOF

  # Surface captured log location if verbose mode is enabled
  print_test_log_location
fi

# ----------------------------------------------------------------------
# 🛑 STEP 9 SHUT DOWN VALIDATOR
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🧹 Step 9.1: Shutdown Validator Container (No Cleanup)
# ----------------------------------------------------------------------
# Gracefully stops the Solana validator container using Beargrease's
# shutdown-validator.sh. This halts the container but **does not**
# remove associated Docker volumes or networks.
#
# Shutdown ensures that:
#   • The validator is no longer running.
#   • Teardown or cleanup steps can proceed cleanly.
#
# Exit Code Reference:
#   0   - Shutdown completed successfully.
#   35  - shutdown-validator.sh failed.
#
# ----------------------------------------------------------------------

log_ts "🧯 Shutting down Solana validator container..."

"$VALIDATOR_SHUTDOWN_SCRIPT"
SHUTDOWN_EXIT=$?

if [[ $SHUTDOWN_EXIT -ne 0 ]]; then
  log_ts "❌ Validator shutdown script failed (exit code $SHUTDOWN_EXIT)"
  log_block <<EOF
💡 NEXT STEPS:
    1. Run the shutdown script manually:
        $VALIDATOR_SHUTDOWN_SCRIPT

    2. Check whether the container is still running:
        docker ps | grep solana-test-validator

    3. If needed, forcibly remove the container and volumes:
        docker compose down -v
       ⚠️ Use with caution - this removes **all** networks and volumes.
EOF
  exit 35
else
  log_ts "✅ Validator container shutdown completed successfully."
fi

# ----------------------------------------------------------------------
# 🧹 STEP 10: CONTINUOUS INTEGRATION (CI) WALLET CLEANUP
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🔐 Step 10.1: CI Wallet Cleanup
# ----------------------------------------------------------------------
# Removes the injected Solana wallet keypair file created during CI runs.
# This prevents residual sensitive material from persisting on disk after
# test execution.
#
# In local mode, this script is a no-op and logs a confirmation instead.
#
# Exit Code Reference:
#   0   - Wallet cleanup succeeded or skipped (local mode).
#   36  - Cleanup script failed or could not remove CI wallet file.
#
# ----------------------------------------------------------------------

"$WALLET_CLEANUP_SCRIPT" "${ARGS[@]}"
CLEANUP_WALLET_EXIT=$?

if [[ $CLEANUP_WALLET_EXIT -ne 0 ]]; then
  log_ts "❌ Wallet cleanup script failed (exit code: $CLEANUP_WALLET_EXIT)"
  log_block <<EOF
💡 NEXT STEPS:
    1. Verify the injected wallet file exists and is writable.
    2. Run the cleanup script manually:
        $WALLET_CLEANUP_SCRIPT

    3. In CI, check whether CI_WALLET_BASE64 is unset or malformed
       in your GitHub Actions workflow.
EOF
else
  if [[ -n "${CI:-}" ]]; then
    log_ts "✅ Injected CI wallet successfully removed."
  else
    log_ts "ℹ️ Local mode detected. Wallet cleanup was not required."
  fi
fi

# ----------------------------------------------------------------------
# 🔎 STEP 11: FINAL VALIDATOR DIAGNOSTICS & CLEANUP (Local Only)
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# 🩺 Step 11.1: Post-Test Validator Diagnostics
# ----------------------------------------------------------------------
# In local mode, runs validator diagnostics to confirm:
#   • Container is no longer running
#   • Volumes/mounts are in expected state
#
# This diagnostic output assists in debugging stuck volumes, leftover
# state, or improper validator shutdown. Not executed in CI mode.
#
# Exit Code Reference:
#   0   - Diagnostics ran successfully.
#   37  - Diagnostic script failed.
#
# ----------------------------------------------------------------------

if [ -z "${CI:-}" ]; then
  log_ts "🔎 Local mode detected. Running final diagnostics before volume cleanup."

  if [[ "$VERBOSE" == "true" ]]; then
    log_ts "🩺 Performing validator diagnostics via $DIAG_SCRIPT (verbose mode)..."
    "$DIAG_SCRIPT" --verbose
  else
    log_ts "🩺 Performing validator diagnostics via $DIAG_SCRIPT (normal mode)..."
    "$DIAG_SCRIPT"
  fi

  DIAG_EXIT=$?
  if [[ $DIAG_EXIT -ne 0 ]]; then
    log_ts "❌ Validator diagnostics script failed (exit code: $DIAG_EXIT)"
    log_block <<EOF
💡 NEXT STEPS:
    1. Check whether Docker volumes or containers are still active:
          docker ps
          docker volume ls

    2. Run the diagnostics script manually to inspect failures:
          $DIAG_SCRIPT

    3. You may force-clean stuck validator state with:
          docker system prune --volumes --force
EOF
    exit 37
  fi
          

# ----------------------------------------------------------------------
# 🧹 Step 11.2: Remove Docker Validator Volumes
# ----------------------------------------------------------------------
# Removes all Docker volumes created by the test validator to
# prevent disk bloat and preserve system cleanliness.
#
# This step is only run in local mode. CI volumes are ephemeral.
#
# Exit Code Reference:
#   0   - Cleanup succeeded.
#   38  - Volume cleanup failed.
#
# ----------------------------------------------------------------------

  log_ts "🧹 Removing validator Docker volumes..."

  "$VOLUME_CLEANUP_SCRIPT"
  VOLUME_EXIT=$?

  if [[ $VOLUME_EXIT -ne 0 ]]; then
    log_ts "❌ Volume cleanup script failed (exit code: $VOLUME_EXIT)"
    log_block <<EOF
💡 NEXT STEPS:
    1. Run the cleanup script manually:
          $VOLUME_CLEANUP_SCRIPT

    2. Check for leftover volumes or stale state:
          docker volume ls
          docker system df -v

    3. You may force-remove all volumes (use caution):
          docker system prune --volumes --force
EOF
    exit 38
  fi

  log_ts "🏁 Local mode teardown completed without error."
  exit 0
else
  log_ts "⚙️ CI mode detected. Skipping local-only final diagnostics and volume cleanup."
  exit 0
fi  # end: if [ -z "${CI:-}" ]

# ----------------------------------------------------------------------
# STEP 12: TEST RUN DURATION & FINAL EXIT
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# ✅ Step 12.1: Print Test Run Duration
# ----------------------------------------------------------------------
# Reports the total elapsed time of the Beargrease test run using
# Bash's built-in SECONDS variable. Formats time as:
#   • MM minutes and SS seconds (if ≥ 60s), or
#   • SS seconds (if < 60s)
#
# ----------------------------------------------------------------------

DURATION="$SECONDS"

if (( DURATION >= 60 )); then
  MINUTES=$((DURATION / 60))
  SECONDS_REMAINING=$((DURATION % 60))
  log_ts "🏁 Beargrease test run completed in $MINUTES minutes and $SECONDS_REMAINING seconds."
else
  log_ts "🏁 Beargrease test run completed in $DURATION seconds."
fi

log
log_ts "✅ Beargrease Test Harness Complete."

# ----------------------------------------------------------------------
# 🚪 Step 12.2 Exit with Test Runner Exit Code
# ----------------------------------------------------------------------
# Preserves the exit code of the underlying test runner command.
# This ensures CI systems and developers receive accurate results.
# 
# Exit Code Reference:
#   0   - All tests passed
#   1+  - One or more test failures (or uncaught error in test script)
# ----------------------------------------------------------------------

exit "$TEST_EXIT_CODE"