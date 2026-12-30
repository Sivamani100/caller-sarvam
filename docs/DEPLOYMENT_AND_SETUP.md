# Telugu AI Call Assistant — Deployment & Setup Guide

**Supabase Project:** `https://zhpayihqgbpxlxlkxrfy.supabase.co` (`zhpayihqgbpxlxlkxrfy`)
**Android Application ID:** `com.caller.ai.telugu_call_assistant`
**Latest Local Migration / Functions:** Database schema migrations (`20261230062110`, `20261230070711`, `20261230082000`, `20261230153000`), RLS policies, `pg_cron` job (`sync-sarvam-calls-15m`), Realtime tables (`calls`, `numbers`, `assistants`, `outbound_calls`), and all 10 Edge Functions (`outbound-call` added).
**Pre-Wired Sarvam Defaults:** Agent App ID `Conversatio-136ac491-e406` (`v3`), Deployment ID `Telugu-call-6296dde8-6a86`, Connection ID `411b2831-10-596ac9d1-b08d`, Org ID `01a2c5ff-d202-7e96-8231-ee827fde3255`, Workspace ID `01a2c5ff-d20a-7af5-87c0-0ebc0aef3ca5`, Rented AI Number `+917965865618`, Stored Webhook `telugu-call-e5a89ddc-b1db`, and Workspace Secret `supabase_tool_secret` (`01a2c614-ebb0-7b87-8441-ac200f628bbf`).

---

## 1. Supabase Secrets (Backend Only — Never in APK)

Set all server-side secrets on project `zhpayihqgbpxlxlkxrfy` via **Supabase Dashboard → Edge Functions → Secrets** (`https://supabase.com/dashboard/project/zhpayihqgbpxlxlkxrfy/functions/secrets`) — or via `supabase secrets set` if your CLI access token includes `secrets_write` permission:

```powershell
# Generate a cryptographically random 32-byte CRON_SECRET:
$bytes = New-Object byte[] 32; [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes); [Convert]::ToBase64String($bytes)

supabase secrets set --remote=zhpayihqgbpxlxlkxrfy `
  SARVAM_API_KEY="<your-samvaad-sk_samvaad_...-api-key>" `
  SARVAM_ORG_ID="01a2c5ff-d202-7e96-8231-ee827fde3255" `
  SARVAM_WORKSPACE_ID="01a2c5ff-d20a-7af5-87c0-0ebc0aef3ca5" `
  SARVAM_DEFAULT_APP_ID="Conversatio-136ac491-e406" `
  SARVAM_DEFAULT_AI_NUMBER="+917965865618" `
  SARVAM_TOOL_SECRET="<exact-value-stored-in-Sarvam-supabase_tool_secret>" `
  SARVAM_WEBHOOK_SECRET="whsec_your_webhook_signing_secret" `
  CRON_SECRET="<your-generated-cron-secret>" `
  FIREBASE_PROJECT_ID="<your-firebase-project-id>" `
  FIREBASE_CLIENT_EMAIL="firebase-adminsdk-xxx@<your-project>.iam.gserviceaccount.com" `
  FIREBASE_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----\n"
```

> **Note:** Scoped Supabase CLI tokens without `secrets_write` or write-mode `db query` permissions will return `403` on `supabase secrets set`; in that case, add these key-value pairs directly in **Supabase Dashboard → Edge Functions → Secrets** and run the Vault SQL below in **SQL Editor**.

### Enable 15-Minute `sync-calls` Cron via Supabase Vault
Run this once in Supabase SQL Editor (`https://supabase.com/dashboard/project/zhpayihqgbpxlxlkxrfy/sql/new`):

```sql
select vault.create_secret('https://zhpayihqgbpxlxlkxrfy.supabase.co', 'project_url');
select vault.create_secret('your-same-CRON_SECRET-value', 'cron_secret');
```

---

## 2. Re-Deploy Supabase Edge Functions (Only Needed After Local Edits)

```powershell
# Public webhook/tool/cron endpoints (signature or secret-header verified in code)
supabase functions deploy call-start --remote=zhpayihqgbpxlxlkxrfy --no-verify-jwt --use-api
supabase functions deploy urgent-alert --remote=zhpayihqgbpxlxlkxrfy --no-verify-jwt --use-api
supabase functions deploy call-ended --remote=zhpayihqgbpxlxlkxrfy --no-verify-jwt --use-api
supabase functions deploy sync-calls --remote=zhpayihqgbpxlxlkxrfy --no-verify-jwt --use-api

# Authenticated app endpoints (verified via Supabase Auth JWT)
supabase functions deploy recording --remote=zhpayihqgbpxlxlkxrfy --use-api
supabase functions deploy delete-call --remote=zhpayihqgbpxlxlkxrfy --use-api
supabase functions deploy setup-assistant --remote=zhpayihqgbpxlxlkxrfy --use-api
supabase functions deploy outbound-call --remote=zhpayihqgbpxlxlkxrfy --use-api
supabase functions deploy register-device --remote=zhpayihqgbpxlxlkxrfy --use-api
supabase functions deploy delete-account --remote=zhpayihqgbpxlxlkxrfy --use-api
```

---

## 3. Authentication & Firebase Cloud Messaging

### A. Normal Email & Password Auth (Active Now)
- Email + Password sign-in/sign-up is active out-of-the-box with no Google OAuth setup required.
- **Recommended for instant signup without waiting for confirmation emails:** in **Supabase Dashboard → Authentication → Sign In / Providers → Email**, turn **Confirm email** OFF (`mailer_autoconfirm`).

### B. Firebase Cloud Messaging (Push Alerts)
1. Create or select a Firebase project for `CALLER`.
2. Add an Android app with package name **`com.caller.ai.telugu_call_assistant`**.
3. Download **`google-services.json`** and place it at:
   `app/android/app/google-services.json`
   *(The Gradle config automatically detects `google-services.json` and activates the Google Services plugin.)*
4. Download a **Firebase Service Account JSON** (Project Settings → Service Accounts → Generate new private key) and paste `project_id`, `client_email`, and `private_key` into Supabase secrets above.

### C. Optional Google Sign-In (Enable Later)
When you are ready to turn Google Sign-In back on:
1. Get your Android SHA-1 fingerprint (`cd app\android && .\gradlew signingReport`).
2. Create Android + Web OAuth Client IDs in Google Cloud Auth Console and enable Google in **Supabase Dashboard → Authentication → Providers → Google**.
3. Add `io.supabase.telugucallassistant://login-callback/` under **Authentication → URL Configuration → Redirect URLs**.
4. Build/run with:
   ```powershell
   cd app
   flutter run --dart-define=ENABLE_GOOGLE_SIGN_IN=true --dart-define=GOOGLE_WEB_CLIENT_ID="YOUR_WEB_CLIENT_ID.apps.googleusercontent.com"
   ```

---

## 4. Sarvam Voice Agent Setup (Stage 0 → Live)

Follow [`sarvam/agent-instructions.md`](../sarvam/agent-instructions.md):
1. Rented phone number `+917965865618`, Agent ID `Conversatio-136ac491-e406`, Workspace Secret `supabase_tool_secret` (`01a2c614-ebb0-7b87-8441-ac200f628bbf`), and Stored Webhook `telugu-call-e5a89ddc-b1db` are live and wired with all 8 Sarvam/Cron secrets + Supabase Vault (`project_url`, `cron_secret`).
2. In Sarvam Studio for Agent `Conversatio-136ac491-e406`, update the sample prompt to our Telugu prompt/greeting/output variables from [`sarvam/agent-instructions.md`](../sarvam/agent-instructions.md), configure the `on_start` (`call-start`) before-call hook and `urgent-alert` API tool using header `X-Tool-Secret` referencing `supabase_tool_secret`, commit a new agent version, and turn Call Transfer **OFF**.
3. Create the **Inbound Deployment** via `node sarvam/scripts/provision_sarvam.mjs create-deployment Conversatio-136ac491-e406 <app_version> <connection_id> +917965865618 telugu-call-e5a89ddc-b1db` (using the `connection_id` shown under **Deploy → Phone Numbers → Sarvam Vobiz** in Sarvam so deliveries use the signed webhook) or create it directly in **Deploy → Inbound** in the Sarvam UI.
4. Set Sarvam Workspace **Data Retention** to the shortest window you require.
5. Sign into the Flutter Android app, open **Setup** (where `+917965865618` is already pre-filled and auto-linked), optionally add your personal SIM number, set **Busy / Unanswered / Unreachable** forwarding in Android Call Settings, and run **Test my setup**.
