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
    const body = (await req.json()) as {
      fcm_token?: string;
      platform?: "android" | "ios";
      device_label?: string;
      deactivate?: boolean;
    };

    const token = body.fcm_token?.trim();
    if (!token) {
      return jsonResponse({ error: "Missing fcm_token" }, 400);
    }

    if (body.deactivate) {
      await supabaseAdmin
        .from("devices")
        .update({ is_active: false })
        .eq("fcm_token", token)
        .eq("user_id", auth.user.id);
      return jsonResponse({ ok: true, deactivated: true }, 200);
    }

    const platform = body.platform === "ios" ? "ios" : "android";
    const { error } = await supabaseAdmin.from("devices").upsert(
      {
        user_id: auth.user.id,
        fcm_token: token,
        platform,
        device_label: body.device_label?.trim() || null,
        is_active: true,
        last_seen_at: new Date().toISOString(),
      },
      { onConflict: "fcm_token" },
    );

    if (error) throw error;

    return jsonResponse({ ok: true }, 200);
  } catch (err) {
    console.error("[register-device] error:", err);
    return jsonResponse({ error: "Failed to register device" }, 500);
  }
});
