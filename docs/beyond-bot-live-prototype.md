# Beyond Bot — Gemini Live prototype (experimental branch)

Branch only. Not merged, not published. The current voice path stays as
fallback; this is an addition.

## Architecture

- Server mints a single-use ephemeral token (`live_token`) locked to the
  session setup (model, instructions, tools, voice, dialect). The
  long-lived Gemini key never leaves the server environment.
- The iPhone app connects directly to Google over WebSocket
  (`BidiGenerateContentConstrained?access_token=...`). Vercel Functions
  can hold WebSockets only pinned to one instance until maxDuration, so
  proxying would add latency and reconnect state; ephemeral tokens are
  Google's documented client-to-server pattern.
- Audio: mic PCM 16kHz up continuously, model PCM 24kHz down, played as
  chunks arrive. Server VAD detects end of speech and barge-in; on
  `interrupted` the app flushes queued playback. iOS `.voiceChat` mode
  provides echo cancellation. No device speech recognition or TTS.
- Tools return to our server (`live_tool`) under the admin session:
  `get_company_stats` computes counts in SQL (employees, projects,
  departments, nationalities, and the vehicles module — «قسم السيارات»
  is the vehicles module, never an employee department value).
  `propose_operation` only creates a proposal; the on-screen confirm
  button executes through the existing confirm path.
- Transcripts persist via `live_transcript` into the conversation
  history, with `first_audio_ms` (end of user speech to first reply
  audio) logged server-side and shown in the live screen.

## Model, language, cost, limits (checked 2026-12-26)

- Model: `gemini-live-1` (GA 2026-12-16, free and paid tiers;
  `BEYOND_BOT_LIVE_MODEL` overrides). 131,072 input / 65,536 output
  tokens.
- Arabic is supported; Live audio models list Arabic (Egyptian) ar-EG.
  Dialect quality must be judged on device.
- Paid: audio $3.00/1M input tokens (~$0.005/min), $12.00/1M output
  (~$0.018/min); context re-bills each turn, so long sessions cost more
  per turn — context compression is enabled in the setup.
- Free tier: free of charge, 65,000 TPM, 5 concurrent sessions,
  20 requests/day reported; audio-only session 15 min without
  compression. Limits are per project, not per key.

## How to try

1. Deploy this branch's server to a preview (not production) so
   `live_token`/`live_tool`/`live_transcript` exist.
2. Build the iPhone app from this branch (TestFlight internal).
3. Open Beyond Bot, enter voice, tap «محادثة مباشرة (تجريبي)», start,
   and ask e.g. «كام موظف نشط؟» and «قسم السيارات فيه كام عربية؟».
   Interrupt the reply by speaking over it. Check the first-audio ms
   shown on screen and the transcript in conversation history.

## Not done / risks

- Not device-tested; token mint shape follows current docs but must be
  verified against the live endpoint with a valid key.
- Current keys: two rejected, one TTS-quota-exhausted; Live needs a
  valid key with quota on its project.
- «قسم السيارات» handling must also be generalized to the current
  (non-live) path.
