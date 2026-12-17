import liveLog from "discourse/plugins/live/discourse/lib/live/logger";
// Camera background blur.
//
// Runs the raw camera stream through MediaPipe selfie segmentation and
// composites each frame on a canvas — blurred frame behind, sharp person
// cutout in front — then captures the canvas as the outgoing stream.
// Mirrors the NoiseSuppressionManager contract: setup(raw stream) returns
// the processed stream; the caller keeps ownership of the raw stream.
import { liveAssetUrl } from "./live-assets.js";

// Pre-rename key, kept so saved preferences survive.
const ENABLED_KEY = "voice_video_blur_enabled";
const AMOUNT_KEY = "voice_video_blur_amount";

// Bounds the wait for the hidden <video> to start playing. Without it, a
// raw stream whose track ends mid-setup could hang the caller forever.
const PLAY_TIMEOUT_MS = 10000;

export const DEFAULT_BLUR_AMOUNT = 50;

// Blur radius in px at 720p with the slider at 100; scales with the actual
// frame height so the effect looks the same at any capture resolution.
const MAX_BLUR_PX = 40;

// Feather the upscaled mask so the person edge blends instead of cutting.
const MASK_FEATHER_PX = 3;

// The wasm runtime and model stay resident after first use so re-enabling
// blur is instant; every manager instance shares one segmenter.
let segmenterPromise = null;

// VIDEO-mode segmentation requires strictly increasing timestamps across
// all users of the shared segmenter.
let lastTimestamp = 0;

let canvasFilterSupported = null;
let visionLoaderOverride = null;

function mediapipeBase() {
  return liveAssetUrl("mediapipe");
}

async function importVisionBundle(base) {
  if (visionLoaderOverride) {
    return await visionLoaderOverride(base);
  }
  return await import(/* @vite-ignore */ `${base}/vision_bundle.js`);
}

export function setCanvasFilterSupportForTesting(override) {
  canvasFilterSupported = override;
}

export function setVisionLoaderForTesting(loader) {
  visionLoaderOverride = loader;
  segmenterPromise = null;
}

export function supportsCanvasFilter() {
  if (typeof canvasFilterSupported === "boolean") {
    return canvasFilterSupported;
  }

  try {
    const canvas = document.createElement("canvas");
    canvas.width = 4;
    canvas.height = 1;
    const ctx = canvas.getContext("2d");
    if (!ctx || !("filter" in ctx)) {
      canvasFilterSupported = false;
      return false;
    }
    ctx.filter = "blur(2px)";
    ctx.fillStyle = "#fff";
    ctx.fillRect(0, 0, 2, 1);
    const data = ctx.getImageData(2, 0, 1, 1).data;
    canvasFilterSupported = data[3] > 0;
  } catch {
    canvasFilterSupported = false;
  }

  return canvasFilterSupported;
}

// Separable edge-clamped sliding-window RGB blur for browsers whose 2D canvas
// context ignores ctx.filter (sets alpha to 255).
export function boxBlurRgb(
  data,
  width,
  height,
  radius,
  passes = 2,
  scratch = null
) {
  const r = Math.floor(radius);
  if (!(r > 0) || width <= 0 || height <= 0) {
    return;
  }

  const kernelSize = r * 2 + 1;
  const needed = width * height * 4;
  const buf =
    scratch && scratch.length >= needed
      ? scratch
      : new Uint8ClampedArray(needed);
  const totalPasses = Math.max(1, Math.floor(passes));
  const stride = width * 4;

  for (let pass = 0; pass < totalPasses; pass++) {
    for (let y = 0; y < height; y++) {
      const rowOffset = y * stride;
      let rSum = 0;
      let gSum = 0;
      let bSum = 0;

      for (let k = -r; k <= r; k++) {
        const cx = Math.min(width - 1, Math.max(0, k));
        const idx = rowOffset + cx * 4;
        rSum += data[idx];
        gSum += data[idx + 1];
        bSum += data[idx + 2];
      }

      for (let x = 0; x < width; x++) {
        const dst = rowOffset + x * 4;
        buf[dst] = Math.round(rSum / kernelSize);
        buf[dst + 1] = Math.round(gSum / kernelSize);
        buf[dst + 2] = Math.round(bSum / kernelSize);
        buf[dst + 3] = 255;

        const outIdx = rowOffset + Math.max(0, x - r) * 4;
        const inIdx = rowOffset + Math.min(width - 1, x + r + 1) * 4;
        rSum += data[inIdx] - data[outIdx];
        gSum += data[inIdx + 1] - data[outIdx + 1];
        bSum += data[inIdx + 2] - data[outIdx + 2];
      }
    }

    for (let x = 0; x < width; x++) {
      const colOffset = x * 4;
      let rSum = 0;
      let gSum = 0;
      let bSum = 0;

      for (let k = -r; k <= r; k++) {
        const cy = Math.min(height - 1, Math.max(0, k));
        const idx = cy * stride + colOffset;
        rSum += buf[idx];
        gSum += buf[idx + 1];
        bSum += buf[idx + 2];
      }

      for (let y = 0; y < height; y++) {
        const dst = y * stride + colOffset;
        data[dst] = Math.round(rSum / kernelSize);
        data[dst + 1] = Math.round(gSum / kernelSize);
        data[dst + 2] = Math.round(bSum / kernelSize);
        data[dst + 3] = 255;

        const outIdx = Math.max(0, y - r) * stride + colOffset;
        const inIdx = Math.min(height - 1, y + r + 1) * stride + colOffset;
        rSum += buf[inIdx] - buf[outIdx];
        gSum += buf[inIdx + 1] - buf[outIdx + 1];
        bSum += buf[inIdx + 2] - buf[outIdx + 2];
      }
    }
  }
}

export function boxBlurAlpha(data, width, height, radius, scratch = null) {
  const r = Math.floor(radius);
  if (!(r > 0) || width <= 0 || height <= 0) {
    return;
  }

  const kernelSize = r * 2 + 1;
  const needed = width * height;
  const buf =
    scratch && scratch.length >= needed
      ? scratch
      : new Uint8ClampedArray(needed);

  for (let y = 0; y < height; y++) {
    const rowPixelOffset = y * width;
    let aSum = 0;

    for (let k = -r; k <= r; k++) {
      const cx = Math.min(width - 1, Math.max(0, k));
      aSum += data[(rowPixelOffset + cx) * 4 + 3];
    }

    for (let x = 0; x < width; x++) {
      buf[rowPixelOffset + x] = Math.round(aSum / kernelSize);

      const outIdx = (rowPixelOffset + Math.max(0, x - r)) * 4 + 3;
      const inIdx = (rowPixelOffset + Math.min(width - 1, x + r + 1)) * 4 + 3;
      aSum += data[inIdx] - data[outIdx];
    }
  }

  for (let x = 0; x < width; x++) {
    let aSum = 0;

    for (let k = -r; k <= r; k++) {
      const cy = Math.min(height - 1, Math.max(0, k));
      aSum += buf[cy * width + x];
    }

    for (let y = 0; y < height; y++) {
      data[(y * width + x) * 4 + 3] = Math.round(aSum / kernelSize);

      const outVal = buf[Math.max(0, y - r) * width + x];
      const inVal = buf[Math.min(height - 1, y + r + 1) * width + x];
      aSum += inVal - outVal;
    }
  }
}

function waitForVideoDimensions(video, timeoutMs) {
  if (video.videoWidth > 0 && video.videoHeight > 0) {
    return Promise.resolve();
  }

  return new Promise((resolve, reject) => {
    let settled = false;
    let timer;

    const cleanup = () => {
      clearTimeout(timer);
      video.removeEventListener("loadeddata", onReady);
      video.removeEventListener("loadedmetadata", onReady);
      video.removeEventListener("resize", onReady);
    };

    const onReady = () => {
      if (!settled && video.videoWidth > 0 && video.videoHeight > 0) {
        settled = true;
        cleanup();
        resolve();
      }
    };

    timer = setTimeout(
      () => {
        if (!settled) {
          settled = true;
          cleanup();
          reject(new Error("camera stream produced no video frames"));
        }
      },
      Math.max(0, timeoutMs)
    );

    video.addEventListener("loadeddata", onReady);
    video.addEventListener("loadedmetadata", onReady);
    video.addEventListener("resize", onReady);
  });
}

export async function loadSegmenter() {
  segmenterPromise ||= (async () => {
    const base = mediapipeBase();
    const vision = await importVisionBundle(base);
    const fileset = await vision.FilesetResolver.forVisionTasks(`${base}/wasm`);
    const baseOptions = {
      modelAssetPath: `${base}/selfie_segmenter.tflite`,
      delegate: "GPU",
    };
    const segmenterOptions = {
      runningMode: "VIDEO",
      outputConfidenceMasks: true,
      outputCategoryMask: false,
    };

    try {
      return await vision.ImageSegmenter.createFromOptions(fileset, {
        ...segmenterOptions,
        baseOptions,
      });
    } catch (error) {
      liveLog.warn(
        "[live] GPU background blur segmenter unavailable, falling back to CPU",
        error
      );
      return await vision.ImageSegmenter.createFromOptions(fileset, {
        ...segmenterOptions,
        baseOptions: { ...baseOptions, delegate: "CPU" },
      });
    }
  })();

  try {
    return await segmenterPromise;
  } catch (error) {
    // Allow a retry after a transient failure (e.g. offline asset fetch).
    segmenterPromise = null;
    throw error;
  }
}

export default class BackgroundBlurManager {
  static isSupported() {
    return (
      typeof HTMLCanvasElement !== "undefined" &&
      typeof HTMLCanvasElement.prototype.captureStream === "function" &&
      typeof WebAssembly !== "undefined"
    );
  }

  static isPreferred() {
    try {
      return localStorage.getItem(ENABLED_KEY) === "1";
    } catch {
      return false;
    }
  }

  static setPreference(enabled) {
    try {
      if (enabled) {
        localStorage.setItem(ENABLED_KEY, "1");
      } else {
        localStorage.removeItem(ENABLED_KEY);
      }
    } catch {
      // ignore storage errors
    }
  }

  static storedAmount() {
    try {
      const value = parseInt(localStorage.getItem(AMOUNT_KEY), 10);
      if (Number.isFinite(value)) {
        return Math.max(0, Math.min(100, value));
      }
    } catch {
      // ignore storage errors
    }
    return DEFAULT_BLUR_AMOUNT;
  }

  static storeAmount(value) {
    try {
      localStorage.setItem(AMOUNT_KEY, String(value));
    } catch {
      // ignore storage errors
    }
  }

  #video = null;
  #outputCanvas = null;
  #outputCtx = null;
  #personCanvas = null;
  #personCtx = null;
  #maskCanvas = null;
  #maskCtx = null;
  #maskImageData = null;
  #blurCanvas = null;
  #blurCtx = null;
  #blurScratch = null;
  #maskBlurScratch = null;
  #useCanvasFilter = false;
  #segmenter = null;
  #stream = null;
  #running = false;
  #frameCallbackId = null;
  #timerId = null;
  #amount = DEFAULT_BLUR_AMOUNT;
  #onVisibilityChange = () => this.#rescheduleRender();

  get active() {
    return this.#running;
  }

  get stream() {
    return this.#stream;
  }

  setAmount(value) {
    this.#amount = Math.max(0, Math.min(100, value));
  }

  async setup(rawStream, amount = BackgroundBlurManager.storedAmount()) {
    this.#amount = Math.max(0, Math.min(100, amount));

    const rawTrack = rawStream.getVideoTracks()[0];
    if (!rawTrack || rawTrack.readyState !== "live") {
      throw new Error("raw video stream is not live");
    }

    this.#segmenter = await loadSegmenter();

    const video = document.createElement("video");
    video.muted = true;
    video.playsInline = true;
    video.srcObject = rawStream;
    video.setAttribute("aria-hidden", "true");
    // Avoid opacity: 0 so WebKit does not throttle video decoding or rVFC.
    video.style.cssText =
      "position:fixed;top:0;left:0;width:1px;height:1px;opacity:0.001;pointer-events:none;z-index:-1";

    // Some browsers reject playback unless the video is attached to the document.
    this.#video = video;
    document.body.appendChild(video);

    const deadline = Date.now() + PLAY_TIMEOUT_MS;
    let playTimer;
    try {
      await Promise.race([
        video.play(),
        new Promise((_, reject) => {
          playTimer = setTimeout(
            () => reject(new Error("camera stream failed to start")),
            PLAY_TIMEOUT_MS
          );
        }),
      ]);
      clearTimeout(playTimer);
      await waitForVideoDimensions(video, deadline - Date.now());
    } finally {
      clearTimeout(playTimer);
    }

    this.#useCanvasFilter = supportsCanvasFilter();
    this.#outputCanvas = document.createElement("canvas");
    this.#outputCtx = this.#outputCanvas.getContext("2d");
    this.#personCanvas = document.createElement("canvas");
    this.#personCtx = this.#personCanvas.getContext("2d");
    this.#maskCanvas = document.createElement("canvas");
    this.#maskCtx = this.#maskCanvas.getContext("2d");

    if (!this.#useCanvasFilter) {
      this.#blurCanvas = document.createElement("canvas");
      this.#blurCtx = this.#blurCanvas.getContext("2d", {
        willReadFrequently: true,
      });
    }

    this.#running = true;
    document.addEventListener("visibilitychange", this.#onVisibilityChange);

    // Paint the first frame before capturing so the track never starts black.
    this.#renderFrame();
    this.#scheduleRender();

    this.#stream = this.#outputCanvas.captureStream(30);
    return this.#stream;
  }

  teardown() {
    this.#running = false;
    document.removeEventListener("visibilitychange", this.#onVisibilityChange);
    this.#cancelScheduledRender();

    this.#stream?.getTracks().forEach((track) => track.stop());
    this.#stream = null;

    if (this.#video) {
      this.#video.srcObject = null;
      this.#video.remove();
      this.#video = null;
    }

    // The shared segmenter stays loaded for the next enable.
    this.#segmenter = null;
    this.#outputCanvas = null;
    this.#outputCtx = null;
    this.#personCanvas = null;
    this.#personCtx = null;
    this.#maskCanvas = null;
    this.#maskCtx = null;
    this.#maskImageData = null;
    this.#blurCanvas = null;
    this.#blurCtx = null;
    this.#blurScratch = null;
    this.#maskBlurScratch = null;
    this.#useCanvasFilter = false;
  }

  #scheduleRender() {
    if (!this.#running) {
      return;
    }

    // rVFC/rAF stall in hidden tabs, which would freeze the outgoing video
    // for everyone watching; fall back to a timer (browser-clamped, but the
    // stream keeps moving).
    if (document.hidden || !this.#video.requestVideoFrameCallback) {
      const delay = document.hidden ? 100 : 1000 / 30;
      this.#timerId = setTimeout(() => this.#render(), delay);
    } else {
      this.#frameCallbackId = this.#video.requestVideoFrameCallback(() =>
        this.#render()
      );
    }
  }

  #cancelScheduledRender() {
    if (this.#frameCallbackId && this.#video?.cancelVideoFrameCallback) {
      this.#video.cancelVideoFrameCallback(this.#frameCallbackId);
    }
    this.#frameCallbackId = null;

    if (this.#timerId) {
      clearTimeout(this.#timerId);
      this.#timerId = null;
    }
  }

  #rescheduleRender() {
    if (!this.#running) {
      return;
    }
    this.#cancelScheduledRender();
    this.#scheduleRender();
  }

  #render() {
    if (!this.#running) {
      return;
    }

    try {
      this.#renderFrame();
    } catch (error) {
      liveLog.warn("[live] background blur frame failed", error);
    }

    this.#scheduleRender();
  }

  #renderFrame() {
    const video = this.#video;
    const width = video.videoWidth;
    const height = video.videoHeight;

    if (!width || !height) {
      return;
    }

    if (
      this.#outputCanvas.width !== width ||
      this.#outputCanvas.height !== height
    ) {
      this.#outputCanvas.width = width;
      this.#outputCanvas.height = height;
      this.#personCanvas.width = width;
      this.#personCanvas.height = height;
    }

    // Capture the video frame once via default source-over: WebKit's direct
    // HTMLVideoElement drawImage path ignores "source-in" and can bypass
    // canvas filters, so all subsequent compositing and segmentation read
    // #personCanvas before masking with "destination-in".
    const personCtx = this.#personCtx;
    personCtx.globalCompositeOperation = "source-over";
    personCtx.clearRect(0, 0, width, height);
    personCtx.drawImage(video, 0, 0, width, height);

    const timestamp = Math.max(performance.now(), lastTimestamp + 1);
    lastTimestamp = timestamp;

    // Callback form: the mask is only valid inside the callback, which runs
    // synchronously, so the mask canvas is current for the composite below.
    this.#segmenter.segmentForVideo(this.#personCanvas, timestamp, (result) =>
      this.#paintMask(result)
    );

    // Blurred background, overscanned so the blur doesn't produce
    // semi-transparent edges, with the masked person cutout composited on top.
    const ctx = this.#outputCtx;
    const blurPx = Math.round(
      (this.#amount / 100) * MAX_BLUR_PX * (height / 720)
    );

    if (blurPx > 0) {
      if (this.#useCanvasFilter) {
        ctx.filter = `blur(${blurPx}px)`;
        ctx.drawImage(
          this.#personCanvas,
          -blurPx,
          -blurPx,
          width + blurPx * 2,
          height + blurPx * 2
        );
        ctx.filter = "none";
      } else {
        this.#drawSoftwareBlurredBackground(
          ctx,
          this.#personCanvas,
          width,
          height,
          blurPx
        );
      }
    } else {
      ctx.drawImage(this.#personCanvas, 0, 0, width, height);
    }

    personCtx.globalCompositeOperation = "destination-in";
    if (this.#useCanvasFilter) {
      personCtx.filter = `blur(${MASK_FEATHER_PX}px)`;
      personCtx.drawImage(this.#maskCanvas, 0, 0, width, height);
      personCtx.filter = "none";
    } else {
      personCtx.drawImage(this.#maskCanvas, 0, 0, width, height);
    }
    personCtx.globalCompositeOperation = "source-over";

    ctx.drawImage(this.#personCanvas, 0, 0);
  }

  #drawSoftwareBlurredBackground(ctx, source, width, height, blurPx) {
    const scale = Math.min(0.5, Math.max(0.125, 4 / blurPx));
    const blurWidth = Math.max(16, Math.round(width * scale));
    const blurHeight = Math.max(16, Math.round(height * scale));

    if (
      this.#blurCanvas.width !== blurWidth ||
      this.#blurCanvas.height !== blurHeight
    ) {
      this.#blurCanvas.width = blurWidth;
      this.#blurCanvas.height = blurHeight;
      this.#blurScratch = new Uint8ClampedArray(blurWidth * blurHeight * 4);
    }

    const blurCtx = this.#blurCtx;
    blurCtx.drawImage(source, 0, 0, blurWidth, blurHeight);
    const imageData = blurCtx.getImageData(0, 0, blurWidth, blurHeight);
    const radius = Math.max(1, Math.round(blurPx * scale));
    boxBlurRgb(
      imageData.data,
      blurWidth,
      blurHeight,
      radius,
      2,
      this.#blurScratch
    );
    blurCtx.putImageData(imageData, 0, 0);

    const prevSmoothing = ctx.imageSmoothingEnabled;
    const prevQuality = ctx.imageSmoothingQuality;
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = "high";
    ctx.drawImage(this.#blurCanvas, 0, 0, width, height);
    ctx.imageSmoothingEnabled = prevSmoothing;
    ctx.imageSmoothingQuality = prevQuality;
  }

  #paintMask(result) {
    const masks = result.confidenceMasks;
    if (!masks?.length) {
      return;
    }

    // The selfie model has categories background(0) / person(1); some builds
    // emit a single person-confidence mask instead.
    const mask = masks.length > 1 ? masks[1] : masks[0];
    const { width, height } = mask;

    if (
      !this.#maskImageData ||
      this.#maskImageData.width !== width ||
      this.#maskImageData.height !== height
    ) {
      this.#maskCanvas.width = width;
      this.#maskCanvas.height = height;
      this.#maskImageData = this.#maskCtx.createImageData(width, height);
      this.#maskImageData.data.fill(255);
    }

    const values = mask.getAsFloat32Array();
    const data = this.#maskImageData.data;
    for (let i = 0; i < values.length; i++) {
      data[i * 4 + 3] = values[i] * 255;
    }

    if (!this.#useCanvasFilter) {
      const pixelCount = width * height;
      if (!this.#maskBlurScratch || this.#maskBlurScratch.length < pixelCount) {
        this.#maskBlurScratch = new Uint8ClampedArray(pixelCount);
      }
      boxBlurAlpha(data, width, height, 2, this.#maskBlurScratch);
    }

    this.#maskCtx.putImageData(this.#maskImageData, 0, 0);
  }
}
