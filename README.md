# Agentic Agency BFF - binary releases

Prebuilt binaries of `agency-bff`, the companion service for the Agentic Agency Chat iOS app.
It is installed on the same host as the Hermes Agent Gateway and is required for the app's
live mode.

This repository distributes **binaries only** (no source). Its audience is the AI agent that
installs or updates the BFF on the gateway host, following the setup runbook that pointed it
here. That runbook (`bff/SETUP.md` in the app repository) remains the authoritative
step-by-step guide; this README only covers getting the right binary.

## Versioning

- Version 0.34.0: app 0.6.0 can switch between assistants. Each Hermes profile with the plugin is an assistant with
  its own chats, name, picture and color. Works with Hermes plugin v0.6.0; update both. With one profile nothing
  changes. No gateway restart is needed, only a separate dashboard service restarts once. See UPDATE.md section 36.
- Version 0.33.0: the user can rename the connected devices of the secret keys, and a Mac is called "Mac" (app
  0.5.2). The plugin stays at 0.5.0. The key service is a separate copy and needs its own update with the
  administrator password. All keys and devices stay. See UPDATE.md section 35.
- Version 0.32.0: secret keys of app 0.5.0. The assistant can use an API key that it never sees. A separate key
  service with its own macOS user keeps the keys and sends the requests (macOS only). The setup is optional and
  needs the administrator password once: SETUP.md section 4c. Works with Hermes plugin v0.5.0; update both.
  See UPDATE.md section 34.
- Version 0.31.1: notifications and Live Activities show only the text that the assistant wrote,
  without Markdown marks, markers and interactive cards. Works with Hermes plugin v0.4.1; update both.
  See UPDATE.md section 33.
- Version 0.31.0: phone integrations of app 0.4.0 (Health, location, place alerts, calendar,
  reminders, contacts, alarms) and approval cards for saved website logins. Everything is off until
  the user allows it in the app. The BFF can keep copies of allowed data in its data folder. Needs
  Hermes plugin v0.4.0; update both. See UPDATE.md section 32.
- Version 0.30.4: approval cards of Hermes 1.1.1 say more in notifications and the Live Activity.
  A card for several scheduled jobs names every job. A connector card says what it does and to
  whom. Hermes plugin v0.3.1 lets several reminders for an app chat share one card. Update both.
  See UPDATE.md section 31.
- Version 0.30.3: counts failed sign-ins per device also behind a proxy on the same machine. New
  `deploy/https-proxy.sh` sets up HTTPS with Caddy for a gateway in the home network (macOS). Hermes
  plugin v0.3.0 is unchanged. See UPDATE.md section 30.
- Version 0.30.2: forwards the time limit of approvals and questions (`timeout_s`, `created_at`,
  `deadline_at`; sent by Hermes 1.0.8 and newer) and reports each answered prompt once. Hermes
  plugin v0.3.0 is unchanged. See UPDATE.md section 29.
- Version 0.30.1: fixes for the gateway Webapp. Live call control works with current Hermes
  adapters, `plugin.request` no longer waits for the BFF, and push previews omit the Hermes runtime
  footer. Hermes plugin v0.3.0 is unchanged. See UPDATE.md section 28.
- Version 0.30.0: connects to the Hermes gateway Webapp (`hermes-gateway-v1`, usually port 9120)
  instead of the API server. Needs Hermes v1.0.5 or newer and Hermes plugin v0.3.0. The app signs
  in with the Webapp username and password. See UPDATE.md section 27.
- Version 0.29.5: shows the last known Claude usage while Anthropic rate-limits its usage endpoint
  (up to 6 hours, marked stale with its fetch time) and refreshes Claude usage at most every 10
  minutes. See UPDATE.md section 25.
- Version 0.29.4: Claude usage works with Hermes 0.23, which stores borrowed Anthropic
  credentials (`env:CLAUDE_CODE_OAUTH_TOKEN`, `claude_code`) as references. The BFF honors the
  usage endpoint's `Retry-After` and refreshes Claude usage at most every 5 minutes. See
  UPDATE.md section 24.
- Version 0.29.3: no behaviour change. Runbooks pair Hermes plugin v0.2.3, which asks the agent
  to explain a step that may need approval in plain words before it runs. Reinstall the plugin per
  UPDATE.md section 23.
- Version 0.29.2: content-free, correlated delivery diagnostics. Each delivery step (receipt,
  duplicate or rejection with reason, inbox entry, event, push sent or suppressed with the limiter
  state, per-device result, media upload) is logged with its `delivery_id`, `session_id`,
  `profile`, `job_id` and request id; `job_id` is added to delivery events, inbox entries and
  pushes. Pairs with Hermes plugin v0.2.2; reinstall it per UPDATE.md section 22. See LOGGING.md
  and the DEBUGGING.md runbook.
- Version 0.29.1: no behaviour change. Runbooks pair Hermes plugin v0.2.1, which stops Hermes'
  gateway-online and restart notices from reaching the app's Assistant inbox. Reinstall the plugin
  per UPDATE.md section 21.
- Version 0.29.0: scheduled and proactive deliveries with Hermes plugin v0.2.0 on Hermes
  v0.22.5+. Adds `POST /v1/plugin/deliveries` and `POST /v1/plugin/media` behind the plugin
  secret, `kind: "delivery"` inbox entries, a `delivery.received` event, rate-limited delivery
  pushes (category `delivery`), and `features.deliveries` plus per-profile `delivery_platform` /
  `inbox_session_id` in capabilities. Reinstall the plugin per UPDATE.md section 21; no new
  secret or BFF config.
- Version 0.28.2: `GET /v1/inbox` returns `"entries": []` instead of `null` when nothing is new, which
  the app could not read. No configuration change.

- Version 0.28.1: no behaviour change. Corrected runbooks: UPDATE.md now has a required section
  for the 0.28.0 Hermes plugin channel (install and enable the `agentic_agency` plugin, wire its
  shared secret, verify every profile), SETUP.md installs the plugin as a required step, and
  links point to the public plugin repository. Hosts on 0.28.0 that skipped the plugin should
  follow UPDATE.md section 18.

- Version 0.28.0: Hermes v0.22.5 readiness and the Agentic Agency Hermes plugin channel.
  Adds `POST /v1/plugin/events` behind a separate plugin secret (`plugin.secret` in the BFF
  config; the app pairing token is rejected there and the plugin secret on app routes). The
  `agentic_agency` Hermes plugin reports served runtime and reasoning, which the BFF adds to
  relayed runs (runtime `attribution: "plugin"`, `reasoning.available` with `source: "plugin"`)
  and serves via `GET /v1/runs/{run_id}/runtime`; capabilities gain `plugin` and `run_runtime`.
  Approval and clarify pushes and Live Activities carry the prompt identity
  (`prompt_id`, `execution_generation`, `prompt_kind`); clarify questions use category
  `AGENT_QUESTION`; `queued` and `unknown` runs stay non-terminal and `unknown` sends one
  attention push. Works against Hermes v0.22.2 and v0.22.5. See [PLUGIN.md](PLUGIN.md).

- Version 0.27.2: Usage reader honors Hermes v0.22.0 `HERMES_DATA_DIR_SUFFIX` homes; an explicit `HERMES_HOME` still takes precedence.

- Version 0.27.1: Usage policy reader works without PyYAML (Hermes v0.22.0) and fails closed when the Hermes config cannot be read.

- Version 0.27.0 adds the authenticated, read-only
  `GET /v1/usage?provider=anthropic` route for sanitized Claude OAuth credential-slot/window quota.
  Reads use existing credentials without refresh or credential-pool selection, with no API-key
  or custom-route fallback. It requires the existing configured Hermes interpreter; no gateway
  update is needed. See [USAGE.md](USAGE.md).

- Version 0.26.3 makes subscription quota strictly read-only. Each poll uses the current
  Hermes-owned access token once per account, never refreshes credentials or writes auth
  state, and picks up independently rotated Hermes tokens on a later poll. Dead or rejected
  accounts remain individually unavailable; healthy available accounts still contribute to
  the iOS overview. Subscription voice retains its existing Hermes credential lifecycle.
  See [USAGE.md](USAGE.md).

- Version 0.26.2 restores private GPT-Live voice replies and readiness with Hermes
  0.21.5 using its supported account/residency identity headers. See
  [VOICE_REPLIES.md](VOICE_REPLIES.md) for compatibility and verification.

- Every commit here is one BFF release, tagged `v<version>` (e.g. `v0.8.1`).
- The head of `main` is always the latest release.
- The installed binary reports its version with `agency-bff version`; the app enforces a
  minimum version, so always install from the latest commit unless instructed otherwise.
- Apps using optional GPT-Live voice replies for typed requests require BFF `0.25.1` or newer.
- Version 0.19.0 adds an optional Codex-subscription Realtime broker. It stays disabled unless
  `realtime_subscription.hermes_python` is explicitly set in the BFF config. Voice preview also
  requires the Hermes environment's `websockets` 15.0+ package. See `SETUP.md` and `UPDATE.md`.
- Version 0.20.0 adds experimental private GPT-Live status, WebRTC SDP exchange and typed
  no-tools control classification under `/v1/live/subscription/`. It uses the same opt-in Hermes
  interpreter, fixed private model/Cove voice and fixed Codex-only classifier. OAuth stays on
  the host, and returned control candidates never execute actions in the BFF. Private
  `preview_ready=false` describes the absent host WAV route; native clients capture audio.
- Version 0.21.0 adds request-ID echo, request/device/session/run correlation in access and
  lifecycle records, richer diagnostic metadata and chunk storage, and cursor-paginated
  `/v1/logs` queries filtered by session, run, request, or device. Query pagination is reported in
  `X-Log-Has-More`, `X-Log-Next-Cursor`, and `X-Log-Skipped-Records`. Request bodies and
  authorization headers are not logged, but paths, queries, and diagnostic messages may contain
  sensitive information; treat the log tree as private. See `LOGGING.md` and `DEBUGGING.md`.
- Version 0.22.0 adds authenticated `/v1/live/subscription/voices` with Cove, Juniper, Maple,
  and Breeze. Legacy private status remains Cove-only for strict older clients, including
  TestFlight build 91; standard Realtime routes stay unchanged. Bounded new-voice provider probes
  decoded nonzero audio without microphone input; complete preview utterances, perceived voice
  identity, and German suitability remain listening checks.
- Version 0.23.0 expands the private voice catalog to Cove, Juniper, Maple, Breeze, Vale, Sol,
  Ember, Spruce, and Arbor. Each new voice passed one bounded native provider audio probe
  without microphone input. Legacy Cove-only status and standard Realtime endpoints remain
  unchanged. This evidence does not establish perceived voice identity or German quality.
- Version 0.24.0 adds bounded `/v1/voice-replies` jobs with immutable request-time voice and
  final-message bindings, ten-minute rendering leases, cancellation, and create-only AAC
  publication into the existing outbox. The iOS app renders through GPT-Live; the BFF stores
  identifiers/digests and audio, without transcripts, speech generation, or a Piper/API-key
  fallback. Unfinished rendering resumes while the app is foregrounded. See
  [VOICE_REPLIES.md](VOICE_REPLIES.md) for API, storage limits, and recovery.
- Version 0.25.0 adds optional voice reservations that remain hidden until canonical final
  assistant history selects the exact registered managed link. Required voice jobs retain their
  legacy behavior. Reservations share bounded job capacity and support explicit recovery and
  cancellation. See [VOICE_REPLIES.md](VOICE_REPLIES.md).
- Version 0.25.1 expires unclaimed optional reservations after seven days and removes
  cancelled optional metadata after seven more days, bounding recovery and idempotency windows.
  Uncancelled claimed optional jobs and all required jobs retain their existing lifecycle.
- Version 0.26.0 adds authenticated `GET /v1/usage` account-wide Codex subscription quota
  and capability `subscription_usage`, using the existing opt-in Hermes interpreter. It reports
  real remaining percentages and reset times, explicit window applicability, and bounded cache
  freshness. Missing or stale values cannot establish healthy quota; there is no API-key fallback.
  Apps using model selection and quota display require BFF `0.26.0` or newer. See
  [USAGE.md](USAGE.md) for the exact account scope and operator verification.
- Version 0.26.1 corrects pooled subscription quota with protocol 2: each configured official
  Codex OAuth account is reported separately, including exhausted accounts in cooldown. Anonymous
  IDs survive token refresh and round-robin rotation; no account percentages are added together.
  Reading quota does not rotate gateway credentials. Fresh available accounts contribute to the
  overview; unknown or stale accounts remain individually unavailable. Model-selection/quota clients now require BFF `0.26.1` or newer. See
  [USAGE.md](USAGE.md) for the identity, refresh, and bounded cache contract.
- Subscription voice uses the existing Hermes Codex credential resolver and has no API-key fallback.
  Local credential readiness does not establish model entitlement, quota, or billing treatment.

## Contents

- `agency-bff-<os>-<arch>` - static binaries for `darwin`/`linux` (`arm64`, `amd64`) and
  `windows` (`amd64`).
- `SHA256SUMS` - checksums for all binaries in this release.
- `SETUP.md`, `UPDATE.md`, and `UNINSTALL.md` - current agent-facing service runbooks.
- `LOGGING.md` and `DEBUGGING.md` - request correlation, remote log query, and incident workflows.
- `VOICE_REPLIES.md` - durable native voice-reply coordination and publication API.
- `USAGE.md` - account-wide subscription quota, explicit availability, and cache freshness contract.
- `PLUGIN.md` - the Hermes plugin channel, its secret, and install/update steps.
- `THIRD_PARTY_NOTICES.md` - third-party notices that must accompany the subscription broker.
- `deploy/` - service templates: `space.rath.agency-bff.plist` (macOS launchd, RunAtLoad +
  KeepAlive) and `agency-bff.service` (Linux systemd user unit). Running the BFF under one of
  these is a required part of the install, so it survives crashes and reboots.

## Install / update (summary)

1. Pick the binary for the host platform (`uname -sm`), download it from this repository, and
   verify its checksum against `SHA256SUMS`.
2. Install it as `~/.local/bin/agency-bff` and make it executable (`chmod +x`).
3. First install: run `agency-bff init` and follow the runbook for configuration. Then set up
   the keep-alive service from `deploy/` (do not leave it running only in a foreground shell).
4. Update: replace the binary, restart the service, and confirm the new version with
   `agency-bff version` and `GET /health`.
