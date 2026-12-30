# Moltaqa assistant API

This document records the backend contract supplied for the Flutter integration. Use the AI Assistant endpoint for app traffic. OpenCode and direct model access are separate developer services.

## Deployed assistant

| Service | Base URL | Purpose |
| --- | --- | --- |
| AI Assistant | `https://10.101.11.177:9444` | Flutter chat, attachments, and streaming |
| OpenCode | `https://10.101.11.177:9443/api` | Administrative and coding integrations |
| Qwen4 | `http://10.101.11.177:12436/v1` | Direct inference for developers |

The AI Assistant accepts `POST /chat` from the private networks `172.25.0.0/16` and `10.101.0.0/16`. Use the deployment certificate for HTTPS and send these headers.

```http
Authorization: Bearer <PHONE_TOKEN>
Content-Type: application/json
Accept: text/event-stream
```

Flutter stores the deployment's phone token in secure storage. Keep the token, OpenCode password, and direct model credentials out of source control. The phone token and the authenticated Moltaqa user session are separate credentials.

### Request

| Field | Type | Meaning |
| --- | --- | --- |
| `text` | String | User prompt |
| `sessionId` | String | Optional ID from a reusable response |
| `format` | String | Optional `text` or `json` |
| `files` | Array | Optional attachments containing `type` and `data` |

Send at least one nonempty prompt or attachment. Each file contains a MIME type and raw Base64 with no data URI prefix.

```json
{
  "text": "Summarize these notes.",
  "format": "text",
  "files": [
    {"type":"text/plain","data":"SGVsbG8="}
  ]
}
```

JPEG, PNG, and WebP support image description and optical character recognition. The server extracts searchable PDF text and uses vision for scanned pages. It omits embedded illustrations on searchable pages. Send text and Markdown as UTF-8. Send video as chronological JPEG frames. The app samples three frames and omits audio.

| Limit | Value |
| --- | --- |
| Combined prompt and document text | 16,000 UTF-8 bytes |
| Image size | 20 megapixels |
| Combined PDF pages | 8 |
| Files or sampled frames | 8 |
| Decoded attachments | 8 MiB total |
| JSON body | 12 MiB |

The endpoint does not accept raw video, audio, DOCX, or XLSX. The model selects the response language and receives the date and weekday in the Africa/Cairo time zone at session creation.

### Streaming response

A successful connection returns HTTP 200 and `Content-Type: text/event-stream; charset=utf-8`. Parse complete server-sent events (SSE) before decoding their JSON. Network chunks can split events and UTF-8 characters.

```text
event: status
data: {"sessionId":"example","state":"generating"}

event: delta
data: {"text":"Here is the summary."}

event: done
data: {"sessionId":"example","reusable":true}

```

Use `status.state` for progress and append only `delta.text` to the reply. Save the `done.sessionId` when `done.reusable` is true. When requesting `format: "json"`, collect all deltas before parsing and validating the result. The model does not guarantee schema compliance.

To continue a conversation, send its `sessionId`. To start a conversation, omit the ID. Sessions expire after about 60 idle minutes or a server restart. Start a fresh session after a device IP change. The server permits one active request per session.

To stop generation, abort the HTTP request and start a fresh session for the next turn. Generation has a 180-second server timeout. A stream that closes before a terminal event is interrupted.

### Errors

HTTP 401 indicates authentication failure and HTTP 404 indicates an unavailable route. A successful HTTP connection can still carry an SSE error.

```text
event: error
data: {"message":"Unknown or expired session"}

```

An expired session requires a fresh ID. A busy session can be retried after the active request ends. Other errors include unsupported attachments, generation failure, and request cancellation or timeout.

## Planned authenticated chat mentions

The Moltaqa gateway route `POST /api/v1/assistant/chat` is prepared but not deployed. The phone-token endpoint does not support chat mentions. Flutter keeps mentions unavailable and sends no cached conversation text to the deployed assistant.

The planned gateway accepts the user's Moltaqa JWT and a request with conversation IDs and sequence cursors.

```json
{
  "text": "Summarize the deadlines from this conversation.",
  "mentions": [
    {"chatId":"12345678-1234-1234-1234-123456789abc","afterSeqId":0}
  ]
}
```

The gateway checks membership and resolves up to 50 authorized messages per conversation for at most three mentions. It rejects client-supplied message history, disables session reuse for mentions, and streams the reply privately to the requester. Keep OpenCode credentials on the server.

## Developer services

Flutter uses the AI Assistant for response filtering, attachments, language selection, and session history. The supplied deployment uses Qwen4-35B-A3B through Basalt with NVFP4 quantization, a 32,768-token context window, a 2,048-token output limit per model call, and temperature 0.3. Tools and reasoning are disabled for the assistant.

The direct Qwen4 API uses a separate key and unencrypted HTTP. It serves `GET /health`, `GET /v1/models`, `GET /v1/models/qwen4-35b-a3b`, and POST requests to `/v1/chat/completions`, `/v1/responses`, `/v1/messages`, and `/v1/messages/count_tokens`. Direct inference supports `reasoning_effort` values `none`, `low`, `high`, and `xhigh`.

OpenCode uses HTTP Basic with the `opencode` user and a separate server password. The administrative API lists models at `GET /model`, manages sessions under `/session`, and serves native events at `GET /event`. Under `/session/{id}`, use `POST /prompt` to send a prompt, `GET /message` to read messages, and `POST /interrupt` to stop execution. `POST /experimental/session/{id}/wait` waits for completion. The model provider and ID are `basalt` and `qwen4-35b-a3b`.

To test the Flutter endpoint from an authorized network, set `MOLTAQA_PHONE_TOKEN` in your local environment and use the supplied deployment certificate.

```bash
curl --no-buffer \
  --cacert opencode.crt \
  -H "Authorization: Bearer ${MOLTAQA_PHONE_TOKEN}" \
  -H 'Content-Type: application/json' \
  -H 'Accept: text/event-stream' \
  --data '{"text":"النهارده يوم ايه والتاريخ كام؟"}' \
  'https://10.101.11.177:9444/chat'
```
