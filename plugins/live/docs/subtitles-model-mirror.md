# Self-hosting the subtitles models (mirror)

By default, live subtitles download their speech-to-text model on first use
from Discourse's HuggingFace repository,
[Discourse/Discourse-STT](https://huggingface.co/Discourse/Discourse-STT). The
plugin pins it to a specific commit.

Some sites can't let browsers reach `huggingface.co`, or prefer not to:
airgapped deployments, enterprise networks, or anyone who wants to control
the bytes. They can serve the models themselves and point the
`live_stt_model_base_url` site setting at their own mirror.

Only the **model weights** are affected. The runtime bundles (worker, Cohere
tokenizer, VAD, onnxruntime) are always served from the plugin's own `public/`
directory and need no extra hosting.

## What to mirror

A mirror has one folder per model. Each user picks a model in their voice
settings, so mirror every folder. **Keep the folder names and file names
exactly as they are.**

| Folder | Model | Download per browser | Languages | License |
| --- | --- | --- | --- | --- |
| `cohere-transcribe-2-nano-q4/` | Cohere Transcribe 2 Nano (450M), 4-bit (default) | ~272–296 MB | 14 global | Apache-2.0 |
| `cohere-transcribe-2-q4/` | Cohere Transcribe 2 (2B), 4-bit | ~1.25–1.38 GB | 14 global | Apache-2.0 |
| `ultra-q4/` | Parakeet Ultra, 4-bit encoder | ~410 MB | 25 European | CC-BY-4.0 |
| `redux-w2a8/` | Parakeet Redux, 2-bit encoder | ~210 MB | 25 European | CC-BY-4.0 |

### Parakeet folders (`ultra-q4/`, `redux-w2a8/`)

Every Parakeet folder holds the same three files:

| File | Purpose |
| --- | --- |
| `encoder-model.onnx` | quantized encoder, a single file (runs on WebGPU) |
| `decoder_joint-model.int8.onnx` | int8 decoder/joint (runs on WASM) |
| `vocab.txt` | tokenizer vocabulary |

### Cohere folders (`cohere-transcribe-2-nano-q4/`, `cohere-transcribe-2-q4/`)

Every Cohere folder holds the WebGPU encoder pair (fp16 when `shader-f16` is
available, fp32 otherwise) and the native WGSL WebGPU decoder weights.
Word-alignment files (`align.onnx*`) and the ORT decoder (`decoder.onnx*`) are
not used.

| File | Purpose |
| --- | --- |
| `encoder-fp16.onnx` + `encoder-fp16.onnx.data` | 4-bit encoder with fp16 activations (WebGPU with `shader-f16`) |
| `encoder.onnx` + `encoder.onnx.data` | 4-bit encoder with fp32 activations (WebGPU without `shader-f16`) |
| `decoder.bin` + `decoder.json` | 4-bit weights for the native WGSL WebGPU decoder |

To download all four folders at the commit pinned in
`assets/javascripts/discourse/lib/live/stt-models.js`:

```bash
REV=adea09a3f301fb6f057b3911541789a700d3a25f
BASE="https://huggingface.co/Discourse/Discourse-STT/resolve/$REV"
PARAKEET_FILES="encoder-model.onnx decoder_joint-model.int8.onnx vocab.txt"
COHERE_FILES="encoder-fp16.onnx encoder-fp16.onnx.data encoder.onnx encoder.onnx.data decoder.bin decoder.json"

download() {
  mkdir -p "discourse-stt/$1"
  for f in $2; do
    curl -fL -o "discourse-stt/$1/$f" "$BASE/$1/$f"
  done
}

download cohere-transcribe-2-nano-q4 "$COHERE_FILES"
download cohere-transcribe-2-q4 "$COHERE_FILES"
download ultra-q4 "$PARAKEET_FILES"
download redux-w2a8 "$PARAKEET_FILES"
```

The plugin requests `<base_url>/<folder>/<file>` and nothing else.

## Hosting requirements

The files are fetched by the **browser**, from a Web Worker on the forum's
origin, not by the Discourse server. So the mirror must be reachable by your
users, and must speak CORS if it lives on a different origin:

- `Access-Control-Allow-Origin: <forum origin>` (or `*`) on every file.
- HTTPS, if the forum is served over HTTPS (mixed content is blocked).
- A correct `Content-Length`, which any static file server sends. It drives
  the download progress shown in the caption overlay. Range requests are
  not needed.
- Long-lived cache headers are recommended, because the files never change.

Example nginx location:

```nginx
location /models/discourse-stt/ {
  root /var/www;
  add_header Access-Control-Allow-Origin "https://forum.example.com";
  add_header Cache-Control "public, max-age=31536000, immutable";
}
```

Then set the site setting (the trailing slash is optional):

```
live_stt_model_base_url = https://cdn.example.com/models/discourse-stt
```

## Updating a mirror

Browsers keep a durable copy of the model they use and look it up by URL.
If you replace a file at the same URL, users who already have the old copy
keep it.

When the plugin moves to a new model revision, publish the new files under a
new directory and point the setting there. For example, put the revision in
the path: `.../discourse-stt/<rev>/`.

Each browser keeps only one model. Switching models, or changing the mirror
URL, frees the previous copy.

## Verifying a mirror

The end-to-end smoke harness lives in the `discourse_voice_assets` gem
repository, alongside the shipped worker bundle. It can run against a local
copy of any model folder:

```bash
flite -t "the quick brown fox jumps over the lazy dog" /tmp/fix.wav

# Parakeet model:
STT_MODEL_DIR=/path/to/discourse-stt/ultra-q4 \
  node scripts/smoke-stt-worker.mjs /tmp/fix.wav

# Cohere model:
STT_ENGINE=cohere STT_MODEL_DIR=/path/to/discourse-stt/cohere-transcribe-2-nano-q4 \
  node scripts/smoke-stt-worker.mjs /tmp/fix.wav
```

Or point it at the mirror itself with `STT_MODEL_BASE_URL=https://...`.
The harness loads the shipped worker in Chromium (WebGPU required) and fails
unless the fixture transcribes.
