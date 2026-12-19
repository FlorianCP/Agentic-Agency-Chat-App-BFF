# BFF debugging playbook

This is an agent-facing incident runbook. Follow it cold on the companion host. Commands are
read-only and do not expose configured secrets. Device diagnostic messages and BFF request
paths/queries are full fidelity and may contain message content or PII, so keep any copied output
inside the customer's support boundary. Request bodies and authorization headers are not logged.
The request-ID echo, request/chunk metadata, and paginated query examples require BFF `0.21.0` or
newer. BFF `0.20.0` does not provide those additions; confirm the installed version before relying
on them. Existing local JSONL files remain readable on older versions.

## 1. Locate the files

The default config is `~/.agency-bff/config.json`; `AGENCY_BFF_DIR` overrides its directory. Read
the configured data directory rather than assuming the default:

```sh
LOG_ROOT="$(jq -r '.data_dir' "${AGENCY_BFF_DIR:-$HOME/.agency-bff}/config.json")/logs"
find "$LOG_ROOT" -type f -maxdepth 4 -print
```

The BFF stream is `$LOG_ROOT/bff-YYYY-MM-DD.log`. Device streams are
`$LOG_ROOT/devices/<device-id>/YYYY-MM-DD.jsonl`.

## 2. Establish the incident and upload windows

Ask for the approximate incident time and timezone. Convert it to UTC and expand the event window
by at least five minutes on both sides. Filter device records by their `ts` value: the query's
default `clock=device` preserves the historical `since`/`until` behavior. Include the reported
device and, when known, its session:

```sh
START='2026-07-12T00:00:00Z'
END='2026-07-13T00:00:00Z'
curl -fsS -D /tmp/bff-log-headers \
  -H "Authorization: Bearer $PAIRING_TOKEN" \
  "$BFF_URL/v1/logs?device=$DEVICE_ID&session=$SESSION_ID&since=$START&until=$END&limit=500"
```

`ts` is the phone's event time and can be skewed. `received_at` is when the BFF received the batch,
not when the phone event occurred. If the phone was offline, incident records may arrive hours or
days later. For BFF access and service records, filter the server-clock `time` separately:

```sh
jq -c --arg start "$START" --arg end "$END" 'select(.time >= $start and .time <= $end)' "$LOG_ROOT"/bff-*.log
```

If device records are missing from the event-time query, use a wider window covering when the
phone reconnected or logs were uploaded, and query by BFF receive time:

```sh
UPLOAD_START='2026-07-12T00:00:00Z'
UPLOAD_END='2026-07-15T00:00:00Z'
curl -fsS -D /tmp/bff-log-headers \
  -H "Authorization: Bearer $PAIRING_TOKEN" \
  "$BFF_URL/v1/logs?device=$DEVICE_ID&session=$SESSION_ID&clock=received&since=$UPLOAD_START&until=$UPLOAD_END&limit=500"
```

Compare each result's `ts` and `received_at` to distinguish a delayed upload from an event that
occurred during the later window. `seq` is the reliable order within one device stream even if its
clock changes.

## 3. Correlate the run and session

Once any record gives you a `run_id`, one recursive search shows both the device action and BFF
watch/relay lifecycle. Substitute the reported id:

```sh
grep -RhF '"run_id":"run-demo-123"' "$LOG_ROOT"
```

If there is no run id, repeat with the exact `session_id`. Keep `received_at`/`time`, `device_id`,
and `seq` visible when manually ordering results.

New app requests carry an `X-Request-ID`; the BFF echoes it and includes it on request-start and
request-completion records. The app's matching shipped entries carry that same `request_id`. Query
the remote store by it when a particular HTTP attempt is in question:

```sh
curl -fsS -D /tmp/bff-log-headers \
  -H "Authorization: Bearer $PAIRING_TOKEN" \
  "$BFF_URL/v1/logs?request=request-id-from-access-log&clock=received&limit=500"
```

The array response stays backwards compatible. Follow `X-Log-Next-Cursor` while
`X-Log-Has-More: true`; inspect `X-Log-Skipped-Records` if records appear missing. The BFF emits a
single warning with the aggregate skipped count, so check the matching raw JSONL file if that count
is nonzero. A `bff.endpoint_started` without a completion record can identify a request that was
still hung when the file was inspected; its completion is written only when the handler returns or
its client context ends.

## 4. Symptom queries

### Send failed

Start with warning/error entries from the request-related app categories, then take their run or
session id into section 3. Categories are `conversation`, `bff`, `media`, and `voice`:

```sh
jq -c 'select((.category == "conversation" or .category == "bff" or .category == "media" or .category == "voice") and (.level == "error" or .level == "warning")) | {received_at,device_id,seq,session_id,run_id,request_id,message}' "$LOG_ROOT"/devices/*/*.jsonl
```

### Push missing

Search the run id across both streams using section 3. Expect device send/watch registration and
BFF `watch started`, `watch terminal`, and `watch push completed` records. Missing terminal state
points to gateway observation; a `failed` count points to APNs/device registration.

### Upload failed

Show upload storage records and HTTP status for the file route:

```sh
jq -c 'select((.msg // "") | test("upload|http")) | select(.path == "/v1/files" or ((.msg // "") | test("upload"))) | {time,level,msg,event,route,path,query,status,status_class,duration_ms,response_bytes,upload_id,bytes}' "$LOG_ROOT"/bff-*.log
```

`413` means the configured upload cap. `401` points to pairing credentials. `500` plus
`upload failed` points to host storage or permissions.

### Pairing or authentication issue

```sh
jq -c 'select(((.msg // "") | test("authentication failed")) or (.path == "/v1/bff/capabilities" and .status >= 400)) | {time,level,msg,path,status,remote_ip}' "$LOG_ROOT"/bff-*.log
```

Repeated `401` means the app's bearer token does not match the configured token hash. `429` means
the per-IP failed-auth window is active. Never ask the user to paste a token into a log or ticket.

### App cannot reach companion

The BFF cannot receive a request that never reaches it. Compare device-side `bff` entries with the
BFF access stream in the same server-clock window:

```sh
jq -c 'select(.category == "bff") | {received_at,device_id,seq,level,message}' "$LOG_ROOT"/devices/*/*.jsonl
```

If the device records connection failures and the BFF has no matching access record, inspect DNS,
TLS, reverse proxy, Tailscale/LAN reachability, and whether the service is running. If access is
present, use its HTTP status to stay at the application/auth layer.

### Filter by device metadata

Use hardware, OS, locale, or timezone to separate a multi-device report:

```sh
jq -c 'select(.device_model_id == "iPhone14,5" or .locale == "de-DE") | {received_at,device_id,device_model,device_model_id,os_version,locale,timezone,message}' "$LOG_ROOT"/devices/*/*.jsonl
```

## 5. Retention caveats

Defaults are 14 days and 256 MiB for the entire log tree. Age eviction happens before
oldest-first size eviction, so an old incident may already be gone even if the tree is small. If GC
unlinks the active BFF daily file on POSIX, the writer reopens the path on its next write, so later
records remain retrievable. Records written before the unlink are still lost with that file.
Confirm `limits.logs_max_age_days` and `limits.logs_max_total_bytes` in config before concluding
that missing records were never emitted.

## Trace a work desk element to Hermes

Query device logs with the Hermes session id using the session filter above, then inspect entries
whose `category` is `workDesk`. Their message contains a JSON event after the correlation prefix.
Find the widget id in `widget_ids`; `widget_applied` gives its operation/type/title. The same entry's
`message_id`, zero-based Markdown `block_index`, and one-based `update_seq` identify the assistant
message and desk block in that session's Hermes history. If the source id was optimistic/local,
find `workDesk.message_id_resolved` in the same session with `local_id` equal to that id, then
use its canonical `message_id` to select the Hermes assistant message. The original block_index
continues to select the same Markdown block. The join appears after the normal history refresh
or reopening the desk; before then the canonical id is pending. `state_hash` joins composed-state parts
and turns without duplicating unchanged state.

`decode_failed` and `unsupported` retain up to 4 KiB raw failure data. `state_composed` records the
locally overlaid state (up to 16 KiB in numbered parts); collapse/remove/archive choices cannot be
recovered from Hermes alone. `change_sent` includes at most 1 KiB of the selected-card request.
Successful widget payloads remain in Hermes; diagnostics retain only operations, ids, and titles.
`media_prefetch` reports individual downloads or unavailable references, bytes and duration.
`media_cache_hits` reports one aggregate count and byte total for the pass. General log query examples above remain read-only; no service restart is needed.

Desk correlation recipe (read-only): query the session's workDesk entries, select the widget's
`widget_applied` event, resolve any local `message_id` using `message_id_resolved.local_id`,
then fetch that session's Hermes history and select the resolved message id. Parse its Markdown
block at `block_index`. Preserve the session filter throughout; ids alone are not a global join.
Pending joins retain only the local id, content digest and later-identical-reply count across chat
navigation. On the next history load, repeated replies match from the end of that session history,
preventing an older identical reply from taking a new turn's id.

## Reconstructing a scheduled or proactive delivery

Requires plugin 0.2.2, BFF 0.29.2 and the matching app. Start with the delivery id from the plugin
spool/acknowledgement, BFF receipt/event/push, or device diagnostics. No production changes or
restart are needed to read these records. Use the configured log root from section 1:

```sh
DELIVERY_ID='delivery-id-from-incident'
grep -RhF "$DELIVERY_ID" "$LOG_ROOT"/bff-*.log "$LOG_ROOT"/devices/*/*.jsonl
jq -c --arg id "$DELIVERY_ID" 'select(.delivery_id == $id)' "$LOG_ROOT"/bff-*.log
jq -c --arg id "$DELIVERY_ID" 'select(.message | contains($id)) | {ts,received_at,device_id,seq,session_id,message}' "$LOG_ROOT"/devices/*/*.jsonl
grep -hF "$DELIVERY_ID" "$HERMES_HOME"/logs/gateway.log*
```

Repeat the Hermes search for every served profile home, including the gateway launch home:
background spool records can land there. Hermes records are timestamped text with a JSON event
payload. To inspect their fields, strip the formatter prefix, then parse:

```sh
grep -hF "$DELIVERY_ID" "$HERMES_HOME"/logs/gateway.log* | sed 's/^[^{]*//' | jq -c .
```

Follow `target_rewritten` (join by session/job/time before a delivery id exists), inbox creation
if needed, `spooled` with target kind and ordering key, `transcript_committed` with numeric message
id, `post_attempt` with request id, then BFF `accepted`/`inbox_appended`/`event_published`. Check
push scheduled/completed or its exact suppression reason. Finally follow device received/catch-up,
routing, unread/toast decision, refresh, and transcript decode. Use `seq` for device order,
plugin/BFF timestamps for server order, and `received_at` only for upload order. The transcript API
omits delivery metadata, so join device `transcript_decoded.message_ids` to the plugin's committed
message id and session. Each nonempty fetch emits one summary: total `count` and at most the last
20 delivery `message_ids`. Older rows are outside this bounded diagnostic sample. Retain every
retry request id, then grep it across access and delivery
records to recover status/duration even if the plugin lost the HTTP response.

Common failure signatures:

- No target rewrite: inspect `cronjob_manage` action, originating platform and explicit target.
  Only a gateway client (`desktop` surface) create with missing/origin target or update with
  explicit origin is rewritten (`reason=app_origin`).
  Explicit targets, other channels, and jobs created before these logs legitimately have no rewrite.
- `transcript_deferred` with `reason=active_turn_lease`: a live turn owns the transcript. Expect
  a retry with backoff, then the committed row. `dropped` shows terminal age/attempt budgets.
  `written_or_duplicate` is the host API's ambiguous first success; later marked retries report
  duplicate. The stable `message_id` identifies the row in both cases.
- BFF `delivery.rejected`: inspect its fixed field-specific reason and matching request status.
  A 401/404 before the handler has only access/auth logs; correlate using the plugin request id.
- Push suppressed: `notify_false` is expected for attachments; `apns_unconfigured` and
  `no_devices` explain setup gaps. `job_window` includes remaining seconds in the five-minute
  window; `hourly_limit` includes count/limit and time until the oldest reservation expires.
- App never received the event: broadcast is not an acknowledgement. Check the app events-stream
  connection logs and foreground lifecycle. Reconnection uses the durable inbox cursor and should
  emit `inbox_processed`. Compare push-provider results with `push_received`/`push_tapped`, then
  check notification permission, device reachability, and diagnostics toggle/upload backlog.
  Missing phone logs alone cannot prove the app never executed: inspect exported local diagnostics,
  shipper health and retention before drawing that conclusion.
