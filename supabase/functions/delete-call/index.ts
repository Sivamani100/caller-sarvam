import "jsr:@supabase/functions-js/edge-runtime.d.ts";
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

  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const supabaseAdmin = createServiceClient();
  const auth = await requireAuthenticatedUser(req, supabaseAdmin);
  if (auth.error) return auth.error;

  try {
    const body = (await req.json()) as { call_id?: string };
    const callId = body.call_id?.trim();

    if (!callId) {
      return jsonResponse({ error: "Missing call_id" }, 400);
    }

    const { data: deleted, error } = await supabaseAdmin
      .from("calls")
      .delete()
      .eq("id", callId)
      .eq("user_id", auth.user.id)
      .select("id, interaction_id")
      .maybeSingle();

    if (error) {
      throw error;
    }

    if (!deleted) {
      return jsonResponse({ error: "Call not found" }, 404);
    }

    return jsonResponse(
      {
        ok: true,
        deleted_id: deleted.id,
        interaction_id: deleted.interaction_id,
        retention_notice:
          "Deleted from your app database. Sarvam's provider copy expires automatically under workspace data retention policy.",
      },
      200,
    );
  } catch (err) {
    console.error("[delete-call] error:", err);
    return jsonResponse({ error: "Failed to delete call" }, 500);
  }
});
