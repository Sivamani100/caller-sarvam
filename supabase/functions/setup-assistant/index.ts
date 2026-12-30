import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { normalizeIndianPhone } from "../_shared/phone.ts";
import {
  createSarvamInboundDeployment,
  extractDeploymentNumbers,
  getSarvamConfig,
  listSarvamDeployments,
  listSarvamWebhooks,
  type SarvamDeploymentRecord,
} from "../_shared/sarvam.ts";
import {
  corsHeaders,
  createServiceClient,
  jsonResponse,
  requireAuthenticatedUser,
} from "../_shared/supabase.ts";

interface SetupRequest {
  action?:
    | "configure"
    | "start_test"
    | "mark_consent"
    | "ensure_default"
    | "check_status"
    | "activate_deployment";
  ai_number?: string;
  own_number?: string;
  carrier?: string;
  sarvam_app_id?: string;
  sarvam_app_version?: number;
  sarvam_connection_id?: string;
  sarvam_deployment_id?: string;
  owner_display_name?: string;
}

const VALID_CARRIERS = new Set(["jio", "airtel", "vi", "bsnl", "other"]);
const FALLBACK_APP_ID = "Conversatio-136ac491-e406";
const FALLBACK_AI_NUMBER = "+917965865618";

async function inspectSarvamLineState(
  supabaseAdmin: ReturnType<typeof createServiceClient>,
  userId: string,
  aiNumber: string | null,
) {
  const { data: assistant } = await supabaseAdmin
    .from("assistants")
    .select("sarvam_app_id, sarvam_app_version, sarvam_deployment_id, sarvam_connection_id")
    .eq("user_id", userId)
    .maybeSingle();

  let deployments: SarvamDeploymentRecord[] = [];
  let sarvamError: string | null = null;
  try {
    deployments = await listSarvamDeployments(100);
  } catch (err) {
    sarvamError = err instanceof Error ? err.message : String(err);
  }

  const normalizedAi = normalizeIndianPhone(aiNumber);
  const matching = deployments.find((d) => {
    if (assistant?.sarvam_deployment_id && d.deployment_id === assistant.sarvam_deployment_id) {
      return true;
    }
    const depNums = extractDeploymentNumbers(d).map((n) => normalizeIndianPhone(n) ?? n);
    if (normalizedAi && depNums.includes(normalizedAi)) {
      return true;
    }
    return false;
  });

  const discoveredConnectionId =
    matching?.connection_configs?.find((c) => typeof c.connection_id === "string" && c.connection_id)
      ?.connection_id ??
    deployments
      .flatMap((d) => d.connection_configs ?? [])
      .find((c) => typeof c.connection_id === "string" && c.connection_id)
      ?.connection_id ??
    null;

  // Auto-sync discovered Sarvam deployment details into assistants table
  if (matching) {
    const updates: Record<string, unknown> = {};
    if (matching.deployment_id !== assistant?.sarvam_deployment_id) {
      updates.sarvam_deployment_id = matching.deployment_id;
    }
    if (
      typeof matching.app_version === "number" &&
      matching.app_version > 0 &&
      matching.app_version !== assistant?.sarvam_app_version
    ) {
      updates.sarvam_app_version = matching.app_version;
    }
    if (discoveredConnectionId && discoveredConnectionId !== assistant?.sarvam_connection_id) {
      updates.sarvam_connection_id = discoveredConnectionId;
    }
    if (Object.keys(updates).length > 0) {
      await supabaseAdmin.from("assistants").update(updates).eq("user_id", userId);
    }
  } else if (discoveredConnectionId && !assistant?.sarvam_connection_id) {
    await supabaseAdmin
      .from("assistants")
      .update({ sarvam_connection_id: discoveredConnectionId })
      .eq("user_id", userId);
  }

  const statusLower = (matching?.status ?? (matching ? "active" : "")).toLowerCase();
  const isReady = Boolean(matching) && statusLower !== "paused";

  return {
    ready: isReady,
    deployment_found: Boolean(matching),
    deployment_id: matching?.deployment_id ?? assistant?.sarvam_deployment_id ?? null,
    deployment_status: matching?.status ?? (matching ? "active" : "missing"),
    app_id: matching?.app_id ?? assistant?.sarvam_app_id ?? FALLBACK_APP_ID,
    app_version: matching?.app_version ?? assistant?.sarvam_app_version ?? 2,
    connection_id: discoveredConnectionId ?? assistant?.sarvam_connection_id ?? null,
    assigned_numbers: matching ? extractDeploymentNumbers(matching) : [],
    schedule: matching?.inbound_config ?? null,
    total_workspace_deployments: deployments.length,
    error: sarvamError,
  };
}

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
    const body = (await req.json()) as SetupRequest;
    const action = body.action ?? "configure";
    const userId = auth.user.id;

    if (action === "mark_consent") {
      const nowIso = new Date().toISOString();
      const { data: existingProfile } = await supabaseAdmin
        .from("profiles")
        .select("id")
        .eq("id", userId)
        .maybeSingle();

      if (existingProfile) {
        const { error } = await supabaseAdmin
          .from("profiles")
          .update({ dpdp_consent_accepted_at: nowIso })
          .eq("id", userId);
        if (error) throw error;
      } else {
        const meta = (auth.user.user_metadata ?? {}) as Record<string, unknown>;
        const fullName =
          (typeof meta.full_name === "string" && meta.full_name.trim()) ||
          (typeof meta.name === "string" && meta.name.trim()) ||
          auth.user.email?.split("@")[0] ||
          "Owner";
        const { error } = await supabaseAdmin.from("profiles").insert({
          id: userId,
          full_name: fullName,
          email: auth.user.email ?? null,
          dpdp_consent_accepted_at: nowIso,
        });
        if (error) throw error;
      }
      return jsonResponse({ ok: true }, 200);
    }

    if (action === "ensure_default") {
      const defaultAppId =
        Deno.env.get("SARVAM_DEFAULT_APP_ID")?.trim() || FALLBACK_APP_ID;
      const defaultAiNumber =
        normalizeIndianPhone(
          Deno.env.get("SARVAM_DEFAULT_AI_NUMBER")?.trim() || FALLBACK_AI_NUMBER,
        ) || FALLBACK_AI_NUMBER;

      await supabaseAdmin
        .from("assistants")
        .update({ sarvam_app_id: defaultAppId })
        .eq("user_id", userId)
        .eq("sarvam_app_id", "");

      const { data: existingOwn } = await supabaseAdmin
        .from("numbers")
        .select("*")
        .eq("user_id", userId)
        .maybeSingle();

      if (existingOwn) {
        return jsonResponse({ ok: true, number: existingOwn }, 200);
      }

      const { data: existingDefaultOwner } = await supabaseAdmin
        .from("numbers")
        .select("id, user_id")
        .eq("ai_number", defaultAiNumber)
        .maybeSingle();

      if (existingDefaultOwner && existingDefaultOwner.user_id !== userId) {
        return jsonResponse(
          { ok: true, number: null, default_number_in_use: true },
          200,
        );
      }

      const { data: created, error: createErr } = await supabaseAdmin
        .from("numbers")
        .upsert(
          {
            user_id: userId,
            ai_number: defaultAiNumber,
            carrier: "jio",
            status: "pending_verification",
          },
          { onConflict: "user_id" },
        )
        .select("*")
        .single();

      if (createErr) throw createErr;
      return jsonResponse({ ok: true, number: created }, 200);
    }

    if (action === "check_status") {
      const { data: numRow } = await supabaseAdmin
        .from("numbers")
        .select("*")
        .eq("user_id", userId)
        .maybeSingle();

      const fallbackAi =
        normalizeIndianPhone(
          Deno.env.get("SARVAM_DEFAULT_AI_NUMBER")?.trim() || FALLBACK_AI_NUMBER,
        ) || FALLBACK_AI_NUMBER;

      const sarvam = await inspectSarvamLineState(
        supabaseAdmin,
        userId,
        numRow?.ai_number ?? fallbackAi,
      );

      const sinceIso = new Date(Date.now() - 15 * 60 * 1000).toISOString();
      const { data: auditRows } = await supabaseAdmin
        .from("webhook_audit_logs")
        .select("endpoint, status, details, created_at")
        .in("endpoint", ["call-start", "call-ended"])
        .gte("created_at", sinceIso)
        .order("created_at", { ascending: false })
        .limit(1);

      return jsonResponse(
        {
          ok: true,
          number: numRow ?? null,
          sarvam,
          latest_audit: auditRows?.[0] ?? null,
        },
        200,
      );
    }

    if (action === "activate_deployment") {
      const connectionId = body.sarvam_connection_id?.trim() || getSarvamConfig().connectionId;
      if (!connectionId) {
        return jsonResponse(
          {
            error:
              "Enter your Sarvam Vobiz connection_id from indus.sarvam.ai (Deploy → Phone Numbers → Sarvam Vobiz).",
          },
          400,
        );
      }

      const { data: assistant } = await supabaseAdmin
        .from("assistants")
        .select("sarvam_app_id, sarvam_app_version")
        .eq("user_id", userId)
        .maybeSingle();

      const { data: numRow } = await supabaseAdmin
        .from("numbers")
        .select("ai_number")
        .eq("user_id", userId)
        .maybeSingle();

      const fallbackAi =
        normalizeIndianPhone(
          Deno.env.get("SARVAM_DEFAULT_AI_NUMBER")?.trim() || FALLBACK_AI_NUMBER,
        ) || FALLBACK_AI_NUMBER;
      const aiNumber = normalizeIndianPhone(body.ai_number) ?? numRow?.ai_number ?? fallbackAi;
      const appId =
        body.sarvam_app_id?.trim() || assistant?.sarvam_app_id || FALLBACK_APP_ID;
      const appVersion =
        typeof body.sarvam_app_version === "number" && body.sarvam_app_version >= 1
          ? Math.floor(body.sarvam_app_version)
          : Math.max(assistant?.sarvam_app_version ?? 3, 3);

      // Persist connection_id immediately even before deployment call completes
      await supabaseAdmin
        .from("assistants")
        .update({
          sarvam_connection_id: connectionId,
          sarvam_app_id: appId,
          sarvam_app_version: appVersion,
        })
        .eq("user_id", userId);

      // Reuse existing deployment if already created for this number
      const existingStatus = await inspectSarvamLineState(supabaseAdmin, userId, aiNumber);
      if (existingStatus.deployment_found && existingStatus.ready) {
        return jsonResponse(
          {
            ok: true,
            already_active: true,
            sarvam: existingStatus,
          },
          200,
        );
      }

      let webhookId: string | null = null;
      try {
        const hooks = await listSarvamWebhooks();
        const targetUrl = `${Deno.env.get("SUPABASE_URL")?.replace(/\/$/, "") || "https://zhpayihqgbpxlxlkxrfy.supabase.co"}/functions/v1/call-ended`;
        const matchedHook =
          hooks.find((h) => h.url === targetUrl) ?? hooks[0] ?? null;
        webhookId = matchedHook?.webhook_id ?? null;
      } catch (_) {}

      const created = await createSarvamInboundDeployment({
        appId,
        appVersion,
        connectionId,
        phoneNumber: aiNumber,
        webhookId,
      });

      await supabaseAdmin
        .from("assistants")
        .update({
          sarvam_deployment_id: created.deployment_id,
          sarvam_connection_id: connectionId,
          sarvam_app_id: created.app_id || appId,
          sarvam_app_version: created.app_version ?? appVersion,
        })
        .eq("user_id", userId);

      const refreshed = await inspectSarvamLineState(supabaseAdmin, userId, aiNumber);
      return jsonResponse(
        {
          ok: true,
          deployment: created,
          sarvam: refreshed,
        },
        200,
      );
    }

    if (action === "start_test") {
      const fallbackAi =
        normalizeIndianPhone(
          Deno.env.get("SARVAM_DEFAULT_AI_NUMBER")?.trim() || FALLBACK_AI_NUMBER,
        ) || FALLBACK_AI_NUMBER;
      const aiNumber = normalizeIndianPhone(body.ai_number || fallbackAi);
      if (!aiNumber) {
        return jsonResponse({ error: "Enter a valid AI phone number (e.g. +917965865618)" }, 400);
      }

      const ownNumber = body.own_number ? normalizeIndianPhone(body.own_number) : undefined;
      if (body.own_number && !ownNumber) {
        return jsonResponse({ error: "Enter a valid 10-digit Indian mobile number" }, 400);
      }

      const carrier =
        body.carrier && VALID_CARRIERS.has(body.carrier) ? body.carrier : undefined;

      const { data: existingAiOwner } = await supabaseAdmin
        .from("numbers")
        .select("id, user_id")
        .eq("ai_number", aiNumber)
        .maybeSingle();

      if (existingAiOwner && existingAiOwner.user_id !== userId) {
        return jsonResponse(
          { error: "This AI number is already assigned to another account" },
          409,
        );
      }

      const { data: currentOwnRow } = await supabaseAdmin
        .from("numbers")
        .select("id, ai_number, own_number, carrier, status, forwarding_verified_at")
        .eq("user_id", userId)
        .maybeSingle();

      const nowIso = new Date().toISOString();
      const upsertRow: Record<string, unknown> = {
        user_id: userId,
        ai_number: aiNumber,
        own_number: ownNumber ?? currentOwnRow?.own_number ?? null,
        carrier: carrier ?? currentOwnRow?.carrier ?? "jio",
        setup_test_requested_at: nowIso,
        status: currentOwnRow?.ai_number === aiNumber ? currentOwnRow.status : "pending_verification",
        forwarding_verified_at:
          currentOwnRow?.ai_number === aiNumber ? currentOwnRow.forwarding_verified_at : null,
      };

      const [{ data: savedNum, error: numErr }, sarvam] = await Promise.all([
        supabaseAdmin.from("numbers").upsert(upsertRow, { onConflict: "user_id" }).select("*").single(),
        inspectSarvamLineState(supabaseAdmin, userId, aiNumber),
      ]);

      if (numErr) throw numErr;

      return jsonResponse({ ok: true, number: savedNum, sarvam }, 200);
    }

    // action === "configure"
    const fallbackAiNumber =
      Deno.env.get("SARVAM_DEFAULT_AI_NUMBER")?.trim() || FALLBACK_AI_NUMBER;
    const aiNumber = normalizeIndianPhone(body.ai_number || fallbackAiNumber);
    if (!aiNumber) {
      return jsonResponse(
        { error: "Enter a valid AI phone number (e.g. +917965865618)" },
        400,
      );
    }

    const ownNumber = body.own_number ? normalizeIndianPhone(body.own_number) : null;
    if (body.own_number && !ownNumber) {
      return jsonResponse({ error: "Enter a valid personal SIM number" }, 400);
    }

    const carrier =
      body.carrier && VALID_CARRIERS.has(body.carrier) ? body.carrier : "jio";

    const { data: existingAiOwner } = await supabaseAdmin
      .from("numbers")
      .select("id, user_id")
      .eq("ai_number", aiNumber)
      .maybeSingle();

    if (existingAiOwner && existingAiOwner.user_id !== userId) {
      return jsonResponse(
        { error: "This AI number is already assigned to another account" },
        409,
      );
    }

    const { data: currentUserNumber } = await supabaseAdmin
      .from("numbers")
      .select("id, ai_number, forwarding_verified_at, status")
      .eq("user_id", userId)
      .maybeSingle();

    const aiNumberChanged =
      !currentUserNumber || currentUserNumber.ai_number !== aiNumber;

    const { data: savedNumber, error: numErr } = await supabaseAdmin
      .from("numbers")
      .upsert(
        {
          user_id: userId,
          ai_number: aiNumber,
          own_number: ownNumber,
          carrier,
          status: aiNumberChanged
            ? "pending_verification"
            : currentUserNumber.status,
          forwarding_verified_at: aiNumberChanged
            ? null
            : currentUserNumber.forwarding_verified_at,
        },
        { onConflict: "user_id" },
      )
      .select("*")
      .single();

    if (numErr) throw numErr;

    const defaultAppId =
      Deno.env.get("SARVAM_DEFAULT_APP_ID")?.trim() || FALLBACK_APP_ID;
    const appId = body.sarvam_app_id?.trim() || defaultAppId;

    const assistantUpdates: Record<string, unknown> = {};
    if (appId) assistantUpdates.sarvam_app_id = appId;
    if (body.sarvam_deployment_id?.trim()) {
      assistantUpdates.sarvam_deployment_id = body.sarvam_deployment_id.trim();
    }
    if (body.sarvam_connection_id?.trim()) {
      assistantUpdates.sarvam_connection_id = body.sarvam_connection_id.trim();
    }
    if (typeof body.sarvam_app_version === "number" && body.sarvam_app_version > 0) {
      assistantUpdates.sarvam_app_version = Math.floor(body.sarvam_app_version);
    }
    if (body.owner_display_name?.trim()) {
      assistantUpdates.owner_display_name = body.owner_display_name.trim();
    }

    if (Object.keys(assistantUpdates).length > 0) {
      const { error: assistErr } = await supabaseAdmin
        .from("assistants")
        .update(assistantUpdates)
        .eq("user_id", userId);
      if (assistErr) throw assistErr;
    }

    return jsonResponse({ ok: true, number: savedNumber }, 200);
  } catch (err) {
    console.error("[setup-assistant] error:", err);
    return jsonResponse(
      { error: err instanceof Error ? err.message : "Failed to save setup" },
      500,
    );
  }
});
