#!/usr/bin/env node
/**
 * End-to-End Live Backend Flow Simulator
 *
 * Tests call-start -> urgent-alert -> call-ended (signed with Sarvam HMAC-SHA256)
 * against your deployed Supabase project https://zhpayihqgbpxlxlkxrfy.supabase.co
 *
 * Usage:
 *   SARVAM_TOOL_SECRET="..." SARVAM_WEBHOOK_SECRET="whsec_..." AI_NUMBER="+91804XXXXXXX" node sarvam/scripts/test_live_flow.mjs
 */

import crypto from "node:crypto";

const BASE_URL =
  process.env.SUPABASE_FUNCTIONS_URL ||
  "https://zhpayihqgbpxlxlkxrfy.supabase.co/functions/v1";

const toolSecret = process.env.SARVAM_TOOL_SECRET;
const webhookSecret = process.env.SARVAM_WEBHOOK_SECRET;
const aiNumber = process.env.AI_NUMBER;
const callerNumber = process.env.CALLER_NUMBER || "+919876500001";

if (!toolSecret || !webhookSecret || !aiNumber) {
  console.error(
    "Required env vars: SARVAM_TOOL_SECRET, SARVAM_WEBHOOK_SECRET, AI_NUMBER",
  );
  process.exit(1);
}

const interactionId = `20261230/sim-${Date.now()}`;

async function postJson(fn, body, extraHeaders = {}) {
  const rawBody = JSON.stringify(body);
  const res = await fetch(`${BASE_URL}/${fn}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...extraHeaders,
    },
    body: rawBody,
  });
  const text = await res.text();
  return { status: res.status, text, rawBody };
}

async function main() {
  console.log("Interaction ID:", interactionId);

  console.log("\n1. Testing call-start...");
  const startRes = await postJson(
    "call-start",
    {
      event_type: "ServerToolEvent.on_start",
      interaction_id: interactionId,
      app_id: "telugu-ai-call-assistant-v1",
      user_phone_number: callerNumber,
      agent_phone_number: aiNumber,
    },
    { "X-Tool-Secret": toolSecret },
  );
  console.log(`Status ${startRes.status}:`, startRes.text);

  console.log("\n2. Testing urgent-alert...");
  const urgentRes = await postJson(
    "urgent-alert",
    {
      interaction_id: interactionId,
      app_id: "telugu-ai-call-assistant-v1",
      user_phone_number: callerNumber,
      agent_phone_number: aiNumber,
      caller_name: "BlueDart Courier",
      reason: "Parcel delivery at gate before 5 PM",
      callback_time: "Before 5 PM",
    },
    { "X-Tool-Secret": toolSecret },
  );
  console.log(`Status ${urgentRes.status}:`, urgentRes.text);

  console.log("\n3. Testing call-ended (signed HMAC-SHA256)...");
  const endedBody = JSON.stringify({
    app_id: "telugu-ai-call-assistant-v1",
    deployment_id: "dep-sim",
    interaction_id: interactionId,
    user_phone_number: callerNumber,
    agent_phone_number: aiNumber,
    duration: 41.5,
    start_datetime: new Date(Date.now() - 42000).toISOString(),
    end_datetime: new Date().toISOString(),
    final_agent_variables: {
      caller_name: "BlueDart Courier",
      reason: "Parcel delivery at main gate",
      callback_time: "Before 5 PM",
      urgency: "urgent",
      summary: "BlueDart parcel delivery waiting at gate before 5 PM.",
    },
    interaction_transcript: [
      {
        role: "agent",
        te_text: "నమస్కారం! నేను శివ గారి AI అసిస్టెంట్‌ని. ఈ కాల్ రికార్డ్ అవుతుంది. చెప్పండి, ఏ విషయం?",
        en_text: "Hello! I am Siva's AI assistant. This call is recorded. What is this about?",
      },
      {
        role: "user",
        te_text: "BlueDart nunchi parcel undi, gate daggara 5 lopu teesukondi.",
        en_text: "Parcel from BlueDart, collect at gate before 5 PM.",
      },
    ],
  });

  const ts = String(Math.floor(Date.now() / 1000));
  const hmacHex = crypto
    .createHmac("sha256", webhookSecret)
    .update(`${ts}.${endedBody}`)
    .digest("hex");

  const endedRes = await fetch(`${BASE_URL}/call-ended`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      "Sarvam-Timestamp": ts,
      "Sarvam-Signature": `sha256=${hmacHex}`,
    },
    body: endedBody,
  });
  console.log(`Status ${endedRes.status}:`, await endedRes.text());
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
