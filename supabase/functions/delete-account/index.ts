import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { deleteSarvamDeployment } from "../_shared/sarvam.ts";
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
    const userId = auth.user.id;

    // Best-effort pause/delete of Sarvam deployment if configured
    const { data: assistant } = await supabaseAdmin
      .from("assistants")
      .select("sarvam_deployment_id")
      .eq("user_id", userId)
      .maybeSingle();

    let deploymentRemoved = false;
    if (assistant?.sarvam_deployment_id) {
      deploymentRemoved = await deleteSarvamDeployment(assistant.sarvam_deployment_id);
    }

    const { error: deleteErr } = await supabaseAdmin.auth.admin.deleteUser(userId);
    if (deleteErr) throw deleteErr;

    return jsonResponse(
      {
        ok: true,
        deployment_removed: deploymentRemoved,
        message: "Account and all stored call data have been erased.",
      },
      200,
    );
  } catch (err) {
    console.error("[delete-account] error:", err);
    return jsonResponse({ error: "Failed to delete account" }, 500);
  }
});
