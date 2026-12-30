# Live

Live is a Discourse plugin that adds Discord-style voice and video rooms powered by WebRTC. Rooms appear in the sidebar; users join or leave with a single click and talk peer-to-peer — no media goes through the Discourse server. Sites that need bigger calls can optionally route rooms through a hosted or self-hosted [LiveKit](https://livekit.io) media server.

> **Status:** early alpha — test with small groups before opening to a full community.

## Features

- **Sidebar-first UX** — click a room to join/leave, see live participant avatars with speaking indicators, all without a route change.
- **Mute, deafen, and per-user volume** — right-click any participant (or use the kebab menu) for audio controls. Room managers can kick participants.
- **Voice settings with mic test** — input/output device pickers, a live input level meter, and an input sensitivity gate that stops transmitting below a chosen level. Preferences persist per device via `localStorage`.
- **User room creation** — users in the allowed group see a "+" button to create rooms directly from the sidebar; room creators and managers can edit rooms in-app.
- **Direct calls** — allowed users can call someone from their user card or profile.
- **Themed audio cues** — synthesized tones for calls, connect/disconnect, user join/leave, and mute/deafen toggles follow each listener's existing **Chat notifications** sound choice. **None**, missing, or legacy choices use **Classic and clean**.
- **Noise suppression** — optional DTLN-based background noise filtering via WebAssembly. See [Noise Suppression](#noise-suppression).
- **Live subtitles** — optional viewer-side captions powered by NVIDIA Parakeet speech recognition running locally via WebGPU. See [Live Subtitles](#live-subtitles).
- **Stage mode** — audio-stage rooms where moderators and speakers appear on stage while up to 200 listeners join the audience. Listeners can raise their hand to queue for the stage, moderators can approve (as session-only speakers), invite listeners to speak, pause requests, dismiss with a cooldown, or mute speakers for everyone, and speakers can step back to the audience anytime. See [Stage rooms](docs/stage-rooms.md).
- **Video and screen sharing** — enabled by default for logged-in users. Each room gets a full page at `/live/r/<slug>` with a tile grid; camera and screen share toggle without renegotiation, and senders only encode toward peers who are actually watching the page. Rooms can opt out individually. See [Video](#video).
- **Video settings with background blur** — a per-room video settings modal with a live preview, camera device picker, and MediaPipe-powered background blur with an adjustable strength slider. See [Background Blur](#background-blur).
- **User-to-user file transfers** — optional mesh-room transfers with a configurable per-file maximum (100 MiB by default), with explicit acceptance, progress/cancel controls, and attachment-only saving. Disabled by default; files are not uploaded to Discourse or scanned for viruses. See [File transfers](docs/file-transfers.md).
- **Pure browser WebRTC** — signaling through Discourse + MessageBus; media stays peer-to-peer, no SFU/MCU required.
- **Optional LiveKit SFU** — point the plugin at a self-hosted LiveKit server and route all rooms (or individually opted-in rooms) through it for enterprise-scale calls; everything else keeps working identically. See [LiveKit](#livekit-media-server-sfu).

## Installation

Live is a core plugin bundled with Discourse — no installation needed. Enable it via **Admin > Settings > Plugins > live enabled**.

The plugin seeds a default "Watercooler" room on first enable.

## Configuration

| Setting                              | Description                                                                          |
| ------------------------------------ | ------------------------------------------------------------------------------------ |
| `live_file_transfer_max_size_mb` | Per-file maximum in binary MiB (1 MiB = 1,048,576 bytes). Default 100; integer range 1–102400 (100 GiB). Receive disk budget is twice the current maximum, including files awaiting deletion; browser quotas still apply. Streaming window remains 8 MiB. |
| `live_file_transfer_allowed_groups` | Groups allowed to send mesh-room files (empty by default; disables all transfers). See [File transfers](docs/file-transfers.md). |
| `live_enabled`                    | Master switch.                                                                       |
| `live_allowed_groups`             | Groups that can access live rooms (default: everyone).                              |
| `live_create_room_allowed_groups` | Groups that can create new rooms (default: admins, moderators, TL2).                 |
| `live_direct_calls_allowed_groups` | Groups that can start direct calls (default: staff).                                 |
| `live_max_rooms_per_user`         | Max rooms per creator (default 5).                                                   |
| `live_participant_ttl_seconds`    | Redis presence TTL in seconds (default 30). Client heartbeat refreshes every 10s.    |
| `live_video_allowed_groups`       | Groups that can share their camera (default: logged-in users). Empty turns cameras off site-wide. |
| `live_screen_share_allowed_groups` | Groups that can share their screen (default: logged-in users). Empty turns screen sharing off site-wide. |
| `live_local_recording_allowed_groups` | Groups that can record calls locally in the browser (default: logged-in users). Empty turns local recording off. |
| `live_video_max_publishers`       | Max simultaneous video/screen publishers per room (default 8).                       |
| `live_video_background_blur_enabled` | Allow users to blur their camera background (default on; requires video).        |
| `live_subtitles_enabled`          | Allow viewers to turn on local live subtitles (default on; requires WebGPU).         |
| `live_stt_model_base_url`         | Optional base URL for a self-hosted mirror of the subtitles models (default: HuggingFace). |
| `live_stun_servers`               | STUN server addresses (pipe-separated).                                              |
| `live_turn_servers`               | TURN server addresses for NAT traversal.                                             |
| `live_livekit_url`                | WebSocket URL of a self-hosted LiveKit server (empty = mesh only).                   |
| `live_livekit_api_key` / `_api_secret` | LiveKit API credentials used to sign short-lived room tokens.                   |
| `live_livekit_room_policy`        | Which rooms use LiveKit: `disabled` (default), `per_room`, or `all_rooms`.           |

## Video

When a user's groups allow camera or screen sharing (and the room's own video toggle is on), the room view at `/live/r/<slug>` shows a video grid alongside the usual controls. Audio joins stay sidebar-first and unchanged; video lives on the page.

- Still pure mesh: a video m-line is pre-negotiated on every peer connection, so toggling the camera or a screen share is a `replaceTrack` with no renegotiation.
- Senders attach video only toward participants currently on the room page (`watching_video` presence flag) — every skipped peer saves a full encoder session.
- Encoding quality scales down with watcher count (720p ≤3 watchers, 480p ≤6, 360p beyond) and is capped by `live_video_max_publishers`.
- Camera and screen share are mutually exclusive per user. In stage rooms, moderators and speakers can publish camera and screen shares when video is enabled; listeners remain receive-only.
- On LiveKit-routed rooms the mesh details above are handled by the SFU instead: each track is published once with simulcast, and per-watcher gating happens on the subscriber side. The UI, the `watching_video` flag, and the publisher cap behave identically.

See `docs/roadmap/video-screenshare.md` for the full design.

### Screen sharing troubleshooting

Screen sharing has more environmental dependencies than the camera, and failures surface as a generic `NotAllowedError` in the browser console:

- **Linux on Wayland**: capture goes through `xdg-desktop-portal` + PipeWire. If the picker never appears and the error is instant, check `systemctl --user is-active graphical-session.target xdg-desktop-portal` — a compositor session that isn't wired into systemd (common on minimal window manager setups) leaves the portal unable to start. The camera is unaffected, which makes this easy to misread as an application bug.
- **macOS Firefox**: needs Screen Recording permission in System Settings, and only picks it up after a full browser restart.
- **Insecure dev origins**: `getDisplayMedia` hard-requires a secure context. Firefox's `about:config` overrides that unlock `getUserMedia` on plain-http dev hosts do **not** extend to screen capture — use `https://` or a `localhost` origin.

## Background Blur

Camera publishers can blur their background from the video settings modal (cog menu on the room page). Person segmentation runs entirely on the publisher's device using [MediaPipe](https://github.com/google-ai-edge/mediapipe) selfie segmentation (Apache-2.0), compiled to WebAssembly — no media leaves the browser unprocessed, and viewers pay no extra cost.

```
Camera → hidden <video> → MediaPipe ImageSegmenter (person mask)
       → canvas composite (blurred frame + sharp person cutout)
       → canvas.captureStream() → WebRTC peers
```

The blur strength slider adjusts the composite live; the toggle swaps tracks on all peers via `replaceTrack` without renegotiation. Preferences persist per device via `localStorage`.

The MediaPipe runtime, wasm binaries, and the `selfie_segmenter.tflite` model (all Apache-2.0, © Google) are vendored in the [discourse_voice_assets](https://github.com/discourse/discourse_voice_assets) gem (served here from `public/javascripts/<gem version>/mediapipe/`). Its `scripts/fetch-mediapipe-assets.sh` pins the `@mediapipe/tasks-vision` npm version and the model version, and verifies the model's SHA-256 checksum.

## LiveKit media server (SFU)

By default media is pure peer-to-peer, which is ideal for small rooms but scales upstream bandwidth with room size. Deploy your own [LiveKit](https://livekit.io) server and set `live_livekit_url`, `live_livekit_api_key`, `live_livekit_api_secret`, and `live_livekit_room_policy` to route rooms through it — each participant then publishes every track exactly once, whatever the room size.

- The server picks each call's transport when its first participant joins and pins it for the whole call; a room is never split across transports, and setting changes only affect the next call.
- Presence, sessions, stats, mute/deafen/PTT, noise suppression, and background blur are transport-independent — they behave identically on both paths.
- The pinned `livekit-client` SDK is vendored in the discourse_voice_assets gem (served from `public/javascripts/<gem version>/livekit/`; rebuild with the gem's `scripts/build-livekit-bundle.sh`) and is only ever loaded in the browser for LiveKit-routed rooms — mesh installs ship zero LiveKit bytes.

See [docs/livekit.md](docs/livekit.md) for the full deployment runbook (provisioning, firewall/CSP notes, verification, emergency levers) and the manual browser checklist.

## Noise Suppression

Selectable AI noise-suppression engines running as WebAssembly AudioWorklets. Users pick a mode (None / Standard / an AI engine) from the voice settings modal or the mic button's dropdown; a badge on the mic button shows while an AI engine is confirmed active. The preference persists per device via `localStorage`. In AI modes the browser's native `noiseSuppression` constraint is turned off so filters never stack.

| Engine | Source | Assets | Profile |
|---|---|---|---|
| RNNoise | [xiph/rnnoise](https://github.com/xiph/rnnoise) @ v0.1.1 (classic model) | ~130KB wasm | lightweight, lowest CPU |
| DTLN | [dtln-rs](https://github.com/DataDog/dtln-rs) | ~6MB wasm | balanced |
| DeepFilterNet3 | [DeepFilterNet](https://github.com/Rikorose/DeepFilterNet) via tract | ~9.5MB wasm + 8MB model | best quality, highest CPU |

```
Microphone → AudioContext → AudioWorkletNode (engine) → MediaStreamDestination → WebRTC peers
```

All engines share one worklet runtime (`src/ns-worklet/runtime.js` in the discourse_voice_assets gem) and protocol: the main thread fetches the engine's assets and posts the bytes to the worklet, which instantiates them and answers a `ready` handshake once a warm-up denoise succeeds — only then is the suppressed track published, so an enabled mode always means the filter is really running.

Pre-built assets ship in the [discourse_voice_assets](https://github.com/discourse/discourse_voice_assets) gem under stable filenames, served from a gem-version-stamped path (`public/javascripts/<gem version>/<engine>/`) that the client learns from the site serializer — the versioned URL busts the immutable `/plugins/` caches, so a gem bump needs no plugin change. The gem's build scripts clone each upstream at a pinned commit (applying patches where needed); `spec/integrity/live_assets_spec.rb` pins the filenames the loaders reference against the gem's vendor tree.

## Live Subtitles

Opt-in, viewer-side captions: the user who enables subtitles transcribes the remote audio they already receive locally in the browser using either [parakeet.js](https://github.com/ysdede/parakeet.js) (Moondream's Parakeet Ultra or Redux, 25 European languages) or Cohere Transcribe 2 / 2 Nano (4-bit ONNX encoder on ORT WebGPU + native WGSL decoder adapted from [earshot](https://github.com/rjwittams/earshot), 14 global languages including Arabic, Chinese, Japanese, Korean, and Vietnamese) — no audio leaves the browser and nothing is required from the other participants, on either transport.

```
remote stream → Silero VAD (per participant) → utterance PCM → Worker (Parakeet / Cohere, WebGPU) → caption overlay
```

Each remote mic stream gets a [Silero VAD](https://github.com/ricky0123/vad) finding utterance boundaries; while a speaker keeps talking, the utterance-so-far is re-transcribed every ~1.5s as a provisional line that updates in place, and the speech-end pass finalizes it. Utterances are transcribed by one shared model in a Web Worker (no COOP/COEP headers required). Requires WebGPU; gated by the `live_subtitles_enabled` site setting.

Each user picks the model in their voice settings (stored per browser, like the noise-suppression mode; registry in `lib/live/stt-models.js`): **Cohere Transcribe 2 Nano** (~280 MB, default, 14 global languages), **Cohere Transcribe 2** (~1.3 GB, 14 global languages), **Parakeet Ultra** (~410 MB, 25 European languages), or **Parakeet Redux** (~210 MB, 25 European languages). Switching reloads the worker on the new model, and the worker keeps only the current model in storage.

The runtime bundles (worker, VAD, onnxruntime, ~30 MB) are pinned and shipped in the discourse_voice_assets gem (served here from `public/javascripts/<gem version>/stt/`, built by the gem's `scripts/build-stt-assets.sh`). The model weights are **not** committed: they download on first use from Discourse's HuggingFace repository ([Discourse/Discourse-STT](https://huggingface.co/Discourse/Discourse-STT), pinned to a commit; kept in a durable Cache API store), or from a self-hosted mirror configured via `live_stt_model_base_url` — see [docs/subtitles-model-mirror.md](docs/subtitles-model-mirror.md) for what to mirror and how.

An end-to-end smoke check (`scripts/smoke-stt-worker.mjs`, real model on WebGPU in Chromium) lives in the gem alongside the build script.

## Development

```bash
bin/rspec plugins/live/spec          # Ruby specs
bin/lint plugins/live                # JS/SCSS/Ruby lint
```

Key entry points:

- `app/controllers/live/rooms_controller.rb` — room CRUD, signaling relay, participant state (mute/deafen/video/watching)
- `app/controllers/live/page_controller.rb` — serves the full-page room view at `/live/r/:slug`
- `lib/live/guardian_extension.rb` — authorization (group-based access and room creation permissions)
- `assets/javascripts/discourse/app/services/live-webrtc.js` — WebRTC orchestration, audio controls, video/screen-share publishing, sound effects
- `assets/javascripts/discourse/initializers/live-sidebar.js` — sidebar section, click/context-menu handlers
- `assets/javascripts/discourse/components/live/room-page.gjs` — room page: tile grid, call controls, watching lifecycle

## Known Limitations

- The default peer-to-peer topology means large rooms may hit browser limits; rooms that outgrow it need a [LiveKit server](docs/livekit.md).
- No call recording or moderation tools beyond kick and the admin "End call" action.
