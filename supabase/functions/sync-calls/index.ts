import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { verifyToolSecret } from "../_shared/crypto.ts";
import { sendUserPushNotifications } from "../_shared/fcm.ts";
import { formatDisplayPhone, normalizeIndianPhone } from "../_shared/phone.ts";
import {
  cleanCallerName,
  extractVariables,
  fetchSarvamInteractions,
  normalizeInteractionTranscript,
  normalizeUrgency,
  pickString,
  resolveCallbackAtIso,
} from "../_shared/sarvam.ts";
import {
  corsHeaders,
  createServiceClient,
  jsonResponse,
  requireAuthenticatedUser,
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
  const isCronAuthorized = verifyToolSecret(req, Deno.env.get("CRON_SECRET"));
  let targetUserId: string | null = null;

  if (!isCronAuthorized) {
    const auth = await requireAuthenticatedUser(req, supabaseAdmin);
    if (auth.error) return auth.error;
    targetUserId = auth.user.id;
  }

  try {
    let assistantQuery = supabaseAdmin
      .from("assistants")
      .select("user_id, sarvam_app_id, sarvam_deployment_id")
      .neq("sarvam_app_id", "");

    if (targetUserId) {
      assistantQuery = assistantQuery.eq("user_id", targetUserId);
    }

    const { data: assistants, error: assistantErr } = await assistantQuery;
    if (assistantErr) throw assistantErr;

    const defaultAppId = Deno.env.get("SARVAM_DEFAULT_APP_ID")?.trim() ?? "";
    const appIds = Array.from(
      new Set(
        [
          ...(assistants ?? []).map((a) => a.sarvam_app_id),
          ...(defaultAppId ? [defaultAppId] : []),
        ].filter(Boolean),
      ),
    );

    if (appIds.length === 0) {
      return jsonResponse({ ok: true, synced: 0, message: "No configured sarvam_app_id" }, 200);
    }

    const endDatetime = new Date().toISOString();
    let insertedCount = 0;
    let scannedCount = 0;

    for (const appId of appIds) {
      const { data: cursor } = await supabaseAdmin
        .from("sync_cursors")
        .select("last_synced_at")
        .eq("sarvam_app_id", appId)
        .maybeSingle();

      // Overlap by 2 hours before last_synced_at (or fall back to 48 hours) to avoid missing delayed logs
      const fallbackStartMs = Date.now() - 48 * 60 * 60 * 1000;
      const cursorMs = cursor?.last_synced_at ? Date.parse(cursor.last_synced_at) : NaN;
      const startMs = Number.isFinite(cursorMs)
        ? Math.min(cursorMs - 2 * 60 * 60 * 1000, Date.now() - 5 * 60 * 1000)
        : fallbackStartMs;
      const startDatetime = new Date(startMs).toISOString();

      const interactions = await fetchSarvamInteractions(appId, {
        startDatetime,
        endDatetime,
        limit: 100,
        includeTranscript: true,
      });
      scannedCount += interactions.length;

      for (const item of interactions) {
        if (item.is_debug_call === 1 || item.is_debug_call === true) {
          continue;
        }

        const interactionId = pickString(item, "interaction_id", "id", "attempt_id");
        if (!interactionId) continue;

        const { data: existing } = await supabaseAdmin
          .from("calls")
          .select("id")
          .eq("interaction_id", interactionId)
          .maybeSingle();

        if (existing) continue;

        const aiNumber = normalizeIndianPhone(
          pickString(item, "agent_phone_number", "bot_contact_identifier", "to", "called_number"),
        );
        const callerNumber = normalizeIndianPhone(
          pickString(item, "user_phone_number", "user_contact", "caller_number", "from"),
        );
        const deploymentId = pickString(item, "deployment_id");

        let ownerUserId: string | null = targetUserId;
        if (!ownerUserId && aiNumber) {
          const { data: numRow } = await supabaseAdmin
            .from("numbers")
            .select("user_id")
            .eq("ai_number", aiNumber)
            .maybeSingle();
          ownerUserId = numRow?.user_id ?? null;
        }
        if (!ownerUserId && deploymentId) {
          const matched = (assistants ?? []).find(
            (a) => a.sarvam_deployment_id === deploymentId,
          );
          ownerUserId = matched?.user_id ?? null;
        }
        if (!ownerUserId) {
          const matchingAppOwners = (assistants ?? []).filter(
            (a) => a.sarvam_app_id === appId,
          );
          if (matchingAppOwners.length === 1) {
            ownerUserId = matchingAppOwners[0].user_id;
          }
        }
        if (!ownerUserId) continue;

        let knownName: string | null = null;
        if (callerNumber) {
          const { data: known } = await supabaseAdmin
            .from("known_callers")
            .select("name")
            .eq("user_id", ownerUserId)
            .eq("phone_number", callerNumber)
            .maybeSingle();
          knownName = known?.name ?? null;
        }

        const vars = extractVariables(item);
        const durationNum = Number(item.duration_in_seconds ?? item.duration ?? 0);
        const durationSeconds = Number.isFinite(durationNum) && durationNum >= 0 ? durationNum : 0;
        const transcript = normalizeInteractionTranscript(item);
        const urgency = normalizeUrgency(
          vars.urgency ?? vars.disposition,
          durationSeconds,
          transcript,
        );
        const callerName =
          knownName ?? cleanCallerName(pickString(vars, "caller_name", "lead_name", "name"));
        const reason = pickString(vars, "reason", "call_reason", "interest_area");
        const callbackTime = pickString(
          vars,
          "callback_time",
          "demo_datetime",
          "preferred_callback_time",
        );
        const summary =
          pickString(vars, "summary", "call_summary") ??
          (urgency === "incomplete"
            ? "Caller disconnected before speaking."
            : reason ?? "Synced call summary.");

        const startTime =
          pickString(item, "start_datetime", "start_time") ?? new Date().toISOString();
        const endTime = pickString(item, "end_datetime", "end_time") ?? null;
        const callbackAt = resolveCallbackAtIso(
          pickString(vars, "callback_iso", "callback_at", "meeting_iso"),
          callbackTime,
          startTime,
        );

        const { error: insertErr } = await supabaseAdmin.from("calls").insert({
          user_id: ownerUserId,
          interaction_id: interactionId,
          agent_id: appId,
          deployment_id: deploymentId,
          caller_number: callerNumber,
          caller_name: callerName,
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
          source: "sync",
        });

        if (insertErr) continue;
        insertedCount++;

        // Only push if call happened within the last 30 minutes and isn't spam/incomplete
        const startMs = Date.parse(startTime);
        const isFresh = Number.isFinite(startMs) && Date.now() - startMs <= 30 * 60 * 1000;
        if (isFresh && (urgency === "urgent" || urgency === "normal")) {
          const callerDisplay = callerName ?? formatDisplayPhone(callerNumber);
          await sendUserPushNotifications(supabaseAdmin, {
            userId: ownerUserId,
            title:
              urgency === "urgent"
                ? `${callerDisplay} · urgent`
                : `${callerDisplay}${callbackTime ? ` · ${callbackTime}` : ""}`,
            body: summary,
            channelId: urgency === "urgent" ? "urgent_calls" : "call_summaries",
            highPriority: urgency === "urgent",
            tag: interactionId,
            data: {
              type: "call_synced",
              interaction_id: interactionId,
              caller_number: callerNumber ?? "",
              caller_name: callerDisplay,
              callback_time: callbackTime ?? "",
              callback_at: callbackAt ?? "",
            },
          });
        }
      }

      await supabaseAdmin.from("sync_cursors").upsert(
        {
          sarvam_app_id: appId,
          last_synced_at: new Date().toISOString(),
        },
        { onConflict: "sarvam_app_id" },
      );
    }

    await writeAuditLog(supabaseAdmin, "sync-calls", "completed", null, {
      scannedCount,
      insertedCount,
      scope: targetUserId ? "user" : "cron",
    });

    return jsonResponse({ ok: true, scanned: scannedCount, inserted: insertedCount }, 200);
  } catch (err) {
    console.error("[sync-calls] error:", err);
    await writeAuditLog(supabaseAdmin, "sync-calls", "error", null, {
      message: err instanceof Error ? err.message : String(err),
    });
    return jsonResponse(
      { error: err instanceof Error ? err.message : "Sync failed" },
      500,
    );
  }
});
