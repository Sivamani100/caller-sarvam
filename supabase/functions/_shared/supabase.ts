import { createClient, type SupabaseClient, type User } from "@supabase/supabase-js";

export const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, x-tool-secret, x-cron-secret",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

export function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

export function createServiceClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !serviceKey) {
    throw new Error("Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY");
  }
  return createClient(url, serviceKey, {
    auth: {
      autoRefreshToken: false,
      persistSession: false,
    },
  });
}

export async function requireAuthenticatedUser(
  req: Request,
  supabaseAdmin: SupabaseClient,
): Promise<{ user: User; error?: never } | { user?: never; error: Response }> {
  const authHeader = req.headers.get("Authorization") ?? "";
  const token = authHeader.replace(/^Bearer\s+/i, "").trim();
  if (!token) {
    return { error: jsonResponse({ error: "Missing Bearer token" }, 401) };
  }

  const { data, error } = await supabaseAdmin.auth.getUser(token);
  if (error || !data?.user) {
    return { error: jsonResponse({ error: "Invalid or expired user token" }, 401) };
  }

  return { user: data.user };
}

export async function writeAuditLog(
  supabaseAdmin: SupabaseClient,
  endpoint: string,
  status: string,
  interactionId?: string | null,
  details?: Record<string, unknown>,
): Promise<void> {
  try {
    await supabaseAdmin.from("webhook_audit_logs").insert({
      endpoint,
      status,
      interaction_id: interactionId ?? null,
      details: details ?? null,
    });
  } catch (err) {
    console.error(`[audit] failed for ${endpoint}:`, err);
  }
}
