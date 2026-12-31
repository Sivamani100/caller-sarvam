import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { verifySarvamWebhookSignature } from "../_shared/crypto.ts";
import { sendUserPushNotifications } from "../_shared/fcm.ts";
import { formatDisplayPhone, normalizeIndianPhone } from "../_shared/phone.ts";
import {
  cleanCallerName,
  extractVariables,
  getSarvamConfig,
  normalizeTranscript,
  normalizeUrgency,
  pickString,
  resolveCallbackAtIso,
} from "../_shared/sarvam.ts";
import {
  corsHeaders,
  createServiceClient,
  jsonResponse,
  writeAuditLog,
} from "../_shared/supabase.ts";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseAdmin = createServiceClient();
  const rawBytes = new Uint8Array(await req.arrayBuffer());
  const timestampHeader = req.headers.get("Sarvam-Timestamp");
  const signatureHeader = req.headers.get("Sarvam-Signature");
  const webhookSecret = Deno.env.get("SARVAM_WEBHOOK_SECRET");

  const sigCheck = await verifySarvamWebhookSignature(
    webhookSecret,
    timestampHeader,
    signatureHeader,
    rawBytes,
  );

  if (!sigCheck.ok) {
    await writeAuditLog(supabaseAdmin, "call-ended", "invalid_signature", null, {
      reason: sigCheck.reason,
      hasTimestamp: Boolean(timestampHeader),
      hasSignature: Boolean(signatureHeader),
    });
    return jsonResponse({ error: sigCheck.reason ?? "Invalid signature" }, 401);
  }

  try {
    const rawText = new TextDecoder().decode(rawBytes);
    const payload = JSON.parse(rawText) as Record<string, unknown>;

    const interactionId = pickString(payload, "interaction_id", "attempt_id");
    if (!interactionId) {
      return jsonResponse({ error: "Missing interaction_id" }, 400);
    }

    const appId =
      pickString(payload, "app_id", "agent_id") ??
      getSarvamConfig().defaultAppId ??
      "Conversatio-136ac491-e406";
    const deploymentId = pickString(payload, "deployment_id");

    const aiNumber = normalizeIndianPhone(
      pickString(payload, "agent_phone_number", "to", "called_number"),
    );
    const callerNumber = normalizeIndianPhone(
      pickString(payload, "user_phone_number", "caller_number", "from"),
    );

    // Resolve call owner: primary by AI number, fallback by deployment_id, fallback by unique app_id
    let numberRow: {
      id: string;
      user_id: string;
      own_number: string | null;
      setup_test_requested_at: string | null;
      forwarding_verified_at: string | null;
    } | null = null;

    if (aiNumber) {
      const { data } = await supabaseAdmin
        .from("numbers")
        .select("id, user_id, own_number, setup_test_requested_at, forwarding_verified_at")
        .eq("ai_number", aiNumber)
        .maybeSingle();
      numberRow = data;
    }

    let userId: string | null = numberRow?.user_id ?? null;

    if (!userId && deploymentId) {
      const { data } = await supabaseAdmin
        .from("assistants")
        .select("user_id")
        .eq("sarvam_deployment_id", deploymentId)
        .maybeSingle();
      userId = data?.user_id ?? null;
    }

    if (!userId && appId) {
      const { data } = await supabaseAdmin
        .from("assistants")
        .select("user_id")
        .eq("sarvam_app_id", appId)
        .limit(2);
      if (data && data.length === 1) {
        userId = data[0].user_id;
      }
    }

    if (!userId) {
      await writeAuditLog(supabaseAdmin, "call-ended", "owner_not_found", interactionId, {
        aiNumber,
        deploymentId,
        appId,
      });
      return jsonResponse({ error: "No owner found for incoming webhook" }, 404);
    }

    const vars = extractVariables(payload);
    const durationNum = Number(payload.duration ?? 0);
    const durationSeconds = Number.isFinite(durationNum) && durationNum >= 0 ? durationNum : 0;
    const transcript = normalizeTranscript(
      payload.interaction_transcript ?? payload.transcript,
    );

    let knownName: string | null = null;
    if (callerNumber) {
      const { data: known } = await supabaseAdmin
        .from("known_callers")
        .select("name")
        .eq("user_id", userId)
        .eq("phone_number", callerNumber)
        .maybeSingle();
      knownName = known?.name ?? null;
    }

    const extractedName = cleanCallerName(
      pickString(vars, "caller_name", "lead_name", "name"),
    );
    const callerName = knownName ?? extractedName;
    const reason = pickString(vars, "reason", "call_reason", "interest_area");
    const callbackTime = pickString(
      vars,
      "callback_time",
      "demo_datetime",
      "preferred_callback_time",
    );
    let urgency = normalizeUrgency(
      vars.urgency ?? vars.disposition,
      durationSeconds,
      transcript,
    );
    const summary =
      pickString(vars, "summary", "call_summary") ??
      (urgency === "incomplete"
        ? "Caller disconnected before speaking."
        : reason ?? "Screened call completed.");

    const startTime =
      pickString(payload, "start_datetime", "start_time") ?? new Date().toISOString();
    const endTime = pickString(payload, "end_datetime", "end_time") ?? new Date().toISOString();
    const callbackAt = resolveCallbackAtIso(
      pickString(vars, "callback_iso", "callback_at", "meeting_iso"),
      callbackTime,
      startTime,
    );

    // Check if an urgent mid-call alert already ran for this interaction
    const { data: existingCall } = await supabaseAdmin
      .from("calls")
      .select("id, urgency, urgent_alerted_at, source, caller_name")
      .eq("interaction_id", interactionId)
      .maybeSingle();

    const resolvedCallerName = callerName ?? existingCall?.caller_name ?? null;
    const wasAlreadyUrgentAlerted = Boolean(existingCall?.urgent_alerted_at);
    const isDuplicateWebhookDelivery = existingCall?.source === "webhook";
    if (wasAlreadyUrgentAlerted && urgency !== "spam") {
      urgency = "urgent";
    }

    const nowIso = new Date().toISOString();
    const shouldMarkUrgentAlertNow = urgency === "urgent" && !wasAlreadyUrgentAlerted;

    const { error: upsertErr } = await supabaseAdmin.from("calls").upsert(
      {
        user_id: userId,
        interaction_id: interactionId,
        agent_id: appId,
        deployment_id: deploymentId,
        caller_number: callerNumber,
        caller_name: resolvedCallerName,
        start_time: startTime,
        end_time: endTime,
        duration_seconds: durationSeconds,
        reason,
        callback_time: callbackTime,
        callback_at: callbackAt,
        urgency,
        summary,
        transcript,
        recording_available: durationSeconds >= 1,
        urgent_alerted_at: existingCall?.urgent_alerted_at ?? (shouldMarkUrgentAlertNow ? nowIso : null),
        source: "webhook",
      },
      { onConflict: "interaction_id" },
    );

    if (upsertErr) {
      throw upsertErr;
    }

    // Complete setup verification if call came during active verification window
    if (numberRow?.setup_test_requested_at) {
      const requestedAtMs = Date.parse(numberRow.setup_test_requested_at);
      const isRecent = Number.isFinite(requestedAtMs) && Date.now() - requestedAtMs <= 15 * 60 * 1000;
      const isDifferentOrigin =
        !numberRow.own_number || !callerNumber || callerNumber !== numberRow.own_number;
      if (isRecent && isDifferentOrigin) {
        await supabaseAdmin
          .from("numbers")
          .update({
            forwarding_verified_at: nowIso,
            status: "active",
            last_test_caller_number: callerNumber,
          })
          .eq("id", numberRow.id);
      } else if (isRecent && !isDifferentOrigin) {
        await writeAuditLog(
          supabaseAdmin,
          "call-ended",
          "test_rejected_direct_dial",
          interactionId,
          { aiNumber, callerNumber },
        );
      }
    }

    let pushResult = null;
    if (!isDuplicateWebhookDelivery && urgency === "urgent") {
      const callerDisplay = resolvedCallerName ?? formatDisplayPhone(callerNumber);
      pushResult = await sendUserPushNotifications(supabaseAdmin, {
        userId,
        title: `${callerDisplay} · urgent`,
        body: summary,
        channelId: "urgent_calls",
        highPriority: !wasAlreadyUrgentAlerted,
        tag: interactionId,
        data: {
          type: wasAlreadyUrgentAlerted ? "urgent_summary_update" : "call_urgent",
          interaction_id: interactionId,
          caller_number: callerNumber ?? "",
          caller_name: callerDisplay,
          callback_time: callbackTime ?? "",
          callback_at: callbackAt ?? "",
        },
      });
    } else if (!isDuplicateWebhookDelivery && urgency === "normal") {
      const callerDisplay = resolvedCallerName ?? formatDisplayPhone(callerNumber);
      pushResult = await sendUserPushNotifications(supabaseAdmin, {
        userId,
        title: `${callerDisplay}${callbackTime ? ` · ${callbackTime}` : ""}`,
        body: summary,
        channelId: "call_summaries",
        highPriority: false,
        tag: interactionId,
        data: {
          type: "call_summary",
          interaction_id: interactionId,
          caller_number: callerNumber ?? "",
          caller_name: callerDisplay,
          callback_time: callbackTime ?? "",
          callback_at: callbackAt ?? "",
        },
      });
    }

    await writeAuditLog(supabaseAdmin, "call-ended", "processed", interactionId, {
      userId,
      urgency,
      durationSeconds,
      wasAlreadyUrgentAlerted,
      pushResult,
    });

    return jsonResponse({ ok: true, interaction_id: interactionId, urgency }, 200);
  } catch (err) {
    console.error("[call-ended] error:", err);
    await writeAuditLog(supabaseAdmin, "call-ended", "error", null, {
      message: err instanceof Error ? err.message : String(err),
    });
    return jsonResponse({ error: "Failed to process webhook" }, 500);
  }
});
