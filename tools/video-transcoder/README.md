# Discourse Remote Video Transcoder (Protocol v1)

Reference companion service implementing Discourse's open `remote_transcoder` HTTP protocol.

## Architecture

- **Zero storage credentials in the worker:** Discourse sends a presigned GET URL for the input and issues batch presigned PUT URLs (or local authenticated PUT URLs) via `/videos/transcoder/jobs/:token/presign-outputs`.
- **Sandboxed FFmpeg execution:** Runs as an unprivileged user with `-protocol_whitelist file,pipe` so FFmpeg cannot open network sockets.
- **Gold-plated defaults:**
  - CMAF fMP4 + HLS (`master.m3u8` + `<height>p/index.m3u8` + `init.mp4` + `seg_*.m4s`)
  - Capped ABR ladder (never upscales above source resolution)
  - CRF quality-driven encoding with maxrate/bufsize caps
  - HDR -> BT.709 SDR color conversion
  - Silent-video safe audio handling
  - Smart poster frame (`thumbnail` filter skipping black intro frames)
  - WebVTT scrubbing storyboard + tiled JPEG sprite sheet
  - Optional 720p progressive MP4 fallback (`+faststart`)

## Endpoints

All requests from Discourse carry:
- `X-Discourse-Video-Protocol: v1`
- `X-Discourse-Video-Timestamp: <unix-seconds>`
- `X-Discourse-Video-Signature: hex(HMAC-SHA256(shared_secret, "<timestamp>.<METHOD>\n<path>\n<body>"))`

`TRANSCODER_SHARED_SECRET` is required; the service refuses to start without it and rejects unsigned requests.

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/v1/health` | Capabilities handshake (encoders, queue depth, protocol version) |
| `POST` | `/v1/jobs` | Enqueue async transcode job |
| `GET` | `/v1/jobs/:job_id` | Poll job status (fallback if callback missed) |
| `DELETE` | `/v1/jobs/:job_id` | Cancel active transcode job |

## Running

```bash
TRANSCODER_SHARED_SECRET="change-me" \
TRANSCODER_LISTEN_ADDR=":8090" \
TRANSCODER_MAX_WORKERS=2 \
go run .
```

Then configure a **Remote Transcoder** provider in Discourse at **Admin → Config → Video**.
