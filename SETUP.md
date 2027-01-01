# Agency BFF - Setup Runbook (for agents)

**Audience:** you are an AI agent (typically the Hermes agent itself, running on the gateway
host) that a user has pointed at this file with a request like *"install the required companion
for my chat app's live mode."* Follow this runbook top to bottom. It tells you how to **(1) scan the machine
and tell the user whether installing is safe and what it means, (2) install, (3) configure,
(4) verify, and (5) hand the user app-side instructions.**

> **Status: v0.28.0 (2026-10-24).** Pairing, upload, media, managed storage, shared workspace,
> foreground events, run relay, watches/inbox, remote logging, optional APNs push, read-only Codex
> and Claude subscription usage, and optional subscription-authenticated Realtime calls are
> implemented. Version 0.21.0 adds request-correlation and paginated diagnostics queries; private
> GPT-Live routes were added in version 0.20.0. `upload`, `media`, `events`,
> `run_relay`, `logs`, `storage`, and `share` are the required live-mode baseline; only `push` may
> truthfully report false. Subscription calls and previews remain disabled until an operator sets
> `realtime_subscription.hermes_python` to the absolute Hermes Python executable path.

**Ground rules while following this runbook:**

- The host is likely a **production machine** running the user's live Hermes agent. Be surgical.
- **Back up before you modify** anything that existed before you started (see section 7).
- Never print, log, or send anywhere: gateway tickets or sign-in secrets, the pairing token hash,
  or APNs keys.
  The **pairing token plaintext** is shown to the user exactly once, at generation.
- The BFF sits beside Hermes. Plugin installation/configuration requires a gateway restart;
  obtain explicit approval before each production change or restart.
- If any step fails in a way this runbook does not cover, stop and report rather than improvise
  destructive fixes.

---

## 1. What you are installing (tell the user this)

Before doing anything, give the user this assessment in your own words:

- **What it is:** the companion service required by live mode in their Agentic Agency ChatApp. One binary, one
  config file, one new background service listening on one port (default 8643) next to their
  Hermes gateway.
- **What it unlocks in the app:** push notifications when the assistant finishes while the app is
  closed; sending files/documents/voice memos to the assistant; receiving voice/video/file replies.
- **Why it must run here:** these features need software on the same machine as the agent. The
  gateway API has no push channel or file-attachment transport, so the companion closes those
  gaps locally.
- **What it gets access to:** its own data directory (uploads and reply media), a local
  connection to the Hermes gateway (with single-use tickets from the `hermes` CLI, to watch runs),
  and - only if the user wants push - an Apple push key they provide. It does **not** proxy or
  store chats.
- **What it does not change:** the app keeps talking to the gateway directly for sessions,
  history, and turn submission. If the BFF stops, history remains readable and accepted text
  turns reconcile, while streaming and upload-dependent sends report the companion outage.
- **The risk surface, honestly:** a new network service that runs next to the gateway and can
  open its local gateway connection (full agent access). The gateway connection stays on this
  machine. Expose the BFF's own port exactly as narrowly as the gateway already is. Uninstall is
  two commands (section 8).

Then run the scan (section 2) and give a concrete recommendation.

## 2. Scan the server

Collect the following. All commands are read-only.

```sh
# OS + architecture (pick the platform's equivalent)
uname -sm                    # macOS/Linux, e.g. "Darwin arm64"
sw_vers 2>/dev/null          # macOS version, if macOS

# Is a Hermes gateway actually running here, and where?
ps aux | grep -i "hermes" | grep -v grep
# Hermes v1.0 or newer with the Webapp listener (gateway v1, default port 9120).
# This asks for a one-time ticket. Discard the output: it holds that ticket.
hermes gateway attach --json >/dev/null && echo "gateway v1 ok"

# Is the default BFF port free? (expect NO output)
netstat -an | grep -E '[.:]8643\b.*LISTEN'

# Existing install? (expect nothing on first install)
ls ~/.agency-bff 2>/dev/null; command -v agency-bff

# Disk headroom for the combined file store (inbox + outbox; default cap 20 GB)
df -h ~

```

**Produce a recommendation** for the user from the results:

- **Safe to proceed** when: a Hermes gateway is running and healthy on this host, port 8643 (or an
  alternative you pick) is free, and there is at least ~25 GB disk headroom. Say which port and
  data directory you will use.
- **Ask first** when: an `~/.agency-bff` directory or running `agency-bff` already exists (this is
  an upgrade/repair, not an install - inventory it and confirm), or disk is tight, or you cannot
  verify the gateway with `hermes gateway attach --json`.
- **Do not proceed** when: there is no Hermes gateway on this host (the BFF is useless elsewhere),
  or `hermes gateway attach --json` fails (section 2), or the user declines after your
  assessment.

## 3. Install the binary

The BFF is a single static Go binary, `agency-bff`. Download it from the official public release
repository: https://github.com/FlorianCP/Agentic-Agency-Chat-App-BFF. The head of `main` is the
latest release and every release commit is tagged `v<version>`. Download
`agency-bff-<os>-<arch>` for this host (`uname -sm`), download `SHA256SUMS` from the same tag,
and verify the binary before installing it. Use the `deploy/` service templates in that same
public repository. For an existing installation, follow [UPDATE.md](UPDATE.md) instead.

Install location: `~/.local/bin/agency-bff` (create the directory if needed) or
`/usr/local/bin` if the user prefers system-wide. `chmod 755` the binary. On Windows:
`%LOCALAPPDATA%\agency-bff\agency-bff.exe`.

## 4. Configure

```sh
agency-bff init
```

`init` creates `~/.agency-bff/config.json` (`0600`, directory `0700`), the state/log data tree,
and `~/.agency-bff/files/{inbox,outbox}`. It generates the **pairing token - it prints once; deliver it to the user verbatim
and do not store it anywhere else** (only its hash lives in the config).

Then fill in `~/.agency-bff/config.json` using the generated structure:

1. **Gateway:** `gateway.hermes_bin` - the absolute path of the `hermes` CLI (default
   `~/.local/bin/hermes`; check `command -v hermes`). `gateway.hermes_home` - the `HERMES_HOME`
   of the gateway (default `~/.hermes`). The BFF needs no gateway key. It runs
   `hermes gateway attach --json` to get a single-use ticket, so it must run as the same user as
   the gateway. Older `gateway.base_url` and `gateway.api_key` values are ignored.
2. **Listen address:** default `127.0.0.1:8643` is only reachable from this machine. For the
   phone to reach the BFF, expose it **the same way the gateway is already exposed** (LAN bind
   like `0.0.0.0:8643`, a Tailscale interface address, or an existing reverse proxy). Do not
   invent a new exposure mechanism; mirror the gateway's. If the user's proxy terminates TLS,
   point it at the BFF; alternatively set `tls_cert_file`/`tls_key_file` for native TLS. The app
   requires `https://` for non-local addresses.
3. **Push (optional, can be added later):** needs an APNs auth key from the user's Apple
   Developer account - `.p8` file into `~/.agency-bff/` (`chmod 600`), plus `key_id`, `team_id`,
   `bundle_id` of the app build, and `environment` (`development` for Xcode installs,
   `production` for TestFlight/App Store). If the user has no Apple Developer membership, skip:
   everything else works, and `capabilities` will simply report `push: false`.
4. **Subscription-authenticated voice calls (optional):** the feature is off by default because
   `realtime_subscription.hermes_python` is an empty string in a new config. If the operator wants
   to enable it, set this to the absolute executable path of the Python interpreter used by this
   Hermes installation. Do not discover Python from `PATH`, install another runtime, or change the
   Hermes gateway. Back up the existing BFF config before editing it and preserve every other key.
   The embedded helper calls Hermes' Codex resolver and accepts only `provider: "openai-codex"`
   plus `auth_mode: "chatgpt"`; conventional `sk-` API keys are rejected and the resolver's
   `base_url` is ignored. The OAuth token and short-lived Realtime credential stay on the host.
   There is no API-key fallback.

   Standard call setup uses the standard Realtime WebRTC signaling endpoints. Version 0.20.0
   also adds separate experimental private GPT-Live `/v1/live/subscription/status`, `/calls`, and
   `/control` routes using this interpreter. Private call readiness requires both `ready` and
   `control_ready`; host `preview_ready=false` is expected because preview capture is native.
   The legacy private status remains Cove-only for strict older clients. Version 0.22.0 adds
   an authenticated `/v1/live/subscription/voices` catalog for new clients. Version 0.23.0
   expands it to Cove, Juniper, Maple, Breeze, Vale, Sol, Ember, Spruce, and Arbor. Bounded provider audio probes passed; perceived identity and German suitability
   still require listening. Classification is fixed Codex-only with tools disabled.
   The BFF returns candidates only and never executes their actions. There is no API-key fallback.
   Version 0.25.0 adds optional reservations to authenticated voice-reply jobs. Reserved jobs
   stay hidden until canonical final assistant history selects their registered media link.
   Required jobs retain the 0.24.0 registration/lease/publication contract; no new
   configuration or Python package is needed for that storage surface. GPT-Live synthesis still
   runs in the foreground iOS app through the existing optional broker. See
   [VOICE_REPLIES.md](VOICE_REPLIES.md) for limits and recovery. Installing the BFF alone does
   not generate replies while the phone is suspended.
   Standard voice preview additionally
   requires the existing Hermes environment's `websockets` 15.0+ synchronous client. The BFF
   checks that dependency before requesting preview credentials and does not install or upgrade
   Python packages. Without it, call readiness can still be true while `preview_ready` is false.
   The helper uses fixed OpenAI endpoints, disables configured HTTP and WebSocket proxies, and
   rejects redirects.

   Authenticated `GET /v1/realtime/subscription/status` checks local credential availability and
   the preview dependency without making an inference request. A ready response does not prove
   model entitlement, quota, or billing treatment. `capabilities.realtime_subscription` means only
   that the helper has been configured. To roll back, restore the backup or clear
   `realtime_subscription.hermes_python`, then restart only the BFF service.
5. **Storage:** `share_dir` defaults to `<files_dir>/share`. Keep it there for a single WebDAV
   root, or set it to an absolute operator-chosen workspace. Share contents are never cleaned up
   or evicted by the BFF's managed inbox/outbox retention policy.
   It is safe to share that parent through WebDAV because state, credentials, and logs stay under
   `data_dir`. Defaults are a combined 20 GB budget, 180-day retention, a 60-day guided cleanup,
   an 18 GB warning threshold, and a 10 GB host-free-space floor. An upgrade automatically moves
   legacy `data/inbox` and `data/outbox` contents and leaves a compatibility symlink at the old
   inbox path. Do not remove that symlink; older chats can contain absolute inbox paths.
6. **Optional - agent tools for app chats (ASK THE USER; their call, either answer is
   fine):** gateway v1 app chats use the `cli` list in `platform_toolsets` of
   `~/.hermes/config.yaml`. When the key is absent, Hermes applies its default tools. Check what
   is enabled:

   ```sh
   hermes tools list --platform cli
   ```

   Present the trade-off to the user and let them decide:

   - **Why enabling helps:** the features the BFF unlocks lean on the agent doing local work.
     With `terminal` and `code_execution` the agent can transcribe voice messages directly (e.g.
     run whisper on the uploaded audio), convert and inspect the files the user sends (unpack
     archives, process spreadsheets), and produce media replies into the outbox (TTS audio via
     Piper, rendered charts, video clips). Without them, the agent depends on whatever skills
     happen to cover these - voice transcription in particular becomes hit-or-miss.
   - **The risk, honestly:** anyone who can sign in to the gateway can then run commands on this
     machine through the agent. Shell access removes a containment layer, both against a leaked
     sign-in secret and against agent mistakes.

   If the user says **yes**: add the tools to the `cli` list (back the file up first). The `cli`
   list also applies to the Hermes terminal and desktop clients. Restart the gateway **only with
   the user's explicit OK** (it interrupts running sessions). Test in a new chat. If **no**:
   everything still works; recommend a local transcription skill (e.g. whisper) so voice messages
   transcribe reliably.

## 4a. REQUIRED: install the Agentic Agency Hermes plugin

BFF 0.28.0 or newer requires this plugin. Without it, model attribution and live thinking
stay missing on Hermes v0.22.3+. Complete this step before service verification or app handoff.
Install it in each Hermes profile that the app shows. Start with `default`. A profile without the plugin works for
simple chats, but it has no phone tools, no saved logins and no secret keys. Later, a new profile needs the plugin too.
[PLUGIN.md](PLUGIN.md#configuration-and-installation) has the steps.

Follow [PLUGIN.md](PLUGIN.md#configuration-and-installation) to generate a separate
secret (`openssl rand -hex 32`), write it to BFF `plugin.secret` and
`$HERMES_HOME/agentic_agency/plugin.json` with 0600 permissions in a 0700 parent directory,
and install/enable
`agentic_agency` from the public plugin repository, pinned by full commit using
[PLUGIN.md](PLUGIN.md#configuration-and-installation) and
[the plugin README](https://github.com/FlorianCP/Agentic-Agency-Chat-App-Hermes-Plugin). Enable
`plugins.stream_reasoning_deltas: true`. Obtain explicit approval before writing
production config, installing the plugin, or restarting BFF/Hermes on a production host.
Start the BFF service in section 5. Then run `hermes plugins disable agentic_agency` and
`hermes plugins enable agentic_agency` with `HERMES_HOME` of each of these profiles. The running gateway loads the plugin
at once. Then verify Connected and version through `GET /v1/bff/capabilities`: require `plugin.connected: true`, version
`0.6.0`, and `plugin.reasoning_stream: true`. For each profile that the app shows, require an entry in
`plugin.profiles` with version `0.6.0`, `reasoning_stream: true`, `delivery_platform: true`
(Hermes v0.22.5 or newer; it lets scheduled jobs deliver into app chats), and `last_seen` within
120 seconds. If a profile restricts `platform_toolsets`, merge `agentic_agency` into its lists and
keep `cronjob` for `cli` (app chats). Then verify a watched run's runtime receipt.

## 4b. REQUIRED: check the Webapp sign-in

The app signs in to the gateway Webapp (gateway v1, default port 9120) with a username and
password, through the Hermes native sign-in. The app stores only a renewable session, never the
password.

1. Check that `webapp.enabled` is `true` in the gateway's `config.yaml`. Note the Webapp host and
   port. Ask first before you change that configuration on a production host.
2. Check that the Webapp offers a password sign-in. This must list a provider with
   `"supports_password": true`:

   ```sh
   curl -s http://127.0.0.1:<webapp-port>/api/auth/providers
   ```

3. If no such provider is listed, ask the user to set a Webapp password. The user runs
   `hermes webapp password --username <name>` and types the password at its prompt. Never choose,
   read or store the password for the user. The new password takes effect at the gateway restart
   in section 5.
4. Expose the Webapp port the same way as the BFF (section 4, listen address). The app requires
   `https://` for non-local addresses.

## 4c. Optional: secret keys (macOS only)

The key service keeps API keys under its own macOS user. The assistant can use them, but it cannot read them.
It needs an administrator password, so the user must approve it and run the commands in a terminal of their own.

**Before you start**

- The wall protects from the moment after a clean setup. It cannot repair a Mac on which a bad program runs already.
- The user opens the Terminal app on the server and types the commands there. Not in a session of the assistant, not in a terminal that
  the assistant started. Somebody who controls that session can catch the administrator password.
- Hermes and its terminal must not have Full Disk Access (System Settings > Privacy & Security > Full Disk Access). Remove them from the list.

**Install**

The assistant can change each file in the home folder. So make a copy that only root can write, check this copy, and run this copy.
Run the commands as the user of the companion, or add `--uid <uid>` in step 3.

1. Copy the program:
   ```sh
   /usr/bin/sudo /usr/bin/install -o root -g wheel -m 0755 ~/.local/bin/agency-bff /var/root/agency-keys-setup
   ```
2. Show the checksum of the copy:
   ```sh
   /usr/bin/sudo /usr/bin/shasum -a 256 /var/root/agency-keys-setup
   ```
   Open `SHA256SUMS` of this version in the public release repository (section 3) on another device, for example the phone. Compare the whole line for this Mac.
   Stop if one character is different, and remove the copy.
3. Install from the copy:
   ```sh
   /usr/bin/sudo /var/root/agency-keys-setup keys install
   ```
4. Enter the pairing code in the app: Settings > Secret keys. It works once and for 10 minutes. Keep the terminal open.
5. The app and the terminal show a check text. If both texts are the same, tap "Yes, the same" in the app **and** answer `y` in the terminal.
   If they differ, or if a phone shows up that is not yours, tap "No" and answer `n`.
6. Check the wall, then remove the copy:
   ```sh
   /usr/bin/sudo /Library/PrivilegedHelperTools/space.rath.agency-keys keys selftest
   /usr/bin/sudo /bin/rm /var/root/agency-keys-setup
   ```

If you are an agent: do not read, copy or repeat the pairing code or the check text, and do not answer the question. The code gives the right to change keys.

**Later**

Use the installed copy for each command with `sudo`. Never run the program in the home folder with `sudo`.

- New phone: `sudo /Library/PrivilegedHelperTools/space.rath.agency-keys keys pair`.
- Status: `/Library/PrivilegedHelperTools/space.rath.agency-keys keys status`.
- Update: replace the program, then do steps 1 to 3 and 6 again. All keys stay. Do this with each update of the companion. An older
  key service does not know which assistant asks: the card then names none.
- Remove: `sudo /Library/PrivilegedHelperTools/space.rath.agency-keys keys uninstall`. Add `--delete-keys` to delete the keys and the user `_agencykeys` too.
  To delete them after a plain uninstall, do steps 1 and 2, then run the copy with `keys uninstall --delete-keys`.
- Log: `/Library/Logs/AgencyKeys.log`. It holds no key and no request.

## 5. REQUIRED: run as a keep-alive service and verify

A foreground `agency-bff run` is for debugging only. The install is incomplete until the service
manager starts it at login/boot and restarts it after a crash. Do not hand the pairing details to
the user before this section and the required plugin checks in section 4a pass.

Service templates ship in `deploy/` of the public release repository:

- **macOS:** install `deploy/space.rath.agency-bff.plist` in `~/Library/LaunchAgents/`. Verify the
  plist keeps both `RunAtLoad` and `KeepAlive` enabled, then run
  `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/space.rath.agency-bff.plist`.
- **Linux:** install `deploy/agency-bff.service` in `~/.config/systemd/user/`. Verify its service
  policy includes `Restart=` and an appropriate restart delay, then run
  `systemctl --user enable --now agency-bff` (or a system unit if the user prefers).
- **Windows:** `sc create agency-bff binPath= "<path>\agency-bff.exe run"` or a Task Scheduler
  at-logon task.

**Verify:**

```sh
curl -s http://127.0.0.1:8643/health
# -> {"status":"ok","version":"..."}

curl -s -H "Authorization: Bearer <PAIRING_TOKEN>" http://127.0.0.1:8643/v1/bff/capabilities
# -> {"push":...,"upload":true,"media":true,...}

curl -s -H "Authorization: Bearer <PAIRING_TOKEN>" http://127.0.0.1:8643/v1/storage
# -> combined usage/budget, host disk free, reclaimable bytes, cleanup age, and episode

agency-bff status        # config sanity + gateway reachability, secrets redacted
```

When `capabilities.subscription_usage` is true, verify Claude quota with one authenticated,
read-only `GET /v1/usage?provider=anthropic`, using the existing pairing bearer through a private
secret-handling path. Confirm `provider` is `anthropic`; inspect only sanitized labels, statuses,
window states, remaining percentages, and reset/fetch times. Anthropic labels identify credential
slots, not verified distinct provider accounts, so do not add their percentages together. The
capability means only that the Hermes interpreter is configured. The quota read uses existing
official Claude OAuth credentials without refreshing tokens or changing account selection, and
has no API-key or custom-route fallback. A chat turn is unnecessary.

Also verify from off-box (the phone's network path) that `/health` responds at the URL you will
give the user. Kill the process once and prove the service manager restarts it. Confirm reboot
survival when the user permits a reboot test; otherwise report that `RunAtLoad`/enablement was
verified but a production reboot was not performed.

**Logs and retention:** the BFF writes structured JSON to stdout and daily UTC files at
`<data_dir>/logs/bff-<date>.log`. Device batches land under
`<data_dir>/logs/devices/<device-id>/<date>.jsonl`. Existing launchd installs may still redirect
stderr to `~/.agency-bff/log/agency-bff.log`; that legacy path only catches raw stderr and panic
output. When diagnosing a failure, inspect the service manager status and these logs before
changing configuration; never print secrets from the config.

## 6. Hand off to the user

Give the user exactly this, filled in:

> The companion service is installed and healthy.
>
> In the **Agentic Agency ChatApp** live onboarding, first enter:
>
> - **Hermes address:** `<the reachable Webapp base URL, e.g. https://myhost.tail1234.ts.net:9120>`
> - **Username** and **password:** your Hermes Webapp sign-in (section 4b)
>
> Then, in the companion step (or Settings -> Connection when editing an existing pairing), enter:
>
> - **URL:** `<the reachable base URL, e.g. https://myhost.tail1234.ts.net:8643>`
> - **Pairing token:** `<the token printed by init>`
>
> Tap **Connect and verify**. The app requires BFF version 0.34.0 or newer and the enabled
> Hermes plugin, and will confirm the required baseline:
> file & voice-memo sending, rich media replies<if push configured>, and notifications when your
> assistant finishes while the app is closed</if>.
>
> The token is like a house key - the app stores it securely; don't paste it anywhere else. You
> can rotate it any time by asking me to run `agency-bff token rotate` (then re-pair the app).

Optionally, when media replies are wanted, persist an agent instruction that messages ending in
`[client: agentic-agency-app]` may deliver generated media by saving the file under
`~/.agency-bff/files/outbox/` and returning its relative path as `media://<path>`. Scope the rule
to that client tag so other channels are unaffected. Record that you installed this instruction;
[UNINSTALL.md](UNINSTALL.md) removes it again.

## 7. Backups and production respect

- Before editing any pre-existing file (shell profiles, proxy configs, launchd/systemd files not
  created by you): copy it to `<file>.bak-<date>` first and tell the user.
- Never modify the Hermes gateway's own config, database, or service definition.
- BFF operational state can be regenerated (`init` + re-pair), but inbox/outbox are user-visible
  files retained for about 180 days, not disposable caches. Include `~/.agency-bff/config.json`
  and the configured `files_dir` and `share_dir` in the user's existing backup policy, and say so in the handoff.

## 8. Uninstall

Follow the dedicated runbook: [UNINSTALL.md](UNINSTALL.md) - it covers explaining the impact to
the user, inventorying what exists, per-OS removal, and verification. Nothing else on the
machine is touched by an install, so removal is complete. If the key service is installed, run
`keys uninstall` (section 4c) before you remove the program.

Version 0.26.0 adds optional authenticated account-wide subscription quota via `GET /v1/usage`
and capability `subscription_usage`. It reuses the configured Hermes interpreter and OAuth
resolver; no API-key fallback or quota estimate is supplied. Read [USAGE.md](USAGE.md) for
window applicability, cache freshness, and bounded operator verification.

Version 0.26.1 upgrades quota to protocol 2: each configured official Codex OAuth account
is reported separately with an anonymous refresh-stable identity. This fixes round-robin
pool ambiguity; account percentages are never added together. One unknown/stale account
keeps the overview unknown. See [USAGE.md](USAGE.md).
