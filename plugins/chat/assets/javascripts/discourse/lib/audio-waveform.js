import { isAudio } from "discourse/lib/uploads";

export const AUDIO_WAVEFORM_VERSION = 1;
export const AUDIO_WAVEFORM_BAR_COUNT = 40;

export function isVoiceMessageUpload(upload) {
  return (
    isAudio(upload?.original_filename) && upload.audio_waveform?.length > 0
  );
}

export function getVoiceMessageUpload(uploads) {
  if (uploads?.length === 1 && isVoiceMessageUpload(uploads[0])) {
    return uploads[0];
  }
}

export function formatAudioTime(seconds) {
  const total = Number.isFinite(seconds) ? Math.max(0, Math.floor(seconds)) : 0;
  const minutes = Math.floor(total / 60);
  const remainder = (total % 60).toString().padStart(2, "0");
  return `${minutes}:${remainder}`;
}

export function normalizeAudioPeaks(
  peaks,
  barCount = AUDIO_WAVEFORM_BAR_COUNT
) {
  if (!peaks.length) {
    return;
  }

  const amplitudes = [];

  for (let bar = 0; bar < barCount; bar++) {
    const start = Math.floor((bar / barCount) * peaks.length);
    const end = Math.max(
      start + 1,
      Math.ceil(((bar + 1) / barCount) * peaks.length)
    );
    const samples = peaks.slice(start, end);
    const peak = Math.max(...samples);
    const average =
      samples.reduce((sum, value) => sum + value, 0) / samples.length;
    amplitudes.push(average * 0.7 + peak * 0.3);
  }

  const maximum = Math.max(...amplitudes);
  if (!maximum) {
    return Array(barCount).fill(0);
  }

  return amplitudes.map((amplitude) =>
    Math.round(Math.sqrt(amplitude / maximum) * 255)
  );
}

export function encodeAudioWaveform(peaks) {
  const waveform = normalizeAudioPeaks(peaks);
  if (!waveform) {
    return;
  }

  return window.btoa(String.fromCharCode(...waveform));
}
