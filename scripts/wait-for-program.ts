#!/usr/bin/env ts-node-esm
/**
 * 🐻 wait-for-program.ts - Beargrease Program Execution Readiness Wait Script
 * --------------------------------------------------------------------------------
 * Probes validator by invoking say_hello() repeatedly until the
 * expected program log is detected in transaction logs.
 * 
 * ✅ **Purpose:**
 *    - Confirms that the deployed program is fully executable, not just deployed.
 *    - Prevents race conditions where tests run before the validator indexes the program.
 * 
 * ✅ **Usage Context:**
 *    - Compatible with both local and CI environments.
 *    - Typically called after deployment in Beargrease test flow.
 * 
 * Provides rigorous evidentiary proof of readiness and clear actionable steps on failure.
 * 
 * ❗ Requires @coral-xyz/anchor v0.31.1+ (ESM module support).
 * 
 * Maintainer: Cabrillo Labs, Ltd. 2025
 * License: MIT
 * Source: https://github.com/rgmelvin/beargrease-by-cabrillo
 * Version: v1.1.1 (2025-07-10)
 * 
 * --------------------------------------------------------------------------------
 * 
 * Usage:
 *    tsx scripts/wait-for-program.ts [--verbose] [--help]
 * 
 * Options:
 *    --verbose   Enables detailed diagnostic output, including transaction logs.
 *    --help      Displays this help message and exits.
 * 
 * --------------------------------------------------------------------------------
 * 
 * Context:
 *    Solana validators sometimes delay log readiness after deployment.
 *    This script ensures that the program has fully indexed and can execute transactions.
 * 
 * --------------------------------------------------------------------------------
 * 
 * Exit Code Reference:
 *   0    - Success
 *   51   - Program log detection failure (execution readiness not confirmed)
 *   52   - Unhandled script error (code execution, uncaught error)
 * 
 * --------------------------------------------------------------------------------
 */

import { AnchorProvider, Program, setProvider } from "@coral-xyz/anchor";
import { PublicKey, Transaction } from "@solana/web3.js";
import { readFileSync } from "fs";
import path from "path";

// --------------------------------------------------------------------------------
// 📝 CLI Flags Parsing
// --------------------------------------------------------------------------------

const VERBOSE = process.argv.includes("--verbose");

// --------------------------------------------------------------------------------
// 🔍 Function: Extract Program ID from Anchor.toml
// --------------------------------------------------------------------------------

function getProgramName(anchorToml: string): string {
  const sectionMatch = anchorToml.match(/\[programs\.localnet\]([\s\S]*?)(\n\[|$)/);
  if (!sectionMatch) throw new Error("❌ Could not find [programs.localnet] section in Anchor.toml");

  const entryMatch = sectionMatch[1].match(/([^\s=]+)\s*=/);
  if (!entryMatch) throw new Error("❌ Could not extract program name from [programs.localnet] section");

  return entryMatch[1];
}

function getProgramId(anchorToml: string, programName: string): PublicKey {
  const match = anchorToml.match(new RegExp(`${programName}\\s*=\\s*"([^"]+)"`));
  if (!match) throw new Error(`❌ Could not extract program ID for ${programName} from Anchor.toml`);
  return new PublicKey(match[1]);
}

// --------------------------------------------------------------------------------
// 🧪 Function: Wait for Program Execution Readiness
// --------------------------------------------------------------------------------

async function waitForExecutionReadiness(program: Program, programId: PublicKey, idlAddress: string): Promise<void> {
  const MAX_ATTEMPTS = 30;
  const DELAY_MS = 4000;
  const EXPECTED_LOG = "Program log: 👋 Hello from Placebo!";

  const provider = program.provider as Required<typeof program.provider>;

  for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
    try {
      console.log(`🔁 Attempt ${attempt}/${MAX_ATTEMPTS}: sending say_hello...`);

      const ix = await program.methods.sayHello().instruction();
      const tx = new Transaction().add(ix);

      const sig = await provider.sendAndConfirm(tx);

      const confirmed = await provider.connection.getParsedTransaction(sig, {
        commitment: "confirmed",
      });

      const logs = confirmed?.meta?.logMessages || [];
      if (logs.some((line) => line.includes(EXPECTED_LOG))) {
        if (VERBOSE) {
          console.log("📄 Transaction log:");
          logs.forEach(line => console.log(`   ${line}`));
        }
        console.log();
        console.log(`✅ Program log detected: ${EXPECTED_LOG}`);
        console.log("✅ [wait-for-program.ts] Execution readiness confirmed.");
        console.log(`🕒 Timestamp: ${new Date().toISOString()}`);
        console.log();
        return;

      } else {
        console.log(`⚠️  Log not yet found. Retrying in ${DELAY_MS / 1000}s...`);
      }
    } catch (err) {
      console.log(`⚠️  Transaction failed (attempt ${attempt}): ${(err as Error).message}`);
    }

    await new Promise((r) => setTimeout(r, DELAY_MS));
  }

  // Final failure summary
  console.error("❌ Execution Readiness Check Failed.");
  console.error("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.error("💡 NEXT STEPS:");
  console.error("   1. Confirm that your program is deployed to the validator:");
  console.error("         anchor build && anchor deploy");
  console.error("   2. Verify program ID consistency:");
  console.error(`         Anchor.toml -> ${programId.toBase58()}`);
  console.error(`         IDL metadata.address -> ${idlAddress}`);
  console.error("   3. Ensure your test wallet has sufficient SOL (run fund-wallets.sh).");
  console.error("   4. Inspect validator logs for deployment errors or typos in method names.");
  console.error("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━");
  console.error(`Exit Code: 51`);
  console.log();
  process.exit(51);
}

// --------------------------------------------------------------------------------
// 🩺 Function: Diagnostics - Solana, Anchor, Node.js Versions
// --------------------------------------------------------------------------------

async function printDiagnostics(): Promise<void> {
  if (!VERBOSE) return;

  console.log("🔬 Environment Diagnostics:");

  const { execSync } = await import("child_process");

  try {
    const solanaVersion = execSync("solana --version", { encoding: "utf8" }).trim();
    console.log(`🔧 Solana CLI: ${solanaVersion}`);
  } catch (err) {
    console.log("⚠️ Solana CLI not found or not in PATH");
  }

  try {
    const anchorVersion = execSync("anchor --version", { encoding: "utf8" }).trim();
    console.log(`🔧 Anchor CLI: ${anchorVersion}`);
  } catch (err) {
    console.log("⚠️ Anchor CLI not found or not in PATH");
  }

  console.log(`🔧 Node.js: ${process.version}`);
}

// --------------------------------------------------------------------------------
// 🚀 Entry Point
// --------------------------------------------------------------------------------

(async function main() {

  console.log("🔧 Running Beargrease wait-for-program.ts");
  console.log(`🕒 Timestamp: ${new Date().toISOString()}`);
  console.log(`🔊 Verbose mode: ${VERBOSE}`);

  await printDiagnostics();
  
  try {

    const anchorTomlContent = readFileSync(path.resolve("Anchor.toml"), "utf8");
    const programName = getProgramName(anchorTomlContent);
    const programId = getProgramId(anchorTomlContent,programName);

    const idlPath = path.resolve("target/idl", `${programName}.json`);
    const idl = JSON.parse(readFileSync(idlPath, "utf8"));

    console.log("📊 Program Diagnostic Info:");
    console.log("  📦 Program Name          :", programName);
    console.log("  🔑 Program ID (Anchor)   :", programId.toBase58());
    console.log("  🧬 IDL metadata.address  :", idl?.metadata?.address);
    
    

    const provider = AnchorProvider.env();
    setProvider(provider);

    // ✅ Anchor v0.31.1+ compatible constructor pattern
    const program = new Program<typeof idl>(idl, provider);

    console.log("🧪 Probing validator for execution readiness using say_hello...");
    await waitForExecutionReadiness(program, programId, idl?.metadata?.address);
  } catch (err) {
    console.error("❌ Unhandled error in wait-for-program.ts");

    if (err instanceof Error) {
      console.error(err.stack);
    } else {
      console.error("Thrown value is not an Error instance:", JSON.stringify(err, null, 2));
    }

    process.exit(52);
  }
})();
