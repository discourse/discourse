import Uppy from "@uppy/core";
import { cacheShortUploadUrl } from "pretty-text/upload-short-url";
import { ajax } from "discourse/lib/ajax";
import { getUploadMarkdown } from "discourse/lib/uploads";
import Session from "discourse/models/session";

const PROBE_TIMEOUT_MS = 1500;

export function probeLocalVideoMetadata(file) {
  return new Promise((resolve) => {
    if (typeof document === "undefined" || !file) {
      resolve({});
      return;
    }

    const video = document.createElement("video");
    const objectUrl = URL.createObjectURL(file);
    let settled = false;

    const finish = (meta) => {
      if (settled) {
        return;
      }
      settled = true;
      clearTimeout(timer);
      URL.revokeObjectURL(objectUrl);
      resolve(meta);
    };

    const timer = setTimeout(() => finish({}), PROBE_TIMEOUT_MS);

    video.preload = "metadata";
    video.muted = true;
    video.onloadedmetadata = () => {
      finish({
        width: video.videoWidth || undefined,
        height: video.videoHeight || undefined,
        duration_ms:
          Number.isFinite(video.duration) && video.duration > 0
            ? Math.round(video.duration * 1000)
            : undefined,
      });
    };
    video.onerror = () => finish({});
    video.src = objectUrl;
  });
}

function isSameOrigin(url) {
  return new URL(url, window.location.href).origin === window.location.origin;
}

function uploadViaPut({ file, uploadUrl, headers, onProgress, signal }) {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open("PUT", uploadUrl, true);
    Object.entries(headers || {}).forEach(([key, value]) => {
      xhr.setRequestHeader(key, value);
    });
    const hasContentType = Object.keys(headers || {}).some(
      (key) => key.toLowerCase() === "content-type"
    );
    if (file.type && !hasContentType) {
      xhr.setRequestHeader("Content-Type", file.type);
    }

    xhr.upload.onprogress = (event) => {
      if (event.lengthComputable && onProgress) {
        onProgress(Math.round((event.loaded / event.total) * 100));
      }
    };

    xhr.onload = () => {
      if (xhr.status >= 200 && xhr.status < 300) {
        resolve();
      } else {
        reject(new Error(`Direct video upload failed with HTTP ${xhr.status}`));
      }
    };

    xhr.onerror = () => reject(new Error("Direct video upload network error"));
    signal?.addEventListener(
      "abort",
      () => {
        reject(signal.reason);
        xhr.abort();
      },
      { once: true }
    );
    xhr.send(file);
  });
}

async function uploadViaTus({
  file,
  uploadUrl,
  headers,
  chunkSize,
  onProgress,
  signal,
}) {
  const { default: Tus } = await import("@uppy/tus");
  signal?.throwIfAborted();

  return new Promise((resolve, reject) => {
    const uppy = new Uppy({ autoProceed: true });
    uppy.use(Tus, {
      endpoint: uploadUrl,
      headers: headers || {},
      chunkSize: chunkSize || Infinity,
      retryDelays: [0, 1000, 3000, 5000],
      // Every upload targets a new remote video, so resuming an earlier one for the same
      // file would send its bytes to the wrong video.
      storeFingerprintForResuming: false,
      removeFingerprintOnSuccess: true,
      // An upload opened through this site needs the session's token, which the provider
      // receiving the bytes must never see.
      onBeforeRequest: (request) => {
        if (isSameOrigin(request.getURL())) {
          request.setHeader("X-CSRF-Token", Session.currentProp("csrfToken"));
        }
      },
    });

    uppy.on("upload-progress", (_f, progress) => {
      if (progress.bytesTotal > 0 && onProgress) {
        onProgress(
          Math.round((progress.bytesUploaded / progress.bytesTotal) * 100)
        );
      }
    });

    uppy.on("complete", (result) => {
      uppy.destroy();
      if (result.failed?.length) {
        reject(new Error(result.failed[0].error || "TUS video upload failed"));
      } else {
        resolve();
      }
    });

    uppy.on("error", (err) => {
      uppy.destroy();
      reject(err);
    });

    signal?.addEventListener(
      "abort",
      () => {
        uppy.destroy();
        reject(signal.reason);
      },
      { once: true }
    );

    uppy.addFile({
      name: file.name,
      type: file.type || "video/mp4",
      data: file,
      meta: { title: file.name },
    });
  });
}

/**
 * Sends a video straight to the provider that will host it.
 *
 * Aborting `signal` stops the transfer and rejects with the signal's reason. Once the
 * provider has been told to expect the video, a rejection of any kind also has it
 * discarded.
 */
export async function performDirectVideoUpload(
  file,
  { onProgress, signal } = {}
) {
  const probe = await probeLocalVideoMetadata(file);
  signal?.throwIfAborted();

  const session = await ajax("/videos/direct-uploads", {
    type: "POST",
    data: {
      filename: file.name,
      filesize: file.size,
      width: probe.width,
      height: probe.height,
      duration_ms: probe.duration_ms,
    },
  });

  try {
    signal?.throwIfAborted();

    const send =
      session.upload_strategy === "tus" ? uploadViaTus : uploadViaPut;
    await send({
      file,
      uploadUrl: session.upload_url,
      headers: session.headers,
      chunkSize: session.chunk_size,
      onProgress,
      signal,
    });

    const completed = await ajax(
      `/videos/direct-uploads/${session.video_token}/complete`,
      { type: "POST" }
    );
    signal?.throwIfAborted();

    cacheShortUploadUrl(completed.short_url, completed);
    return {
      upload: completed,
      markdown: getUploadMarkdown(completed),
    };
  } catch (error) {
    // The provider would otherwise keep, transcode and bill what it received.
    await ajax(`/videos/direct-uploads/${session.video_token}`, {
      type: "DELETE",
    }).catch(() => {});
    throw error;
  }
}
