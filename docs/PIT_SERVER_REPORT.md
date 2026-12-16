# IT412 Final Performance Integration Task — Server Environment Audit Report

**Project:** AESS (Alumni Engagement and Support System / USTP Alumni System)  
**Audit Date:** 2026-12-11  
**Audit Mode:** Read-only repository inspection (no files modified, no live writes, no secrets exposed)

---

## 0. Audit Summary & Evidence Legend

This read-only audit documents the server environment hosting **AESS** (`alumni_system`), a Flutter web and Android alumni portal backed by **Supabase** (PostgreSQL `17.6.1.141` in AWS `ap-northeast-2` Seoul) `[CODE: supabase/.temp/postgres-version, supabase/.temp/pooler-url]`. The Flutter web SPA is deployed manually to **Firebase Hosting** (`https://ustp-aess.web.app`, project `aess-alumni`, site `ustp-aess`) `[CODE: firebase.json:2-4, deploy.sh:49]`, while Android APKs are distributed via **GitHub Releases** on `Ralph722/AESS_Capstone_Project` `[CODE: docs/deployment/sharing-the-app.md:10-11]`. Backend automation runs on **9 Supabase Edge Functions** (Deno 2), **12 `pg_cron` jobs**, and external integrations for **Gmail SMTP**, **Semaphore SMS**, **Google Gemini**, **FCM**, and **Web Push (VAPID)** `[CODE: supabase/config.toml:396-429, docs/database/secrets-runbook.md:9-23]`. All **55 `public` tables** have Row Level Security (RLS) enabled, and zero `.env` or `service_role` secrets were found in git history `[CMD]`. Key hardening gaps include wildcard CORS (`*`) on Edge Functions, hardcoded weak default credentials in a local admin-restore script, 6 newer tables missing the `active_caller_only` restrictive RLS policy, and no automated CI/CD or external crash monitoring `[CODE]`.

### Evidence Labels
- **`[CODE]`** — Directly observed in a repository file (cited with path and line number where applicable).
- **`[CMD]`** — Directly observed from a non-destructive shell command run during this audit.
- **`[INFERRED]`** — Logically reasoned from repository evidence (reasoning explicitly stated).
- **`[NOT FOUND]`** — Not present in the repository; must be verified manually in the specified dashboard or environment.

### Non-Destructive Commands Executed During This Audit
| # | Command (PowerShell) | Purpose | Key Outcome |
|---|---|---|---|
| 1 | `Get-ChildItem -Force -Path . \| Select-Object Mode, Name, Length` | Inventory root directory and config files | Confirmed `firebase.json`, `.firebaserc`, `deploy.sh`/`deploy.bat`, `supabase/`, `pubspec.yaml`, no `.github/` or Dockerfiles |
| 2 | `git status --short; git remote -v; git log -n 5 --oneline` | Check git remote, branch activity, and recent commits | Remote `https://github.com/Ralph722/AESS_Capstone_Project.git`; active development up to `c41821f` |
| 3 | `git --version; node --version; npm --version` | Verify local CLI runtime versions | Git `2.51.2.windows.1`, Node `v24.11.1`, npm `11.6.2` |
| 4 | `Get-Content .metadata` | Identify Flutter SDK channel/revision | Flutter `stable` channel, revision `ac4e799d237041cf905519190471f657b657155a` |
| 5 | `(Get-ChildItem -Path supabase/migrations -Filter *.sql).Count; (Get-ChildItem -Path supabase/functions -Directory \| Where-Object { $_.Name -ne '_shared' }).Name` | Count SQL migrations and list Edge Functions | `134` SQL migrations; `9` Edge Functions |
| 6 | `Get-Content supabase/.temp/pooler-url \| ForEach-Object { $_ -replace '://[^@]+@', '://<masked>@' }` | Identify Supabase database region without exposing credentials | Host `aws-1-ap-northeast-2.pooler.supabase.com:5432` (AWS Seoul) |
| 7 | `Select-String -Path (Get-ChildItem supabase/migrations -Filter *.sql \| Where-Object { $_.Name -gt '20261005' }) -Pattern 'create table\|create or replace view\|create type\|cron\.schedule'` | Reconcile schema additions after the `2026-10-05` DB snapshot | Found `15` additional tables (`55` total), `1` new view (`gts_report_facts`), and `4` new `pg_cron` jobs |
| 8 | `Select-String -Path supabase/functions/*/index.ts -Pattern 'Access-Control-Allow-Origin\|Authorization\|x-dispatch-secret\|getUser\|is_admin\|GEMINI\|smtp\|semaphore\|fcm'` | Inspect Edge Function auth mechanisms, CORS headers, and third-party APIs | Verified JWT/`x-dispatch-secret` guards and wildcard `*` CORS headers |
| 9 | `git log --all --oneline -- .env supabase/.env supabase/.env.local .env.local` | Check if real `.env` files were ever committed to git | Empty output — no `.env` files in git history |
| 10 | `git ls-files firebase_defines.json supabase/.env supabase/.env.demo supabase/demo.dart_defines.json config/dart_defines.json lib/core/config/supabase_defaults.dart lib/core/config/push_config.dart` | Verify which config/secret files are tracked vs gitignored | Only public client configs tracked; `supabase/.env`, `.env.demo`, `dart_defines.json` gitignored |
| 11 | `Select-String` (masked) across `lib/`, `web/`, `android/`, `ios/`, `supabase/functions/`, `scripts/` | Scan source for leaked `service_role`, API keys, or private keys | Zero server secrets hardcoded; only public client keys (`AIza****`, `eyJh****`, `BEDS****`) in client configs |
| 12 | `Get-Content supabase/.env \| Where-Object { $_ -match '^[A-Za-z_][A-Za-z0-9_]*=' } \| ForEach-Object { ($_.Split('=', 2))[0] }` | Confirm variable names present in local gitignored `supabase/.env` (no values read) | `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY` |
| 13 | `Select-String -Path (Get-ChildItem lib -Recurse -Filter *.dart) -Pattern 'sentry\|crashlytics\|firebase_analytics\|datadog\|bugsnag\|health\|debugPrint\|print\('` | Check for crash reporting, analytics, or logging libraries | No Sentry/Crashlytics/Analytics; `35` `debugPrint` and `9` `print(` calls |
| 14 | `Select-String -Path pubspec.lock ...` | Extract exact resolved Dart/Flutter package versions | Confirmed exact locked versions (e.g., `supabase_flutter 2.16.0`, `syncfusion_flutter_pdf 33.2.13`) |

*(Note: `flutter --version` and `flutter pub outdated` timed out inside the offline read-only audit sandbox; run them locally with internet access to capture live CLI output for Section 8.)*

---

## 1. Capstone Project Information

| Attribute | Details | Evidence |
|---|---|---|
| **Project Title** | **AESS** — Alumni Engagement and Support System (USTP Alumni System) | `[CODE: web/index.html:52, README.md:1]` |
| **Package / App ID** | Dart package: `alumni_system` v`1.0.0+1`; Android `applicationId`: `com.example.alumni_system` | `[CODE: pubspec.yaml:1,19; android/app/build.gradle.kts:35]` |
| **Institutional Scope** | Official roster courses: `BSIT`, `BFPT`, `BTLED-IA`, `BTLED-ICT`, `BTLED-HE` (USTP Oroquieta) | `[CODE: README.md:40, pubspec.yaml:120]` |
| **Purpose** | Multi-platform web and mobile alumni portal combining official roster-gated registration, CHED Graduate Tracer Study (GTS) collection & analytics, Decision Support System (DSS / Program Insights), events, job postings, community forum, announcements, support messaging, and institutional PDF/Excel reporting. | `[CODE: README.md:3, docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:59-64]` |

### User Roles & Access Boundaries
| Role | Identifier | Access Surface | Evidence |
|---|---|---|---|
| **Alumni** | `public.users.role = 'user'` (linked to active `public.alumni_members` row) | Web SPA (`ustp-aess.web.app`) and Android APK (`MainNavigation` 6-tab portal after onboarding) | `[CODE: lib/features/auth/presentation/auth_gate.dart:19-22, docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:72]` |
| **Administrator** | `public.users.role = 'admin'` | Web-oriented admin shell (`AdminDashboardWeb`, 13 active sidebar modules) | `[CODE: lib/features/auth/presentation/auth_gate.dart:20, docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:73,174-191]` |
| **Public (Unauthenticated)** | Supabase `anon` role | Login, Roster Eligibility Check, Registration/OTP, Forgot Password, and QR Digital Alumni Card Verification (`/?verify=<token>`) | `[CODE: lib/main.dart:98-105, docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:74]` |

### Key System Modules
- **Alumni Portal:** Authentication & Roster-Gated Registration, Onboarding, Home Dashboard, Events (RSVP, comments, reminders), CHED GTS Tracer & History (Sections A–D + Q19/Q20 AI helper), Custom Surveys, Job Postings (favorites/interest), Community Forum (topics, posts, polls, bookmarks, reports), Profile & Digital Alumni Card (QR verification), Support Messages (alumni ↔ admin), Notifications & Preferences (in-app, web push, Android FCM), Feedback Tickets, Contact Verification (Email/SMS OTP) `[CODE: docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:78,198-224]`.
- **Admin Portal:** Dashboard, Alumni Directory (roster CRUD, CSV/Excel import, updates timeline), Surveys & Templates, Reports & Analytics (20 report products, CHED GTS PDF/Excel/ZIP exports), Program Insights (DSS rules, automated flags, interventions), Events, Announcements, Forum Moderation, Support Messages Inbox, Job Management, Activity Logs (audit trail), Archives, Feedback Management `[CODE: docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:80,176-190]`.

---

## 2. Existing Server Environment & Architecture

### Component & Hosting Inventory
| Component | Hosting Platform / Service | Server OS / Runtime | Version / Spec | Tier / Plan | Evidence |
|---|---|---|---|---|---|
| **Web Frontend (SPA + PWA)** | **Firebase Hosting** (Google Cloud CDN) — project `aess-alumni`, site `ustp-aess` | Managed / Serverless CDN | Flutter Web (`stable` rev `ac4e799d`), Dart SDK `^3.9.2` | Spark (Free) tier (~10 GB/month transfer cited in docs) `[INFERRED: verify in Firebase Console]` | `[CODE: firebase.json:2-4, .firebaserc:3, pubspec.yaml:22, docs/deployment/sharing-the-app.md:20]` |
| **Android Mobile Distribution** | **GitHub Releases** (`Ralph722/AESS_Capstone_Project`) | Managed file hosting | APK `v1.0.0+1`, Java 11 target, Gradle Android plugin | Free public/private repo releases | `[CODE: docs/deployment/sharing-the-app.md:11,29-32; android/app/build.gradle.kts:26,38-39]` |
| **Primary Database** | **Supabase Managed PostgreSQL** (`lhukeauszbnsyybazauy.supabase.co`) | Managed Linux container (AWS `ap-northeast-2`, Seoul) | PostgreSQL **`17.6.1.141`** (`major_version = 17`), Pooler port `5432` | `[NOT FOUND]` — verify Free vs Pro tier in Supabase Dashboard > Settings > Billing | `[CODE: supabase/.temp/postgres-version, supabase/.temp/pooler-url, supabase/config.toml:42]` |
| **Data API / Auth / Realtime** | **Supabase Managed Platform** | Managed / Serverless | PostgREST **`v14.5`**, GoTrue Auth **`v2.197.0`**, Realtime enabled | Managed with Supabase project | `[CODE: supabase/.temp/rest-version, supabase/.temp/gotrue-version, supabase/config.toml:87-88]` |
| **Object Storage** | **Supabase Storage** (S3-backed) | Managed / Serverless | Storage API **`v1.94.2`**; 2 buckets (`images`, `message-attachments`, 2 MB JPEG limit) | Managed with Supabase project | `[CODE: supabase/.temp/storage-version, docs/database/other-objects.md:17-20]` |
| **Serverless Compute (Edge Functions)** | **Supabase Edge Functions** (9 functions) | Managed Deno runtime | **Deno 2** (`deno_version = 2`), TypeScript | Managed with Supabase project | `[CODE: supabase/config.toml:387-428]` `[CMD]` |
| **Email Service** | **Gmail SMTP** (invoked by `send-email`, `contact-verify`, `send-scheduled-emails`, `send-queued-notification-emails` + Supabase Auth SMTP) | External managed SMTP (`smtp.gmail.com`) | Google App Password auth; **not EmailJS / not Resend** | Personal/Org Gmail account (~500 emails/day standard limit) | `[CODE: README.md:24-26, docs/database/secrets-runbook.md:11-13, supabase/functions/send-email/index.ts:99]` |
| **SMS Service** | **Semaphore SMS API** (invoked by `contact-verify`, `send-scheduled-sms`, `send-survey-reminder-sms`) | External REST API | Controlled by `SMS_MODE` (`live`/`semaphore`/`mock`/`disabled`) | Prepaid SMS credits `[NOT FOUND: check Semaphore Dashboard]` | `[CODE: docs/database/secrets-runbook.md:14-16, supabase/functions/_shared/semaphore_sms.ts:22]` |
| **Push Notifications** | **Firebase Cloud Messaging (FCM HTTP v1)** (Android) + **Web Push (VAPID)** (`web/push-sw.js`) | Managed Google / Browser Push Services | `firebase_core 4.15.0`, `firebase_messaging 16.7.0` | Free (FCM) / Open standard (Web Push) | `[CODE: supabase/functions/send-push/index.ts:16,205; web/push-sw.js:1-56; pubspec.lock]` |
| **AI / LLM Service** | **Google Gemini API** (proxied via `ai-assist` and `tracer-help` Edge Functions) | External Google AI API | Default model `gemini-2.5-flash` (fallback `gemini-3.5-flash-lite`) | `[NOT FOUND]` — verify Free vs Paid API key in Google AI Studio | `[CODE: supabase/functions/ai-assist/index.ts:25-26,204; docs/database/secrets-runbook.md:18-19]` |
| **PDF / Excel Export Engine** | **Client-side in Flutter** (NO live Python/PDF server) | Runs in user's browser/device | `syncfusion_flutter_pdf 33.2.13`, `pdf 3.12.0`, `printing 5.14.3`, `excel 3.0.0`, `archive 3.6.1`. Python + `reportlab` is **dev/build-time only** (`tool/ched_gts_pdf/generate_v3_1_0_fillable.py` generates static asset `assets/ched_gts/CHED-GTS-v3.1.0-fillable.pdf`). | N/A (client CPU/RAM) | `[CODE: pubspec.lock, tool/ched_gts_pdf/generate_v3_1_0_fillable.py:1-26]` |

### Key Resolved Technology Stack Versions (`[CODE: pubspec.lock]`, `[CMD]`)
- **Flutter / Dart:** Dart SDK `^3.9.2`, Flutter `stable` rev `ac4e799d` `[CODE: pubspec.yaml:22, .metadata:7-8]`
- **Core Networking & Backend Packages:** `supabase_flutter 2.16.0`, `supabase 2.14.0`, `http 1.6.0`, `app_links 6.4.1`, `shared_preferences 2.5.5` `[CODE: pubspec.lock]`
- **Push & Notifications:** `firebase_core 4.15.0`, `firebase_messaging 16.7.0`, `flutter_local_notifications 18.0.1` `[CODE: pubspec.lock]`
- **Documents, Media & Maps:** `syncfusion_flutter_pdf 33.2.13`, `pdf 3.12.0`, `printing 5.14.3`, `excel 3.0.0`, `archive 3.6.1`, `image_picker 1.2.2`, `flutter_image_compress 2.4.0`, `qr_flutter 4.1.0`, `flutter_map 8.3.1` `[CODE: pubspec.lock]`
- **Admin Recovery Tooling (Local):** Node.js `v24.11.1`, `@supabase/supabase-js ^2.49.0` `[CMD]`, `[CODE: scripts/restore_admin/package.json:9]`
- **Database Extensions:** `pg_cron 1.6.4`, `pg_net 0.20.3`, `pg_stat_statements 1.11`, `pgcrypto 1.3`, `supabase_vault 0.3.1`, `uuid-ossp 1.1` `[CODE: docs/database/other-objects.md:51-59]`

### Architecture Description
AESS follows a **serverless Backend-as-a-Service (BaaS)** architecture `[CODE: docs/system-audit/AESS-COMPLETE-SYSTEM-OVERVIEW.md:96]`. Users access a single-codebase Flutter client either as a Web SPA/PWA served over HTTPS from **Firebase Hosting** (`ustp-aess.web.app`) or as an Android APK downloaded from **GitHub Releases**. The Flutter client communicates directly over HTTPS/WSS with **Supabase** (`lhukeauszbnsyybazauy.supabase.co`) using the public `anon` key and the signed-in user's JWT. All data reads and writes go through **PostgREST**, **PostgreSQL RPCs**, **Supabase Storage**, and **Supabase Realtime**, protected by PostgreSQL Row Level Security (RLS) and database triggers. Privileged server-side work — sending emails, SMS, push notifications, and AI prompts — is isolated inside **9 Deno Edge Functions**, which hold all private third-party credentials and are invoked either by authenticated clients (with JWT validation) or by **`pg_cron` + `pg_net`** scheduled jobs (with a shared `x-dispatch-secret` stored in **Supabase Vault**). **Firebase** is used strictly for Web Hosting and Android FCM — Firestore/Firebase Auth are disabled (`MigrationConfig` defaults to `false`) `[CODE: lib/core/config/migration_config.dart:6-14]`.

### System Architecture Diagram
```mermaid
flowchart LR
    subgraph Clients["Client Layer"]
        WebUser["Web Browser / PWA\n(Alumni & Admin)"]
        AndroidUser["Android App APK\n(GitHub Releases)"]
    end

    subgraph Hosting["Static Web Hosting & CDN"]
        FBHost["Firebase Hosting\n(ustp-aess.web.app)\nSPA Rewrites + Cache Headers"]
    end

    subgraph Supabase["Supabase Cloud (AWS ap-northeast-2)"]
        Auth["GoTrue Auth v2.197.0\n(Email/Pass + OTP + JWT)"]
        PostgREST["PostgREST v14.5\n(REST API + RPCs)"]
        Realtime["Supabase Realtime\n(WebSockets: 11 tables)"]
        Storage["Supabase Storage v1.94.2\n(images, message-attachments)"]
        PG["PostgreSQL 17.6.1.141\n(55 Tables, RLS, Triggers,\npg_cron, pg_net, Vault)"]
        Edge["9 Edge Functions (Deno 2)\nsend-email, send-push, ai-assist,\ntracer-help, contact-verify,\nscheduled email/SMS workers"]
    end

    subgraph External["External Managed Services"]
        Gmail["Gmail SMTP\n(App Password)"]
        Semaphore["Semaphore SMS API"]
        Gemini["Google Gemini API\n(gemini-2.5-flash)"]
        PushSvc["FCM HTTP v1 (Android)\n& Web Push (VAPID)"]
    end

    WebUser -->|"HTTPS GET static assets"| FBHost
    WebUser -->|"HTTPS / WSS (JWT)"| Auth
    WebUser -->|"HTTPS (JWT)"| PostgREST
    WebUser -->|"WSS (JWT)"| Realtime
    WebUser -->|"HTTPS (JWT)"| Storage
    WebUser -->|"HTTPS (JWT)"| Edge

    AndroidUser -->|"HTTPS / WSS (JWT)"| Auth
    AndroidUser -->|"HTTPS (JWT)"| PostgREST
    AndroidUser -->|"WSS (JWT)"| Realtime
    AndroidUser -->|"HTTPS (JWT)"| Storage
    AndroidUser -->|"HTTPS (JWT)"| Edge

    Auth --> PG
    PostgREST --> PG
    Realtime --> PG
    Storage --> PG
    PG -->|"pg_cron + pg_net\n(x-dispatch-secret)"| Edge
    Edge -->|"Service Role"| PG

    Edge -->|"SMTP TLS"| Gmail
    Edge -->|"HTTPS REST"| Semaphore
    Edge -->|"HTTPS REST"| Gemini
    Edge -->|"HTTPS Push"| PushSvc
    PushSvc -.->|"Push Alert"| AndroidUser
    PushSvc -.->|"push-sw.js"| WebUser
```

---

## 3. Web Server & Application Verification

### Deployed URLs, Domains & Package IDs
| Identifier | Value | Evidence |
|---|---|---|
| **Primary Web URL** | `https://ustp-aess.web.app` | `[CODE: deploy.sh:49, web/index.html:23]` |
| **Secondary Firebase URL** | `https://ustp-aess.firebaseapp.com` | `[CODE: deploy.sh:50]` |
| **Firebase Project / Site** | Project: `aess-alumni` / Hosting site: `ustp-aess` | `[CODE: .firebaserc:3, firebase.json:3]` |
| **Supabase API Base URL** | `https://lhukeauszbnsyybazauy.supabase.co` | `[CODE: lib/core/config/supabase_defaults.dart:11]` |
| **Android Package ID** | `com.example.alumni_system` (also declared in Android App Links `web/assetlinks.json`) | `[CODE: android/app/build.gradle.kts:35, web/assetlinks.json:6]` |
| **GitHub Repo (APK Releases)** | `https://github.com/Ralph722/AESS_Capstone_Project` | `[CMD: git remote -v]`, `[CODE: docs/deployment/sharing-the-app.md:11]` |
| **Legacy Hosts (Do Not Use)** | `alumni-3fb4d` / `aess-alumni` default host (warned against in deploy script) | `[CODE: deploy.sh:52-53]` |

### Build, Serving, Caching & PWA Configuration
- **Web Build Command:** `flutter build web --release --no-tree-shake-icons` followed by `python tool/bust_web_icon_font.py` (cache-busts `MaterialIcons-Regular.otf` and enforces >500 KB full font check so icons do not render blank) `[CODE: deploy.sh:14-36, deploy.bat:13-49]`.
- **Output Directory:** `build/web` (`firebase.json` `"public": "build/web"`) `[CODE: firebase.json:4]`.
- **Base Href:** `<base href="$FLUTTER_BASE_HREF">` in `web/index.html:17` (resolves to `/` by default on root hosting).
- **Rewrite Rules (`firebase.json:10-19`):**
  1. `/.well-known/assetlinks.json` → `/assetlinks.json` (Android App Links deep-link verification).
  2. `**` → `/index.html` (SPA catch-all so deep links like `/events/<uuid>`, `/tracer/<uuid>`, `/?verify=<token>` load the Flutter app).
- **Caching Headers (`firebase.json:20-177`):**
  - `Cache-Control: no-cache` on `/index.html`, `/flutter_bootstrap.js`, `/flutter.js`, `/main.dart.js`, `/push-sw.js`, `/flutter_service_worker.js`, `/version.json`, `/manifest.json`, `/assets/FontManifest.json`, `/assets/AssetManifest*`, and `assetlinks.json` (prevents stale JS/manifest after deploy).
  - `Cache-Control: no-cache, no-store, must-revalidate` on `/assets/fonts/**`.
  - `Cache-Control: public,max-age=31536000,immutable` on `**/*.@(wasm|data|png|jpg|jpeg|gif|svg)`, `/assets/**`, and `/canvaskit/**` (1-year CDN/browser caching for static media and CanvasKit).
- **PWA & Service Workers:**
  - `web/manifest.json` configures `display: standalone`, `theme_color: #1A1851`, and 192/512px maskable icons `[CODE: web/manifest.json:1-35]`.
  - `web/index.html:89-95` calls `registrations[i].update()` on load to keep service workers fresh.
  - `web/push-sw.js` registers under an isolated scope (`aess-push/`) solely to display Web Push notifications and route clicks back into the app without caching app bundles `[CODE: web/push-sw.js:1-56]`.

### Deployment Pipeline & Environment Flavors
- **Pipeline Type:** **Manual CLI deployment** — no GitHub Actions (`.github/workflows/` does not exist) `[CMD]`.
  - Web: developer runs `./deploy.sh` or `deploy.bat`, which executes `flutter build web --release --no-tree-shake-icons`, `bust_web_icon_font.py`, and `firebase deploy --only hosting --project aess-alumni` `[CODE: deploy.sh:14-42]`.
  - Android: developer runs `flutter build apk --release` and manually uploads `app-release.apk` to a GitHub Release `[CODE: docs/deployment/sharing-the-app.md:29-32]`.
  - Database & Edge Functions: deployed manually via Supabase CLI (`supabase db push`, `supabase functions deploy`) — **not** included in `deploy.sh` `[INFERRED: deploy.sh only runs firebase deploy]`.
- **Environment / Flavor Guards:** `SupabaseConfig` supports `--dart-define=SUPABASE_URL=...`, `SUPABASE_ANON_KEY=...`, and `AESS_ENV=demo`. `lib/main.dart:22-27` throws a `StateError` if `AESS_ENV` is set in a `kReleaseMode` build, preventing accidental demo builds from shipping to production `[CODE: lib/main.dart:22-27, lib/core/config/supabase_config.dart:20-89]`.

### Safe, Non-Destructive Verification Commands (Run Locally on Your Machine)
*(Note: The audit sandbox has no outbound internet access, so run these commands from your own terminal and screenshot the outputs for Section 8.)*

1. **HTTP Status, Hosting & Cache Headers:**
   ```powershell
   curl.exe -I https://ustp-aess.web.app
   ```
   *Expected output:* `HTTP/2 200`, `content-type: text/html; charset=utf-8`, `cache-control: no-cache`, `server` / Fastly-Firebase CDN headers (`x-served-by`, `strict-transport-security`).

2. **SPA Rewrite & Android App Links Check:**
   ```powershell
   curl.exe -I https://ustp-aess.web.app/.well-known/assetlinks.json
   ```
   *Expected output:* `HTTP/2 200`, `content-type: application/json`, `cache-control: no-cache`.

3. **DNS Resolution:**
   ```powershell
   nslookup ustp-aess.web.app
   nslookup lhukeauszbnsyybazauy.supabase.co
   ```
   *Expected output:* Resolves to Google/Fastly Firebase Hosting IPs (e.g., `199.36.158.100`) and AWS `ap-northeast-2` / Cloudflare Supabase edge IPs.

4. **TLS Certificate Verification:**
   ```powershell
   openssl s_client -connect ustp-aess.web.app:443 -servername ustp-aess.web.app </dev/null 2>$null | openssl x509 -noout -subject -issuer -dates
   ```
   *Expected output:* Valid TLS certificate issued by Google Trust Services (`WE1`/`WR2`) covering `ustp-aess.web.app` with non-expired `notBefore`/`notAfter` dates.

5. **Supabase Auth Health (Read-Only):**
   ```powershell
   curl.exe -s https://lhukeauszbnsyybazauy.supabase.co/auth/v1/health
   ```
   *Expected output:* JSON containing `{"version":"v2.197.0","name":"GoTrue","description":"..."}`.

### Step-by-Step User Request Flow
1. **DNS & TLS Handshake:** The user's browser resolves `ustp-aess.web.app` via DNS and establishes a TLS 1.2/1.3 HTTPS connection to Firebase Hosting's edge CDN.
2. **SPA Bootstrap:** Firebase Hosting evaluates `firebase.json` rewrites, serves `/index.html` (`no-cache`), and the browser fetches `flutter_bootstrap.js`, `main.dart.js`, CanvasKit/WASM, and fonts (`immutable` cached where configured).
3. **Client Initialization (`lib/main.dart`):** Flutter initializes `Supabase.initialize(url, publishableKey)`, checks for a persisted session in browser `localStorage` (or Android secure/shared storage), initializes `PushService` and `ShareLinkRouter`, and mounts `AuthGate` (or `AlumniCardVerifyPage` if `/?verify=` is present).
4. **Authentication & Routing (`AuthGate`):** If a valid JWT session exists, the app sends `GET /rest/v1/users?select=role,onboarding_complete&id=eq.<uid>` with `Authorization: Bearer <jwt>` and `apikey: <anonKey>` to Supabase PostgREST. PostgREST verifies the JWT signature, sets PostgreSQL `request.jwt.claims`, evaluates RLS (`active_caller_only` + `users_select_*`), and returns the role.
5. **Data Operation:** On an alumni screen (e.g., Events), Flutter calls `supabase.from('events').select(...)`. PostgREST translates the HTTP query to parameterized SQL, PostgreSQL enforces RLS and returns JSON rows over HTTPS, and Flutter renders the Material 3 UI.
6. **Server-Side Side Effects:** If the action triggers an Edge Function (e.g., `ai-assist`) or a DB trigger (e.g., new announcement → `user_notifications` → `pg_net` → `send-push`), Supabase executes the Deno worker or `pg_cron` job server-side and delivers email/SMS/push via external APIs.

---

## 4. Database Server & Integration Verification

### DBMS & Client Connection Method
- **DBMS:** Supabase Managed PostgreSQL **`17.6.1.141`** (`ap-northeast-2` Seoul) `[CODE: supabase/.temp/postgres-version, supabase/.temp/pooler-url]`.
- **Client Initialization:** `lib/main.dart:28-31` calls `await Supabase.initialize(url: SupabaseConfig.url, publishableKey: SupabaseConfig.anonKey);`.
- **Variables & Masked Values:**
  - `SUPABASE_URL` (`lib/core/config/supabase_defaults.dart:11`, `lib/core/config/supabase_config.dart:20`): `https://lhukeauszbnsyybazauy.supabase.co`
  - `SUPABASE_ANON_KEY` (`lib/core/config/supabase_defaults.dart:12-13`, `lib/core/config/supabase_config.dart:25`): `eyJh****` (JWT with `"role": "anon"`, public client key enforced by RLS).
  - **Service-role key:** Explicitly **blocked** on the client by `SupabaseConfig.validate()` (`lib/core/config/supabase_config.dart:61-63`).

### Full Database Schema Summary (`public` Schema — 55 Tables)
*(Combines the 40-table snapshot in `docs/database/tables-and-columns.md` [2026-10-05] with the 15 tables added in subsequent migrations up to `20261201090000` `[CODE]`. All 55 tables have RLS enabled.)*

#### Core Identity, Roster & Programs (6 tables)
| Table | Key Columns & Keys (PK / FK) | Purpose | Source |
|---|---|---|---|
| `programs` | `code` (PK), `name`, `active`, `sort_order` | Official degree catalog (`BSIT`, `BFPT`, `BTLED-*`) | `[CODE: docs/database/tables-and-columns.md:470-478]` |
| `users` | `id` (PK, FK `auth.users`), `role`, `display_name`, `email`, `student_id`, `program`, `year_graduated`, `onboarding_complete`, `tracer_profile_complete`, `deactivated_at`, `anonymized_at` (28 cols) | Application profile & role store | `[CODE: docs/database/tables-and-columns.md:662-693]` |
| `alumni_members` | `id` (PK), `full_name`, `course` (FK `programs.code`), `student_id`, `auth_uid` (FK `auth.users`), `former_auth_uid`, `is_registered_user`, `is_deactivated`, `year_graduated` (22 cols) | Official school roster gating registration | `[CODE: docs/database/tables-and-columns.md:50-76]` |
| `alumni_card_tokens` | `id` / `user_id` (FK `users`), `token`, `short_code`, `revoked_at` | QR & short-code tokens for public digital ID verification | `[CODE: supabase/migrations/20261016050000_alumni_card_tokens.sql:15]` |
| `contact_verifications` | `id`, `user_id`, `channel` (`email`/`sms`), `target`, `code_hash`, `expires_at`, `verified_at`, `attempts` | Server-side OTP verification for email & mobile changes | `[CODE: supabase/migrations/20261016010000_contact_verification.sql:104]` |
| `audit_logs` & `audit_logs_archive` | `id` (PK), `user_id` (FK `auth.users`), `action`, `entity_type`, `entity_id`, `details` (jsonb), `created_at` | Append-only activity & security audit trail with tiered archive retention | `[CODE: docs/database/tables-and-columns.md:91-102, supabase/migrations/20261104020000_audit_tiered_retention.sql:18]` |

#### Surveys, CHED GTS & Reports (10 tables)
| Table | Key Columns & Keys (PK / FK) | Purpose | Source |
|---|---|---|---|
| `surveys` | `id` (PK), `title`, `status`, `target_programs[]`, `target_batch_years[]`, `open_at`, `close_at`, `template_id`, `assignment_count`, `response_count`, `data` (jsonb) | Survey & CHED GTS wave definitions | `[CODE: docs/database/tables-and-columns.md:597-616]` |
| `survey_questions` | `id` (PK), `survey_id` (FK `surveys`), `order`, `type`, `prompt`, `required`, `options[]`, `ched_item_number` | Questions for custom/editable surveys | `[CODE: docs/database/tables-and-columns.md:512-530]` |
| `survey_templates` & `survey_template_questions` | `id` (PK), `template_id` (FK `survey_templates`), `title`, `version`, `prompt`, `type` | Reusable survey blueprints | `[CODE: docs/database/tables-and-columns.md:565-595]` |
| `survey_assignments` | `id` (PK), `survey_id` (FK `surveys`), `user_id` (FK `users`), `status`, `assigned_at`, `reminder_count` | Tracks who is assigned to each survey wave | `[CODE: docs/database/tables-and-columns.md:497-510]` |
| `survey_responses` | `id` (PK), `survey_id` (FK `surveys`), `user_id` (FK `users`), `status` (`draft`/`submitted`), `answers` (jsonb), `submitted_at`, `device_category` | Alumni survey & CHED GTS answers | `[CODE: docs/database/tables-and-columns.md:547-563]` |
| `survey_response_events` | `id` (PK), `survey_id`, `user_id`, `response_id`, `event_type` (`opened`/`draft_saved`/`submitted`) | Funnel telemetry for survey completion | `[CODE: docs/database/tables-and-columns.md:532-545]` |
| `survey_roster_snapshots` | `survey_id` (FK `surveys`), cohort counts | Frozen denominator snapshots per survey wave | `[CODE: supabase/migrations/20261129020000_survey_roster_snapshots.sql:48]` |
| `gts_question_catalog` | `(schema_version, item_id)` (PK), `ched_number`, `section`, `field_type`, `options` (jsonb) | Reference metadata for CHED GTS items | `[CODE: docs/database/tables-and-columns.md:373-392]` |
| `report_definitions` | `id` (PK), `name`, `kind`, `filters` (jsonb), `created_by` | Saved custom admin report presets | `[CODE: supabase/migrations/20261012030000_report_definitions.sql:5]` |

#### Decision Support System / Program Insights (8 tables)
| Table | Key Columns & Keys (PK / FK) | Purpose | Source |
|---|---|---|---|
| `dss_rules` | `rule_id` (PK), `name`, `metric_key`, `operator`, `threshold`, `min_n`, `severity`, `enabled`, `playbook` (jsonb) | Configurable early-warning rules | `[CODE: docs/database/tables-and-columns.md:172-190]` |
| `dss_flags` | `id` (PK), `rule_id` (FK `dss_rules`), `course`, `batch_year`, `survey_id`, `metric_value`, `status`, `assigned_to`, `impact_verdict` (32 cols) | Generated cohort/program risk findings | `[CODE: docs/database/tables-and-columns.md:135-170]` |
| `dss_flag_checks` | `flag_id` (PK/FK `dss_flags`), `metric_value`, `state`, `checked_at` | Periodic recheck outcomes | `[CODE: docs/database/tables-and-columns.md:104-118]` |
| `dss_flag_notes` | `id` (PK), `flag_id` (FK `dss_flags`), `author_id`, `note`, `event_type` | Admin investigation timeline notes | `[CODE: docs/database/tables-and-columns.md:120-133]` |
| `dss_flag_evidence` | `id`, `flag_id` (FK `dss_flags`), evidence payload | Supporting evidence attached to findings | `[CODE: supabase/migrations/20261011050000_dss_phase6_accountability.sql:88]` |
| `dss_interventions` | `id`, `flag_id` (FK `dss_flags`), action/outcome columns | Tracked institutional interventions | `[CODE: supabase/migrations/20261011060000_dss_phase7_outcomes.sql:18]` |
| `dss_wave_cohort_snapshots` | `survey_id`, `course`, `batch_year`, metrics | Historical cohort baselines across waves | `[CODE: supabase/migrations/20261011010000_dss_phase1_guardrails.sql:35]` |
| `dss_evaluation_events` | `id`, trigger mode, run summary | Server-side DSS evaluation audit log | `[CODE: supabase/migrations/20261011040000_dss_phase4_finding_identity.sql:346]` |

#### Events, Jobs & Announcements (10 tables)
| Table | Key Columns & Keys (PK / FK) | Purpose | Source |
|---|---|---|---|
| `events` | `id` (PK), `theme`, `batch_year`, `date`, `venue`, `status`, `starts_at`, `ends_at`, `capacity`, `views_count`, `cancelled` (23+ cols) | Alumni events calendar & details | `[CODE: docs/database/tables-and-columns.md:226-252]` |
| `event_rsvps` | `id` (PK), `event_id` (FK `events`), `user_id` (FK `users`), `status` (`going`/`cant_attend`), UNIQUE `(event_id, user_id)` | Event attendance RSVPs | `[CODE: docs/database/tables-and-columns.md:215-224]` |
| `event_comments` & `event_replies` | `id` (PK), `event_id` (FK `events`), `comment_id` (FK `event_comments`), `user_id`, `body` | Event Q&A and admin replies | `[CODE: docs/database/tables-and-columns.md:192-213]` |
| `event_viewers` | `(event_id, user_id)` | Deduplicates unique event view counts | `[CODE: supabase/migrations/20261201080000_increment_event_views.sql:6]` |
| `jobs` | `id` (PK), `title`, `company`, `location`, `description`, `status`, `views`, `data` (jsonb) | Job postings board | `[CODE: docs/database/tables-and-columns.md:402-415]` |
| `favorite_jobs` & `job_interests` | `(user_id, job_id)` (PK, FKs `auth.users`, `jobs`) | Saved jobs & applicant interest tracking | `[CODE: docs/database/tables-and-columns.md:254-260,394-400]` |
| `job_viewers` | `(job_id, user_id)` | Deduplicates unique job view counts | `[CODE: supabase/migrations/20261201020000_unique_job_forum_views.sql:5]` |
| `announcements` | `id` (PK), `title`, `body`, `status` (`draft`/`published`/`archived`), `published_at`, `data` (jsonb) | Campus/alumni office broadcasts | `[CODE: docs/database/tables-and-columns.md:78-89]` |

#### Community Forum (10 tables)
| Table | Key Columns & Keys (PK / FK) | Purpose | Source |
|---|---|---|---|
| `forum_topics` | `id` (PK), `title`, `body`, `author_uid`, `reply_count`, `is_locked`, `is_pinned`, `is_solved`, `view_count` (19+ cols) | Discussion threads & community job offers | `[CODE: docs/database/tables-and-columns.md:349-371]` |
| `forum_posts` | `id` (PK), `topic_id` (FK `forum_topics`), `body`, `author_uid`, `parent_post_id`, `quoted_post_id` | Threaded replies | `[CODE: docs/database/tables-and-columns.md:303-317]` |
| `forum_tags` & `forum_topic_tags` | `id` (PK), `slug`, `label`; join `(topic_id, tag_id)` | Topic categorization tags | `[CODE: docs/database/tables-and-columns.md:332-347]` |
| `forum_bookmarks` & `forum_helpful_reactions` | `(user_id, topic_id)` / `(user_id, post_id)` | User bookmarks & helpful upvotes | `[CODE: docs/database/tables-and-columns.md:275-289]` |
| `forum_reports` & `forum_moderation_events` | `id` (PK), `reporter_uid`/`actor_uid`, `topic_id`, `post_id`, `reason`, `status`/`action` | Abuse reporting & moderation audit log | `[CODE: docs/database/tables-and-columns.md:291-301,319-330]` |
| `forum_poll_options` & `forum_poll_votes` | `id`, `topic_id`, `label`; `(option_id, user_id)` | Community polls inside forum topics | `[CODE: supabase/migrations/20261126040000_forum_community_polls.sql:29,42]` |
| `forum_topic_viewers` | `(topic_id, user_id)` | Deduplicates unique topic view counts | `[CODE: supabase/migrations/20261201020000_unique_job_forum_views.sql:14]` |

#### Messaging, Notifications, Feedback & AI Quotas (10 tables)
| Table | Key Columns & Keys (PK / FK) | Purpose | Source |
|---|---|---|---|
| `messages` | `id` (PK), `sender_id`, `recipient_id`, `body`, `image_base64`, `is_read`, `reactions` (15 cols) | Alumni ↔ Admin office support chat | `[CODE: docs/database/tables-and-columns.md:417-435]` |
| `feedback` | `id` (PK), `user_id`, `status` (`submitted`/`inReview`/`resolved`/`closed`), `message`, `admin_reply` | Support/feedback tickets | `[CODE: docs/database/tables-and-columns.md:262-273]` |
| `user_notifications` | `id` (PK), `user_id`, `title`, `body`, `type`, `is_read`, `priority`, `dedupe_key`, `route` (15 cols) | In-app notification inbox | `[CODE: docs/database/tables-and-columns.md:642-660]` |
| `notification_preferences` | `user_id` (PK), `in_app` (jsonb), `push` (jsonb), `quiet_hours_enabled`, `timezone` (`Asia/Manila`) | Per-user channel & quiet-hours settings | `[CODE: docs/database/tables-and-columns.md:456-468]` |
| `notification_deliveries` | `id` (PK), `notification_id`, `user_id`, `token_id`, `channel`, `status`, `attempts`, `last_error` | Outbox & delivery log for push/email/SMS | `[CODE: docs/database/tables-and-columns.md:437-454]` |
| `push_tokens` | `id` (PK), `user_id`, `provider` (`fcm`/`webpush`), `platform`, `token`, `subscription` (jsonb), `failure_count` | Registered Android FCM & Web Push endpoints | `[CODE: docs/database/tables-and-columns.md:480-495]` |
| `tracer_draft_reminders` | `id` (PK), `user_id`, `survey_id`, `remind_at`, `repeat_hourly`, `followups_sent` | Self-scheduled reminders for unfinished GTS drafts | `[CODE: docs/database/tables-and-columns.md:618-631]` |
| `tracer_help_usage` & `ai_usage` | `(user_id, used_on)`, `count` | Daily per-user AI rate-limiting counters (30/day alumni, 200/day admin) | `[CODE: docs/database/tables-and-columns.md:633-640, supabase/migrations/20261012010000_ai_usage.sql:6]` |

### Views, Functions, Triggers, Indexes, Enums, Storage, Realtime & Scheduled Jobs
- **Views (3):** `gts_respondent_facts`, `gts_employment_records`, `gts_report_facts` `[CODE: docs/database/other-objects.md:10-13, supabase/migrations/20261012020000_gts_report_facts.sql:6]`.
- **Enums:** None (custom PostgreSQL `ENUM` types are not used; status/category fields use `text` with `CHECK` constraints) `[CODE: docs/database/constraints.md:12-119]`.
- **Indexes:** `114+` B-tree/unique/partial indexes across PKs, FKs, and query paths (e.g., `alumni_members_student_course_key`, `events_date_status_idx`, `uq_dss_flags_active_cohort`) `[CODE: docs/database/indexes.md:5-97]`.
- **Functions & RPCs:** `111+` PL/pgSQL and SQL functions (`docs/database/functions.md:5`), including `SECURITY DEFINER` RPCs with pinned `search_path=public` (`is_admin`, `caller_is_active`, `validate_alumni_eligibility`, `link_alumni_registration`, `verify_alumni_card`, `admin_conversation_inbox`, `admin_remove_alumni_account`, `dss_evaluate_all`, `register_push_token`, `increment_event_views`, `increment_job_views`, `increment_forum_topic_views`).
- **Triggers:** `73+` triggers on `public` and `auth.users` (`handle_new_user`, `sync_user_email_from_auth`, `alumni_members_sync_auth_ban`, `users_guard_protected_columns`, `survey_children_recount`, notification outbox triggers, and `set_updated_at`) `[CODE: docs/database/triggers.md:5-209]`.
- **Storage Buckets (2):**
  - `images` — `public = true`, `file_size_limit = 2097152` (2 MB), `allowed_mime_types = ['image/jpeg']` `[CODE: docs/database/other-objects.md:19]`.
  - `message-attachments` — `public = false` (private, signed URLs), `file_size_limit = 2097152` (2 MB), `allowed_mime_types = ['image/jpeg']` `[CODE: docs/database/other-objects.md:20]`.
- **Realtime Publications (11 tables):** `announcements`, `event_comments`, `event_replies`, `event_rsvps`, `events`, `feedback`, `forum_posts`, `forum_topics`, `messages`, `survey_assignments`, `user_notifications` `[CODE: docs/database/other-objects.md:22-35]`.
- **Scheduled Jobs (`pg_cron`, 12 jobs):**
  - `aess-push-dispatch` (`* * * * *`), `aess-notify-tracer-reminders` (`*/5 * * * *`), `aess-notify-frequent` (`*/15 * * * *`), `aess-email-scheduled` (`5 * * * *`), `aess-email-event-job` (`10 * * * *`), `aess-sms-scheduled` (`15 * * * *`), `aess-dss-recheck` (`15 19 * * *`), `aess-dss-evaluate` (`25 19 * * *`), `aess-notify-cleanup` (`30 19 * * *`), `aess-audit-retention` (`45 19 * * *`), `aess-notify-events` (`0 23 * * *`), `aess-notify-morning` (`0 0 * * *`) `[CODE: docs/database/other-objects.md:38-47]` `[CMD]`.

### Entity-Relationship Summary Diagram
```mermaid
erDiagram
    programs ||--o{ alumni_members : "course FK"
    users ||--o| alumni_members : "auth_uid"
    users ||--o{ alumni_card_tokens : "owns"
    users ||--o{ contact_verifications : "verifies"
    users ||--o{ audit_logs : "performs"

    surveys ||--o{ survey_questions : "contains"
    surveys ||--o{ survey_assignments : "assigned_to"
    users ||--o{ survey_assignments : "receives"
    surveys ||--o{ survey_responses : "collects"
    users ||--o{ survey_responses : "submits"
    survey_templates ||--o{ survey_template_questions : "defines"

    dss_rules ||--o{ dss_flags : "triggers"
    dss_flags ||--o| dss_flag_checks : "rechecked_by"
    dss_flags ||--o{ dss_flag_notes : "annotated_by"
    dss_flags ||--o{ dss_interventions : "addressed_by"

    events ||--o{ event_rsvps : "has"
    users ||--o{ event_rsvps : "submits"
    events ||--o{ event_comments : "has"
    event_comments ||--o{ event_replies : "replied_by"

    jobs ||--o{ favorite_jobs : "saved_in"
    jobs ||--o{ job_interests : "tracks"
    forum_topics ||--o{ forum_posts : "contains"
    forum_topics ||--o{ forum_topic_tags : "tagged"
    forum_tags ||--o{ forum_topic_tags : "labels"
    forum_topics ||--o{ forum_poll_options : "polls"
    forum_poll_options ||--o{ forum_poll_votes : "votes"

    users ||--o{ messages : "sends_receives"
    users ||--o{ feedback : "submits"
    users ||--o{ user_notifications : "notified"
    users ||--o| notification_preferences : "configures"
    users ||--o{ push_tokens : "registers"
    user_notifications ||--o{ notification_deliveries : "dispatches"
```

### Main Database-Dependent Operations in Code
| Operation | Table(s) / RPC | CRUD Type | File Path & Function |
|---|---|---|---|
| **Load Active Events** | `events` | `SELECT` | `lib/features/events/data/event_service.dart` → `EventService.getActiveEvents()` / `_fetchActiveFromSupabase()` |
| **Create / Update Event** | `events`, `audit_logs` | `INSERT` / `UPDATE` (`upsert`) | `lib/features/events/data/event_service.dart` → `EventService.addEvent()` |
| **Load Announcements** | `announcements` | `SELECT` | `lib/features/announcements/data/announcement_service.dart` → `AnnouncementService.getAllAnnouncements()` |
| **Create Announcement** | `announcements`, `audit_logs` | `INSERT` (`upsert`) | `lib/features/announcements/data/announcement_service.dart` → `AnnouncementService.createAnnouncement()` |
| **Load Active Jobs** | `jobs` | `SELECT` | `lib/features/jobs/data/job_service.dart` → `JobService.getActiveJobs()` |
| **Lookup / Manage Roster** | `alumni_members` | `SELECT` / `INSERT` / `UPDATE` / `DELETE` | `lib/features/admin/roster/data/alumni_member_service.dart` → `AlumniMemberService.findByStudentIdAndCourse()` |
| **Login & Role Routing** | `auth.users`, `users` | `SELECT` + Auth | `lib/features/auth/data/auth_service.dart` → `AuthService.getLoginRouting()` |
| **Submit / Save CHED GTS** | `survey_responses`, `survey_assignments`, `survey_response_events` | `INSERT` / `UPDATE` | `lib/features/surveys/data/survey_service.dart` |
| **Verify Digital Alumni Card** | `alumni_card_tokens`, `alumni_members` | `RPC` (`verify_alumni_card`) | `lib/features/alumni/card/data/alumni_card_token_service.dart` |

#### Recommended Two Simplest, Safest Live-Demo Operations (Read-Only)
1. **View Upcoming / Active Alumni Events (`SELECT` on `public.events`):**
   - **UI Trigger:** Sign in as an Alumni (or Admin) at `https://ustp-aess.web.app` → click the **Events** tab in the bottom navigation bar / left `NavigationRail` (`EventsScreen`).
   - **Code Path:** Calls `EventService.getActiveEvents()` (`lib/features/events/data/event_service.dart:49-58`), which queries `GET /rest/v1/events?select=...&status=eq.Active`.
   - **Why Safe:** Pure read-only `SELECT` (open Browser DevTools → Network tab to show live `200 OK` JSON response from `lhukeauszbnsyybazauy.supabase.co`).
2. **Load Published Announcements (`SELECT` on `public.announcements`):**
   - **UI Trigger:** On the Alumni **Home** tab (`HomeScreen`) or Admin **Announcements** sidebar tab (`AdminAnnouncementsScreen`).
   - **Code Path:** Calls `AnnouncementService.getAllAnnouncements()` (`lib/features/announcements/data/announcement_service.dart:27-34`), querying `GET /rest/v1/announcements?select=id,title,body,status,published_at,created_at,data&order=created_at.desc&limit=300`.
   - **Why Safe:** Pure read-only `SELECT` with zero mutations to live data.

### Database Communication & Authentication Flow
- **Communication Channels:**
  1. **PostgREST (`supabase.from(...)`)** for standard CRUD with RLS.
  2. **PostgreSQL RPC (`supabase.rpc(...)`)** for atomic/privileged logic (e.g., `validate_alumni_eligibility`, `link_alumni_registration`, `verify_alumni_card`, `is_admin_user`, `increment_event_views`).
  3. **Realtime (`supabase.channel(...)`)** over WebSockets for live updates on 11 tables (e.g., `messages`, `user_notifications`, `events`, `forum_posts`).
  4. **Edge Functions (`supabase.functions.invoke(...)`)** for Gmail SMTP, Semaphore SMS, Gemini AI, and contact OTPs.
- **Authentication Flow (`lib/features/auth/data/auth_service.dart`, `supabase/config.toml:155-263`):**
  - **Registration:** Public user submits Full Name + Student ID + Course → `validate_alumni_eligibility` RPC checks `alumni_members` without enumerating roster rows → `supabase.auth.signUp()` sends a 6-digit email OTP (`confirmation.html` using `{{ .Token }}`, expiry `3600s`) → user enters OTP (`verifyOTP`) → `link_alumni_registration` RPC links `auth.uid()` to `alumni_members` → onboarding (`AlumniOnboardingScreen`).
  - **Login & Session Handling:** Email/password sign-in via GoTrue → JWT issued (`jwt_expiry = 3600s` / 1 hour) with `enable_refresh_token_rotation = true` and `refresh_token_reuse_interval = 10s`. `AuthGate` listens to `onAuthStateChange` and clears image/card caches on `signedOut`. Deactivated alumni are synced to `auth.users` ban via `alumni_members_sync_auth_ban` trigger and blocked by `active_caller_only` RLS `[CODE: docs/database/triggers.md:21, docs/database/rls-policies.md:12]`.

---

## 5. Security & Access Control Assessment

### Roles & Privileges
- **Database-Level Enforcement (Primary Boundary):** Roles (`'admin'` vs `'user'`) live in `public.users.role` and are checked server-side by `SECURITY DEFINER` helper `public.is_admin()` and `public.caller_is_active()`. Column-guard triggers (`users_guard_protected_columns`, `alumni_members_guard_owner_update`, `survey_responses_guard_owner_update`) prevent alumni from escalating their own `role` or modifying locked roster fields `[CODE: docs/database/triggers.md:19,159,208; docs/database/rls-policies.md:365-367]`.
- **App-Level Routing (UX Only):** `AuthGate` routes `'admin'` to `AdminDashboardWeb` and `'user'` to `MainNavigation` `[CODE: lib/features/auth/presentation/auth_gate.dart:19-23]`.

### Row Level Security (RLS) Audit
- **Coverage:** **55 of 55 `public` tables (100%)** and `storage.objects` have `ENABLE ROW LEVEL SECURITY` set (`forced = false`, which is standard because `service_role` / `postgres` intentionally bypass RLS for server-side jobs) `[CODE: docs/database/tables-and-columns.md:7-48]` `[CMD]`.
- **Policy Summary:**
  - **Admin-only tables:** `dss_*` (8 tables), `report_definitions`, `survey_roster_snapshots`, `notification_deliveries`, `forum_moderation_events`, `audit_logs` (select), `audit_logs_archive` (select) require `is_admin()`.
  - **Owner-scoped tables:** `users`, `alumni_members`, `survey_assignments`, `survey_responses`, `survey_response_events`, `user_notifications`, `notification_preferences`, `push_tokens`, `favorite_jobs`, `job_interests`, `forum_bookmarks`, `tracer_draft_reminders`, `feedback`, `messages` restrict access to `auth.uid()` (plus admin where required).
  - **Signed-in read / Admin write tables:** `events`, `announcements`, `jobs`, `surveys`, `survey_questions`, `survey_templates`, `survey_template_questions`, `forum_tags`, `gts_question_catalog` allow `SELECT` via `is_signed_in()` and writes only via `is_admin()`.
  - **Service-role / RPC-only tables (no permissive client policies):** `tracer_help_usage`, `ai_usage`, `contact_verifications`, `alumni_card_tokens` — direct client table reads/writes are denied; access occurs only via Edge Functions or `SECURITY DEFINER` RPCs.
- **Flagged RLS / Grant Observations:**
  1. **`public.programs` has `USING (true)` for `anon, authenticated` (`programs_select_all`):** Intentional and low-risk (public degree list needed on the registration form) `[CODE: docs/database/rls-policies.md:254]`.
  2. **6 newer tables lack the restrictive `active_caller_only` policy:** `audit_logs_archive`, `forum_poll_options`, `forum_poll_votes`, `job_viewers`, `forum_topic_viewers`, and `event_viewers` were created in Nov–Dec 2026 migrations without `CREATE POLICY active_caller_only AS RESTRICTIVE` `[CMD]`. A deactivated user with an unexpired JWT (up to 1 hour) could still query/interact with those tables until token expiry.
  3. **Broad default `anon` SQL table grants:** `docs/database/rls-policies.md:387-464` shows `anon` holds `DELETE, INSERT, UPDATE, TRUNCATE` privileges on most tables. While RLS currently blocks `anon` rows, revoking unneeded `anon` write/truncate grants provides defense-in-depth.
  4. **Permissive legacy `storage.rules` in repo root:** `storage.rules:7` contains `allow read, write: if request.auth != null;` for Firebase Storage `[CODE: storage.rules:1-10]`. Although Supabase Storage is used instead, this file should be locked down or removed if Firebase Storage is unused.

### Secret & Key Handling Audit (Masked Only)
- **Git History Check:** `git log --all --oneline -- .env supabase/.env supabase/.env.local .env.local` returned **0 commits** `[CMD]`. Real `.env` files are properly gitignored in `.gitignore:53-60` and `supabase/.gitignore:4-6`.
- **Service-Role Key Check:** Not found in any Flutter source file or tracked git file. `SupabaseConfig.validate()` actively aborts startup if a `service_role` or `sb_secret_` key is ever supplied to Flutter `[CODE: lib/core/config/supabase_config.dart:61-63]`.

| Variable Name | File Path & Line | Masked Value | Storage / Exposure Status |
|---|---|---|---|
| `SUPABASE_ANON_KEY` | `lib/core/config/supabase_defaults.dart:12`, `supabase/.env.example:7` | `eyJh****` | Committed to git & bundled in client (public anon JWT by design; RLS-enforced) |
| `FIREBASE_API_KEY` | `firebase_defines.json:2`, `lib/core/config/push_config.dart:21` | `AIza****` | Committed to git & bundled in client (public Firebase client identifier for FCM) |
| `WEB_PUSH_VAPID_PUBLIC_KEY` | `lib/core/config/push_config.dart:16` | `BEDS****` | Committed to git & bundled in client (public VAPID key; private key is server-side) |
| `SUPABASE_SERVICE_ROLE_KEY` | `supabase/.env` (local only) | *(gitignored, not read)* | Local dev/admin script only; **gitignored**, NOT in client or git history |
| `GMAIL_USER`, `GMAIL_APP_PASSWORD`, `SEMAPHORE_API_KEY`, `GEMINI_API_KEY`, `PUSH_DISPATCH_SECRET`, `VAPID_PRIVATE_KEY`, `FCM_SERVICE_ACCOUNT`, `CONTACT_OTP_SECRET` | Supabase Edge Function Secrets & Vault (`docs/database/secrets-runbook.md:9-41`) | `[NOT FOUND]` (server-side only) | Properly kept server-side in Supabase Secrets / Vault |
| Hardcoded dev admin password | `scripts/restore_admin/ensure_supabase_admin.js:26,39` & `README.md:36` | `1231****` | **Committed to git** (local restore script; dangerous if run against production) |

### Transport, CORS, Auth Policy, Rate Limiting & File Uploads
- **HTTPS Enforcement:** Enforced automatically by Firebase Hosting (`ustp-aess.web.app`) and Supabase Cloud (`*.supabase.co`). Local `supabase/config.toml:84` has `db.ssl_enforcement` commented out (local dev only; verify hosted DB SSL enforcement in Dashboard) `[CODE: supabase/config.toml:84-85]`.
- **CORS Settings:** All 8 HTTP-invoked Edge Functions with CORS headers return `"Access-Control-Allow-Origin": "*"` `[CMD]`.
- **Auth Redirect URLs:** Local `supabase/config.toml:159-163` lists `127.0.0.1:3000`; hosted production Site URL and Redirect URLs are Dashboard-only `[NOT FOUND: Supabase Dashboard > Authentication > URL Configuration]`.
- **Password & OTP Policy:** Minimum 8 characters with letters + digits (`minimum_password_length = 8`, `password_requirements = "letters_digits"`), email confirmation enabled, 6-digit OTP expiring in `3600s` `[CODE: supabase/config.toml:182-185,226,233-235]`.
- **Rate Limiting:** GoTrue limits configured (`email_sent = 2/hr` local, `sign_in_sign_ups = 30/5m`, `token_verifications = 30/5m` per IP) `[CODE: supabase/config.toml:197-211]`; AI usage capped in DB (`ai_usage`: 30/day alumni, 200/day admin; `tracer_help_usage` daily cap) `[CODE: docs/database/secrets-runbook.md:49]`.
- **Input Validation & Storage Upload Restrictions:** PostgreSQL `CHECK` constraints enforce status enums, year regex `^(19|20)[0-9]{2}$`, and minimum feedback length (`length(message) >= 10`). Both Supabase Storage buckets strictly enforce **2 MB max** (`2097152` bytes) and **`image/jpeg` only**, with owner/participant folder RLS policies `[CODE: docs/database/other-objects.md:19-20, docs/database/rls-policies.md:373-381]`.
- **Dependency Hygiene:** `pubspec.lock` pins modern 2026 package versions (`supabase_flutter 2.16.0`, `firebase_core 4.15.0`); `scripts/restore_admin/package.json` uses `@supabase/supabase-js ^2.49.0`. Live vulnerability scans (`flutter pub outdated`, `npm audit`) could not reach the internet from the offline audit sandbox `[NOT FOUND: run locally and attach output]`.
- **Firewall / Network Restrictions:** `supabase/config.toml:73-81` has `db.network_restrictions.enabled = false` (`0.0.0.0/0`, `::/0`). Hosted IP restrictions / WAF rules are `[NOT FOUND: verify in Supabase Dashboard > Settings > Network Restrictions]`.

### Security Measures Already Implemented (5 Confirmed)
1. **100% RLS Coverage + Restrictive Deactivation Guard:** Every `public` table enforces RLS, and 49 tables enforce `active_caller_only` so deactivated alumni are immediately cut off `[CODE: docs/database/rls-policies.md]`.
2. **Client-Side Service-Role Guard & Server-Side Secret Isolation:** `SupabaseConfig.validate()` blocks startup if a `service_role` key is ever passed to Flutter, and all third-party keys (Gemini, Gmail, Semaphore, FCM, VAPID private) live exclusively in Supabase Secrets/Vault `[CODE: lib/core/config/supabase_config.dart:61-63, docs/database/secrets-runbook.md]`.
3. **Strict Storage Upload & Path Isolation:** Both buckets cap uploads at 2 MB `image/jpeg` only, and `message-attachments` is a private bucket restricting reads to conversation participants `[CODE: docs/database/other-objects.md:19-20, docs/database/rls-policies.md:375-381]`.
4. **Hardened `SECURITY DEFINER` RPCs & Column-Guard Triggers:** All `definer` functions pin `SET search_path = public` (preventing search-path hijacking), and `BEFORE UPDATE` triggers prevent users from altering their own `role` or locked roster fields `[CODE: docs/database/functions.md:9-119, docs/database/triggers.md:19,208]`.
5. **Release-Build Environment Guard & Roster Non-Enumeration:** `main.dart:22-27` rejects release builds with `AESS_ENV` set, and `validate_alumni_eligibility` prevents unauthenticated roster scraping `[CODE: lib/main.dart:22-27, supabase/migrations/20261007010000_eligibility_no_enumeration.sql]`.

### Prioritized Recommended Improvements
| Priority | Finding | Concrete, Low-Risk Fix |
|---|---|---|
| **High** | Hardcoded weak admin password (`123123`) in `scripts/restore_admin/ensure_supabase_admin.js:26,39` (also resets existing admin password on run). | Read `ADMIN_EMAIL` and `ADMIN_PASSWORD` from environment variables (fail if unset), enforce ≥12-character strong password, and never overwrite an existing production admin password without an explicit `--reset` flag. |
| **High** | 6 newer tables (`audit_logs_archive`, `forum_poll_options`, `forum_poll_votes`, `job_viewers`, `forum_topic_viewers`, `event_viewers`) lack the restrictive `active_caller_only` RLS policy. | Add a single SQL migration applying `CREATE POLICY active_caller_only ON public.<table> AS RESTRICTIVE FOR ALL TO authenticated USING ((SELECT public.caller_is_active())) WITH CHECK ((SELECT public.caller_is_active()));` to all 6 tables. |
| **Medium** | Wildcard CORS (`Access-Control-Allow-Origin: *`) on all Edge Functions (`supabase/functions/*/index.ts`). | Read an `ALLOWED_ORIGIN` env var (default `https://ustp-aess.web.app`) and echo only allowlisted origins (`https://ustp-aess.web.app`, `https://ustp-aess.firebaseapp.com`, and `http://localhost:*` in dev). |
| **Medium** | Permissive legacy `storage.rules` (`allow read, write: if request.auth != null;`) and default `anon` SQL `INSERT/UPDATE/DELETE/TRUNCATE` grants on `public` tables. | Replace `storage.rules` with `allow read, write: if false;` (since Supabase Storage is used), and add a migration revoking unneeded `INSERT, UPDATE, DELETE, TRUNCATE` grants from `anon` on `public` tables. |
| **Medium** | Android release signing falls back to debug keystore if `android/key.properties` is absent (`android/app/build.gradle.kts:55-59`), and `applicationId` is still `com.example.alumni_system`. | Generate a dedicated release keystore (kept outside git) and plan a reverse-domain `applicationId` (e.g., `edu.ustp.aess`) before any Google Play submission. |

---

## 6. Monitoring & Troubleshooting

### Existing Logging, Auditing & Monitoring Inventory
- **Application Audit Trail (Implemented):** `AuditService` (`lib/core/services/audit_service.dart`) writes append-only records to `public.audit_logs` with server-stamped actor metadata and nightly tiered retention (`aess-audit-retention` → `audit_logs_archive`: logins 90d, activity 1y hot / 3y archive, security 3y hot / 5y archive) `[CODE: lib/core/services/audit_service.dart:13-16, supabase/migrations/20261104020000_audit_tiered_retention.sql]`.
- **Notification Delivery Log (Implemented):** `public.notification_deliveries` records `status`, `attempts`, `sent_at`, and `last_error` for push, email, and SMS dispatches `[CODE: docs/database/tables-and-columns.md:437-454]`.
- **Client Console Logging Only:** `35` `debugPrint` calls and `9` `print(` calls in `lib/`; web debug error guard in `lib/main.dart:48-65` `[CMD]`, `[CODE: lib/main.dart:48-65]`.
- **External Crash / Uptime Monitoring:** **`[NOT FOUND]`** — No Sentry, Firebase Crashlytics, Firebase Analytics, Datadog, or external uptime monitor (e.g., UptimeRobot) is integrated in `pubspec.yaml` or code `[CODE: pubspec.yaml:30-67]`.

### Where to View Resource Usage & Logs (Take Screenshots Here)
1. **Supabase Dashboard → Reports** (Database, API, Auth, Storage, Realtime): CPU/RAM, disk usage, active DB connections, API request volume, and HTTP 4xx/5xx error rates.
2. **Supabase Dashboard → Logs** (Postgres, PostgREST, Auth, Storage, Edge Functions): Live request traces, SQL errors, and Deno `console.error` output.
3. **Supabase Dashboard → Database → Cron Jobs** (or SQL `SELECT * FROM cron.job_run_details ORDER BY start_time DESC LIMIT 20;`): Execution history and failures for the 12 `pg_cron` jobs.
4. **Firebase Console → Hosting (`ustp-aess`) → Usage**: Monthly bandwidth transfer (against 10 GB free-tier allowance) and deployment release history.
5. **AESS Admin Portal → Activity Logs (`AdminActivityLogsScreen`)**: In-app audit trail of admin and alumni actions.

### Realistic Server-Related Problems & Maintenance Concerns for AESS
1. **Supabase Free-Tier Project Pausing (7-day inactivity):** If hosted on Supabase Free Tier, 7 days with no DB/API traffic pauses the PostgreSQL instance, causing total login/data outage until manually resumed. *(Mitigated somewhat by `pg_cron`, unless free-tier pauses idle projects externally — verify tier in Billing.)*
2. **Scheduled Push/Email/SMS Dispatch Failure (`PUSH_DISPATCH_SECRET` / Vault Drift or Gmail App Password Revocation):** `pg_cron` dispatches `send-push`, `send-scheduled-emails`, `send-scheduled-sms`, and `send-queued-notification-emails` using Vault `push_dispatch_secret` + `push_dispatch_url` `[CODE: docs/database/secrets-runbook.md:20,27-35]`. If secrets drift or Google revokes `GMAIL_APP_PASSWORD` / hits Gmail's ~500/day sending limit, rows pile up in `notification_deliveries` with `status = 'failed'` or `'queued'`.
3. **Large Batch CHED GTS PDF/ZIP Export Memory Pressure & Supabase `max_rows = 1000`:** Client-side PDF/ZIP generation (`syncfusion_flutter_pdf` + `archive`) runs in browser RAM and can crash mobile/low-RAM browser tabs on large cohorts; additionally, PostgREST `max_rows = 1000` (`supabase/config.toml:18`) truncates unpaginated queries if a table exceeds 1,000 rows.
4. **Firebase Hosting Bandwidth Exhaustion / Stale Service Worker Cache:** Serving large assets or an accidental APK on Firebase Hosting can exhaust the ~10 GB/month free quota `[CODE: docs/deployment/sharing-the-app.md:20]`, and forgetting `--no-tree-shake-icons` causes blank Material Icons `[CODE: deploy.sh:12-31]`.
5. **Supabase Auth Confirmation / OTP Misconfiguration:** If hosted `mailer_autoconfirm` or `password_requirements` drift from `supabase/config.toml`, alumni registration fails with *"We couldn't send a verification code"* or generic password errors `[CODE: docs/database/secrets-runbook.md:65-72]`.

### Troubleshooting Procedures (Top 2 Incidents — Read-Only Checks First)

#### Incident 1: Alumni Cannot Log In or Pages Show Network / 503 Errors (Suspected Supabase Pause or Auth/DB Outage)
- **Symptom:** Opening `https://ustp-aess.web.app` loads the login screen, but signing in hangs or fails with a network/timeout/5xx error; `AuthGate` shows a failure message after 20 seconds (`_resolveTimeout`).
- **How to Check (Read-Only):**
  1. Check GoTrue health: `curl.exe -i https://lhukeauszbnsyybazauy.supabase.co/auth/v1/health`
  2. Open **Supabase Dashboard → Project Home** and verify project status (`Active` vs `Paused`) and **Reports → Database** (CPU/Connections).
  3. Open **Supabase Dashboard → Logs → Auth** and **Postgres** for `5xx`, `too many connections`, or `timeout` entries.
- **Likely Cause:** Free-tier project auto-paused due to inactivity, connection pool saturation, or expired/mismatched `SUPABASE_URL` / `SUPABASE_ANON_KEY`.
- **Fix:** If paused, click **Restore project** in Supabase Dashboard (or upgrade to Pro to eliminate auto-pausing). If connections are saturated, inspect long-running queries in `pg_stat_activity` and ensure pooler mode is `transaction`.
- **How to Verify:** Re-run `curl.exe -s https://lhukeauszbnsyybazauy.supabase.co/auth/v1/health` (expect `200 OK` JSON), then sign in at `https://ustp-aess.web.app` and load the Events tab.

#### Incident 2: Scheduled Survey Emails / Push Notifications Are Not Delivered
- **Symptom:** Admin publishes a survey or announcement, in-app notifications appear, but alumni do not receive emails or push alerts.
- **How to Check (Read-Only):**
  1. In **Supabase Dashboard → SQL Editor**, run read-only checks:
     ```sql
     SELECT channel, status, count(*), max(last_error) AS sample_error
     FROM public.notification_deliveries
     WHERE created_at > now() - interval '24 hours'
     GROUP BY channel, status;
     ```
     ```sql
     SELECT jobname, status, return_message, start_time
     FROM cron.job_run_details
     ORDER BY start_time DESC LIMIT 15;
     ```
  2. In **Supabase Dashboard → Edge Functions → `send-email` / `send-push` / `send-scheduled-emails` → Logs**, check for `401 Unauthorized` (dispatch secret mismatch), `535` (Gmail auth error), or `429` (rate limit).
- **Likely Cause:** Mismatch between Vault `push_dispatch_secret` and Edge Function secret `PUSH_DISPATCH_SECRET`, expired `GMAIL_APP_PASSWORD`, Gmail daily send cap reached, or `FCM_SERVICE_ACCOUNT` JSON missing/invalid.
- **Fix:** Re-sync `PUSH_DISPATCH_SECRET` via `supabase secrets set` and `vault.update_secret()` (see `docs/database/secrets-runbook.md:76-80`), or rotate `GMAIL_APP_PASSWORD` in Google Account → App Passwords and update the Edge Function secret.
- **How to Verify:** Re-run the `notification_deliveries` query above after the next 1-minute (`aess-push-dispatch`) or hourly (`aess-email-scheduled`) cron tick and confirm new rows transition from `queued` to `sent` with `last_error IS NULL`.

---

## 7. Backup, Restoration & Maintenance Plan

### Asset Backup Inventory
| Asset | Location | Backup Priority | Notes |
|---|---|---|---|
| **PostgreSQL Database (Schema + Data + `auth.users`)** | Supabase (`lhukeauszbnsyybazauy`) | **Critical** | Includes all 55 `public` tables, `auth.users`/`auth.identities`, `cron.job`, and RLS policies |
| **Storage Buckets (`images`, `message-attachments`)** | Supabase Storage | **High** | Avatars, event/job covers, and private chat images |
| **Source Code & 134 SQL Migrations** | Git (`Ralph722/AESS_Capstone_Project`) | **Critical** | Includes Flutter app, 9 Edge Functions, `firebase.json`, `deploy.sh`/`bat`, `supabase/templates/*.html`, and CHED GTS PDF templates (`assets/ched_gts/`) |
| **Secrets & Dashboard Configs** | Supabase Edge Secrets, Vault, Auth SMTP/URLs, local `supabase/.env` | **Critical** | Documented by name in `docs/database/secrets-runbook.md`; actual values must be stored in an encrypted password manager (never in git) |
| **Android Release Keystore & APKs** | Local machine / GitHub Releases | **High** | Required to sign future APK updates with the same certificate |

### Existing Backup Mechanisms Found
- **Git Version Control:** Full source, migrations, Edge Functions, email templates, and PDF assets backed up to GitHub (`origin: https://github.com/Ralph722/AESS_Capstone_Project.git`) `[CMD]`.
- **Manual JSON Backup & Drill Documentation:** `docs/database/README.md:37-47` documents a prior Phase 8 restore drill (2026-10-06) using per-table JSON backups `[CODE: docs/database/README.md:37-47]`.
- **Supabase Automated Backups / PITR:** **`[NOT FOUND]`** — Depends on the Supabase billing tier (Free tier = **no** automated downloadable backups; Pro tier = daily backups + optional PITR). Verify in **Supabase Dashboard → Database → Backups**.

### Safe Local Backup Procedure (Copy-Paste Commands — Replace Placeholders)
*(Read-only against production; stores backups locally outside the git repo, e.g., `C:\aess_backups\`.)*

```powershell
# 1. Create timestamped backup folder outside the repository
$stamp = Get-Date -Format "yyyyMMdd_HHmm"
$dir = "C:\aess_backups\aess_$stamp"
New-Item -ItemType Directory -Force -Path $dir | Out-Null

# 2. Logical PostgreSQL schema + data dump (read-only) via Supabase CLI or pg_dump
# Option A: Supabase CLI (uses linked project, prompts for DB password)
supabase db dump --linked -f "$dir\schema.sql"
supabase db dump --linked --data-only -f "$dir\data.sql"

# Option B: Direct pg_dump (replace <DB_PASSWORD> and <HOST> from Dashboard > Connect)
$env:PGPASSWORD = "<DB_PASSWORD>"
pg_dump -h aws-1-ap-northeast-2.pooler.supabase.com -p 5432 -U postgres.lhukeauszbnsyybazauy -d postgres -Fc -f "$dir\aess_full.dump"
Remove-Item Env:PGPASSWORD

# 3. Git bundle snapshot of repository + all branches/tags
git bundle create "$dir\aess_repo.bundle" --all

# 4. Storage buckets export (use Supabase Dashboard > Storage or read-only S3/CLI sync to $dir\storage\)
```

### Safe Non-Production Restoration Demo (NEVER Target Live Production)
Use a **local Supabase stack via Docker** (or a local scratch PostgreSQL 17 instance) to safely verify your backup:

```powershell
# 1. Start an isolated local Supabase stack (PostgreSQL 17 on localhost:54322)
supabase start

# 2. Verify you are pointing ONLY at local port 54322 (NOT *.supabase.co)
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -c "SELECT current_database(), inet_server_addr(), version();"

# 3. Apply all 134 migrations to local Postgres (or restore your local dump)
supabase db reset
# Or test restoring a pg_dump into a scratch database:
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -c "CREATE DATABASE aess_restore_test;"
pg_restore -h 127.0.0.1 -p 54322 -U postgres -d aess_restore_test --no-owner "$dir\aess_full.dump"

# 4. Verify row counts & schema integrity (read-only)
psql "postgresql://postgres:postgres@127.0.0.1:54322/aess_restore_test" -c "SELECT count(*) AS tables FROM information_schema.tables WHERE table_schema='public';"
psql "postgresql://postgres:postgres@127.0.0.1:54322/aess_restore_test" -c "SELECT count(*) AS alumni_count FROM public.alumni_members;"

# 5. Clean up scratch database & stop local stack when done
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -c "DROP DATABASE aess_restore_test;"
supabase stop
```

### Preventive Maintenance Plan
| Task | Frequency | Responsible Role | Tool / Method |
|---|---|---|---|
| **Check site uptime & Auth health** | Daily | System Admin / DevOps Student | `curl -I https://ustp-aess.web.app`, `/auth/v1/health`, or UptimeRobot monitor |
| **Review `notification_deliveries` & `cron.job_run_details` for failures** | Weekly | System Admin | Supabase Dashboard → SQL Editor / Edge Function Logs |
| **Review `audit_logs` & failed login spikes** | Weekly | System Admin / Alumni Office | AESS Admin Portal → Activity Logs + Supabase Auth Logs |
| **Take off-site DB dump & verify backup file size** | Weekly (or before every release) | System Admin / DevOps | `supabase db dump` / `pg_dump` stored in encrypted off-site drive |
| **Check Firebase Hosting transfer & Supabase DB/Storage quotas** | Monthly | System Admin | Firebase Console → Usage; Supabase Dashboard → Reports & Billing |
| **Run dependency & security updates (`flutter pub outdated`, `npm audit`)** | Monthly | Developer / Maintainer | Local CLI + `flutter test` + `supabase/regression/run_all.ps1` |
| **User access & admin role review (deactivate departed staff, audit `users.role='admin'`)** | Per Semester | Alumni Office Head + Admin | SQL query on `public.users WHERE role = 'admin'` |
| **Rotate sensitive secrets (`PUSH_DISPATCH_SECRET`, `GMAIL_APP_PASSWORD`, `GEMINI_API_KEY`)** | Per Semester (or on staff turnover) | System Admin | `supabase secrets set` + `vault.update_secret()` (`secrets-runbook.md`) |
| **Full non-production backup restoration drill** | Per Semester | System Admin / DevOps | Local Docker `supabase start` + `pg_restore` into scratch DB |

---

## 8. Evidence Checklist (Screenshots & Test Results to Capture Yourself)

> **Privacy & Security Reminder:** Before submitting or presenting your screenshots, **blur or redact** any real passwords, API keys, JWTs, service-role keys, SMTP credentials, personal email addresses, student IDs, and phone numbers.

| Task | Evidence Item | Exact Location / Command | What It Must Show |
|---|---|---|---|
| **Task 1** | Firebase Hosting Overview | Firebase Console → Project `aess-alumni` → Hosting → Site `ustp-aess` | Live domain `ustp-aess.web.app`, latest release timestamp, Spark/Blaze plan |
| **Task 1** | Supabase Project & Region | Supabase Dashboard → Project `lhukeauszbnsyybazauy` → Settings → General & Infrastructure | Project ref, AWS `ap-northeast-2` region, PostgreSQL 17, Free/Pro tier |
| **Task 1** | Local SDK Versions | Terminal: `flutter --version` and `dart --version` | Installed Flutter & Dart SDK versions |
| **Task 2** | HTTP Headers & TLS Cert | Terminal: `curl.exe -I https://ustp-aess.web.app` and `openssl s_client ...` | `HTTP/2 200`, `cache-control: no-cache`, valid TLS cert dates/issuer |
| **Task 2** | DNS & App Links | Terminal: `nslookup ustp-aess.web.app` and `curl.exe -I https://ustp-aess.web.app/.well-known/assetlinks.json` | Valid DNS A records and `200 OK` JSON response |
| **Task 2** | Live Web App Loaded | Browser: `https://ustp-aess.web.app` (with DevTools Network tab open) | HTTPS padlock, AESS login/home UI, `200` status on `index.html` |
| **Task 3** | Database Tables & RLS | Supabase Dashboard → Database → Tables (or Table Editor) | `public` tables list showing RLS badge enabled |
| **Task 3** | Live Demo 1 (Events) | AESS App → **Events** tab + Browser DevTools Network tab | `GET .../rest/v1/events` returning `200 OK` and rendered event cards |
| **Task 3** | Live Demo 2 (Announcements) | AESS App → **Home** / **Announcements** + DevTools Network tab | `GET .../rest/v1/announcements` returning `200 OK` and rendered items |
| **Task 4** | RLS Policies & Auth Settings | Supabase Dashboard → Authentication → Policies & Providers → Email | `active_caller_only` policy, min password length 8, Confirm Email ON |
| **Task 4** | Edge Function Secrets (Names Only) | Supabase Dashboard → Edge Functions → Secrets | List of configured secret **names** (values are masked by Supabase) |
| **Task 4** | Dependency Audit | Terminal: `flutter pub outdated` and `cd scripts/restore_admin; npm audit` | Outdated/vulnerable package status |
| **Task 5** | Resource Usage & Logs | Supabase Dashboard → Reports (Database/API) & Logs (Postgres/Edge Functions) | Healthy CPU/disk/connections and recent `200` log entries |
| **Task 5** | Cron & Audit Trail | AESS Admin → **Activity Logs** + Supabase SQL `cron.job_run_details` | Recent audit rows and successful `pg_cron` executions |
| **Task 6** | Backup File & Restore Test | Terminal: local `supabase db dump` file size (`dir C:\aess_backups\...`) + local Docker `psql` row count check | Non-empty `.sql`/`.dump` file and successful restore into local scratch DB |

---

## 9. Unknowns I Must Verify Manually (`[NOT FOUND]` Register)

| # | Unknown Item | Why Not in Repo | Exact Place to Verify Manually |
|---|---|---|---|
| 1 | **Supabase Billing Tier (Free vs Pro)** & compute/disk limits | Billing/plan metadata is not stored in git | Supabase Dashboard → Organization / Project Settings → **Billing** |
| 2 | **Supabase Automated Backups / PITR status** | Depends on live billing plan | Supabase Dashboard → Database → **Backups** |
| 3 | **Firebase Hosting Plan (Spark vs Blaze)** & monthly bandwidth used | Managed in Google Cloud / Firebase Console | Firebase Console → `aess-alumni` → **Usage and billing** & **Hosting → Usage** |
| 4 | **Hosted Supabase Auth Settings** (`Site URL`, `Redirect URLs`, `SMTP`, `Email OTP Length`, `Confirm email`, `Leaked password protection`) | `supabase/config.toml` only governs local CLI; hosted settings are Dashboard-only | Supabase Dashboard → Authentication → **URL Configuration**, **Providers → Email**, **SMTP Settings**, **Rate Limits** |
| 5 | **Live Edge Function Secrets & `SMS_MODE` value** | Secrets are never committed to git | Supabase Dashboard → Edge Functions → **Secrets** (verify `SMS_MODE` is `live`/`semaphore`, never `mock`) |
| 6 | **Hosted Database Network Restrictions & SSL Enforcement** | `supabase/config.toml` reflects local defaults only | Supabase Dashboard → Settings → **Database** (SSL Enforcement) & **Network Restrictions** |
| 7 | **Semaphore SMS Credit Balance & Sender Name Approval** | External provider account | Semaphore Dashboard (https://semaphore.co) |
| 8 | **Google Gemini API Tier / Quota** | External Google AI Studio account | Google AI Studio → **API Keys / Usage & Billing** |
| 9 | **Live Outdated/Vulnerable Package Counts** | Audit sandbox has no internet access | Run `flutter pub outdated` and `npm audit` (inside `scripts/restore_admin`) on your machine |
| 10 | **GitHub Releases APK Status** | Remote GitHub metadata not stored in git objects | `https://github.com/Ralph722/AESS_Capstone_Project/releases` |

---

## 10. Likely Oral-Defense Questions & Model Answers

1. **Q: Why does your project use both Firebase and Supabase?**  
   **A:** Each platform serves a distinct role: **Firebase** is used strictly for **Firebase Hosting** (serving the Flutter web SPA/PWA via global CDN at `ustp-aess.web.app`) and **FCM** (Android push notifications). **Supabase** is our entire backend — PostgreSQL 17 database, GoTrue authentication, PostgREST API, Storage, Realtime, and 9 Deno Edge Functions. Firestore is completely disabled (`MigrationConfig` defaults to `false`).

2. **Q: Where is your database hosted, what version is it, and why is there no separate Python backend server?**  
   **A:** Our database is Supabase Managed **PostgreSQL 17.6.1.141** hosted in **AWS `ap-northeast-2` (Seoul)**. There is no live Python server: the Python `reportlab` script (`tool/ched_gts_pdf/generate_v3_1_0_fillable.py`) is only a build-time tool that generates the static fillable CHED GTS PDF template bundled in `assets/ched_gts/`. At runtime, PDF/Excel exports are generated client-side in Flutter using `syncfusion_flutter_pdf`, `pdf`, and `excel`.

3. **Q: Isn't putting `SUPABASE_ANON_KEY` in Flutter client code a security vulnerability?**  
   **A:** No. The Supabase `anon` key is designed to be public — it only identifies the project and grants the unauthenticated `anon` PostgreSQL role. Real access control is enforced server-side by **Row Level Security (RLS)** on all **55 `public` tables** using the signed-in user's JWT (`auth.uid()`). The privileged `service_role` key is never in client code, and `SupabaseConfig.validate()` actively blocks the app from starting if a `service_role` key is ever passed.

4. **Q: How do you prevent a regular alumni user from escalating their role to `admin`?**  
   **A:** Three server-side layers prevent privilege escalation: (1) RLS policies on `public.users` require `role = 'user'` on self-insert/update (`users_update_self_user_role`); (2) a `BEFORE UPDATE` trigger (`users_guard_protected_columns`) blocks non-admins from changing `role` or locked fields; and (3) admin-only tables and RPCs verify `public.is_admin()`, a `SECURITY DEFINER` function with `search_path = public`.

5. **Q: Why do all 9 Edge Functions have `verify_jwt = false` in `supabase/config.toml`? Does that mean they are publicly open?**  
   **A:** No. User-invoked functions (`ai-assist`, `contact-verify`, `send-email`, `send-survey-reminder-sms`, `tracer-help`) disable gateway JWT verification so they can handle CORS preflight and custom error responses, then manually validate the caller's `Authorization` bearer token via `supabase.auth.getUser()` (and `is_admin` where needed). Cron-invoked workers (`send-push`, `send-scheduled-emails`, `send-scheduled-sms`, `send-queued-notification-emails`) have no user JWT and instead verify a shared `x-dispatch-secret` header stored in Supabase Vault.

6. **Q: Why is the Android APK hosted on GitHub Releases instead of Firebase Hosting?**  
   **A:** Firebase Hosting's free tier provides about 10 GB of monthly transfer. An Android APK is 20–40 MB, so a few hundred downloads from Firebase Hosting could exhaust the monthly quota and take the web portal down. Hosting APKs on GitHub Releases keeps versioned binaries off Firebase's bandwidth meter.

7. **Q: What happens when an administrator deactivates an alumni account?**  
   **A:** Updating `alumni_members.is_deactivated = true` fires the `alumni_members_sync_auth_ban` trigger (banning the account in `auth.users`) and causes `caller_is_active()` to return `false`, immediately blocking queries via the restrictive `active_caller_only` RLS policy. *(Audit finding: we identified 6 newer tables missing `active_caller_only` and scheduled a migration to add it.)*

8. **Q: How are automated survey reminders and push notifications executed without a dedicated cron server?**  
   **A:** PostgreSQL runs **12 scheduled jobs via `pg_cron`**. For example, `aess-push-dispatch` runs every minute and `aess-email-scheduled` runs hourly; they use `pg_net` to invoke the corresponding Supabase Edge Function with the `x-dispatch-secret` retrieved from Supabase Vault, and log every attempt in `public.notification_deliveries`.

9. **Q: What is your backup and disaster-recovery strategy, and how do you test it safely?**  
   **A:** Source code, 134 SQL migrations, Edge Functions, and email/PDF templates are versioned in GitHub. Database backups are taken read-only via `supabase db dump` / `pg_dump` (and Supabase automated backups if on Pro), while secrets are documented by name in `docs/database/secrets-runbook.md` and stored in an encrypted vault. Restoration is tested exclusively against an isolated **local Docker Supabase stack (`127.0.0.1:54322`)** or scratch database — never against live production.

10. **Q: What are the top security or operational improvements you would prioritize next?**  
    **A:** (1) Remove the hardcoded `123123` default password from `scripts/restore_admin/ensure_supabase_admin.js`; (2) add the `active_caller_only` restrictive RLS policy to the 6 newer tables; (3) restrict Edge Function CORS headers from `*` to `https://ustp-aess.web.app`; (4) add external uptime monitoring and Sentry crash reporting; and (5) automate web/DB testing and deployment via GitHub Actions CI/CD.
