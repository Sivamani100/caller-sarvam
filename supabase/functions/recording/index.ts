import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { fetchSarvamRecording } from "../_shared/sarvam.ts";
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
      .select("id, user_id, interaction_id, agent_id, recording_available")
      .eq("user_id", auth.user.id);

    query = callId ? query.eq("id", callId) : query.eq("interaction_id", interactionId!);
    const { data: call, error } = await query.maybeSingle();

    if (error || !call) {
      return jsonResponse({ error: "Call not found" }, 404);
    }

    if (!call.recording_available) {
      return jsonResponse({ error: "Recording is no longer available" }, 410);
    }

    const sarvamRes = await fetchSarvamRecording(call.agent_id, call.interaction_id);

    if (sarvamRes.status === 404 || sarvamRes.status === 410) {
      await supabaseAdmin
        .from("calls")
        .update({ recording_available: false })
        .eq("id", call.id);
      return jsonResponse(
        { error: "Recording expired or unavailable on Sarvam" },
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
    headers.set("Content-Type", sarvamRes.headers.get("Content-Type") ?? "audio/wav");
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
