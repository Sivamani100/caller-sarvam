import { SignJWT, importPKCS8 } from "jose";
import type { SupabaseClient } from "@supabase/supabase-js";

interface CachedToken {
  accessToken: string;
  expiresAtMs: number;
}

let tokenCache: CachedToken | null = null;

async function getFirebaseAccessToken(): Promise<{ token: string; projectId: string } | null> {
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID")?.trim();
  const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL")?.trim();
  const privateKeyRaw = Deno.env.get("FIREBASE_PRIVATE_KEY")?.replace(/\\n/g, "\n").trim();

  if (!projectId || !clientEmail || !privateKeyRaw) {
    return null;
  }

  const nowMs = Date.now();
  if (tokenCache && tokenCache.expiresAtMs - 60_000 > nowMs) {
    return { token: tokenCache.accessToken, projectId };
  }

  const privateKey = await importPKCS8(privateKeyRaw, "RS256");
  const nowSec = Math.floor(nowMs / 1000);
  const assertion = await new SignJWT({
    scope: "https://www.googleapis.com/auth/firebase.messaging",
  })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(clientEmail)
    .setSubject(clientEmail)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(nowSec)
    .setExpirationTime(nowSec + 3600)
    .sign(privateKey);

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });

  if (!res.ok) {
    const errText = await res.text();
    throw new Error(`Google OAuth token exchange failed (${res.status}): ${errText}`);
  }

  const json = await res.json();
  const expiresInSec = Number(json.expires_in ?? 3600);
  tokenCache = {
    accessToken: json.access_token,
    expiresAtMs: nowMs + expiresInSec * 1000,
  };

  return { token: tokenCache.accessToken, projectId };
}

export interface PushPayload {
  userId: string;
  title: string;
  body: string;
  channelId: "urgent_calls" | "call_summaries";
  highPriority: boolean;
  tag?: string;
  data?: Record<string, string>;
}

export interface PushResult {
  configured: boolean;
  sent: number;
  failed: number;
  deactivated: number;
}

export async function sendUserPushNotifications(
  supabaseAdmin: SupabaseClient,
  payload: PushPayload,
): Promise<PushResult> {
  const auth = await getFirebaseAccessToken();
  if (!auth) {
    console.warn("[fcm] Firebase secrets not configured; skipping push delivery.");
    return { configured: false, sent: 0, failed: 0, deactivated: 0 };
  }

  const { data: devices, error } = await supabaseAdmin
    .from("devices")
    .select("id, fcm_token")
    .eq("user_id", payload.userId)
    .eq("is_active", true);

  if (error || !devices || devices.length === 0) {
    return { configured: true, sent: 0, failed: 0, deactivated: 0 };
  }

  let sent = 0;
  let failed = 0;
  let deactivated = 0;

  await Promise.all(
    devices.map(async (device) => {
      const fcmBody = {
        message: {
          token: device.fcm_token,
          notification: {
            title: payload.title,
            body: payload.body,
          },
          data: payload.data ?? {},
          android: {
            priority: payload.highPriority ? "HIGH" : "NORMAL",
            notification: {
              channel_id: payload.channelId,
              tag: payload.tag,
              sound: "default",
              default_vibrate_timings: true,
              notification_priority: payload.highPriority ? "PRIORITY_MAX" : "PRIORITY_DEFAULT",
            },
          },
        },
      };

      try {
        const res = await fetch(
          `https://fcm.googleapis.com/v1/projects/${auth.projectId}/messages:send`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${auth.accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify(fcmBody),
          },
        );

        if (res.ok) {
          sent++;
          return;
        }

        failed++;
        const errText = await res.text();
        console.error(`[fcm] send failed (${res.status}):`, errText);

        if (
          res.status === 404 ||
          errText.includes("UNREGISTERED") ||
          errText.includes("Requested entity was not found") ||
          errText.includes("INVALID_ARGUMENT")
        ) {
          await supabaseAdmin
            .from("devices")
            .update({ is_active: false })
            .eq("id", device.id);
          deactivated++;
        }
      } catch (err) {
        failed++;
        console.error("[fcm] fetch error:", err);
      }
    }),
  );

  return { configured: true, sent, failed, deactivated };
}
