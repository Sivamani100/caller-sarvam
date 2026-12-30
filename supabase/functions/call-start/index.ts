import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { verifyToolSecret } from "../_shared/crypto.ts";
import { normalizeIndianPhone } from "../_shared/phone.ts";
import {
  corsHeaders,
  createServiceClient,
  jsonResponse,
  writeAuditLog,
} from "../_shared/supabase.ts";

interface CallStartContext {
  user_id: string;
  number_id: string;
  ai_number: string;
  own_number: string | null;
  setup_test_requested_at: string | null;
  forwarding_verified_at: string | null;
  sarvam_app_id: string;
  owner_name: string;
  greeting_template: string;
  status_note: string;
  allowed_info: string;
  preferred_language: string;
  summary_language: string;
  is_active: boolean;
  caller_name: string;
}

const DEFAULT_FALLBACK = {
  owner_name: "Owner",
  status_note: "unavailable right now",
  caller_name: "",
  allowed_info: "",
  preferred_language: "te-IN",
  summary_language: "en",
  assistant_enabled: true,
  is_loop_call: false,
  greeting:
    "నమస్కారం! నేను Owner గారి AI అసిస్టెంట్‌ని. ఈ కాల్ రికార్డ్ అవుతుంది. చెప్పండి, ఏ విషయం?",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseAdmin = createServiceClient();
  const expectedSecret = Deno.env.get("SARVAM_TOOL_SECRET");
  if (!verifyToolSecret(req, expectedSecret)) {
    EdgeRuntime.waitUntil(
      writeAuditLog(supabaseAdmin, "call-start", "unauthorized", null, {
        hasSecretHeader: Boolean(
          req.headers.get("x-tool-secret") ?? req.headers.get("X-Tool-Secret"),
        ),
      }),
    );
    return jsonResponse({ error: "Unauthorized" }, 401);
  }

  try {
    const body = (await req.json().catch(() => ({}))) as Record<string, unknown>;
    const interactionId =
      typeof body.interaction_id === "string" ? body.interaction_id : null;

    const rawAiNumber =
      (typeof body.agent_phone_number === "string" && body.agent_phone_number) ||
      (typeof body.to === "string" && body.to) ||
      (typeof body.called_number === "string" && body.called_number) ||
      null;
    const rawCallerNumber =
      (typeof body.user_phone_number === "string" && body.user_phone_number) ||
      (typeof body.caller_number === "string" && body.caller_number) ||
      (typeof body.from === "string" && body.from) ||
      null;

    const aiNumber = normalizeIndianPhone(rawAiNumber);
    const callerNumber = normalizeIndianPhone(rawCallerNumber);

    if (!aiNumber) {
      EdgeRuntime.waitUntil(
        writeAuditLog(supabaseAdmin, "call-start", "missing_ai_number", interactionId, {
          rawAiNumber,
          rawCallerNumber,
        }),
      );
      return jsonResponse({ ...DEFAULT_FALLBACK, matched: false }, 200);
    }

    // Loop prevention guard (if AI ever dialed its own forwarded SIM in future V2)
    if (callerNumber && callerNumber === aiNumber) {
      return jsonResponse(
        {
          ...DEFAULT_FALLBACK,
          matched: true,
          is_loop_call: true,
          assistant_enabled: false,
        },
        200,
      );
    }

    const { data, error } = await supabaseAdmin.rpc("get_call_start_context", {
      p_ai_number: aiNumber,
      p_caller_number: callerNumber,
    });

    if (error || !Array.isArray(data) || data.length === 0) {
      EdgeRuntime.waitUntil(
        writeAuditLog(supabaseAdmin, "call-start", "unmatched_number", interactionId, {
          aiNumber,
          callerNumber,
          error: error?.message ?? null,
        }),
      );
      return jsonResponse({ ...DEFAULT_FALLBACK, matched: false }, 200);
    }

    const ctx = data[0] as CallStartContext;
    const ownerName = ctx.owner_name || "Owner";
    const greeting = (ctx.greeting_template || DEFAULT_FALLBACK.greeting).replaceAll(
      "{owner_name}",
      ownerName,
    );

    // Non-blocking setup test verification handshake
    if (ctx.setup_test_requested_at) {
      const requestedAtMs = Date.parse(ctx.setup_test_requested_at);
      const isRecentTest = Number.isFinite(requestedAtMs) && Date.now() - requestedAtMs <= 15 * 60 * 1000;
      const isDifferentOrigin = !ctx.own_number || !callerNumber || callerNumber !== ctx.own_number;

      if (isRecentTest && isDifferentOrigin) {
        EdgeRuntime.waitUntil(
          supabaseAdmin
            .from("numbers")
            .update({
              forwarding_verified_at: new Date().toISOString(),
              status: "active",
              last_test_caller_number: callerNumber,
            })
            .eq("id", ctx.number_id)
            .then(() => undefined),
        );
      } else if (isRecentTest && !isDifferentOrigin) {
        EdgeRuntime.waitUntil(
          writeAuditLog(
            supabaseAdmin,
            "call-start",
            "test_rejected_direct_dial",
            interactionId,
            { aiNumber, callerNumber },
          ),
        );
      }
    }

    return jsonResponse(
      {
        matched: true,
        owner_name: ownerName,
        status_note: ctx.status_note || "",
        caller_name: ctx.caller_name || "",
        allowed_info: ctx.allowed_info || "",
        preferred_language: ctx.preferred_language || "te-IN",
        summary_language: ctx.summary_language || "en",
        assistant_enabled: ctx.is_active,
        is_loop_call: false,
        greeting,
      },
      200,
    );
  } catch (err) {
    console.error("[call-start] fail-open fallback triggered:", err);
    EdgeRuntime.waitUntil(
      writeAuditLog(supabaseAdmin, "call-start", "error_fail_open", null, {
        message: err instanceof Error ? err.message : String(err),
      }),
    );
    return jsonResponse({ ...DEFAULT_FALLBACK, matched: false, fail_open: true }, 200);
  }
});
