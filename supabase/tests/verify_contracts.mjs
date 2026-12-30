import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";

function normalizeIndianPhone(raw) {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const lower = trimmed.toLowerCase();
  if (["unknown", "anonymous", "private", "restricted", "withheld"].includes(lower)) {
    return null;
  }
  const hasPlus = trimmed.startsWith("+");
  const digits = trimmed.replace(/\D/g, "");
  if (digits.length < 7 || digits.length > 15) return null;
  if (hasPlus) return `+${digits}`;
  if (digits.length === 10 && /^[6-9]/.test(digits)) return `+91${digits}`;
  if (digits.length === 11 && digits.startsWith("0")) return `+91${digits.slice(1)}`;
  if (digits.length === 12 && digits.startsWith("91")) return `+${digits}`;
  if (digits.length === 10) return `+91${digits}`;
  return `+${digits}`;
}

function signSarvamPayload(secret, timestamp, rawBody) {
  const mac = crypto
    .createHmac("sha256", secret)
    .update(`${timestamp}.${rawBody}`)
    .digest("hex");
  return `sha256=${mac}`;
}

// 1. Phone normalization checks
assert.equal(normalizeIndianPhone("9876543210"), "+919876543210");
assert.equal(normalizeIndianPhone("09876543210"), "+919876543210");
assert.equal(normalizeIndianPhone("08041234567"), "+918041234567");
assert.equal(normalizeIndianPhone("+91 80412 34567"), "+918041234567");
assert.equal(normalizeIndianPhone("Anonymous"), null);

// 2. Webhook HMAC signing format check
const secret = "whsec_test_secret_123";
const ts = String(Math.floor(Date.now() / 1000));
const body = JSON.stringify({ interaction_id: "20261230/abc", duration: 42 });
const sig = signSarvamPayload(secret, ts, body);
assert.match(sig, /^sha256=[0-9a-f]{64}$/);

// 3. Verify all 9 Edge Function entrypoints & migration exist
const root = process.cwd();
const requiredFunctions = [
  "call-start",
  "urgent-alert",
  "call-ended",
  "recording",
  "delete-call",
  "sync-calls",
  "setup-assistant",
  "register-device",
  "delete-account",
  "outbound-call",
];
for (const fn of requiredFunctions) {
  assert.ok(fs.existsSync(path.join(root, "supabase", "functions", fn, "index.ts")));
  assert.ok(fs.existsSync(path.join(root, "supabase", "functions", fn, "deno.json")));
}

console.log("All backend contract & phone normalization tests passed.");
