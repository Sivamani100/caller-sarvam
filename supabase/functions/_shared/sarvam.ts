export type CallUrgency = "urgent" | "normal" | "spam" | "in_progress" | "incomplete";

export interface TranscriptTurn {
  role: "agent" | "caller";
  text: string;
  en_text?: string;
  te_text?: string;
  timestamp?: string;
}

export function normalizeUrgency(raw: unknown, durationSeconds: number, transcript: TranscriptTurn[]): CallUrgency {
  if (typeof raw === "string") {
    const clean = raw.trim().toLowerCase();
    if (clean === "urgent" || clean === "high" || clean === "emergency" || clean === "hot") {
      return "urgent";
    }
    if (
      clean === "spam" ||
      clean === "telemarketer" ||
      clean === "promotional" ||
      clean === "robocall" ||
      clean === "not_interested" ||
      clean === "wrong_number"
    ) {
      return "spam";
    }
    if (clean === "normal" || clean === "low" || clean === "medium" || clean === "callback_requested") {
      return "normal";
    }
  }

  if (durationSeconds < 3 && transcript.length === 0) {
    return "incomplete";
  }

  return "normal";
}

export function cleanCallerName(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (!trimmed) return null;
  const lower = trimmed.toLowerCase();
  if (
    lower === "unknown" ||
    lower === "null" ||
    lower === "none" ||
    lower === "n/a" ||
    lower === "na" ||
    lower === "not provided" ||
    lower === "not specified" ||
    lower === "anonymous"
  ) {
    return null;
  }
  return trimmed;
}

const IST_OFFSET_MS = 330 * 60 * 1000;

function istPartsFromUtcMs(utcMs: number) {
  const d = new Date(utcMs + IST_OFFSET_MS);
  return {
    year: d.getUTCFullYear(),
    month: d.getUTCMonth(), // 0-indexed
    day: d.getUTCDate(),
    hour: d.getUTCHours(),
    minute: d.getUTCMinutes(),
  };
}

function utcIsoFromIstParts(
  year: number,
  month: number,
  day: number,
  hour: number,
  minute: number,
): string {
  const utcMs = Date.UTC(year, month, day, hour, minute, 0) - IST_OFFSET_MS;
  return new Date(utcMs).toISOString();
}

/**
 * Resolves either an extracted ISO callback timestamp or natural phrases
 * like "Tomorrow 11 AM", "Today 5:30 PM", "In 30 minutes" to UTC ISO string.
 */
export function resolveCallbackAtIso(
  callbackIsoRaw: unknown,
  callbackTimeRaw: unknown,
  referenceIso?: string | null,
): string | null {
  if (typeof callbackIsoRaw === "string" && callbackIsoRaw.trim().length > 0) {
    const cleaned = callbackIsoRaw.trim();
    const parsedMs = Date.parse(
      /[zZ]|[+-]\d{2}:?\d{2}$/.test(cleaned) ? cleaned : `${cleaned}+05:30`,
    );
    if (Number.isFinite(parsedMs)) {
      return new Date(parsedMs).toISOString();
    }
  }

  if (typeof callbackTimeRaw !== "string" || callbackTimeRaw.trim().length === 0) {
    return null;
  }

  const raw = callbackTimeRaw.trim().toLowerCase();
  if (
    raw === "not specified" ||
    raw === "none" ||
    raw === "n/a" ||
    raw === "unknown"
  ) {
    return null;
  }

  const refParsed = referenceIso ? Date.parse(referenceIso) : NaN;
  const refMs = Number.isFinite(refParsed) ? refParsed : Date.now();

  // Relative durations: "in 15 min", "after 2 hours", "30 minutes"
  const relMatch = raw.match(
    /\b(?:in|after)?\s*(\d{1,3})\s*(min|mins|minute|minutes|hr|hrs|hour|hours)\b/,
  );
  if (relMatch) {
    const amount = Number(relMatch[1]);
    const unit = relMatch[2];
    if (Number.isFinite(amount) && amount > 0 && amount <= 1440) {
      const mult = unit.startsWith("hr") || unit.startsWith("hour") ? 3600_000 : 60_000;
      return new Date(refMs + amount * mult).toISOString();
    }
  }

  if (raw === "now" || raw === "asap" || raw.includes("immediately")) {
    return new Date(refMs + 10 * 60_000).toISOString();
  }

  const refIst = istPartsFromUtcMs(refMs);
  let dayOffset = 0;
  let explicitDayWord = false;
  if (raw.includes("day after tomorrow")) {
    dayOffset = 2;
    explicitDayWord = true;
  } else if (raw.includes("tomorrow") || raw.includes("repu")) {
    dayOffset = 1;
    explicitDayWord = true;
  } else if (raw.includes("today")) {
    dayOffset = 0;
    explicitDayWord = true;
  }

  let hour: number | null = null;
  let minute = 0;

  const clockMatch = raw.match(
    /\b(\d{1,2})(?:[:.](\d{2}))?\s*(am|pm|a\.m\.|p\.m\.)\b/,
  );
  const twentyFourMatch = raw.match(/\b([01]?\d|2[0-3]):([0-5]\d)\b/);
  const oClockMatch = raw.match(/\b(\d{1,2})\s*(?:o'?clock|hrs)\b/);

  if (clockMatch) {
    let h = Number(clockMatch[1]);
    const m = clockMatch[2] ? Number(clockMatch[2]) : 0;
    const meridiem = clockMatch[3].replaceAll(".", "");
    if (h >= 1 && h <= 12 && m >= 0 && m <= 59) {
      if (meridiem === "pm" && h < 12) h += 12;
      if (meridiem === "am" && h === 12) h = 0;
      hour = h;
      minute = m;
    }
  } else if (twentyFourMatch) {
    hour = Number(twentyFourMatch[1]);
    minute = Number(twentyFourMatch[2]);
  } else if (oClockMatch) {
    const h = Number(oClockMatch[1]);
    if (h >= 1 && h <= 12) {
      // Business hours assumption: 1-7 o'clock means PM unless morning stated
      hour = raw.includes("morning") || h >= 8 ? h : h + 12;
      minute = 0;
    }
  } else if (raw.includes("morning")) {
    hour = 10;
  } else if (raw.includes("afternoon") || raw.includes("lunch")) {
    hour = 14;
    minute = 30;
  } else if (raw.includes("evening")) {
    hour = 17;
    minute = 30;
  } else if (raw.includes("night")) {
    hour = 20;
    minute = 30;
  }

  if (hour === null) return null;

  let candidateIso = utcIsoFromIstParts(
    refIst.year,
    refIst.month,
    refIst.day + dayOffset,
    hour,
    minute,
  );

  // If no day word was given and the time already passed today, move to tomorrow
  if (!explicitDayWord && Date.parse(candidateIso) <= refMs) {
    candidateIso = utcIsoFromIstParts(
      refIst.year,
      refIst.month,
      refIst.day + 1,
      hour,
      minute,
    );
  }

  return candidateIso;
}

export function extractVariables(payload: Record<string, unknown>): Record<string, unknown> {
  const analyticsVars =
    payload.agent_variables && typeof payload.agent_variables === "object"
      ? (payload.agent_variables as Record<string, unknown>)
      : {};
  const finalVars =
    payload.final_agent_variables && typeof payload.final_agent_variables === "object"
      ? (payload.final_agent_variables as Record<string, unknown>)
      : {};
  const outputVars =
    payload.output_agent_variables && typeof payload.output_agent_variables === "object"
      ? (payload.output_agent_variables as Record<string, unknown>)
      : {};

  // Webhook output_agent_variables / final_agent_variables override analytics agent_variables if both exist
  return { ...analyticsVars, ...finalVars, ...outputVars };
}

export function pickString(obj: Record<string, unknown>, ...keys: string[]): string | null {
  for (const key of keys) {
    const val = obj[key];
    if (typeof val === "string") {
      const trimmed = val.trim();
      if (trimmed.length > 0 && trimmed.toLowerCase() !== "null" && trimmed.toLowerCase() !== "none") {
        return trimmed;
      }
    }
  }
  return null;
}

export function normalizeTranscript(raw: unknown): TranscriptTurn[] {
  if (!raw) return [];

  if (Array.isArray(raw)) {
    const turns: TranscriptTurn[] = [];
    for (const item of raw) {
      if (!item || typeof item !== "object") continue;
      const rec = item as Record<string, unknown>;
      const roleRaw = String(rec.role ?? rec.speaker ?? "caller").toLowerCase();
      const role: "agent" | "caller" =
        roleRaw.includes("agent") || roleRaw.includes("assistant") || roleRaw.includes("bot")
          ? "agent"
          : "caller";

      const enText = pickString(rec, "en_text", "english_text", "text", "content", "message");
      const teText = pickString(rec, "te_text", "indic_text", "regional_text", "native_text", "transcript");
      const text = teText ?? enText ?? "";
      if (!text) continue;

      turns.push({
        role,
        text,
        en_text: enText ?? undefined,
        te_text: teText ?? undefined,
        timestamp: pickString(rec, "timestamp", "created_at") ?? undefined,
      });
    }
    return turns;
  }

  if (typeof raw === "string" && raw.trim().length > 0) {
    return raw
      .split(/\r?\n/)
      .map((line) => line.trim())
      .filter(Boolean)
      .map((line) => {
        const isAgent = /^(agent|assistant|ai)\s*:/i.test(line);
        const text = line.replace(/^(agent|assistant|ai|user|caller)\s*:\s*/i, "").trim();
        return {
          role: isAgent ? ("agent" as const) : ("caller" as const),
          text,
        };
      });
  }

  return [];
}

/**
 * Extracts normalized transcript turns from either webhook payloads
 * (`interaction_transcript`) or Analytics Interactions API responses
 * (`original_transcript` + aligned `translate_transcript`).
 */
export function normalizeInteractionTranscript(
  item: Record<string, unknown>,
): TranscriptTurn[] {
  const direct = item.interaction_transcript ?? item.transcript;
  if (direct) {
    const parsed = normalizeTranscript(direct);
    if (parsed.length > 0) return parsed;
  }

  const origRaw = item.original_transcript;
  const transRaw = item.translate_transcript;
  if (!Array.isArray(origRaw) && !Array.isArray(transRaw)) {
    return [];
  }

  const origArr = Array.isArray(origRaw) ? origRaw : [];
  const transArr = Array.isArray(transRaw) ? transRaw : [];
  const maxLen = Math.max(origArr.length, transArr.length);
  const merged: TranscriptTurn[] = [];

  for (let i = 0; i < maxLen; i++) {
    const o =
      origArr[i] && typeof origArr[i] === "object"
        ? (origArr[i] as Record<string, unknown>)
        : {};
    const t =
      transArr[i] && typeof transArr[i] === "object"
        ? (transArr[i] as Record<string, unknown>)
        : {};

    const roleRaw = String(o.role ?? t.role ?? "user").toLowerCase();
    const role: "agent" | "caller" =
      roleRaw.includes("agent") || roleRaw.includes("assistant") || roleRaw.includes("bot")
        ? "agent"
        : "caller";

    const origText = pickString(o, "text", "indic_text", "te_text");
    const enText = pickString(t, "text", "en_text");
    const text = origText ?? enText ?? "";
    if (!text) continue;

    merged.push({
      role,
      text,
      en_text: enText ?? undefined,
      te_text: origText ?? undefined,
    });
  }

  return merged;
}

export function getSarvamConfig() {
  return {
    apiKey: Deno.env.get("SARVAM_API_KEY")?.trim() ?? "",
    orgId:
      Deno.env.get("SARVAM_ORG_ID")?.trim() ||
      "01a2c5ff-d202-7e96-8231-ee827fde3255",
    workspaceId:
      Deno.env.get("SARVAM_WORKSPACE_ID")?.trim() ||
      "01a2c5ff-d20a-7af5-87c0-0ebc0aef3ca5",
    defaultAppId:
      Deno.env.get("SARVAM_DEFAULT_APP_ID")?.trim() ||
      "Conversatio-136ac491-e406",
    defaultAppVersion: 3,
    defaultDeploymentId: "Telugu-call-6296dde8-6a86",
    connectionId:
      Deno.env.get("SARVAM_CONNECTION_ID")?.trim() ||
      "411b2831-10-596ac9d1-b08d",
  };
}

export async function fetchSarvamRecording(
  appId: string,
  interactionId: string,
): Promise<Response> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials (SARVAM_API_KEY/ORG_ID/WORKSPACE_ID) not configured");
  }
  const encodedWhole = encodeURIComponent(interactionId);
  const urlEncoded = `https://apps.sarvam.ai/api/analytics/v1/${encodeURIComponent(cfg.orgId)}/${encodeURIComponent(cfg.workspaceId)}/${encodeURIComponent(appId)}/recordings/${encodedWhole}`;

  const res = await fetch(urlEncoded, {
    method: "GET",
    headers: {
      "X-API-Key": cfg.apiKey,
    },
  });
  if (res.ok || !interactionId.includes("/")) {
    return res;
  }

  const slashPreserved = interactionId
    .split("/")
    .map((part) => encodeURIComponent(part))
    .join("/");
  const urlSlash = `https://apps.sarvam.ai/api/analytics/v1/${encodeURIComponent(cfg.orgId)}/${encodeURIComponent(cfg.workspaceId)}/${encodeURIComponent(appId)}/recordings/${slashPreserved}`;
  return await fetch(urlSlash, {
    method: "GET",
    headers: {
      "X-API-Key": cfg.apiKey,
    },
  });
}

export interface FetchInteractionsOptions {
  startDatetime?: string;
  endDatetime?: string;
  limit?: number;
  includeTranscript?: boolean;
}

export async function fetchSarvamInteractions(
  appId: string,
  optionsOrLimit: FetchInteractionsOptions | number = {},
): Promise<Record<string, unknown>[]> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials not configured");
  }

  const options: FetchInteractionsOptions =
    typeof optionsOrLimit === "number" ? { limit: optionsOrLimit } : optionsOrLimit;

  const endDatetime = options.endDatetime ?? new Date().toISOString();
  const startDatetime =
    options.startDatetime ??
    new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  const limit = Math.min(Math.max(options.limit ?? 100, 1), 1000);
  const includeTranscript = options.includeTranscript ?? true;

  const params = new URLSearchParams({
    start_datetime: startDatetime,
    end_datetime: endDatetime,
    limit: String(limit),
    sort_by: "start_datetime",
    sort_order: "desc",
    include_transcript: includeTranscript ? "true" : "false",
  });

  const url = `https://apps.sarvam.ai/api/analytics/v1/${encodeURIComponent(cfg.orgId)}/${encodeURIComponent(cfg.workspaceId)}/${encodeURIComponent(appId)}/interactions?${params.toString()}`;
  const res = await fetch(url, {
    method: "GET",
    headers: {
      "X-API-Key": cfg.apiKey,
      "Accept": "application/json",
    },
  });

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`Sarvam list interactions failed (${res.status}): ${text}`);
  }

  const data = await res.json();
  if (Array.isArray(data)) return data as Record<string, unknown>[];
  if (Array.isArray(data?.items)) return data.items as Record<string, unknown>[];
  if (Array.isArray(data?.interactions)) return data.interactions as Record<string, unknown>[];
  if (Array.isArray(data?.data)) return data.data as Record<string, unknown>[];
  return [];
}

export async function deleteSarvamDeployment(deploymentId: string): Promise<boolean> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId || !deploymentId) {
    return false;
  }

  const url = `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${encodeURIComponent(cfg.orgId)}/workspaces/${encodeURIComponent(cfg.workspaceId)}/deployments/${encodeURIComponent(deploymentId)}`;
  const res = await fetch(url, {
    method: "DELETE",
    headers: { "X-API-Key": cfg.apiKey },
  });

  return res.ok || res.status === 404;
}

export interface SarvamDeploymentRecord {
  deployment_id: string;
  app_id: string;
  app_version?: number;
  status?: string | null;
  phone_numbers?: string[];
  connection_configs?: Array<{
    connection_id?: string;
    phone_numbers?: string[];
    agent_phone_number?: string;
  }>;
  inbound_config?: {
    start_time?: string;
    end_time?: string;
    allowed_days?: string[];
    timezone?: string;
  } | null;
  webhook_config?: {
    url?: string;
    webhook_id?: string;
  } | null;
}

export function extractDeploymentNumbers(dep: SarvamDeploymentRecord): string[] {
  const nums = new Set<string>();
  if (Array.isArray(dep.phone_numbers)) {
    for (const n of dep.phone_numbers) {
      if (typeof n === "string" && n.trim()) nums.add(n.trim());
    }
  }
  if (Array.isArray(dep.connection_configs)) {
    for (const cc of dep.connection_configs) {
      if (typeof cc.agent_phone_number === "string" && cc.agent_phone_number.trim()) {
        nums.add(cc.agent_phone_number.trim());
      }
      if (Array.isArray(cc.phone_numbers)) {
        for (const n of cc.phone_numbers) {
          if (typeof n === "string" && n.trim()) nums.add(n.trim());
        }
      }
    }
  }
  return Array.from(nums);
}

export async function listSarvamDeployments(limit = 100): Promise<SarvamDeploymentRecord[]> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials not configured");
  }

  const url = `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${encodeURIComponent(cfg.orgId)}/workspaces/${encodeURIComponent(cfg.workspaceId)}/deployments?limit=${limit}`;
  const res = await fetch(url, {
    method: "GET",
    headers: {
      "X-API-Key": cfg.apiKey,
      Accept: "application/json",
    },
  });

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`Sarvam list deployments failed (${res.status}): ${text}`);
  }

  const data = await res.json();
  if (Array.isArray(data?.items)) return data.items as SarvamDeploymentRecord[];
  if (Array.isArray(data)) return data as SarvamDeploymentRecord[];
  return [];
}

export async function listSarvamWebhooks(): Promise<Array<{ webhook_id: string; name?: string; url?: string }>> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials not configured");
  }

  const url = `https://apps.sarvam.ai/api/scheduling/v1/orgs/${encodeURIComponent(cfg.orgId)}/workspaces/${encodeURIComponent(cfg.workspaceId)}/webhooks`;
  const res = await fetch(url, {
    method: "GET",
    headers: {
      "X-API-Key": cfg.apiKey,
      Accept: "application/json",
    },
  });

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`Sarvam list webhooks failed (${res.status}): ${text}`);
  }

  const data = await res.json();
  if (Array.isArray(data)) return data as Array<{ webhook_id: string; name?: string; url?: string }>;
  if (Array.isArray(data?.value)) return data.value as Array<{ webhook_id: string; name?: string; url?: string }>;
  if (Array.isArray(data?.items)) return data.items as Array<{ webhook_id: string; name?: string; url?: string }>;
  return [];
}

export async function createSarvamInboundDeployment(input: {
  appId: string;
  appVersion: number;
  connectionId: string;
  phoneNumber: string;
  webhookId?: string | null;
}): Promise<SarvamDeploymentRecord> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials not configured");
  }

  const webhookUrl = `${Deno.env.get("SUPABASE_URL")?.replace(/\/$/, "") || "https://zhpayihqgbpxlxlkxrfy.supabase.co"}/functions/v1/call-ended`;
  const payload = {
    name: `inbound-${input.phoneNumber.replace(/[^0-9A-Za-z_-]/g, "")}`,
    app_id: input.appId,
    app_version: input.appVersion,
    description: `24x7 AI Call Assistant deployment for ${input.phoneNumber}`,
    connection_configs: [
      {
        connection_id: input.connectionId,
        phone_numbers: [input.phoneNumber],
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
    webhook_config: input.webhookId
      ? { webhook_id: input.webhookId }
      : { url: webhookUrl },
  };

  const url = `https://apps.sarvam.ai/api/app-authoring/v1/orgs/${encodeURIComponent(cfg.orgId)}/workspaces/${encodeURIComponent(cfg.workspaceId)}/deployments`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      "X-API-Key": cfg.apiKey,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(payload),
  });

  const text = await res.text();
  let parsed: unknown = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = text;
  }

  if (!res.ok) {
    throw new Error(
      `Sarvam deployment failed (${res.status}): ${typeof parsed === "string" ? parsed : JSON.stringify(parsed)}`,
    );
  }

  return parsed as SarvamDeploymentRecord;
}

export async function initiateSarvamOutboundCall(input: {
  appId: string;
  appVersion: number;
  connectionId: string;
  agentPhoneNumber: string;
  userPhoneNumber: string;
  initialBotMessage?: string;
  agentVariables?: Record<string, unknown>;
  webhookUrl?: string;
  metadata?: Record<string, unknown>;
}): Promise<{ attempt_id: string }> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials not configured");
  }

  const appConfig: Record<string, unknown> = {
    app_id: input.appId,
    app_version: input.appVersion,
    connection_config: {
      connection_id: input.connectionId,
      agent_phone_number: input.agentPhoneNumber,
    },
  };

  if (input.agentVariables && Object.keys(input.agentVariables).length > 0) {
    appConfig.agent_variables = input.agentVariables;
  }

  if (input.initialBotMessage && input.initialBotMessage.trim().length > 0) {
    appConfig.app_overrides = {
      initial_bot_message: input.initialBotMessage.trim(),
    };
  }

  const body: Record<string, unknown> = {
    app_config: appConfig,
    user_config: {
      user_phone_number: input.userPhoneNumber,
    },
  };

  if (input.webhookUrl) {
    body.webhook_config = {
      url: input.webhookUrl,
      ...(input.metadata ? { metadata: input.metadata } : {}),
    };
  }

  const url = `https://apps.sarvam.ai/api/outbounds/v1/orgs/${encodeURIComponent(cfg.orgId)}/workspaces/${encodeURIComponent(cfg.workspaceId)}/outbounds`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      "X-API-Key": cfg.apiKey,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(body),
  });

  const text = await res.text();
  let parsed: unknown = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = text;
  }

  if (!res.ok) {
    throw new Error(
      `Sarvam outbound failed (${res.status}): ${typeof parsed === "string" ? parsed : JSON.stringify(parsed)}`,
    );
  }

  const attemptId = (parsed as Record<string, unknown>)?.attempt_id;
  if (typeof attemptId !== "string" || !attemptId) {
    throw new Error("Sarvam outbound succeeded without returning attempt_id");
  }

  return { attempt_id: attemptId };
}

export async function fetchSarvamAttempts(
  appId: string,
  options: FetchInteractionsOptions = {},
): Promise<Record<string, unknown>[]> {
  const cfg = getSarvamConfig();
  if (!cfg.apiKey || !cfg.orgId || !cfg.workspaceId) {
    throw new Error("Sarvam API credentials not configured");
  }

  const endDatetime = options.endDatetime ?? new Date().toISOString();
  const startDatetime =
    options.startDatetime ??
    new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
  const limit = Math.min(Math.max(options.limit ?? 100, 1), 1000);

  const params = new URLSearchParams({
    start_datetime: startDatetime,
    end_datetime: endDatetime,
    limit: String(limit),
    sort_by: "attempted_at",
    sort_order: "desc",
  });

  const url = `https://apps.sarvam.ai/api/analytics/v1/${encodeURIComponent(cfg.orgId)}/${encodeURIComponent(cfg.workspaceId)}/${encodeURIComponent(appId)}/attempts?${params.toString()}`;
  const res = await fetch(url, {
    method: "GET",
    headers: {
      "X-API-Key": cfg.apiKey,
      Accept: "application/json",
    },
  });

  if (!res.ok) {
    const text = await res.text();
    throw new Error(`Sarvam list attempts failed (${res.status}): ${text}`);
  }

  const data = await res.json();
  if (Array.isArray(data?.items)) return data.items as Record<string, unknown>[];
  if (Array.isArray(data)) return data as Record<string, unknown>[];
  return [];
}
