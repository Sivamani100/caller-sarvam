#!/usr/bin/env node
/**
 * Sarvam Voice Agents (Samvaad) Provisioning & Operations Helper (Node 18+)
 *
 * Verified against https://docs.sarvam.ai/api-reference/conversations.md
 * Requires: SARVAM_API_KEY (Samvaad key: sk_samvaad_...)
 * Optional: SARVAM_ORG_ID, SARVAM_WORKSPACE_ID (pre-configured defaults below)
 *
 * Commands (all commands print pure JSON to stdout; status messages go to stderr):
 *   create-secret
 *   create-webhook
 *   list-webhooks
 *   delete-webhook <webhook_id>
 *   list-deployments
 *   create-deployment <app_id> <app_version> <connection_id> <+917965865618> [webhook_id]
 *   update-deployment <deployment_id> <app_version>
 *   list-deliveries <deployment_id>
 *   retry-deliveries <deployment_id> <attempt_id...>
 *   list-interactions <app_id> [hours_back=24]
 *   create-outbound <app_id> <app_version> <connection_id> <agent_phone> <to_phone> [webhook_id]
 */

const SUPABASE_WEBHOOK_URL =
  process.env.SUPABASE_WEBHOOK_URL ||
  "https://zhpayihqgbpxlxlkxrfy.supabase.co/functions/v1/call-ended";

const apiKey = process.env.SARVAM_API_KEY?.trim();
const orgId =
  process.env.SARVAM_ORG_ID?.trim() || "01a2c5ff-d202-7e96-8231-ee827fde3255";
const workspaceId =
  process.env.SARVAM_WORKSPACE_ID?.trim() ||
  "01a2c5ff-d20a-7af5-87c0-0ebc0aef3ca5";

if (!apiKey) {
  console.error("Missing SARVAM_API_KEY (set a Samvaad sk_samvaad_... key)");
  process.exit(1);
}

const [, , command, ...args] = process.argv;

async function request(url, method = "GET", body) {
  const res = await fetch(url, {
    method,
    headers: {
      "X-API-Key": apiKey,
      ...(body ? { "Content-Type": "application/json" } : {}),
      Accept: "application/json",
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let parsed;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = text;
  }
  if (!res.ok) {
    console.error(`HTTP ${res.status}:`, parsed);
    process.exit(1);
  }
  return parsed;
}

async function main() {
  if (command === "create-webhook") {
    const res = await request(
      `https://apps.sarvam.ai/api/scheduling/v1/orgs/${orgId}/workspaces/${workspaceId}/webhooks`,
      "POST",
      {
        name: "telugu-call-assistant-call-ended",
        url: SUPABASE_WEBHOOK_URL,
      },
    );
    console.error("Webhook created. SAVE signing_secret IMMEDIATELY as SARVAM_WEBHOOK_SECRET.");
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "list-webhooks") {
    const res = await request(
      `https://apps.sarvam.ai/api/scheduling/v1/orgs/${orgId}/workspaces/${workspaceId}/webhooks`,
    );
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "delete-webhook") {
    const [webhookId] = args;
    if (!webhookId) {
      console.error("Usage: delete-webhook <webhook_id>");
      process.exit(1);
    }
    const res = await request(
      `https://apps.sarvam.ai/api/scheduling/v1/orgs/${orgId}/workspaces/${workspaceId}/webhooks/${encodeURIComponent(webhookId)}`,
      "DELETE",
    );
    console.log(JSON.stringify({ deleted: true, webhook_id: webhookId, response: res }, null, 2));
    return;
  }

  if (command === "create-secret") {
    const toolSecret = process.env.SARVAM_TOOL_SECRET?.trim();
    if (!toolSecret) {
      console.error("Missing SARVAM_TOOL_SECRET env var");
      process.exit(1);
    }
    const res = await request(
      `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${orgId}/workspaces/${workspaceId}/secrets`,
      "POST",
      {
        name: "supabase_tool_secret",
        plaintext: toolSecret,
      },
    );
    console.error("Workspace secret created (reference in call-start & urgent-alert tools).");
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "create-deployment") {
    const [appId, appVersionStr, connectionId, phoneNumber, webhookId] = args;
    if (!appId || !appVersionStr || !connectionId || !phoneNumber) {
      console.error(
        "Usage: create-deployment <app_id> <app_version> <connection_id> <+917965865618> [webhook_id]",
      );
      process.exit(1);
    }
    const payload = {
      name: `inbound-${phoneNumber.replace(/[^0-9A-Za-z_-]/g, "")}`,
      app_id: appId,
      app_version: Number(appVersionStr),
      description: "24x7 missed/busy/unreachable call screening for +917965865618",
      connection_configs: [
        {
          connection_id: connectionId,
          phone_numbers: [phoneNumber],
        },
      ],
      inbound_config: {
        start_time: "00:00",
        end_time: "23:59",
        allowed_days: [
          "Monday",
          "Tuesday",
          "Wednesday",
          "Thursday",
          "Friday",
          "Saturday",
          "Sunday",
        ],
        timezone: "Asia/Kolkata",
      },
      webhook_config: webhookId
        ? { webhook_id: webhookId }
        : { url: SUPABASE_WEBHOOK_URL },
    };
    const res = await request(
      `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${orgId}/workspaces/${workspaceId}/deployments`,
      "POST",
      payload,
    );
    console.error("Deployment created.");
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "list-deployments") {
    const res = await request(
      `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${orgId}/workspaces/${workspaceId}/deployments`,
    );
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "update-deployment") {
    const [deploymentId, appVersionStr] = args;
    const appVersion = Number(appVersionStr);
    if (!deploymentId || !Number.isFinite(appVersion) || appVersion < 1) {
      console.error("Usage: update-deployment <deployment_id> <app_version>");
      process.exit(1);
    }
    const res = await request(
      `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${orgId}/workspaces/${workspaceId}/deployments/${encodeURIComponent(deploymentId)}`,
      "PATCH",
      { app_version: Math.floor(appVersion) },
    );
    console.error(`Deployment ${deploymentId} updated to app_version=${Math.floor(appVersion)}.`);
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "list-deliveries") {
    const [deploymentId] = args;
    if (!deploymentId) {
      console.error("Usage: list-deliveries <deployment_id>");
      process.exit(1);
    }
    const res = await request(
      `https://apps.sarvam.ai/api/scheduling/v1/orgs/${orgId}/workspaces/${workspaceId}/deployments/${encodeURIComponent(deploymentId)}/webhooks?limit=50`,
    );
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "retry-deliveries") {
    const [deploymentId, ...attemptIds] = args;
    if (!deploymentId || attemptIds.length === 0) {
      console.error("Usage: retry-deliveries <deployment_id> <attempt_id...>");
      process.exit(1);
    }
    const res = await request(
      `https://apps.sarvam.ai/api/scheduling/v1/orgs/${orgId}/workspaces/${workspaceId}/deployments/${encodeURIComponent(deploymentId)}/webhooks/retry`,
      "POST",
      { attempt_ids: attemptIds },
    );
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "list-interactions") {
    const [appId, hoursStr = "24"] = args;
    if (!appId) {
      console.error("Usage: list-interactions <app_id> [hours_back=24]");
      process.exit(1);
    }
    const hours = Math.max(1, Number(hoursStr) || 24);
    const endDt = new Date().toISOString();
    const startDt = new Date(Date.now() - hours * 3600 * 1000).toISOString();
    const qs = new URLSearchParams({
      start_datetime: startDt,
      end_datetime: endDt,
      include_transcript: "true",
      sort_by: "start_datetime",
      sort_order: "desc",
      limit: "20",
    });
    const res = await request(
      `https://apps.sarvam.ai/api/analytics/v1/${orgId}/${workspaceId}/${encodeURIComponent(appId)}/interactions?${qs.toString()}`,
    );
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  if (command === "create-outbound") {
    const [appId, appVersionStr, connectionId, agentPhone, userPhone, webhookId] = args;
    if (!appId || !appVersionStr || !connectionId || !agentPhone || !userPhone) {
      console.error(
        "Usage: create-outbound <app_id> <app_version> <connection_id> <agent_phone> <to_phone> [webhook_id]",
      );
      process.exit(1);
    }
    const res = await request(
      `https://apps.sarvam.ai/api/outbounds/v1/orgs/${orgId}/workspaces/${workspaceId}/outbounds`,
      "POST",
      {
        app_config: {
          app_id: appId,
          app_version: Number(appVersionStr),
          connection_config: {
            connection_id: connectionId,
            agent_phone_number: agentPhone,
          },
        },
        user_config: {
          user_phone_number: userPhone,
        },
        webhook_config: webhookId
          ? { webhook_id: webhookId }
          : { url: SUPABASE_WEBHOOK_URL },
      },
    );
    console.error("Outbound call queued.");
    console.log(JSON.stringify(res, null, 2));
    return;
  }

  console.error(
    "Unknown command. Use: create-secret | create-webhook | list-webhooks | delete-webhook | list-deployments | update-deployment | create-deployment | list-deliveries | retry-deliveries | list-interactions | create-outbound",
  );
  process.exit(1);
}

main();
