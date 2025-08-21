#!/usr/bin/env bash
# shellcheck shell=bash
# ----------------------------------------------------------------------
# 🐻 Beargrease Helper: verify-program-id.sh
# ----------------------------------------------------------------------
# Purpose:
#   Parse Anchor.toml to determine the program name, verify IDL exists,
#   and read IDL metadata.address.
#
# Context:
#   Sourced by run-tests.sh (not executed directly).
#
# Responsibilities:
#   • Robustly parse [programs.localnet] key (tolerant of CRLF/comments)
#   • Check target/idl/<program>.json exists
#   • Read .metadata.address from IDL
#
# Exports:
#   PROGRAM_NAME, IDL_PATH, EMBEDDED_ID
#
# Returns:
#   0 on success
#   $EXIT_PROGRAM_VERIFICATION_FAILED on failure
#
# Maintainer: Cabrillo Labs, Ltd. 2025
# License: MIT
# Source: https://github.com/rgmelvin/beargrease-by-cabrillo
# Version: v1.1.1 (follows run-tests.sh)
# Last Modified 16/08/2025 by R.G.Melvin
# ----------------------------------------------------------------------

verify_program_id() {
    local anchor_toml="$1"
    local project_root="$2"

    log_ts "🔍 Verifying program name and IDL metadata..."

    PROGRAM_NAME="$(
        awk '
            BEGIN{inblk=0}
            { sub(/\r$/, "") } # strip CR
            /^[ \t]*\[[ \t]*programs\.localnet[ \t]*\][ \t]*([#;].*)?$/ { inblk=1; next }
            inblk && /^[ \t]*\[[^]]+\][ \t]*([#;].*)?$/                 { inblk=0; next }
            inblk {
                line=$0
                sub(/[ \t]*[#;].*$/, "", line)
                sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
                if (line == "") next
                n = split(line, kv, "=")
                if (n >= 2) {
                    key = kv[1]
                    sub(/[ \t]+$/, "", key)
                    sub(/^[ \t]+/, "", key)
                    if (key ~ /^".*"$/) { sub(/^"/, "", key); sub(/"$/, "", key) }
                    print key; exit
                }
            }
        ' "$anchor_toml"
    )"

    if [[ -z "$PROGRAM_NAME" ]]; then
        log_ts "❌ Could not determine program name from Anchor.toml."
        log_block <<'EOF'
💡 NEXT STEPS:
    1. Ensure [programs.localnet] section exists in Anchor.toml.
    2. Format should be:

        [programs.localnet]
        your_program_name = "..."

    3. If needed, reinitialize with:
        anchor init -name your_program_name
EOF
        return "${EXIT_PROGRAM_VERIFICATION_FAILED:-104}"
    fi

    log_ts "📦 Detected program name: $PROGRAM_NAME"

    IDL_PATH="$project_root/target/idl/${PROGRAM_NAME}.json"
    log_ts "📄 Expected IDL path: $IDL_PATH"

    if [[ ! -f "$IDL_PATH" ]]; then
        log_ts "❌ IDL file not found at expected path."
        log_block <<'EOF'
💡 NEXT STEPS:
    1. Rebuild the program to regenerate the IDL:
        anchor build
    2. Verify that Cargo.toml and lib.rs define the program correctly.
EOF
        return "${EXIT_PROGRAM_VERIFICATION_FAILED:-104}"
    fi

    EMBEDDED_ID="$(jq -r '.metadata.address // empty' "$IDL_PATH")"
    if [[ -z "$EMBEDDED_ID" || "$EMBEDDED_ID" == "null" ]]; then
        log_ts "❌ IDL metadata.address not set in: $IDL_PATH"
        log_block <<'EOF'
💡 NEXT STEPS:
    1. Confirm that lib.rs includes a valid declare_id! macro.
    2. Verify that update-program-id.sh completed successfully.
    3. Inspect the raw IDL manually:
        jq . target/idl/<program>.json
EOF
        return "${EXIT_PROGRAM_VERIFICATION_FAILED:-104}"
    fi

    export PROGRAM_NAME IDL_PATH EMBEDDED_ID
    log_ts "✅ IDL check passed for '$PROGRAM_NAME'. metadata.address = $EMBEDDED_ID"
    return 0
}
