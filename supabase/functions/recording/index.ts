import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { fetchSarvamRecording, getSarvamConfig } from "../_shared/sarvam.ts";
import {
  corsHeaders,
  createServiceClient,
  jsonResponse,
  requireAuthenticatedUser,
} from "../_shared/supabase.ts";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "GET") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseAdmin = createServiceClient();
  const auth = await requireAuthenticatedUser(req, supabaseAdmin);
  if (auth.error) return auth.error;

  try {
    const url = new URL(req.url);
    const callId = url.searchParams.get("call_id")?.trim();
    const interactionId = url.searchParams.get("interaction_id")?.trim();

    if (!callId && !interactionId) {
      return jsonResponse({ error: "Provide call_id or interaction_id" }, 400);
    }

    let query = supabaseAdmin
      .from("calls")
      .select(
        "id, user_id, interaction_id, agent_id, recording_available, duration_seconds, start_time, end_time",
      )
      .eq("user_id", auth.user.id);

    query = callId
      ? query.eq("id", callId)
      : query.eq("interaction_id", interactionId!);
    const { data: call, error } = await query.maybeSingle();

    if (error || !call) {
      return jsonResponse({ error: "Call not found" }, 404);
    }

    const durationSec = Number(call.duration_seconds ?? 0);
    if (!call.recording_available && durationSec < 1) {
      return jsonResponse({ error: "No audio captured for this short call" }, 410);
    }

    const { data: assistant } = await supabaseAdmin
      .from("assistants")
      .select("sarvam_app_id")
      .eq("user_id", auth.user.id)
      .maybeSingle();

    const sarvamCfg = getSarvamConfig();
    const candidateAppIds = Array.from(
      new Set(
        [
          call.agent_id,
          assistant?.sarvam_app_id,
          sarvamCfg.defaultAppId,
          "Conversatio-136ac491-e406",
        ]
          .map((id) => (typeof id === "string" ? id.trim() : ""))
          .filter((id) => id.length > 0 && id !== "sarvam-agent"),
      ),
    );

    let sarvamRes: Response | null = null;
    for (const candidateAppId of candidateAppIds) {
      const attemptRes = await fetchSarvamRecording(candidateAppId, call.interaction_id);
      sarvamRes = attemptRes;
      if (attemptRes.ok) {
        const ct = (attemptRes.headers.get("Content-Type") ?? "").toLowerCase();
        if (!ct.includes("application/json")) {
          // Heal flag if previously marked false prematurely right after hangup
          if (!call.recording_available) {
            await supabaseAdmin
              .from("calls")
              .update({ recording_available: true })
              .eq("id", call.id);
          }
          break;
        }
      }
      if (attemptRes.status === 410) {
        break;
      }
    }

    if (!sarvamRes) {
      return jsonResponse({ error: "Recording lookup failed" }, 502);
    }

    if (sarvamRes.status === 410) {
      await supabaseAdmin
        .from("calls")
        .update({ recording_available: false })
        .eq("id", call.id);
      return jsonResponse(
        { error: "Recording expired or removed on Sarvam" },
        410,
      );
    }

    if (sarvamRes.status === 404) {
      const refTimeStr = call.end_time ?? call.start_time;
      const refMs = refTimeStr ? Date.parse(refTimeStr) : Date.now();
      const ageHours = Number.isFinite(refMs)
        ? (Date.now() - refMs) / (3600 * 1000)
        : 0;

      if (durationSec >= 1 && ageHours < 24) {
        // Sarvam stitches WAV shortly after hangup — never permanently disable recent >= 1s calls
        return jsonResponse(
          {
            error: "Recording is still preparing on Sarvam. Tap Play again in a few seconds.",
            retryable: true,
          },
          409,
        );
      }

      await supabaseAdmin
        .from("calls")
        .update({ recording_available: false })
        .eq("id", call.id);
      return jsonResponse(
        { error: "Recording unavailable on Sarvam" },
        410,
      );
    }

    if (!sarvamRes.ok) {
      const text = await sarvamRes.text();
      console.error("[recording] Sarvam fetch error:", sarvamRes.status, text);
      return jsonResponse(
        { error: `Failed to fetch recording (${sarvamRes.status})` },
        502,
      );
    }

    const headers = new Headers(corsHeaders);
    headers.set(
      "Content-Type",
      sarvamRes.headers.get("Content-Type") ?? "audio/wav",
    );
    const contentLen = sarvamRes.headers.get("Content-Length");
    if (contentLen) {
      headers.set("Content-Length", contentLen);
    }
    headers.set("Cache-Control", "private, max-age=300");

    return new Response(sarvamRes.body, {
      status: 200,
      headers,
    });
  } catch (err) {
    console.error("[recording] error:", err);
    return jsonResponse(
      { error: err instanceof Error ? err.message : "Unexpected error" },
      500,
    );
  }
});
