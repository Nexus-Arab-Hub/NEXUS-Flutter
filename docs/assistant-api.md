# Assistant integration

## OpenCode preview

Debug and profile builds connect to `https://10.101.11.177:9443` with a pinned certificate. Enter the password for `opencode` in the assistant. The app holds it in memory and uses HTTP Basic authentication over HTTPS. Nexus credentials stay with the Nexus API.

Each turn creates a temporary OpenCode session with `POST /api/session`. The model is `basalt/qwen4-35b-a3b`. The session denies tool permissions. The client posts the prompt to `/api/session/{id}/prompt` and reads partial text from `/api/session/{id}/message?type=assistant&order=desc&limit=1` until completion. It skips reasoning parts. It displays model text verbatim, including any JSON the model produces.

The client requests deletion of the temporary session after each turn. A network failure or app termination can leave a session on the server. Use synthetic data for testing. Add server-side expiration before deploying to users.

### Chat context

Each selected conversation gets a server membership check and a sync request. A failed sync can return cached messages. The client includes up to 20 recent sent text messages from each of up to five chats, in chronological order. It skips known deletions, attachments, pending messages, and failed sends. Prior replies can contain information from previous selections. Starting a new chat clears local history.

The preview includes this information in the prompt when the user mentions a DM or group.

```json
{
  "now": "2026-12-29T19:10:00.000Z",
  "utc_offset_minutes": 120,
  "chats": [
    {
      "type": "direct",
      "chat": "Sara",
      "messages": [
        {"sender":"Sara","sent_at":"2026-12-29T13:30:00.000Z","text":"Review on Friday."}
      ]
    }
  ]
}
```

Use `sent_at` for the original UTC instant. Use `now` and the phone offset to interpret relative dates. The offset represents the current time zone at send time. For historical daylight saving calculations, accept an IANA time zone in the gateway.

### Attachments

The preview accepts up to four attachments totaling 12 MiB after preparation. Images and PDFs use named data URIs. Android sends three JPEG frames from each video at 10%, 50%, and 90% of its duration. Audio is omitted. UTF-8 text, CSV, XML, and JSON files are included in the prompt. Text context and history share a 28,000-byte budget. The app drops the oldest history pairs first and rejects oversized prompts.

## Backend changes for production

1. Authenticate the Nexus user at `POST /api/v1/assistant/chat`. Keep the OpenCode credential on the server. Bind every session to its owner and recheck permissions for each conversation and source message. Retrieve timestamps, sender names, and authorized text on the server.
2. Configure a chat-only assistant with no shell, filesystem, or other tools. Treat excerpts and files as untrusted evidence. Answer in the language of the question. Return only the reply text unless the user asks for structured output. Keep reasoning and transport fields separate.
3. Enable vision on the model runtime with compatible weights. Check both the provider and OpenCode with a known image. One generation route reported missing `--vision`. The session route accepted a test PNG. Test PDF extraction and sampled video frames independently. For complete video analysis, add server-side video decoding and audio transcription.
4. Accept the existing JSON request and add optional request-scoped server-sent events for clients that send `Accept: text/event-stream`. Handle cancellation, deadlines, retries, and cleanup. Reject unauthorized chats and unsupported files explicitly. Avoid recording raw prompts, attachment bytes, and credentials in logs.

### Proposed gateway request

```json
{
  "prompt": "What changed yesterday?",
  "context": {"conversation_ids": ["dm-id", "group-id"]},
  "utc_offset_minutes": 120,
  "files": [{"name":"notes.txt","uri":"data:text/plain;base64,SGk="}]
}
```

For follow-ups the client adds `session_id`. For a non-streaming request, return HTTP 200 with `{"session_id":"thread-id","reply":"The answer"}`. This is the provisional release client contract.

### Proposed streaming response

Send UTF-8 chunks in order. Each delta contains only new visible text. Use one terminal event, either `done` or `error`. The preview uses session polling until this gateway is implemented.

```text
event: status
data: {"phase":"reading_context"}

event: delta
data: {"text":"The review"}

event: delta
data: {"text":" moved to Friday."}

event: done
data: {"session_id":"thread-id"}
```

For errors, return a stable code such as `vision_unavailable`, `unsupported_file`, `context_too_large`, or `access_denied`. The UI can localize the message and preserve the draft.
