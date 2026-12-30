import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { verifyToolSecret } from "../_shared/crypto.ts";
import { sendUserPushNotifications } from "../_shared/fcm.ts";
import { formatDisplayPhone, normalizeIndianPhone } from "../_shared/phone.ts";
import { pickString } from "../_shared/sarvam.ts";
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

  const expectedSecret = Deno.env.get("SARVAM_TOOL_SECRET");
  if (!verifyToolSecret(req, expectedSecret)) {
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  const supabaseAdmin = createServiceClient();

  try {
    const body = (await req.json()) as Record<string, unknown>;
    const interactionId = pickString(body, "interaction_id", "attempt_id");
    const aiNumber = normalizeIndianPhone(
      pickString(body, "agent_phone_number", "to", "called_number"),
    );
    const callerNumber = normalizeIndianPhone(
      pickString(body, "user_phone_number", "caller_number", "from"),
    );
    const appId =
      pickString(body, "app_id", "agent_id") ??
      Deno.env.get("SARVAM_DEFAULT_APP_ID") ??
      "sarvam-agent";

    const callerName = pickString(body, "caller_name", "name");
    const reason = pickString(body, "reason", "summary") ?? "Urgent call needs your attention";
    const callbackTime = pickString(body, "callback_time") ?? "Now";

    let userId: string | null = null;
    if (aiNumber) {
      const { data: numRow } = await supabaseAdmin
        .from("numbers")
        .select("user_id")
        .eq("ai_number", aiNumber)
        .maybeSingle();
      userId = numRow?.user_id ?? null;
    }

    if (!userId && appId) {
      const { data: assistantRows } = await supabaseAdmin
        .from("assistants")
        .select("user_id")
        .eq("sarvam_app_id", appId)
        .limit(2);
      if (assistantRows && assistantRows.length === 1) {
        userId = assistantRows[0].user_id;
      }
    }

    if (!userId) {
      await writeAuditLog(supabaseAdmin, "urgent-alert", "owner_not_found", interactionId, {
        aiNumber,
        appId,
      });
      return jsonResponse({ notified: false, error: "Owner not found for number" }, 404);
    }

    let resolvedName = callerName;
    if (!resolvedName && callerNumber) {
      const { data: known } = await supabaseAdmin
        .from("known_callers")
        .select("name")
        .eq("user_id", userId)
        .eq("phone_number", callerNumber)
        .maybeSingle();
      resolvedName = known?.name ?? null;
    }

    // Deduplicate: do not ring twice for the same live call
    if (interactionId) {
      const { data: existing } = await supabaseAdmin
        .from("calls")
        .select("id, urgent_alerted_at")
        .eq("interaction_id", interactionId)
        .maybeSingle();

      if (existing?.urgent_alerted_at) {
        return jsonResponse({ ok: true, notified: true, deduplicated: true }, 200);
      }

      const nowIso = new Date().toISOString();
      await supabaseAdmin.from("calls").upsert(
        {
          user_id: userId,
          interaction_id: interactionId,
          agent_id: appId,
          caller_number: callerNumber,
          caller_name: resolvedName,
          start_time: nowIso,
          reason,
          callback_time: callbackTime,
          urgency: "urgent",
          summary: `${resolvedName ?? formatDisplayPhone(callerNumber)}: ${reason}`,
          urgent_alerted_at: nowIso,
          source: "urgent_tool",
          is_read: false,
        },
        { onConflict: "interaction_id" },
      );
    }

    const callerDisplay = resolvedName ?? formatDisplayPhone(callerNumber);
    const pushResult = await sendUserPushNotifications(supabaseAdmin, {
      userId,
      title: `${callerDisplay} · URGENT`,
      body: reason,
      channelId: "urgent_calls",
      highPriority: true,
      tag: interactionId ?? undefined,
      data: {
        type: "urgent_alert",
        interaction_id: interactionId ?? "",
        caller_number: callerNumber ?? "",
      },
    });

    await writeAuditLog(supabaseAdmin, "urgent-alert", "sent", interactionId, {
      userId,
      pushResult,
    });

    return jsonResponse({ ok: true, notified: true, push: pushResult }, 200);
  } catch (err) {
    console.error("[urgent-alert] error:", err);
    await writeAuditLog(supabaseAdmin, "urgent-alert", "error", null, {
      message: err instanceof Error ? err.message : String(err),
    });
    return jsonResponse({ error: "Failed to process urgent alert" }, 500);
  }
});
