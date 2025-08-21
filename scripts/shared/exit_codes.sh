#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 📛 exit_codes.sh - Beargrease Centralized Exit Code Constants
# ----------------------------------------------------------------------
# Provides shared symbolic names for all exit codes used in Beargrease
# scripts. Source this file in each script once migration is complete;
# do not execute it directly.
#
# Ranges (conventions, not hard rules):
#   0-9     - General success/control
#   20-39   - Core preflight/orchestrator/common failures
#   50-69   - Docker lifecycle & volume ops
#   100-129 - Build/deploy/program readiness (Anchor, validator, program logs)
#   200-255 - Reserved for future expansion
#
# ❗ DO NOT hardcode numeric values in any script once this file is in use.
# ----------------------------------------------------------------------

# --- guard: must be sourced, not executed
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    printf 'This file defines constants and must be sourced, not executed.\n' >&2
    exit 2
fi

# --- idempotency with versioning
BEARGREASE_EXIT_CODES_THIS_VERSION="1.0"

# If a different version is already loaded, refuse to proceed.
if [[ -n "${BEARGREASE_EXIT_CODES_LOADED:-}" && "${BEARGREASE_EXIT_CODES_LOADED}" != "$BEARGREASE_EXIT_CODES_THIS_VERSION" ]]; then
    printf 'beargrease: exit_codes.sh version mismatch (loaded=%s, requested=%s)\n' \
            "$BEARGREASE_EXIT_CODES_LOADED" "$BEARGREASE_EXIT_CODES_THIS_VERSION" >&2
    return 1
fi

# If already loaded with the same version then bail out early.
if [[ "${BEARGREASE_EXIT_CODES_LOADED:-}" == "$BEARGREASE_EXIT_CODES_THIS_VERSION" ]]; then
    return 0
fi

# Record the loaded version (so future sources can short-circuit).
BEARGREASE_EXIT_CODES_LOADED="$BEARGREASE_EXIT_CODES_THIS_VERSION"
readonly BEARGREASE_EXIT_CODES_LOADED



# ----------------------------------------------------------------------
# ✅ General Success / Control (0-9 plus specific control exits)
# ----------------------------------------------------------------------
: "${EXIT_SUCCESS:=0}"                              # Successful completion
: "${EXIT_UNKNOWN_OPTION:=1}"                       # Parser error on unknown option
: "${EXIT_HELP_DISPLAYED:=33}"                      # --help printed, exit
: "${EXIT_VERSION_DISPLAYED:=34}"                   # --version printed, exit

# ----------------------------------------------------------------------
# 🔧 Core preflight/orchestrator/common (20-39)
# ----------------------------------------------------------------------
: "${EXIT_VALIDATOR_HEALTHCHECK_FAILED:=21}"        # Validator not healthy (RPC/getHealth)
: "${EXIT_VALIDATOR_CONFLICT:=25}"                  # Validator container already running
: "${EXIT_PROJECT_ROOT_UNAVAILABLE:=26}"            # Project root path not accessible
: "${EXIT_WALLET_NOT_FOUND:=27}"                    # Wallet file missing in expected paths
: "${EXIT_WALLET_SETUP_FAILED:=28}"                 # Wallet could not be created/decoded
: "${EXIT_ANCHOR_TOML_MISSING:=29}"                 # Anchor.toml missing
: "${EXIT_WALLET_FUNDING_FAILED:=30}"               # Wallet airdrop/funding step failed
: "${EXIT_SHARED_MODULE_MISSING:=31}"               # Missing shared helper or parser
: "${EXIT_VERSION_METADATA_MISSING:=32}"            # Missing version metadata file or script
: "${EXIT_VALIDATOR_SHUTDOWN_FAILED:=35}"           # shutdown-validator.sh failed
: "${EXIT_DEPENDENCY_MISSING:=36}"                  # Required CLI tool missing (e.g. docker)
: "${EXIT_DIAGNOSTICS_FAILED:=37}"                  # diagnose-validator.sh failed
: "${EXIT_VOLUME_CLEANUP_FAILED:=38}"               # cleanup-validator-volumes.sh failed
: "${EXIT_WALLET_CLEANUP_FAILED:=39}"               # CI wallet cleanup failed
: "${EXIT_TEST_COMMAND_UNRESOLVED:=40}"             # No test command could be resolved

# Optional control/safety exits (still non-fatal in some flows)
: "${EXIT_CI_GUARD:=24}"                            # local-only script skipped in CI (guard)
: "${EXIT_SHARED_MODULE_DIRECT:=41}"                # A shared module was executed directly

# ----------------------------------------------------------------------
# 🐳 Docker Lifecycle & volume ops (50-69)
# ----------------------------------------------------------------------

: "${EXIT_DOCKER_DOWN_FAILURE:=52}"                 # docker compose down failed
: "${EXIT_DOCKER_UP_FAILURE:=53}"                   # docker compose up failed

# cleanup-validator-volumes.sh (historic allocation to this band)
: "${EXIT_DOCKER_VOLUME_LIST_FAILED:=55}"           # docker volumes ls failure (pre)
: "${EXIT_VOLUME_FILTER_GREP_FAILED:=56}"           # grep failure during volume filtering
: "${EXIT_DOCKER_VOLUME_REMOVE_FAILED:=57}"         # docker volume rm failure
: "${EXIT_DOCKER_VOLUME_LIST_POST_FAILED:=58}"      # docker volume ls failure (post)
: "${EXIT_VOLUME_FILTER_POST_GREP_FAILED:=59}"      # grep failure (post-removal)
: "${EXIT_VOLUME_REMOVAL_VERIFICATION_FAILED:=60}"  # Volumes still detected after removal
: "${EXIT_DOCKER_VOLUME_INSPECT_FAILED:=61}"        # docker volume inspect failure
: "${EXIT_DU_COMMAND_FAILED:=62}"                   # du command failure

# shutdown-validator.sh (local script-internal failures)
: "${EXIT_LEDGER_CLEANUP_FAILURE:=63}"              # Ledger directory removal failed
: "${EXIT_VOLUME_LIST_FAILURE:=64}"                 # Docker volume listing failed
: "${EXIT_VOLUME_REMOVAL_FAILURE:=65}"              # Docker volume removal failed

# ----------------------------------------------------------------------
# 🧱 Anchor Build / Deploy / IDL & readiness (100-129)
#   101-109: Anchor build/deploy/IDL
#   110-119: Validator readiness (wait-for-validator)
#   120-129: Program log readiness (wait-for-program)
# ----------------------------------------------------------------------
# 101-109 Anchor
: "${EXIT_ANCHOR_BUILD_FAILED:=101}"                # anchor build failed (Step 7.1)
: "${EXIT_ANCHOR_DEPLOY_FAILED:=102}"               # anchor deploy failed (Step 7.2)
: "${EXIT_ANCHOR_IDL_REFRESH_FAILED:=103}"          # post-deploy anchor build failed (Step 7.2)
: "${EXIT_PROGRAM_VERIFICATION_FAILED:=104}"        # Step 7.5 verification failure (name/IDL/address)
: "${EXIT_UPDATE_PROGRAM_ID_FAILED:=105}"           # update-program-id.sh failed (file write/syntax)
: "${EXIT_PROGRAM_NAME_PARSE_FAILED:=106}"          # Could not parse program name from Anchor.toml
: "${EXIT_PROGRAM_KEYPAIR_MISSING:=107}"            # target/deploy/<prog>-keypair.json not found
: "${EXIT_PROGRAM_ID_RESOLVE_FAILED:=108}"          # 'solana address -k <keypair>' failed
: "${EXIT_IDL_METADATA_PATCH_FAILED:=109}"          # Could not patch IDL .metadata.address

# 110-119 validator readiness
: "${EXIT_RPC_UNREACHABLE:=110}"                    # RPC never became reachable
: "${EXIT_VALIDATOR_UNHEALTHY_AFTER_RETRIES:=111}"  # getHealth never returned ok
: "${EXIT_CURL_FAILURE:=112}"                       # curl failed during health check

# 120-129 program log readiness
: "${EXIT_WAIT_FOR_PROGRAM_SCRIPT_MISSING:=120}"    # wait-for-program.ts missing
: "${EXIT_WAIT_FOR_PROGRAM_FAILURE:=121}"           # Script ran, logs not detected in time
: "${EXIT_WAIT_FOR_PROGRAM_SHUTDOWN:=122}"          # Failure → emergency shutdown succeeded
: "${EXIT_EMERGENCY_SHUTDOWN_FAILED:=123}"          # Emergency shutdown ran but failed
: "${EXIT_EMERGENCY_SCRIPT_MISSING:=124}"           # emergency-shutdown.sh missing

readonly \
EXIT_SUCCESS EXIT_UNKNOWN_OPTION EXIT_HELP_DISPLAYED EXIT_VERSION_DISPLAYED \
EXIT_VALIDATOR_HEALTHCHECK_FAILED EXIT_VALIDATOR_CONFLICT EXIT_PROJECT_ROOT_UNAVAILABLE \
EXIT_WALLET_NOT_FOUND EXIT_WALLET_SETUP_FAILED EXIT_ANCHOR_TOML_MISSING EXIT_WALLET_FUNDING_FAILED \
EXIT_SHARED_MODULE_MISSING EXIT_VERSION_METADATA_MISSING EXIT_VALIDATOR_SHUTDOWN_FAILED \
EXIT_DEPENDENCY_MISSING EXIT_DIAGNOSTICS_FAILED EXIT_VOLUME_CLEANUP_FAILED \
EXIT_WALLET_CLEANUP_FAILED EXIT_TEST_COMMAND_UNRESOLVED \
EXIT_CI_GUARD EXIT_SHARED_MODULE_DIRECT \
EXIT_DOCKER_DOWN_FAILURE EXIT_DOCKER_UP_FAILURE \
EXIT_DOCKER_VOLUME_LIST_FAILED EXIT_VOLUME_FILTER_GREP_FAILED EXIT_DOCKER_VOLUME_REMOVE_FAILED \
EXIT_DOCKER_VOLUME_LIST_POST_FAILED EXIT_VOLUME_FILTER_POST_GREP_FAILED \
EXIT_VOLUME_REMOVAL_VERIFICATION_FAILED EXIT_DOCKER_VOLUME_INSPECT_FAILED EXIT_DU_COMMAND_FAILED \
EXIT_LEDGER_CLEANUP_FAILURE EXIT_VOLUME_LIST_FAILURE EXIT_VOLUME_REMOVAL_FAILURE \
EXIT_ANCHOR_BUILD_FAILED EXIT_ANCHOR_DEPLOY_FAILED EXIT_ANCHOR_IDL_REFRESH_FAILED \
EXIT_PROGRAM_VERIFICATION_FAILED EXIT_UPDATE_PROGRAM_ID_FAILED EXIT_PROGRAM_NAME_PARSE_FAILED \
EXIT_PROGRAM_KEYPAIR_MISSING EXIT_PROGRAM_ID_RESOLVE_FAILED EXIT_IDL_METADATA_PATCH_FAILED \
EXIT_RPC_UNREACHABLE EXIT_VALIDATOR_UNHEALTHY_AFTER_RETRIES EXIT_CURL_FAILURE \
EXIT_WAIT_FOR_PROGRAM_SCRIPT_MISSING EXIT_WAIT_FOR_PROGRAM_FAILURE EXIT_WAIT_FOR_PROGRAM_SHUTDOWN \
EXIT_EMERGENCY_SHUTDOWN_FAILED EXIT_EMERGENCY_SCRIPT_MISSING
