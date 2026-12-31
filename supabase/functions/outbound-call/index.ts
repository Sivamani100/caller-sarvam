import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { normalizeIndianPhone } from "../_shared/phone.ts";
import {
  cleanCallerName,
  extractVariables,
  fetchSarvamAttempts,
  fetchSarvamInteractions,
  getSarvamConfig,
  initiateSarvamOutboundCall,
  listSarvamDeployments,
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
} from "../_shared/supabase.ts";

interface OutboundTargetInput {
  phone_number: string;
  contact_name?: string;
  purpose?: string;
}

interface OutboundRequest {
  action?: "start_calling" | "refresh_status";
  queue_ids?: string[];
  targets?: OutboundTargetInput[];
  connection_id?: string;
  app_version?: number;
}

const FALLBACK_APP_ID = "Conversatio-136ac491-e406";
const FALLBACK_AI_NUMBER = "+917965865618";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseAdmin = createServiceClient();
  const auth = await requireAuthenticatedUser(req, supabaseAdmin);
  if (auth.error) return auth.error;

  try {
    const body = (await req.json().catch(() => ({}))) as OutboundRequest;
    const action = body.action ?? "start_calling";
    const userId = auth.user.id;
    const sarvamCfg = getSarvamConfig();

    const [{ data: assistant }, { data: numberRow }] = await Promise.all([
      supabaseAdmin
        .from("assistants")
        .select(
          "sarvam_app_id, sarvam_app_version, sarvam_connection_id, sarvam_deployment_id, owner_display_name, status_note, status_expires_at, allowed_info",
        )
        .eq("user_id", userId)
        .maybeSingle(),
      supabaseAdmin
        .from("numbers")
        .select("ai_number")
        .eq("user_id", userId)
        .maybeSingle(),
    ]);

    let appId = assistant?.sarvam_app_id?.trim() || sarvamCfg.defaultAppId || FALLBACK_APP_ID;
    let appVersion =
      typeof body.app_version === "number" && body.app_version >= 1
        ? Math.floor(body.app_version)
        : Math.max(assistant?.sarvam_app_version ?? sarvamCfg.defaultAppVersion ?? 3, 3);
    let connectionId =
      body.connection_id?.trim() ||
      assistant?.sarvam_connection_id?.trim() ||
      sarvamCfg.connectionId;
    const agentPhoneNumber =
      normalizeIndianPhone(numberRow?.ai_number) ??
      normalizeIndianPhone(Deno.env.get("SARVAM_DEFAULT_AI_NUMBER")) ??
      FALLBACK_AI_NUMBER;

    // Always keep connection_id and live deployed app_version synced from Sarvam unless explicitly pinned
    if (!connectionId || !body.app_version) {
      try {
        const deployments = await listSarvamDeployments(50);
        const match =
          deployments.find((d) => d.deployment_id === assistant?.sarvam_deployment_id) ??
          deployments.find((d) => (d.connection_configs?.length ?? 0) > 0) ??
          null;
        const foundConn = match?.connection_configs?.find(
          (c) => typeof c.connection_id === "string" && c.connection_id.trim().length > 0,
        )?.connection_id?.trim();
        if (foundConn && !connectionId) {
          connectionId = foundConn;
        }
        if (match) {
          const updates: Record<string, unknown> = {};
          if (!body.app_version && typeof match.app_version === "number" && match.app_version >= 1) {
            appVersion = match.app_version;
            if (match.app_version !== assistant?.sarvam_app_version) {
              updates.sarvam_app_version = match.app_version;
            }
          }
          if (match.app_id && match.app_id !== assistant?.sarvam_app_id) {
            appId = match.app_id;
            updates.sarvam_app_id = match.app_id;
          }
          if (match.deployment_id && match.deployment_id !== assistant?.sarvam_deployment_id) {
            updates.sarvam_deployment_id = match.deployment_id;
          }
          if (foundConn && foundConn !== assistant?.sarvam_connection_id) {
            updates.sarvam_connection_id = foundConn;
          }
          if (Object.keys(updates).length > 0) {
            await supabaseAdmin.from("assistants").update(updates).eq("user_id", userId);
          }
        }
      } catch (_) {}
    }

    if (action === "refresh_status") {
      const { data: activeRows, error: fetchErr } = await supabaseAdmin
        .from("outbound_calls")
        .select("*")
        .eq("user_id", userId)
        .in("status", ["dialing"])
        .order("created_at", { ascending: false })
        .limit(50);

      if (fetchErr) throw fetchErr;
      if (!activeRows || activeRows.length === 0) {
        return jsonResponse({ ok: true, updated: 0 }, 200);
      }

      const endDt = new Date().toISOString();
      const startDt = new Date(Date.now() - 48 * 3600 * 1000).toISOString();
      const [attempts, interactions] = await Promise.all([
        fetchSarvamAttempts(appId, { startDatetime: startDt, endDatetime: endDt, limit: 200 }),
        fetchSarvamInteractions(appId, {
          startDatetime: startDt,
          endDatetime: endDt,
          limit: 200,
          includeTranscript: true,
        }),
      ]);

      const attemptById = new Map<string, Record<string, unknown>>();
      for (const a of attempts) {
        const aid = pickString(a, "attempt_id");
        if (aid && aid !== "NO_JOB_ID") attemptById.set(aid, a);
      }

      const interactionByJobOrId = new Map<string, Record<string, unknown>>();
      for (const inter of interactions) {
        const iid = pickString(inter, "interaction_id");
        const jid = pickString(inter, "job_id");
        if (iid) interactionByJobOrId.set(iid, inter);
        if (jid && jid !== "NO_JOB_ID") interactionByJobOrId.set(jid, inter);
      }

      let updatedCount = 0;
      for (const row of activeRows) {
        const attemptId = row.sarvam_attempt_id as string | null;
        if (!attemptId) continue;

        const attempt = attemptById.get(attemptId);
        const interaction =
          interactionByJobOrId.get(attemptId) ??
          (attempt && typeof attempt.interaction_id === "string"
            ? interactionByJobOrId.get(attempt.interaction_id)
            : undefined);

        if (!attempt && !interaction) continue;

        const connStatus = String(attempt?.connectivity_status ?? "").toLowerCase();
        const failureReason = pickString(
          (attempt ?? interaction ?? {}) as Record<string, unknown>,
          "failure_reason",
        );
        const durationNum = Number(
          interaction?.duration_in_seconds ?? attempt?.duration_in_seconds ?? 0,
        );
        const durationSeconds = Number.isFinite(durationNum) ? durationNum : 0;
        const interactionId = pickString(
          (interaction ?? attempt ?? {}) as Record<string, unknown>,
          "interaction_id",
        );

        let nextStatus: "completed" | "failed" | "dialing" = "dialing";
        if (interaction || connStatus === "connected" || connStatus === "completed") {
          nextStatus = "completed";
        } else if (
          connStatus === "failed" ||
          connStatus === "busy" ||
          connStatus === "no_answer" ||
          (failureReason && failureReason !== "NO_FAILURE_REASON")
        ) {
          nextStatus = "failed";
        }

        if (nextStatus === "dialing") continue;

        const cleanFailureReason =
          failureReason && failureReason !== "NO_FAILURE_REASON"
            ? failureReason
            : null;
        const friendlyError =
          nextStatus === "failed"
            ? cleanFailureReason ??
              (connStatus === "busy"
                ? "Line was busy"
                : connStatus === "no_answer"
                  ? "No answer from recipient"
                  : `Call ${connStatus || "failed"}`)
            : null;

        await supabaseAdmin
          .from("outbound_calls")
          .update({
            status: nextStatus,
            sarvam_interaction_id: interactionId,
            failure_reason: cleanFailureReason,
            error_message: friendlyError,
            duration_seconds: durationSeconds,
            started_at:
              pickString(
                (interaction ?? attempt ?? {}) as Record<string, unknown>,
                "start_datetime",
                "attempted_at",
              ) ?? row.started_at,
            ended_at:
              pickString(
                (interaction ?? attempt ?? {}) as Record<string, unknown>,
                "end_datetime",
              ) ?? new Date().toISOString(),
          })
          .eq("id", row.id);
        updatedCount++;

        // Store completed conversation transcript/summary in user's Calls inbox
        if (interaction && interactionId) {
          const vars = extractVariables(interaction);
          const transcript = normalizeInteractionTranscript(interaction);
          const urgency = normalizeUrgency(
            vars.urgency ?? vars.disposition,
            durationSeconds,
            transcript,
          );
          const summary =
            pickString(vars, "summary", "call_summary") ??
            (row.purpose
              ? `Outbound call (${row.purpose}) finished in ${Math.round(durationSeconds)}s.`
              : `Outbound AI call completed (${Math.round(durationSeconds)}s).`);

          const callbackTime = pickString(vars, "callback_time", "demo_datetime");
          const outStart =
            pickString(interaction, "start_datetime", "attempted_at") ??
            new Date().toISOString();
          const callbackAt = resolveCallbackAtIso(
            pickString(vars, "callback_iso", "callback_at", "meeting_iso"),
            callbackTime,
            outStart,
          );

          await supabaseAdmin.from("calls").upsert(
            {
              user_id: userId,
              interaction_id: interactionId,
              agent_id: appId,
              caller_number: row.phone_number,
              caller_name:
                cleanCallerName(row.contact_name) ??
                cleanCallerName(pickString(vars, "caller_name", "lead_name", "name")),
              start_time: outStart,
              end_time: pickString(interaction, "end_datetime") ?? null,
              duration_seconds: durationSeconds,
              reason: row.purpose || pickString(vars, "reason", "call_reason", "interest_area"),
              callback_time: callbackTime,
              callback_at: callbackAt,
              urgency,
              summary,
              transcript,
              recording_available: durationSeconds >= 1,
              source: "sync",
            },
            { onConflict: "interaction_id" },
          );
        }
      }

      return jsonResponse({ ok: true, updated: updatedCount }, 200);
    }

    // action === "start_calling"
    if (Array.isArray(body.targets) && body.targets.length > 0) {
      const inserts: Array<Record<string, unknown>> = [];
      for (const t of body.targets) {
        const normalized = normalizeIndianPhone(t.phone_number);
        if (!normalized) continue;
        inserts.push({
          user_id: userId,
          phone_number: normalized,
          contact_name: t.contact_name?.trim() || null,
          purpose: t.purpose?.trim() || "",
          status: "queued",
        });
      }
      if (inserts.length > 0) {
        const { error: insertErr } = await supabaseAdmin.from("outbound_calls").insert(inserts);
        if (insertErr) throw insertErr;
      }
    }

    if (!connectionId) {
      return jsonResponse(
        {
          error:
            "Missing Sarvam Vobiz connection_id. Open Setup → Connect Sarvam Line, paste your connection_id from indus.sarvam.ai, and tap Activate AI Line first.",
          code: "MISSING_CONNECTION_ID",
        },
        400,
      );
    }

    const isRetrySelection = Array.isArray(body.queue_ids) && body.queue_ids.length > 0;
    let queueQuery = supabaseAdmin
      .from("outbound_calls")
      .select("*")
      .eq("user_id", userId)
      .in("status", isRetrySelection ? ["queued", "failed"] : ["queued"])
      .order("created_at", { ascending: true })
      .limit(20);

    if (isRetrySelection) {
      queueQuery = queueQuery.in("id", body.queue_ids!);
    }

    const { data: queuedRows, error: qErr } = await queueQuery;
    if (qErr) throw qErr;

    if (!queuedRows || queuedRows.length === 0) {
      return jsonResponse(
        { ok: true, started: 0, failed: 0, message: "No numbers in queue to call" },
        200,
      );
    }

    const results: Array<{
      id: string;
      phone_number: string;
      status: string;
      attempt_id?: string;
      error?: string;
    }> = [];
    let startedCount = 0;
    let failedCount = 0;

    for (const row of queuedRows) {
      const normalized = normalizeIndianPhone(row.phone_number as string);
      if (!normalized) {
        failedCount++;
        await supabaseAdmin
          .from("outbound_calls")
          .update({
            status: "failed",
            error_message: "Invalid phone number",
          })
          .eq("id", row.id);
        results.push({
          id: row.id as string,
          phone_number: row.phone_number as string,
          status: "failed",
          error: "Invalid phone number",
        });
        continue;
      }

      try {
        const contactName =
          typeof row.contact_name === "string" && row.contact_name.trim().length > 0
            ? row.contact_name.trim()
            : "";
        const instructionText =
          typeof row.purpose === "string" && row.purpose.trim().length > 0
            ? row.purpose.trim()
            : "Introduce Gateway Software Solutions website, mobile app, and custom software services politely, find out what software or website they need, collect their name, and book a callback time for our developer.";
        const expiresAtMs = assistant?.status_expires_at
          ? Date.parse(assistant.status_expires_at)
          : NaN;
        const activeStatusNote =
          Number.isFinite(expiresAtMs) && expiresAtMs <= Date.now()
            ? ""
            : (assistant?.status_note ?? "");

        const res = await initiateSarvamOutboundCall({
          appId,
          appVersion,
          connectionId,
          agentPhoneNumber,
          userPhoneNumber: normalized,
          initialBotMessage: contactName
            ? `హలో ${contactName} గారూ! గేట్‌వే సాఫ్ట్‌వేర్ సొల్యూషన్స్ నుంచి అపర్ణ మాట్లాడుతున్నానండి. ఒక్క నిమిషం ఫ్రీగా ఉన్నారా?`
            : "హలో అండి! గేట్‌వే సాఫ్ట్‌వేర్ సొల్యూషన్స్ నుంచి అపర్ణ మాట్లాడుతున్నానండి. ఒక్క నిమిషం ఫ్రీగా ఉన్నారా?",
          agentVariables: {
            call_direction: "outbound",
            company_name: "Gateway Software Solutions",
            representative_name: "Aparna",
            website_url: "https://www.gatewaywebs.com",
            company_phone: "+91 93911 15006",
            caller_name: contactName,
            contact_name: contactName,
            outbound_instruction: instructionText,
            status_note: activeStatusNote,
            allowed_info: assistant?.allowed_info ?? "",
            owner_name: assistant?.owner_display_name || "Gateway Software Solutions",
          },
        });

        await supabaseAdmin
          .from("outbound_calls")
          .update({
            status: "dialing",
            sarvam_attempt_id: res.attempt_id,
            error_message: null,
            failure_reason: null,
            started_at: new Date().toISOString(),
          })
          .eq("id", row.id);

        startedCount++;
        results.push({
          id: row.id as string,
          phone_number: normalized,
          status: "dialing",
          attempt_id: res.attempt_id,
        });
      } catch (callErr) {
        const errMsg = callErr instanceof Error ? callErr.message : String(callErr);
        await supabaseAdmin
          .from("outbound_calls")
          .update({
            status: "failed",
            error_message: errMsg,
          })
          .eq("id", row.id);
        failedCount++;
        results.push({
          id: row.id as string,
          phone_number: normalized,
          status: "failed",
          error: errMsg,
        });
      }
    }

    return jsonResponse(
      {
        ok: true,
        started: startedCount,
        failed: failedCount,
        results,
      },
      200,
    );
  } catch (err) {
    console.error("[outbound-call] error:", err);
    return jsonResponse(
      { error: err instanceof Error ? err.message : "Failed to run outbound call" },
      500,
    );
  }
});
