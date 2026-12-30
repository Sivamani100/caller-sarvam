const textEncoder = new TextEncoder();

export function timingSafeEqual(a: string, b: string): boolean {
  const bytesA = textEncoder.encode(a);
  const bytesB = textEncoder.encode(b);
  if (bytesA.length !== bytesB.length) {
    // Still iterate to avoid timing leak on short prefixes
    let dummy = 0;
    for (let i = 0; i < bytesA.length; i++) {
      dummy |= bytesA[i] ^ bytesB[i % Math.max(1, bytesB.length)];
    }
    void dummy;
    return false;
  }
  let diff = 0;
  for (let i = 0; i < bytesA.length; i++) {
    diff |= bytesA[i] ^ bytesB[i];
  }
  return diff === 0;
}

export function verifyToolSecret(req: Request, expectedSecret: string | undefined): boolean {
  if (!expectedSecret) return false;
  const provided =
    req.headers.get("x-tool-secret") ??
    req.headers.get("X-Tool-Secret") ??
    req.headers.get("x-cron-secret") ??
    "";
  if (!provided) return false;
  return timingSafeEqual(provided.trim(), expectedSecret.trim());
}

export interface WebhookVerifyResult {
  ok: boolean;
  reason?: string;
}

/**
 * Verifies Sarvam signed webhook headers:
 *  - Sarvam-Timestamp: Unix seconds string
 *  - Sarvam-Signature: "sha256=<hex>" (or raw hex)
 * String to sign: "<timestamp>." + raw_request_body_bytes
 * Secret: full signing_secret (including "whsec_" prefix).
 */
export async function verifySarvamWebhookSignature(
  signingSecret: string | undefined,
  timestampHeader: string | null,
  signatureHeader: string | null,
  rawBody: Uint8Array,
  maxSkewSeconds = 300,
): Promise<WebhookVerifyResult> {
  if (!signingSecret) {
    return { ok: false, reason: "Missing SARVAM_WEBHOOK_SECRET on server" };
  }
  if (!timestampHeader || !signatureHeader) {
    return { ok: false, reason: "Missing Sarvam-Timestamp or Sarvam-Signature header" };
  }

  const tsNum = Number(timestampHeader.trim());
  if (!Number.isFinite(tsNum) || tsNum <= 0) {
    return { ok: false, reason: "Invalid Sarvam-Timestamp header" };
  }

  const nowSec = Math.floor(Date.now() / 1000);
  if (Math.abs(nowSec - tsNum) > maxSkewSeconds) {
    return { ok: false, reason: "Webhook timestamp outside allowed replay window" };
  }

  const prefixBytes = textEncoder.encode(`${timestampHeader.trim()}.`);
  const payloadToSign = new Uint8Array(prefixBytes.length + rawBody.length);
  payloadToSign.set(prefixBytes, 0);
  payloadToSign.set(rawBody, prefixBytes.length);

  const key = await crypto.subtle.importKey(
    "raw",
    textEncoder.encode(signingSecret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const macBuffer = await crypto.subtle.sign("HMAC", key, payloadToSign);
  const computedHex = Array.from(new Uint8Array(macBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");

  const providedHex = signatureHeader.trim().replace(/^sha256=/i, "").toLowerCase();
  if (!/^[0-9a-f]{64}$/.test(providedHex)) {
    return { ok: false, reason: "Malformed Sarvam-Signature hex digest" };
  }

  return timingSafeEqual(computedHex, providedHex)
    ? { ok: true }
    : { ok: false, reason: "Signature mismatch" };
}
