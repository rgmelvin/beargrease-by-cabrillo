#!/usr/bin/env bash
# ----------------------------------------------------------------------
# 📛 exit_codes.sh - Beargrease Centralized Exit Code Constants
# ----------------------------------------------------------------------
# Provides shared symbolic names for all exit codes used in Beargrease
# scripts. Source this file in each script once migration is complete.
#
# Ranges (conventions, not hard rules):
#   0xx - General success/failure
#   2xx - Environment and dependencies
#   3xx - Shared modules and metadata
#   5xx - Docker lifecycle
#   6xx - Validator and wallet setup
#   7xx Build / deploy / program readiness
#       • 701-709   Anchor build/deploy/IDL refresh
#       • 710-719   Validator readiness (wait-for-validator)
#       • 720-729   Program log readiness (wait-for-program)
#
# ❗ DO NOT hardcode numeric values in any script once this file is in use.
# ----------------------------------------------------------------------

# ----------------------------------------------------------------------
# ✅ General Success / Control
# ----------------------------------------------------------------------
EXIT_SUCCESS=0                              # Successful completion
EXIT_UNKNOWN_OPTION=1                       # Parser error on unknown option
EXIT_HELP_DISPLAYED=33                      # --help printed, exit
EXIT_VERSION_DISPLAYED=34                   # --version printed, exit

# ----------------------------------------------------------------------
# 🔧 Dependency and Environment (200-299)
# ----------------------------------------------------------------------
EXIT_DEPENDENCY_MISSING=36                  # Required CLI tool missing (e.g. docker)

# ----------------------------------------------------------------------
# 📦 Shared Module + Metadata (300-399)
# ----------------------------------------------------------------------
EXIT_SHARED_MODULE_MISSING=31               # Missing shared helper or parser
EXIT_VERSION_METADATA_MISSING=32            # Missing version metadata file or script

# ----------------------------------------------------------------------
# 🐳 Docker Lifecycle (500-599)
# ----------------------------------------------------------------------

EXIT_DOCKER_DOWN_FAILURE=52                 # docker compose down failed
EXIT_DOCKER_UP_FAILURE=53                   # docker compose up failed

# ----------------------------------------------------------------------
# 🩺 Validator & Wallet Setup (600-699)
# ----------------------------------------------------------------------

EXIT_VALIDATOR_HEALTHCHECK_FAILED=21        # Validator not healthy (RPC/getHealth)
EXIT_VALIDATOR_CONFLICT=25                  # Validator container already running
EXIT_WALLET_NOT_FOUND=27                    # Wallet file missing in expected paths
EXIT_WALLET_SETUP_FAILED=28                 # Wallet could not be created/decoded
EXIT_ANCHOR_TOML_MISSING=29                 # Anchor.toml missing

# ----------------------------------------------------------------------
# 🧱 Anchor Build / Deploy / IDL (701-709)
# ----------------------------------------------------------------------
EXIT_ANCHOR_BUILD_FAILED=701                # anchor build failed (Step 7.1)
EXIT_ANCHOR_DEPLOY_FAILED=702               # anchor deploy failed (Step 7.2)
EXIT_ANCHOR_IDL_REFRESH_FAILED=703          # post-deploy anchor build failed (Step 7.2)
EXIT_PROGRAM_VERIFICATION_FAILED=704        # Step 7.5 verification failure (name/IDL/address)
EXIT_UPDATE_PROGRAM_ID_FAILED=705           # update-program-id.sh failed (file write/syntax)
EXIT_PROGRAM_NAME_PARSE_FAILED=706          # Could not parse program name from Anchor.toml
EXIT_PROGRAM_KEYPAIR_MISSING=707            # target/deploy/<prog>-keypair.json not found
EXIT_PROGRAM_ID_RESOLVE_FAILED=708         # 'solana address -k <keypair>' failed
EXIT_IDL_METADATA_PATCH_FAILED=709          # Could not patch IDL .metadata.address

# ----------------------------------------------------------------------
# ⏳ Validator Readiness (wait-for-validator) (710-719)
# ----------------------------------------------------------------------
EXIT_RPC_UNREACHABLE=710                    # RPC never became reachable
EXIT_VALIDATOR_UNHEALTHY_AFTER_RETRIES=711  # getHealth never returned ok
EXIT_CURL_FAILURE=712                       # curl failed during health check

# ----------------------------------------------------------------------
# 🕵️ Program Log Readiness (wait-for-program) (720-729)
# ----------------------------------------------------------------------
EXIT_WAIT_FOR_PROGRAM_SCRIPT_MISSING=720    # wait-for-program.ts missing
EXIT_WAIT_FOR_PROGRAM_FAILURE=721           # Script ran, logs not detected in time
EXIT_WAIT_FOR_PROGRAM_SHUTDOWN=722          # Failure → emergency shutdown succeeded
EXIT_EMERGENCY_SHUTDOWN_FAILED=723          # Emergency shutdown ran but failed
EXIT_EMERGENCY_SCRIPT_MISSING=724           # emergency-shutdown.sh missing

# ----------------------------------------------------------------------
# 🧹 cleanup-validator-volumes.sh (55-62 kept for historical reasons)
# ----------------------------------------------------------------------

EXIT_DOCKER_VOLUME_LIST_FAILED=55           # docker volumes ls failure (pre)
EXIT_VOLUME_FILTER_GREP_FAILED=56          # grep failure during volume filtering
EXIT_DOCKER_VOLUME_REMOVE_FAILED=57         # docker volume rm failure
EXIT_DOCKER_VOLUME_LIST_POST_FAILED=58      # docker volume ls failure (post)
EXIT_VOLUME_FILTER_POST_GREP_FAILED=59      # grep failure (post-removal)
EXIT_VOLUME_REMOVAL_VERIFICATION_FAILED=60  # Volumes still detected after removal
EXIT_DOCKER_VOLUME_INSPECT_FAILED=61        # docker volume inspect failure
EXIT_DU_COMMAND_FAILED=62                   # du command failure

# ----------------------------------------------------------------------
# 🛑 shutdown-validator.sh (local script-internal failures)
# ----------------------------------------------------------------------

EXIT_LEDGER_CLEANUP_FAILURE=63              # Ledger directory removal failed
EXIT_VOLUME_LIST_FAILURE=64                 # Docker volume listing failed
EXIT_VOLUME_REMOVAL_FAILURE=65              # Docker volume removal failed

# ----------------------------------------------------------------------
# 📋 Orchestrator-level post-run failures (used by run-tests.sh)
# ----------------------------------------------------------------------
EXIT_SHUTDOWN_VALIDATOR_FAILED=35           # shutdown-validator.sh failed
EXIT_DIAGNOSTICS_FAILED=37                  # diagnose-validator.sh failed
EXIT_VOLUME_CLEANUP_FAILED=38               # cleanup-validator-volumes.sh failed

